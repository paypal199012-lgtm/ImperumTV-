import Foundation
import Network
import Darwin

/// AirPlay für Live-Sender: Der Fernseher holt ein AirPlay-Video selbst ab, kommt beim Anbieter aber oft nicht durch
/// (fremde Kennung, nur eine Verbindung erlaubt, nur TS). Deshalb holt das iPhone den Sender und bietet ihn im WLAN
/// als HLS an: Der TS-Strom wird an Schlüsselbildern in kurze Stücke geschnitten, nichts wird neu kodiert.
final class AirHLS: NSObject, URLSessionDataDelegate {
    static let shared = AirHLS()

    private struct Seg { let n: Int; let dur: Double; let data: Data; let gap: Bool }

    private let q = DispatchQueue(label: "airhls")
    private var listener: NWListener?
    private var port: UInt16 = 0
    private var token = ""
    private var gen = 0
    private var running = false
    private var upstream: URL?
    private var ua = ""
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var fails = 0
    private var onReady: ((URL?) -> Void)?

    // Zerlegen
    private var carry = Data()
    private var pat: [Data] = [], pmt: [Data] = []
    private var pmtPid = -1, videoPid = -1, videoType = 0, audioTypes: [Int] = []
    private var patCC: UInt8 = 0, pmtCC: UInt8 = 0
    private var cur = Data(), curStart = -1.0, lastPts = -1.0, curWall = Date(), curGap = false, haveKey = false
    private var segs: [Seg] = []
    private var nextN = 0
    private var target = 2
    private var droppedGaps = 0
    // Senderwechsel bei laufender Übertragung
    private var onSwitch: ((Bool?) -> Void)?
    private var firstNew = 0, oldTypes: [Int] = [], t0 = Date(), tFirst = -1.0, tReady = -1.0, tTv = -1.0, newTv = 0, newOwn = 0
    // Für den Bericht
    private var bytes = 0, tvReq = 0, tvSeg = 0, ownReq = 0, httpCode = 0

    private static let minSeg = 2.0, maxSeg = 10.0, keep = 14, listed = 7

    // MARK: Start / Stopp

    /// Sender holen; ready kommt auf dem Hauptfaden mit der WLAN-Adresse, sobald genug da ist (nil = klappt nicht)
    func start(_ url: URL, userAgent: String, ready: @escaping (URL?) -> Void) {
        q.async {
            self.reset()
            self.running = true
            self.gen += 1
            let g = self.gen
            self.upstream = url; self.ua = userAgent
            self.token = String(UInt64.random(in: 1...UInt64.max), radix: 36)
            self.onReady = ready
            self.clock()
            self.listen()
            self.fetch()
            self.q.asyncAfter(deadline: .now() + 20) { if self.gen == g { self.finish(nil) } }
        }
    }

    /// Anderen Sender in dieselbe laufende Übertragung holen: Adresse bleibt, der Fernseher muss nichts neu aufbauen.
    /// ready auf dem Hauptfaden: true = neuer Sender steht bereit, false = anderes Bild-/Tonformat (neu öffnen), nil = klappt nicht
    func change(_ url: URL, ready: @escaping (Bool?) -> Void) {
        q.async {
            guard self.running, self.onReady == nil, !self.segs.isEmpty else { DispatchQueue.main.async { ready(nil) }; return }
            self.gen += 1
            let g = self.gen
            self.task?.cancel(); self.task = nil
            self.upstream = url; self.fails = 0; self.bytes = 0
            self.oldTypes = [self.videoType] + self.audioTypes
            self.carry = Data(); self.pat = []; self.pmt = []; self.pmtPid = -1; self.videoPid = -1; self.videoType = 0; self.audioTypes = []
            self.cur = Data(); self.curStart = -1; self.lastPts = -1; self.haveKey = false; self.curGap = true
            self.firstNew = self.nextN; self.newTv = 0; self.newOwn = 0
            self.clock()
            self.onSwitch = ready
            self.fetch()
            self.q.asyncAfter(deadline: .now() + 15) { if self.gen == g { self.switched(nil) } }
        }
    }
    private func clock() { t0 = Date(); tFirst = -1; tReady = -1; tTv = -1 }
    private func switched(_ ok: Bool?) {
        guard let r = onSwitch else { return }
        onSwitch = nil
        DispatchQueue.main.async { r(ok) }
    }
    /// Wie viele Stücke des neuen Senders schon abgeholt wurden (Fernseher / dieses Gerät selbst)
    var fetched: (tv: Int, own: Int) { q.sync { (newTv, newOwn) } }
    /// Zeiten in Sekunden seit dem Umschalten: erste Daten vom Anbieter, bereit, vom Fernseher geholt
    var times: String { q.sync { String(format: "Anbieter %.1f · bereit %.1f · Fernseher %.1f", tFirst, tReady, tTv) } }

    func stop() { q.async { if self.running { self.reset() } } }

    /// Kurzer Stand für den Bericht (ohne Adressen)
    var info: String {
        q.sync {
            func hex(_ v: Int) -> String { "0x" + String(v, radix: 16) }
            return "Weiterreichen \(running ? "an" : "aus") · Bildart \(hex(videoType)) · Tonart \(audioTypes.map(hex).joined(separator: ",")) · Stücke \(nextN) · \(bytes / 1024) KB · HTTP \(httpCode) · Fernseher \(tvReq)/\(tvSeg) · selbst \(ownReq)"
        }
    }

    private func finish(_ u: URL?) {
        guard let r = onReady else { return }
        onReady = nil
        DispatchQueue.main.async { r(u) }
    }

    private func reset() {
        running = false; gen += 1; onReady = nil; onSwitch = nil; firstNew = 0; newTv = 0; newOwn = 0; droppedGaps = 0
        task?.cancel(); task = nil; session?.invalidateAndCancel(); session = nil
        listener?.cancel(); listener = nil; port = 0
        carry = Data(); pat = []; pmt = []; pmtPid = -1; videoPid = -1; videoType = 0; audioTypes = []
        cur = Data(); curStart = -1; lastPts = -1; curGap = false; haveKey = false
        segs = []; nextN = 0; target = 2; fails = 0
        bytes = 0; tvReq = 0; tvSeg = 0; ownReq = 0; httpCode = 0
    }

    // MARK: Sender holen

    private func fetch() {
        guard running, let u = upstream else { return }
        var req = URLRequest(url: u)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 24 * 3600
        let oq = OperationQueue(); oq.maxConcurrentOperationCount = 1; oq.underlyingQueue = q
        session?.invalidateAndCancel()
        let s = URLSession(configuration: cfg, delegate: self, delegateQueue: oq)
        session = s
        let t = s.dataTask(with: req)
        task = t
        t.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if dataTask === task { httpCode = (response as? HTTPURLResponse)?.statusCode ?? 0 }
        completionHandler(httpCode < 400 ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard running, dataTask === task else { return }
        if bytes == 0 && tFirst < 0 { tFirst = Date().timeIntervalSince(t0) }
        bytes += data.count
        if bytes > 200_000 { fails = 0 }
        feed(data)
    }

    func urlSession(_ session: URLSession, task t: URLSessionTask, didCompleteWithError error: Error?) {
        guard running, t === task else { return }
        task = nil
        fails += 1
        if fails > 6 { finish(nil); switched(nil); return }
        // Verbindung weg: neu holen, das nächste Stück beginnt mit einer Lücke
        carry = Data(); cur = Data(); curStart = -1; lastPts = -1; haveKey = false; curGap = !segs.isEmpty || onSwitch != nil
        let g = gen
        q.asyncAfter(deadline: .now() + (fails == 1 ? 0.4 : min(5, Double(fails - 1)))) { if self.gen == g { self.fetch() } }
    }

    // MARK: TS zerlegen

    private func feed(_ d: Data) {
        carry.append(d)
        let n = carry.count
        var i = 0
        carry.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            while i + 188 <= n {
                if b[i] != 0x47 || (i + 188 < n && b[i + 188] != 0x47) { i += 1; continue }
                packet(UnsafeBufferPointer(rebasing: b[i..<(i + 188)]))
                i += 188
            }
        }
        carry = i > 0 ? Data(carry.suffix(n - i)) : carry
    }

    private func packet(_ p: UnsafeBufferPointer<UInt8>) {
        let pid = (Int(p[1] & 0x1F) << 8) | Int(p[2])
        if pid == 0x1FFF { return }
        let start = (p[1] & 0x40) != 0, afc = (p[3] >> 4) & 3
        var off = 4, rai = false
        if afc & 2 != 0 { let l = Int(p[4]); if l > 0 { rai = (p[5] & 0x40) != 0 }; off = 5 + l }
        let hasPayload = afc & 1 != 0 && off < 188
        // Senderinfo merken; sie kommt an den Anfang jedes Stücks
        if pid == 0 {
            if start && hasPayload { pat = [Data(p)]; readPAT(p, off) }
            return
        }
        if pid == pmtPid {
            if start && hasPayload { pmt = [Data(p)]; readPMT(p, off) } else if !pmt.isEmpty && pmt.count < 4 { pmt.append(Data(p)) }
            return
        }
        guard videoPid >= 0 else { return }
        if pid == videoPid && start && hasPayload {
            let (pts, key) = pes(p, off)
            let isKey = key || rai
            if pts >= 0 {
                if curStart >= 0 {
                    var len = pts - curStart
                    let jump = lastPts >= 0 && abs(pts - lastPts) > 5
                    if jump || len < 0 { len = max(0.5, min(Self.maxSeg, Date().timeIntervalSince(curWall))) }
                    if jump || (isKey && len >= (nextN - firstNew < 3 ? 1.0 : Self.minSeg)) || len >= Self.maxSeg { cut(len); curGap = jump }
                }
                if curStart < 0 && (isKey || haveKey) { haveKey = true; begin(pts) }
                lastPts = pts
            }
        }
        if curStart >= 0 { cur.append(p) }
    }

    private func begin(_ pts: Double) {
        curStart = pts; curWall = Date()
        cur = Data(capacity: 2 << 20)
        for x in pat { cur.append(stamp(x, &patCC)) }
        for x in pmt { cur.append(stamp(x, &pmtCC)) }
    }

    private func stamp(_ d: Data, _ cc: inout UInt8) -> Data {
        var x = Data(d); x[3] = (x[3] & 0xF0) | cc; cc = (cc + 1) & 15
        return x
    }

    private func cut(_ len: Double) {
        segs.append(Seg(n: nextN, dur: len, data: cur, gap: curGap)); nextN += 1
        curGap = false
        target = max(target, Int(len.rounded(.up)))
        if segs.count > Self.keep { drop(segs.count - Self.keep) }
        cur = Data(); curStart = -1
        if onSwitch != nil {
            // Genug vom neuen Sender da: der alte fliegt aus der Liste
            let new = segs.filter { $0.n >= firstNew }, sum = new.reduce(0) { $0 + $1.dur }
            guard new.count >= 3 || (new.count >= 2 && sum >= 3) || sum >= 6 else { return }
            drop(segs.count - new.count)
            tReady = Date().timeIntervalSince(t0)
            switched([videoType] + audioTypes == oldTypes)
            return
        }
        let sum = segs.reduce(0) { $0 + $1.dur }
        if onReady != nil, segs.count >= 3 || (segs.count >= 2 && sum >= 3.5) || sum >= 7, port != 0, let ip = Self.wifiIP() {
            tReady = Date().timeIntervalSince(t0)
            finish(URL(string: "http://\(ip):\(port)/\(token)/live.m3u8"))
        }
    }

    private func drop(_ k: Int) {
        guard k > 0 else { return }
        droppedGaps += segs.prefix(k).filter { $0.gap }.count
        segs.removeFirst(k)
    }

    private func readPAT(_ p: UnsafeBufferPointer<UInt8>, _ off: Int) {
        let s = off + 1 + Int(p[off])
        guard s + 12 <= 188, p[s] == 0 else { return }
        var i = s + 8
        let end = min(188, s + 3 + ((Int(p[s + 1] & 0x0F) << 8) | Int(p[s + 2])) - 4)
        while i + 4 <= end {
            let prog = (Int(p[i]) << 8) | Int(p[i + 1]), pid = (Int(p[i + 2] & 0x1F) << 8) | Int(p[i + 3])
            if prog != 0 { if pid != pmtPid { pmtPid = pid; pmt = []; videoPid = -1 }; return }
            i += 4
        }
    }

    private func readPMT(_ p: UnsafeBufferPointer<UInt8>, _ off: Int) {
        let s = off + 1 + Int(p[off])
        guard s + 12 <= 188, p[s] == 2 else { return }
        let end = min(188, s + 3 + ((Int(p[s + 1] & 0x0F) << 8) | Int(p[s + 2])) - 4)
        var i = s + 12 + ((Int(p[s + 10] & 0x0F) << 8) | Int(p[s + 11])), at: [Int] = [], v = -1, vt = 0
        while i + 5 <= end {
            let t = Int(p[i]), pid = (Int(p[i + 1] & 0x1F) << 8) | Int(p[i + 2])
            if [0x01, 0x02, 0x1B, 0x24].contains(t) { if v < 0 { v = pid; vt = t } } else { at.append(t) }
            i += 5 + ((Int(p[i + 3] & 0x0F) << 8) | Int(p[i + 4]))
        }
        if v >= 0 { videoPid = v; videoType = vt; audioTypes = at }
    }

    /// Zeitmarke (Sekunden) und ob hier ein Schlüsselbild beginnt
    private func pes(_ p: UnsafeBufferPointer<UInt8>, _ o: Int) -> (Double, Bool) {
        guard o + 14 <= 188, p[o] == 0, p[o + 1] == 0, p[o + 2] == 1 else { return (-1, false) }
        let fl = p[o + 7] & 0xC0
        guard fl != 0 else { return (-1, false) }
        // Entschlüsselungszeit nehmen, wenn sie da ist: sie läuft gleichmäßig
        let t = fl == 0xC0 && o + 19 <= 188 ? o + 14 : o + 9
        var v = UInt64((p[t] >> 1) & 7)
        v = (v << 8) | UInt64(p[t + 1])
        v = (v << 7) | UInt64(p[t + 2] >> 1)
        v = (v << 8) | UInt64(p[t + 3])
        v = (v << 7) | UInt64(p[t + 4] >> 1)
        var i = o + 9 + Int(p[o + 8]), key = false
        while i + 4 < 188 {
            if p[i] == 0 && p[i + 1] == 0 && p[i + 2] == 1 {
                let c = p[i + 3]
                switch videoType {
                case 0x1B: if [5, 7].contains(c & 0x1F) { key = true }
                case 0x24: let k = (c >> 1) & 0x3F; if (k >= 16 && k <= 21) || k == 32 || k == 33 { key = true }
                default: if c == 0xB3 { key = true }
                }
                if key { break }
                i += 3
            } else { i += 1 }
        }
        return (Double(v) / 90000, key)
    }

    // MARK: Kleiner Server im WLAN

    private func listen() {
        guard let l = try? NWListener(using: .tcp, on: .any) else { return }
        listener = l
        l.stateUpdateHandler = { [weak self, weak l] st in
            guard let self = self, let l = l, l === self.listener else { return }
            if case .ready = st { self.port = l.port?.rawValue ?? 0 }
        }
        l.newConnectionHandler = { [weak self] c in
            guard let self = self else { c.cancel(); return }
            c.start(queue: self.q)
            self.read(c, Data())
        }
        l.start(queue: q)
    }

    private func read(_ c: NWConnection, _ had: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, done, err in
            guard let self = self, self.running else { c.cancel(); return }
            var all = had; if let d = d { all.append(d) }
            if let e = all.range(of: Data("\r\n\r\n".utf8)) {
                self.answer(c, String(decoding: all[..<e.lowerBound], as: UTF8.self), rest: Data(all[e.upperBound...]))
            } else if done || err != nil || all.count > 32768 { c.cancel() } else { self.read(c, all) }
        }
    }

    private func answer(_ c: NWConnection, _ head: String, rest: Data) {
        let lines = head.components(separatedBy: "\r\n"), first = (lines.first ?? "").split(separator: " ")
        guard first.count >= 2 else { c.cancel(); return }
        let path = String(first[1]).components(separatedBy: "?")[0], isHead = first[0] == "HEAD"
        var own = false
        if case .hostPort(let h, _) = c.endpoint { own = "\(h)".components(separatedBy: "%")[0] == Self.wifiIP() || "\(h)".hasPrefix("127.") }
        if own { ownReq += 1 } else { tvReq += 1 }
        var body: Data?, type = "application/vnd.apple.mpegurl"
        if path == "/\(token)/live.m3u8" { body = Data(playlist().utf8) }
        else if path.hasPrefix("/\(token)/s"), path.hasSuffix(".ts"), let n = Int(path.dropFirst(token.count + 3).dropLast(3)), let s = segs.first(where: { $0.n == n }) {
            body = s.data; type = "video/mp2t"
            if !own { tvSeg += 1 }
            if n >= firstNew && onSwitch == nil {
                if own { newOwn += 1 } else { newTv += 1 }
                if tTv < 0 { tTv = Date().timeIntervalSince(t0) }
            }
        }
        guard let b = body else {
            send(c, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n", nil, rest); return
        }
        var status = "200 OK", part = b, extra = ""
        if type == "video/mp2t", let r = lines.first(where: { $0.lowercased().hasPrefix("range: bytes=") }) {
            let v = r.dropFirst(13).components(separatedBy: "-")
            if let a = Int(v[0]), a < b.count {
                let z = min(b.count - 1, v.count > 1 ? Int(v[1]) ?? b.count - 1 : b.count - 1)
                if z >= a { part = b.subdata(in: a..<(z + 1)); status = "206 Partial Content"; extra = "Content-Range: bytes \(a)-\(z)/\(b.count)\r\n" }
            }
        }
        let h = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(part.count)\r\n\(extra)Accept-Ranges: bytes\r\nCache-Control: \(type == "video/mp2t" ? "max-age=60" : "no-cache")\r\nAccess-Control-Allow-Origin: *\r\nConnection: keep-alive\r\n\r\n"
        send(c, h, isHead ? nil : part, rest)
    }

    private func send(_ c: NWConnection, _ head: String, _ body: Data?, _ rest: Data) {
        var d = Data(head.utf8); if let b = body { d.append(b) }
        c.send(content: d, completion: .contentProcessed { [weak self] err in
            guard let self = self, err == nil, self.running else { c.cancel(); return }
            self.read(c, rest)                      // Verbindung bleibt für die nächste Anfrage offen
        })
    }

    private func playlist() -> String {
        // Während des Umschaltens bleibt die Liste des alten Senders stehen, bis der neue bereit ist
        let all = onSwitch == nil ? segs : segs.filter { $0.n < firstNew }
        let l = all.suffix(Self.listed)
        let disc = droppedGaps + all.dropLast(Self.listed).filter { $0.gap }.count
        var s = "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:\(target)\n#EXT-X-MEDIA-SEQUENCE:\(l.first?.n ?? 0)\n#EXT-X-DISCONTINUITY-SEQUENCE:\(disc)\n"
        for x in l {
            if x.gap { s += "#EXT-X-DISCONTINUITY\n" }
            s += String(format: "#EXTINF:%.3f,\n", x.dur) + "s\(x.n).ts\n"
        }
        return s
    }

    /// Eigene Adresse im WLAN (en0)
    static func wifiIP() -> String? {
        var ifa: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifa) == 0 else { return nil }
        defer { freeifaddrs(ifa) }
        var p = ifa
        while let c = p {
            if let a = c.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), String(cString: c.pointee.ifa_name) == "en0" {
                var h = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(a, socklen_t(a.pointee.sa_len), &h, socklen_t(h.count), nil, 0, NI_NUMERICHOST) == 0 { return String(cString: h) }
            }
            p = c.pointee.ifa_next
        }
        return nil
    }
}
