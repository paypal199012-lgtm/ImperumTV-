import Foundation
import Darwin

/// TEST „Auf Fernseher“: Sender per DLNA (UPnP AV) an einen Fernseher im WLAN schicken.
/// Der Fernseher holt sich den Sender dann selbst – das Handy ist frei.
final class TvCast {
    static let shared = TvCast()

    struct Device { let id: String; let name: String; let control: URL }

    private let q = DispatchQueue(label: "tvcast")
    private var devices: [String: Device] = [:]   // Schlüssel = Beschreibungs-Adresse
    private var scanning = false

    // MARK: Suchen

    /// Sucht Fernseher (Bild-Empfänger) im WLAN. ip: zusätzlich genau dieses Gerät fragen (von Hand eingegeben)
    func scan(ip: String?, done: @escaping ([Device]) -> Void) {
        q.async {
            if self.scanning { return }
            self.scanning = true
            let locs = self.ssdp(extra: ip)
            let group = DispatchGroup()
            var found: [String: Device] = [:]
            let lock = NSLock()
            for loc in locs {
                guard let u = URL(string: loc) else { continue }
                group.enter()
                self.describe(u) { d in
                    if let d = d { lock.lock(); found[d.id] = d; lock.unlock() }
                    group.leave()
                }
            }
            _ = group.wait(timeout: .now() + 5)
            lock.lock(); let res = found; lock.unlock()
            for (k, v) in res { self.devices[k] = v }
            self.scanning = false
            let list = Array(self.devices.values).sorted { $0.name < $1.name }
            DispatchQueue.main.async { done(list) }
        }
    }

    /// Eigene IPv4-Adresse im WLAN (en0)
    private func wifiIP() -> in_addr? {
        var ifa: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifa) == 0, let first = ifa else { return nil }
        defer { freeifaddrs(ifa) }
        var res: in_addr?
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let name = String(cString: cur.pointee.ifa_name)
            if let a = cur.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), name == "en0" {
                res = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            }
            p = cur.pointee.ifa_next
        }
        return res
    }

    /// M-SEARCH: an die Sammeladresse (klappt am iPhone oft nicht) und einzeln an jede Adresse im eigenen Netz (/24)
    private func ssdp(extra: String?) -> [String] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return [] }
        defer { close(fd) }
        var tv = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var any = sockaddr_in(); any.sin_family = sa_family_t(AF_INET); any.sin_port = 0; any.sin_addr.s_addr = 0
        _ = withUnsafePointer(to: &any) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }

        func send(_ ip: String, _ st: String) {
            let msg = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: \(st)\r\nUSER-AGENT: iOS UPnP/1.1 ImperumTV/1.0\r\n\r\n"
            var to = sockaddr_in(); to.sin_family = sa_family_t(AF_INET); to.sin_port = in_port_t(1900).bigEndian
            guard inet_pton(AF_INET, ip, &to.sin_addr) == 1 else { return }
            let bytes = Array(msg.utf8)
            _ = withUnsafePointer(to: &to) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, bytes, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        }
        let st1 = "urn:schemas-upnp-org:device:MediaRenderer:1", st2 = "urn:schemas-upnp-org:service:AVTransport:1"
        send("239.255.255.250", st1); send("239.255.255.250", st2)
        if let e = extra, !e.isEmpty { send(e, st1); send(e, st2); send(e, "ssdp:all") }
        var locs = Set<String>()
        func receive(until: Date) {
            var buf = [UInt8](repeating: 0, count: 4096)
            while Date() < until {
                let n = recv(fd, &buf, buf.count, 0)
                if n <= 0 { continue }
                let text = String(decoding: buf[0..<n], as: UTF8.self)
                for line in text.components(separatedBy: "\r\n") {
                    let parts = line.split(separator: ":", maxSplits: 1)
                    if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "location" {
                        locs.insert(parts[1].trimmingCharacters(in: .whitespaces))
                    }
                }
            }
        }
        if let me = wifiIP() {
            let host = UInt32(bigEndian: me.s_addr)
            let net = host & 0xFFFFFF00
            for i in 1...254 {
                let a = net | UInt32(i)
                if a == host { continue }
                let ip = "\((a >> 24) & 255).\((a >> 16) & 255).\((a >> 8) & 255).\(a & 255)"
                send(ip, st1)
                if i % 32 == 0 { receive(until: Date().addingTimeInterval(0.05)) }
            }
        }
        receive(until: Date().addingTimeInterval(3))
        return Array(locs)
    }

    /// Gerätebeschreibung lesen: Name + Steueradresse für „Abspielen“ (AVTransport)
    private func describe(_ loc: URL, done: @escaping (Device?) -> Void) {
        var req = URLRequest(url: loc); req.timeoutInterval = 4
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let data = data, let xml = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { done(nil); return }
            func tag(_ s: String, _ t: String) -> String? {
                guard let a = s.range(of: "<\(t)>"), let b = s.range(of: "</\(t)>", range: a.upperBound..<s.endIndex) else { return nil }
                return String(s[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // den <service>-Block mit AVTransport suchen
            var control: String?
            var rest = xml[...]
            while let s = rest.range(of: "<service>"), let e = rest.range(of: "</service>", range: s.upperBound..<rest.endIndex) {
                let block = String(rest[s.upperBound..<e.lowerBound])
                if block.contains("AVTransport") { control = tag(block, "controlURL"); break }
                rest = rest[e.upperBound...]
            }
            guard let c = control else { done(nil); return }
            var base = loc
            if let b = tag(xml, "URLBase"), let bu = URL(string: b) { base = bu }
            let cu: URL? = c.hasPrefix("http") ? URL(string: c) : URL(string: c, relativeTo: base)?.absoluteURL
            guard let ctl = cu else { done(nil); return }
            let name = Self.unescape(tag(xml, "friendlyName") ?? (loc.host ?? "Fernseher"))
            done(Device(id: loc.absoluteString, name: name, control: ctl))
        }.resume()
    }

    // MARK: Abspielen

    private static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
    }

    private func soap(_ dev: Device, _ action: String, _ args: String, done: @escaping (Bool, String) -> Void) {
        var req = URLRequest(url: dev.control)
        req.httpMethod = "POST"
        req.timeoutInterval = 8
        req.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        req.setValue("\"urn:schemas-upnp-org:service:AVTransport:1#\(action)\"", forHTTPHeaderField: "SOAPACTION")
        let body = "<?xml version=\"1.0\" encoding=\"utf-8\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:\(action) xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\"><InstanceID>0</InstanceID>\(args)</u:\(action)></s:Body></s:Envelope>"
        req.httpBody = body.data(using: .utf8)
        URLSession.shared.dataTask(with: req) { data, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200 { done(true, ""); return }
            var msg = err?.localizedDescription ?? "HTTP \(code)"
            if let d = data, let t = String(data: d, encoding: .utf8), let a = t.range(of: "<errorDescription>"), let b = t.range(of: "</errorDescription>") , a.upperBound <= b.lowerBound {
                msg += " – " + t[a.upperBound..<b.lowerBound]
            }
            done(false, msg)
        }.resume()
    }

    private static func mime(_ url: String) -> String {
        let l = url.lowercased().components(separatedBy: "?")[0]
        if l.hasSuffix(".mp4") || l.hasSuffix(".m4v") { return "video/mp4" }
        if l.hasSuffix(".mkv") { return "video/x-matroska" }
        if l.hasSuffix(".avi") { return "video/x-msvideo" }
        if l.hasSuffix(".m3u8") { return "application/vnd.apple.mpegurl" }
        return "video/mpeg"
    }

    func play(id: String, url: String, title: String, done: @escaping (Bool, String) -> Void) {
        guard let dev = q.sync(execute: { devices[id] }) else { done(false, "Fernseher nicht mehr gefunden"); return }
        let meta = "<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\"><item id=\"0\" parentID=\"-1\" restricted=\"1\"><dc:title>\(Self.esc(title))</dc:title><upnp:class>object.item.videoItem</upnp:class><res protocolInfo=\"http-get:*:\(Self.mime(url)):*\">\(Self.esc(url))</res></item></DIDL-Lite>"
        let finish: (Bool, String) -> Void = { ok, m in DispatchQueue.main.async { done(ok, m) } }
        func set(_ withMeta: Bool) {
            soap(dev, "SetAVTransportURI", "<CurrentURI>\(Self.esc(url))</CurrentURI><CurrentURIMetaData>\(withMeta ? Self.esc(meta) : "")</CurrentURIMetaData>") { ok, m in
                if !ok && withMeta { set(false); return }          // manche Fernseher mögen die Zusatzangaben nicht
                if !ok { finish(false, m); return }
                self.soap(dev, "Play", "<Speed>1</Speed>") { ok2, m2 in finish(ok2, ok2 ? dev.name : m2) }
            }
        }
        // erst anhalten (sonst ignorieren manche Fernseher den neuen Sender)
        soap(dev, "Stop", "") { _, _ in set(true) }
    }

    func stop(id: String) {
        guard let dev = q.sync(execute: { devices[id] }) else { return }
        soap(dev, "Stop", "") { _, _ in }
    }
}
