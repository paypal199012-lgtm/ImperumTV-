import Foundation
import Network

/// TEST „Gemeinsam schauen“: Sync-Messung auf Apple-Geräten.
/// VLC liest einen Live-Sender über einen kleinen Durchreicher auf 127.0.0.1. Dabei liest die App die Zeitmarken
/// aus dem Sendersignal mit (erste PCR/PTS). Zusammen mit der VLC-Zeit ergibt das die Zeitmarke des gezeigten Bildes –
/// vergleichbar mit Android (dort kommt sie direkt aus dem Player).
final class SyncTap: NSObject, URLSessionDataDelegate {
    static let shared = SyncTap()

    /// Messung an/aus (bleibt gespeichert)
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "syncProbe") }
        set { UserDefaults.standard.set(newValue, forKey: "syncProbe") }
    }

    private let q = DispatchQueue(label: "synctap")
    private var listener: NWListener?
    private(set) var port: UInt16 = 0
    private var conn: NWConnection?
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var upstream: URL?
    private var ua = ""
    private var gen = 0
    private var carry = Data()
    private var pcrPid = -1

    // Messwerte in ms (90-kHz-Takte / 90); -1 = noch unbekannt
    private(set) var firstPcrMs: Double = -1
    private(set) var firstPtsMs: Double = -1
    private(set) var lastPcrMs: Double = -1
    private(set) var lastPtsMs: Double = -1
    private(set) var bytes = 0

    /// Lokale Adresse, über die VLC den Sender lesen soll (nil = Durchreicher nicht bereit → direkt abspielen)
    /// Durchreicher schon vorab starten (sonst wartet das erste Öffnen kurz darauf)
    func prewarm() { DispatchQueue.global(qos: .userInitiated).async { self.startListener() } }

    func localURL(for url: URL, userAgent: String) -> URL? {
        startListener()
        guard port != 0 else { return nil }
        q.sync {
            gen += 1
            upstream = url; ua = userAgent
            firstPcrMs = -1; firstPtsMs = -1; lastPcrMs = -1; lastPtsMs = -1; bytes = 0
            carry = Data(); pcrPid = -1
            task?.cancel(); task = nil
            conn?.cancel(); conn = nil
        }
        return URL(string: "http://127.0.0.1:\(port)/s\(gen).ts")
    }

    func stop() {
        q.sync {
            gen += 1
            task?.cancel(); task = nil
            conn?.cancel(); conn = nil
            upstream = nil
        }
    }

    private func startListener() {
        if listener != nil {
            // Kurz warten, falls der Port noch vergeben wird
            for _ in 0..<20 where port == 0 { Thread.sleep(forTimeInterval: 0.02) }
            return
        }
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: params, on: .any) else { return }
        listener = l
        let sem = DispatchSemaphore(value: 0)
        l.stateUpdateHandler = { [weak self] st in
            if case .ready = st { self?.port = l.port?.rawValue ?? 0; sem.signal() }
            if case .failed = st { sem.signal() }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.start(queue: q)
        _ = sem.wait(timeout: .now() + 1.5)
    }

    private func accept(_ c: NWConnection) {
        // Nur eine Verbindung gleichzeitig: VLC öffnet beim Senderwechsel neu
        conn?.cancel(); task?.cancel()
        conn = c
        let myGen = gen
        c.start(queue: q)
        // Anfrage von VLC lesen (Inhalt egal), dann den Sender holen und durchreichen
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] _, _, _, _ in
            guard let self = self, myGen == self.gen, let up = self.upstream else { c.cancel(); return }
            let head = "HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
            c.send(content: head.data(using: .utf8), completion: .contentProcessed { _ in })
            var req = URLRequest(url: up)
            req.setValue(self.ua, forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 30
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 30
            cfg.timeoutIntervalForResource = 24 * 3600
            let oq = OperationQueue(); oq.maxConcurrentOperationCount = 1; oq.underlyingQueue = self.q
            let s = URLSession(configuration: cfg, delegate: self, delegateQueue: oq)
            self.session?.invalidateAndCancel()
            self.session = s
            let t = s.dataTask(with: req)
            self.task = t
            t.resume()
        }
    }

    // MARK: Durchreichen + Zeitmarken lesen

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask === task, let c = conn else { return }
        bytes += data.count
        parse(data)
        c.send(content: data, completion: .contentProcessed { [weak self] err in
            if err != nil { self?.q.async { if self?.task === dataTask { dataTask.cancel() } } }
        })
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task === self.task else { return }
        conn?.cancel()
    }

    private func parse(_ data: Data) {
        var buf = carry; buf.append(data)
        let n = buf.count
        var i = 0
        buf.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let b = raw.bindMemory(to: UInt8.self)
            // auf das Sync-Byte 0x47 ausrichten
            while i + 188 <= n {
                if b[i] != 0x47 { i += 1; continue }
                let pusi = (b[i + 1] & 0x40) != 0
                let pid = (Int(b[i + 1] & 0x1F) << 8) | Int(b[i + 2])
                let afc = (b[i + 3] >> 4) & 3
                var off = 4
                if afc & 2 != 0 {
                    let alen = Int(b[i + 4])
                    if alen > 0 && (b[i + 5] & 0x10) != 0 && alen >= 7 && (pcrPid < 0 || pcrPid == pid) {
                        let base = (UInt64(b[i + 6]) << 25) | (UInt64(b[i + 7]) << 17) | (UInt64(b[i + 8]) << 9) | (UInt64(b[i + 9]) << 1) | (UInt64(b[i + 10]) >> 7)
                        let ms = Double(base) / 90.0
                        if pcrPid < 0 { pcrPid = pid }
                        if firstPcrMs < 0 { firstPcrMs = ms }
                        lastPcrMs = ms
                    }
                    off = 5 + alen
                }
                if pusi && afc & 1 != 0 && off + 14 <= 188 {
                    let p = i + off
                    if b[p] == 0 && b[p + 1] == 0 && b[p + 2] == 1 && b[p + 3] >= 0xE0 && b[p + 3] <= 0xEF && (b[p + 7] & 0x80) != 0 {
                        let pts = (UInt64((b[p + 9] >> 1) & 7) << 30) | (UInt64(b[p + 10]) << 22) | (UInt64(b[p + 11] >> 1) << 15)
                            | (UInt64(b[p + 12]) << 7) | (UInt64(b[p + 13]) >> 1)
                        let ms = Double(pts) / 90.0
                        if firstPtsMs < 0 { firstPtsMs = ms }
                        lastPtsMs = ms
                    }
                }
                i += 188
            }
        }
        carry = i < n ? buf.subdata(in: i..<n) : Data()
        if carry.count > 188 * 4 { carry = Data() }
    }

    /// Momentaufnahme für die Messung (thread-sicher)
    func snapshot() -> (fpcr: Double, fpts: Double, lpcr: Double, lpts: Double, bytes: Int) {
        q.sync { (firstPcrMs, firstPtsMs, lastPcrMs, lastPtsMs, bytes) }
    }
}

/// Uhr mit dem Server abgleichen + Messpunkte hochladen (für Apple TV; iPhone/Mac nutzen die Oberfläche)
final class SyncProbeUploader {
    static let shared = SyncProbeUploader()
    private(set) var offMs: Double = 0
    private(set) var rttMs: Double = -1
    private var lastSync = Date.distantPast
    private var rows: [[String: Any]] = []
    private let lock = NSLock()

    func syncClock() async {
        var best: (rtt: Double, off: Double)?
        for _ in 0..<6 {
            let t0 = Date().timeIntervalSince1970 * 1000
            guard let d = try? await RemoteAPI.rpc("sync_now", [:]),
                  let s = String(data: d, encoding: .utf8), let srv = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }
            let t1 = Date().timeIntervalSince1970 * 1000
            let rtt = t1 - t0
            if best == nil || rtt < best!.rtt { best = (rtt, srv - (t0 + t1) / 2) }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        if let b = best { offMs = b.off; rttMs = b.rtt; lastSync = Date() }
    }

    var serverNowMs: Double { Date().timeIntervalSince1970 * 1000 + offMs }
    var needsSync: Bool { Date().timeIntervalSince(lastSync) > 300 }

    func add(_ r: [String: Any]) { lock.lock(); rows.append(r); if rows.count > 120 { rows.removeFirst() }; lock.unlock() }

    func upload() async {
        lock.lock(); let send = Array(rows.prefix(60)); rows.removeFirst(min(60, rows.count)); lock.unlock()
        guard !send.isEmpty else { return }
        let ids = DeviceIdentity.load()
        _ = try? await RemoteAPI.rpc("sync_probe_add", ["p_mac": ids.mac, "p_key": ids.key, "p_rows": send])
    }
}
