import Foundation

// =====================================================================
// Programm (EPG) auf dem iPhone/iPad speichern – wie auf Android:
// XMLTV des Anbieters einmal laden (im Hintergrund, Stück für Stück gelesen, wenig Speicher),
// nur die eigenen Sender und die nächsten 48 Stunden behalten (für „Morgen 20:15“) und als kleine Datei ablegen.
// Die Oberfläche (app.js) holt die Datei über „/__epg.json“ und beantwortet daraus „Was läuft“.
// =====================================================================

final class EpgStore: NSObject {
    static let shared = EpgStore()

    /// Fertige Datei: {"meta":{at,account,channels,count},"map":{"epg-id":[[start,ende,"Titel","Text"],…]}}
    static var fileURL: URL {
        #if os(tvOS)
        // Apple TV: nur der Zwischenspeicher ist beschreibbar (kann das System bei Platzmangel leeren – dann lädt die App neu)
        let where_: FileManager.SearchPathDirectory = .cachesDirectory
        #else
        let where_: FileManager.SearchPathDirectory = .applicationSupportDirectory
        #endif
        let dir = (try? FileManager.default.url(for: where_, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("epg.json")
    }

    // MARK: Apple TV: Programm im Speicher (die iPhone-Oberfläche liest die Datei selbst)

    /// epg-id → Sendungen (sortiert, ohne Verschiebung)
    private(set) var map: [String: [EPGEntry]] = [:]
    private(set) var account = ""
    private(set) var savedAt: Double = 0
    /// zählt hoch, sobald neues Programm da ist (Bildschirme rechnen dann neu)
    private(set) var version = 0

    private struct Saved { let map: [String: [EPGEntry]]; let account: String; let at: Double }
    private var loadedOnce = false

    /// Datei lesen (im Hintergrund aufrufen – bei vielen Sendern dauert das einen Moment)
    private static func read() -> Saved? {
        guard let data = try? Data(contentsOf: fileURL),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let m = obj["map"] as? [String: [[Any]]] else { return nil }
        var out: [String: [EPGEntry]] = [:]
        out.reserveCapacity(m.count)
        for (id, list) in m {
            out[id] = list.compactMap { x in
                guard x.count >= 3, let s = (x[0] as? NSNumber)?.doubleValue, let e = (x[1] as? NSNumber)?.doubleValue, let t = x[2] as? String else { return nil }
                let d = x.count > 3 ? (x[3] as? String ?? "") : ""
                return EPGEntry(title: t, start: Date(timeIntervalSince1970: s / 1000), end: Date(timeIntervalSince1970: e / 1000), desc: d.isEmpty ? nil : d)
            }
        }
        let meta = obj["meta"] as? [String: Any] ?? [:]
        return Saved(map: out, account: meta["account"] as? String ?? "", at: (meta["at"] as? NSNumber)?.doubleValue ?? 0)
    }

    private func apply(_ r: Saved) { map = r.map; account = r.account; savedAt = r.at; version += 1 }

    /// Gespeicherte Datei im Hintergrund einlesen, danach then() im Haupt-Thread
    func loadSaved(_ then: @escaping () -> Void = {}) {
        queue.async {
            let r = Self.read()
            DispatchQueue.main.async { self.loadedOnce = true; if let r = r { self.apply(r) }; then() }
        }
    }

    /// Beim ersten Mal die gespeicherte Datei lesen, sonst sofort weiter
    func prepare(_ then: @escaping () -> Void) {
        if loadedOnce { then(); return }
        loadSaved(then)
    }

    /// Programm eines Senders (nil = nicht gespeichert)
    func entries(_ epgId: String, account acc: String) -> [EPGEntry]? {
        guard !epgId.isEmpty, acc == account, let l = map[epgId], !l.isEmpty else { return nil }
        return l
    }

    func ready(account acc: String) -> Bool { !map.isEmpty && acc == account }

    /// Einmal am Tag (bzw. bei anderem Zugang) neu laden
    func syncIfNeeded(url: String, account acc: String, wanted: [String], done: @escaping () -> Void) {
        let now = Date().timeIntervalSince1970 * 1000
        if acc == account && !map.isEmpty && now - savedAt < 20 * 3_600_000 { return }
        let ids = (try? JSONSerialization.data(withJSONObject: Array(Set(wanted)))).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        sync(url: url, account: acc, ids: ids) { [weak self] state, _ in
            if state == "done" { self?.loadSaved(done) }
        }
    }

    private(set) var busy = false
    private let queue = DispatchQueue(label: "imperumtv.epg", qos: .utility)

    /// url: XMLTV-Adresse, account: Kennung des Zugangs, ids: JSON-Liste der benötigten Sender.
    /// done(state, infoJSON): state = "done" oder "error" (im Haupt-Thread)
    func sync(url: String, account: String, ids: String, done: @escaping (String, String) -> Void) {
        if busy { return }
        guard let address = URL(string: url) else { done("error", Self.err("Ungültige Adresse")); return }
        busy = true
        var wanted = Set<String>()
        if let d = ids.data(using: .utf8), let a = try? JSONSerialization.jsonObject(with: d) as? [Any] {
            for x in a { wanted.insert("\(x)") }
        }
        var req = URLRequest(url: address)
        req.timeoutInterval = 90
        req.setValue("ImperumTV/1.0 (iPhone)", forHTTPHeaderField: "User-Agent")
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 90
        cfg.timeoutIntervalForResource = 15 * 60
        let session = URLSession(configuration: cfg)
        // Als Datei laden (kein riesiger Block im Speicher), dann Stück für Stück lesen
        session.downloadTask(with: req) { [weak self] tmp, resp, error in
            guard let self = self else { return }
            func fail(_ msg: String) {
                DispatchQueue.main.async { self.busy = false; done("error", Self.err(msg)) }
            }
            if let error = error { fail(error.localizedDescription); return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            guard code == 200, let tmp = tmp else { fail("HTTP \(code)"); return }
            // Die vorläufige Datei verschwindet nach dieser Funktion: sofort umlegen
            let keep = FileManager.default.temporaryDirectory.appendingPathComponent("xmltv-\(UUID().uuidString).xml")
            do { try FileManager.default.moveItem(at: tmp, to: keep) } catch { fail("Datei: \(error.localizedDescription)"); return }
            self.queue.async {
                defer { try? FileManager.default.removeItem(at: keep) }
                let now = Date().timeIntervalSince1970 * 1000
                let parser = XmltvReader(wanted: wanted, from: now - 3 * 3_600_000, until: now + 48 * 3_600_000)
                guard let stream = InputStream(url: keep) else { fail("Datei nicht lesbar"); return }
                let xml = XMLParser(stream: stream)
                xml.delegate = parser
                xml.shouldResolveExternalEntities = false
                _ = xml.parse()          // auch bei einem Fehler am Ende: alles bis dahin Gelesene behalten
                if parser.count == 0 { fail("Anbieter liefert kein Programm"); return }
                var map: [String: [[Any]]] = [:]
                for (id, list) in parser.progs {
                    map[id] = list.sorted { $0.start < $1.start }.map { [Int64($0.start), Int64($0.stop), $0.title, $0.desc] }
                }
                let meta: [String: Any] = ["at": Int64(now), "account": account, "channels": map.count, "count": parser.count]
                do {
                    let data = try JSONSerialization.data(withJSONObject: ["meta": meta, "map": map])
                    try data.write(to: Self.fileURL, options: .atomic)
                } catch { fail("Speichern: \(error.localizedDescription)"); return }
                let metaJSON = (try? JSONSerialization.data(withJSONObject: meta)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                DispatchQueue.main.async { self.busy = false; done("done", metaJSON) }
            }
        }.resume()
        session.finishTasksAndInvalidate()
    }

    static func err(_ msg: String) -> String {
        (try? JSONSerialization.data(withJSONObject: ["message": msg])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}

/// Liest XMLTV (<programme channel="…" start="…" stop="…"><title>…</title><desc>…</desc></programme>)
private final class XmltvReader: NSObject, XMLParserDelegate {
    struct Prog { let start: Double; let stop: Double; let title: String; let desc: String }
    let wanted: Set<String>
    let from: Double
    let until: Double
    var progs: [String: [Prog]] = [:]
    var count = 0

    private var chan: String?
    private var start: Double = 0
    private var stop: Double = 0
    private var keep = false
    private var field = ""          // "title" oder "desc", solange wir darin lesen
    private var title = ""
    private var desc = ""
    private var buf = ""

    init(wanted: Set<String>, from: Double, until: Double) {
        self.wanted = wanted; self.from = from; self.until = until
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        switch name {
        case "programme":
            chan = a["channel"]
            start = Self.time(a["start"]); stop = Self.time(a["stop"])
            title = ""; desc = ""
            if let c = chan { keep = (wanted.isEmpty || wanted.contains(c)) && stop > from && start < until && start > 0 } else { keep = false }
        case "title":
            if keep && title.isEmpty { field = "title"; buf = "" }
        case "desc":
            if keep && desc.isEmpty { field = "desc"; buf = "" }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters s: String) {
        if !field.isEmpty && buf.count < 400 { buf += s }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "title":
            if field == "title" { title = buf.trimmingCharacters(in: .whitespacesAndNewlines); field = "" }
        case "desc":
            if field == "desc" { desc = String(buf.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)); field = "" }
        case "programme":
            if keep, let c = chan, !title.isEmpty {
                progs[c, default: []].append(Prog(start: start, stop: stop, title: title, desc: desc))
                count += 1
            }
            keep = false; field = ""
        default: break
        }
    }

    /// XMLTV-Zeit „20261030170000 +0100“ → Millisekunden (UTC)
    static func time(_ v: String?) -> Double {
        guard let v = v, v.count >= 14 else { return 0 }
        let ch = Array(v)
        func num(_ a: Int, _ b: Int) -> Int? { Int(String(ch[a..<b])) }
        guard let y = num(0, 4), let mo = num(4, 6), let d = num(6, 8), let h = num(8, 10), let mi = num(10, 12), let se = num(12, 14) else { return 0 }
        var comps = DateComponents()
        comps.year = y; comps.month = mo; comps.day = d; comps.hour = h; comps.minute = mi; comps.second = se
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        guard let date = cal.date(from: comps) else { return 0 }
        var ms = date.timeIntervalSince1970 * 1000
        // Zeitzone „+0100“ / „-05:00“
        let rest = String(ch[14...]).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ":", with: "")
        if rest.count >= 5, let sign = rest.first, sign == "+" || sign == "-",
           let hh = Int(rest.dropFirst().prefix(2)), let mm = Int(rest.dropFirst(3).prefix(2)) {
            let off = Double((hh * 60 + mm) * 60_000)
            ms -= (sign == "-" ? -1 : 1) * off
        }
        return ms
    }
}
