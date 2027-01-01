import SwiftUI

// MARK: - Am Handy bearbeiten (Gegenstück zu „Handy“ in app.js, gleiche Seite imperumtv.xyz/handy)
// Der QR-Code enthält nur einen zufälligen Einmal-Schlüssel – keine Zugangsdaten, keine MAC-Adresse.
// Das Handy legt Wünsche ab, ausgeführt wird alles hier; der Abgleich bringt es auf die anderen Geräte.

@MainActor
final class Handy: ObservableObject {
    static let shared = Handy()
    weak var store: TVStore?
    weak var resume: ResumeBook?
    weak var engine: PlayerEngine?
    weak var nav: Nav?

    @Published private(set) var connected = false
    @Published private(set) var bad = false
    @Published private(set) var token = ""
    /// kurze Meldung „Handy verbunden“, auch wenn das Fenster schon zu ist
    @Published var flash: String?
    /// Fenster offen?
    var windowOpen = false { didSet { if windowOpen { since = Date() } } }

    private var on = false
    private var loop: Task<Void, Never>?
    private var done = 0
    private var phone: Double?
    private var fails = 0
    private var missing = false
    private var sent = Data()
    private var sentAt = Date.distantPast
    private var dirty = true
    private var findId = 0
    private var since = Date()
    private var counts = -1
    /// Kurze Antworten (Suche, Programm, Filmseite, was läuft): ein Objekt, das nur bei Änderungen verschickt wird
    private var short: [String: Any] = [:]
    private var shortSent = Data()
    /// ohne QR-Code verbunden und Kinderschutz an: erst die PIN am Handy, vorher geht nichts raus
    private var locked = false
    private var pinTry = 0
    private var busy = false
    private var again = false
    /// Profil und eigene Änderungen am Fernseher beim letzten Durchgang
    private var prof = ""
    private var mark = 0
    private var slept = false

    var available: Bool {
        guard let st = store, !Profiles.isKids else { return false }
        if TVStore.testMode { return true }
        if case .demo = st.source { return false }
        return st.hasSource
    }
    var active: Bool { on }
    var link: String { RemoteConfig.website + "handy#t=" + token + "&l=de" }

    private static func newToken() -> String {
        let a = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")
        var g = SystemRandomNumberGenerator()
        return String((0..<28).map { _ in a[Int.random(in: 0..<a.count, using: &g)] })
    }

    // MARK: Verbindung

    func start(locked lock: Bool = false) {
        guard !on else { if !lock && locked { locked = false; pinTry = 0; sent = Data(); dirty = true }; return }
        locked = lock; pinTry = 0; short = [:]; shortSent = Data()
        on = true; token = Self.newToken(); done = 0; phone = nil; fails = 0; missing = false; bad = false; connected = false
        sent = Data(); sentAt = .distantPast; dirty = true; since = Date(); prof = ""
        guard !TVStore.testMode else { return }
        run()
    }

    /// Nächster Durchgang sofort (Anstoß vom Server, neue Antwort) – sonst nach der Pause
    private func run(after: Double = 0) {
        loop?.cancel()
        loop = Task { [weak self] in
            if after > 0 { try? await Task.sleep(nanoseconds: UInt64(after * 1_000_000_000)) }
            while !Task.isCancelled {
                guard let self = self, self.on else { return }
                if self.busy { self.again = true; return }
                self.busy = true
                var gap = await self.tick()
                self.busy = false
                if self.again { self.again = false; gap = self.on ? 0.05 : 0 }
                if gap <= 0 { return }
                // neuer Task, damit ein Anstoß währenddessen die Pause abkürzen kann, ohne eine laufende Anfrage abzubrechen
                self.run(after: gap)
                return
            }
        }
    }
    private func wake(_ after: Double = 0) {
        guard on else { return }
        if busy { again = true } else { run(after: after) }
    }

    /// Anstoß vom Server: „handy“ = neuer Wunsch liegt da, „ruf“ = gemerktes Handy möchte sich verbinden
    func push(_ k: String) {
        if k == "handy" { wake(); return }
        guard k == "ruf", available, UIApplication.shared.applicationState == .active else { return }
        if on { wake() } else { start(locked: Parental.enabled) }
    }

    func stop() {
        guard on else { return }
        on = false; loop?.cancel(); loop = nil
        connected = false; phone = nil
        guard !TVStore.testMode else { return }
        let ids = DeviceIdentity.load(), t = token, d = done
        Task { _ = try? await RemoteAPI.rpc("handy_tv", ["p_mac": ids.mac, "p_key": ids.key, "p_tok": t, "p_state": NSNull(), "p_find": NSNull(), "p_done": d, "p_end": true]) }
    }

    /// Ein Durchgang: Stand schicken, Wünsche holen. Gibt die Pause bis zum nächsten zurück (0 = beendet)
    private func tick() async -> Double {
        // App nicht vorn oder Apple TV aus: ruhen und nichts ausführen, sonst liefe der Ton wieder an
        if UIApplication.shared.applicationState != .active { slept = true; return 5 }
        let alone = !windowOpen && !connected && Date().timeIntervalSince(since) > 60
        if Profiles.isKids || alone || Date().timeIntervalSince(since) > 7200 { stop(); return 0 }
        guard let st = store else { stop(); return 0 }
        var body: Any = NSNull()
        let now = st.live.count + st.vod.count + st.series.count
        let age = Date().timeIntervalSince(sentAt), tok = token, who = Profiles.currentId, neu = !prof.isEmpty && prof != who
        if neu { sent = Data() }                                   // anderes Profil am Fernseher: sofort den neuen Stand schicken
        prof = who
        let m = ownMark(st)
        if m != mark { mark = m; dirty = true }                    // am Fernseher selbst etwas geändert
        if sent.isEmpty || now != counts || (dirty && age > 6) || age > 300 {
            let s = state()
            if let d = try? JSONSerialization.data(withJSONObject: s, options: [.sortedKeys]), d != sent { body = s; sent = d }
            sentAt = Date(); dirty = false; counts = now
        }
        if !locked {
            short["now"] = (connected ? nowPlaying() : nil) ?? NSNull()      // nur, solange wirklich ein Handy verbunden ist
            short["inp"] = HandyText.shared.open ? ["v": HandyText.shared.value, "p": "Sender, Filme oder Serien suchen"] as Any : NSNull()
            short["sl"] = engine?.sleepAt.map { max(1, Int(($0.timeIntervalSinceNow / 60).rounded(.up))) } ?? 0
        }
        var f: Any?
        if !locked, let d = try? JSONSerialization.data(withJSONObject: short, options: [.sortedKeys]), d != shortSent { f = short; shortSent = d }
        let ids = DeviceIdentity.load()
        do {
            let d = try await RemoteAPI.rpc("handy_tv", ["p_mac": ids.mac, "p_key": ids.key, "p_tok": token, "p_state": body,
                                                         "p_find": f ?? NSNull(), "p_done": done, "p_end": false])
            guard on else { return 0 }
            if UIApplication.shared.applicationState != .active { slept = true; sent = Data(); shortSent = Data(); return 5 }
            guard tok == token else { return 0.05 }                // Antwort einer schon beendeten Verbindung
            let r = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]) ?? [:]
            if (r["ok"] as? Bool) != true {
                shortSent = Data(); sent = Data()
                if (r["error"] as? String) == "neu" { sent = Data(); done = 0 }
                return failed()
            }
            fails = 0; if bad { bad = false }
            phone = (r["phone"] as? NSNumber)?.doubleValue
            var did = 0, quick = false
            let old = slept
            slept = false
            for o in (r["ops"] as? [[String: Any]]) ?? [] {
                let n = (o["n"] as? NSNumber)?.intValue ?? 0
                guard n > done else { continue }
                done = n
                if old && ["find", "key", "text", "epg", "film", "chans", "play", "search", "sleep"].contains(o["t"] as? String ?? "") { continue }   // lag dort, während der Fernseher aus war
                if neu || Profiles.currentId != who { continue }                                 // galt noch dem vorherigen Profil
                if ["find", "key", "text", "epg", "film", "chans", "play", "search"].contains(o["t"] as? String ?? "") { quick = true } else { did += 1 }
                perform(o)
            }
            let c = (phone ?? 999) < 25
            if c != connected {
                connected = c
                if c { show("Handy verbunden") }
            }
            return did > 0 ? 0.25 : quick ? 0.12 : connected ? 1.3 : windowOpen ? 2 : 5
        } catch {
            if let e = error as? RemoteError, e.isMissingFunction { missing = true }
            guard tok == token else { return on ? 0.05 : 0 }
            shortSent = Data(); sent = Data()
            return failed()
        }
    }

    /// Kennzahl über alles, was man am Fernseher selbst ändern kann und was am Handy zu sehen ist
    private func ownMark(_ st: TVStore) -> Int {
        var h = Hasher()
        let src = st.sourceName
        h.combine(st.favKeys(src)); h.combine(st.hiddenKeys(src)); h.combine(st.lands.sorted()); h.combine(HomeTiles.current.sorted())
        h.combine(Theme.currentId); h.combine(Profiles.list.map(\.name)); h.combine((try? JSONSerialization.data(withJSONObject: sets())) ?? Data())
        return h.finalize()
    }

    private func failed() -> Double {
        fails += 1
        if fails > 3 || missing { phone = nil; connected = false }
        if fails > 1 || missing { bad = true }
        if fails > 40 || missing { on = false; return 0 }
        return min(15, 2 * Double(fails))
    }

    private func show(_ t: String) {
        flash = t
        Task { [weak self] in try? await Task.sleep(nanoseconds: 3_000_000_000); if self?.flash == t { self?.flash = nil } }
    }

    // MARK: Was das Handy sieht

    func catNames(_ kind: MediaKind) -> [String: String] {
        Dictionary((store?.cats(kind) ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    }
    static func pic(_ a: Art) -> String {
        if case .url(let u) = a, u.scheme == "https" { return u.absoluteString }
        return ""
    }
    static func entry(_ kind: MediaKind, _ it: TVItem, _ names: [String: String]) -> [String: Any] {
        ["k": kind.rawValue + ":" + String(it.id), "n": it.name, "i": pic(it.art), "c": names[it.cat] ?? ""]
    }

    func catRows(_ kind: MediaKind) -> [[Any]] {
        guard let st = store else { return [] }
        var n: [String: Int] = [:]
        for it in st.items(kind) { n[it.cat, default: 0] += 1 }
        let hid = st.hiddenCats, own = Parental.lockedCats, lock = Parental.enabled, auto = Parental.autoAdult
        var seen: Set<String> = []
        var out: [[Any]] = []
        for c in st.cats(kind) where out.count < 3000 {
            guard let k = n[c.id], seen.insert(c.name).inserted else { continue }
            let key = kind.rawValue + ":" + c.name
            let l = !lock ? 0 : own.contains(key) ? 1 : auto && Parental.isAdult(c.name) ? 2 : 0
            out.append([c.name, k, hid.contains(key) ? 1 : 0, l])
        }
        return out
    }

    private func favs() -> [[String: Any]] {
        guard let st = store else { return [] }
        let keys = st.favKeys(st.sourceName)
        var got: [String: [String: Any]] = [:]
        for kind in [MediaKind.live, .movie, .series] {
            let pre = kind.rawValue + ":"
            let want = Set(keys.filter { $0.hasPrefix(pre) }.compactMap { Int($0.dropFirst(pre.count)) })
            if want.isEmpty { continue }
            let names = catNames(kind)
            for it in st.items(kind) where want.contains(it.id) && got[pre + String(it.id)] == nil { got[pre + String(it.id)] = Self.entry(kind, it, names) }
        }
        return keys.compactMap { got[$0] }.prefix(2000).map { $0 }
    }

    func sets() -> [[String: Any]] {
        let d = UserDefaults.standard
        func opt(_ v: Any, _ l: String) -> [Any] { [v, l] }
        var L: [[String: Any]] = []
        L.append(["k": "theme", "l": "Farbthema", "v": Theme.currentId, "o": Theme.all.map { opt($0.id, $0.name) } + [opt("custom", "Eigene Farbe")]])
        L.append(["k": "clock", "l": "Uhrzeit oben rechts", "v": d.string(forKey: "tv.clock") ?? "sec",
                  "o": [opt("sec", "Mit Sekunden"), opt("min", "Ohne Sekunden"), opt("off", "Aus")]])
        L.append(["k": "autonext", "l": "Nächste Folge", "v": (d.object(forKey: "tv.autonext") as? Bool ?? true) ? 1 : 0, "o": [opt(1, "An · 10 s"), opt(0, "Aus")]])
        L.append(["k": "merge", "l": "Sender zusammenfassen", "v": store?.mergeOn == true ? 1 : 0, "o": [opt(1, "An"), opt(0, "Aus")]])
        L.append(["k": "netq", "l": "Verbindungsanzeige", "v": d.string(forKey: "tv.netq") ?? "always",
                  "o": [opt("always", "Immer"), opt("problems", "Nur bei Problemen"), opt("off", "Aus")]])
        L.append(["k": "buffer", "l": "Puffer", "v": engine?.bufferMode ?? "normal",
                  "o": [opt("small", "Klein · 1 s"), opt("normal", "Normal · 2,5 s"), opt("large", "Groß · 5 s")]])
        return L
    }

    func state() -> [String: Any] {
        guard let st = store else { return ["v": 1, "d": done] }
        if locked { return ["v": 1, "d": done, "dev": "Apple TV", "need": 1, "bad": pinTry] }
        let src = st.sourceName
        let names = Dictionary(st.live.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let hid: [[String]] = st.hiddenKeys(src).filter { $0.hasPrefix("s:") }.prefix(1000).compactMap { k in
            let id = String(k.dropFirst(2))
            guard let n = Int(id), let name = names[n] else { return nil }
            return [id, name]
        }
        let res: [[String: Any]] = (resume?.list(source: src) ?? []).prefix(40).map { e in
            ["k": String(e.key.dropFirst(src.count + 1)), "n": e.name + (e.episodeTitle.map { " · " + $0 } ?? ""),
             "i": e.art.flatMap { $0.hasPrefix("https:") ? $0 : nil } ?? "", "p": Int((e.part * 100).rounded()), "s": Self.left(e)]
        }
        let base: [String: Any] = ["v": 1, "d": done, "dev": "Apple TV", "prof": Profiles.list.count > 1 ? Profiles.current.name : "", "pin": Parental.enabled ? 1 : 0,
                "favs": favs(), "cats": ["live": catRows(.live), "movie": catRows(.movie), "series": catRows(.series)],
                "wait": ["movie": 0, "series": 0], "hid": hid, "res": res, "set": sets()]
        return base.merging(more()) { a, _ in a }
    }
    static func left(_ e: TVResumeEntry) -> String {
        guard e.dur > 0, e.pos > 0 else { return "" }
        return "noch \(max(1, Int(((e.dur - e.pos) / 60).rounded()))) Min."
    }

    // MARK: Wünsche vom Handy ausführen

    private static func split(_ k: String) -> (MediaKind, String)? {
        guard let i = k.firstIndex(of: ":"), let kind = MediaKind(rawValue: String(k[..<i])) else { return nil }
        let rest = String(k[k.index(after: i)...])
        return rest.isEmpty ? nil : (kind, rest)
    }
    static func flag(_ v: Any?) -> Bool { (v as? NSNumber)?.boolValue ?? false }

    func perform(_ o: [String: Any]) {
        guard let st = store else { return }
        let t = o["t"] as? String ?? "", k = (o["k"] as? String) ?? (o["k"] as? NSNumber)?.stringValue ?? "", src = st.sourceName
        if locked {                                     // gemerktes Handy bei eingeschaltetem Kinderschutz: erst die PIN
            if t == "pin", pinTry < 5 { if Parental.check(o["v"] as? String ?? "") { locked = false } else { pinTry += 1 }; sent = Data() }
            return
        }
        if let big = second(t, k, o, src) { if big { dirty = true }; return }
        switch t {
        case "fav":
            guard let (_, id) = Self.split(k), Int(id) != nil else { return }
            var keys = st.favKeys(src)
            let has = keys.contains(k), want = Self.flag(o["on"])
            if has == want { break }
            if want { keys.append(k) } else { keys.removeAll { $0 == k } }
            st.setFavKeys(src, keys); ListSync.shared.changed()
        case "move":
            if st.favKeys(src).contains(k) { st.moveFav(k, after: o["a"] as? String) }
        case "hide":
            if Self.split(k) != nil { st.setCatHidden(k, Self.flag(o["on"])) }
        case "hides":
            guard let kind = MediaKind(rawValue: k), let c = o["c"] as? [String] else { return }
            var h = st.hiddenCats
            for n in c.prefix(200) { let key = kind.rawValue + ":" + n; if Self.flag(o["on"]) { h.insert(key) } else { h.remove(key) } }
            st.replaceHidden(st.hidden, h); ListSync.shared.changed()
        case "lock":
            guard Parental.enabled, Self.split(k) != nil else { return }
            var l = Parental.lockedCats
            if Self.flag(o["on"]) { l.insert(k) } else { l.remove(k) }
            Parental.lockedCats = l; st.unlockTick += 1
        case "show": st.setHidden(src + "|" + k, false)
        case "res": if let e = resume?.list(source: src).first(where: { $0.key == src + "|" + k }) { resume?.remove(e) }
        case "set": setting(k, o["v"])
        case "find":
            search(o["q"] as? String ?? "", o["id"])
            return
        default: return
        }
        dirty = true
    }

    func answer(_ k: String, _ v: Any) { short[k] = v; wake() }
    /// Gleich nachsehen, ob sich „was läuft“ geändert hat
    func soon(_ after: Double = 0.35) { Task { [weak self] in try? await Task.sleep(nanoseconds: UInt64(after * 1_000_000_000)); self?.wake() } }

    private func setting(_ k: String, _ v: Any?) {
        guard let row = sets().first(where: { ($0["k"] as? String) == k }), let opts = row["o"] as? [[Any]] else { return }
        let text = v as? String, num = (v as? NSNumber)?.intValue
        guard opts.contains(where: { ($0[0] as? String).map { $0 == text } ?? (($0[0] as? Int) == num) }) else { return }
        let d = UserDefaults.standard
        switch k {
        case "theme": Theme.currentId = text ?? "gold"; resume?.lookChanged()
        case "clock": d.set(text, forKey: "tv.clock")
        case "autonext": d.set(num == 1, forKey: "tv.autonext")
        case "merge": store?.mergeOn = num == 1
        case "netq": d.set(text, forKey: "tv.netq")
        case "buffer": engine?.bufferMode = text ?? "normal"
        default: break
        }
    }

    /// Suche am Handy: läuft neben der Oberfläche, höchstens 25 Treffer je Art
    private func search(_ raw: String, _ id: Any?) {
        guard let st = store else { return }
        let q = String(raw.prefix(60)).trimmingCharacters(in: .whitespaces)
        findId += 1
        let mine = findId
        guard q.count > 1 else { return }
        let parts: [(MediaKind, [TVItem], [String: String])] = [MediaKind.live, .movie, .series].map { ($0, st.visible($0), catNames($0)) }
        Task { [weak self] in
            let hits: [(MediaKind, TVItem)] = await Task.detached(priority: .userInitiated) {
                let words = q.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split(separator: " ").map(String.init)
                var out: [(MediaKind, TVItem)] = []
                for (kind, list, _) in parts {
                    var n = 0
                    for it in list {
                        let name = it.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                        if words.allSatisfy({ name.contains($0) }) { out.append((kind, it)); n += 1; if n >= 25 { break } }
                    }
                }
                return out
            }.value
            guard let self = self, self.findId == mine, self.on else { return }
            let names = Dictionary(parts.map { ($0.0.rawValue, $0.2) }, uniquingKeysWith: { a, _ in a })
            let list: [[String: Any]] = hits.map { Self.entry($0.0, $0.1, names[$0.0.rawValue] ?? [:]) }
            self.short["q"] = q.lowercased(); self.short["n"] = id ?? 0; self.short["r"] = list
            self.wake()
        }
    }
}

// MARK: - Zweiter Teil: bedienen, Programm, Filmseite, Länder, Startseite, Farbe, Profile (wie Handy.run2 in app.js)

extension Handy {
    private func can() -> [String: Int] {
        var c = ["play": 1, "key": 1, "text": 1, "sleep": 1, "order": 1, "chans": 1, "film": 1, "color": 1, "prof": 1, "merk": 1]
        if let st = store { if case .m3u = st.source {} else { c["epg"] = 1 }; if st.landCounts().count > 1 || !st.lands.isEmpty { c["lands"] = 1 } }
        if HomeTiles.can { c["tiles"] = 1 }
        return c
    }

    func more() -> [String: Any] {
        guard let st = store else { return [:] }
        let c = can()
        var o: [String: Any] = ["can": c]
        if c["lands"] != nil { o["lands"] = st.landCounts().prefix(60).map { [$0.id, Land.name($0.id), $0.live, st.lands.contains($0.id) ? 1 : 0] as [Any] } }
        if c["tiles"] != nil { let on = HomeTiles.current; o["tiles"] = HomeTiles.all.map { [$0.id, $0.label.capitalized, on.contains($0.id) ? 1 : 0] as [Any] }; o["tmax"] = HomeTiles.all.count }
        let t = Theme.current, own = Theme.currentId == "custom", cu = Theme.custom
        o["color"] = own ? ["h": cu.h, "s": cu.s, "l": cu.l] : ["h": t.hue ?? 40, "s": t.hue == nil ? 1 : t.sat, "l": t.light]
        o["colorOn"] = own ? 1 : 0
        o["profs"] = Profiles.list.count > 1 ? Profiles.list.map { [$0.id, $0.name, $0.kids ? 1 : 0, $0.id == Profiles.currentId ? 1 : 0] as [Any] } : []
        o["recent"] = CatUse.recent.map { "live:" + String($0) }
        let s = CatUse.stale(st)
        o["stale"] = s.list.map { [$0.0, $0.1] as [Any] }; o["staleAt"] = s.from
        return o
    }

    func nowPlaying() -> [String: Any]? {
        guard let e = engine, let it = e.item, nav?.top == .player else { return nil }
        let kind = e.kind == .live ? "live" : e.kind == .series ? "episode" : "movie"
        var o: [String: Any] = ["t": e.title.isEmpty ? it.name : e.title, "kind": kind, "pl": e.playing ? 1 : 0, "i": Self.pic(e.art), "k": (e.kind == .series ? "ep" : e.kind.rawValue) + ":" + String(it.id)]
        if e.kind == .live {
            let now = TVTime.now
            if let x = store?.storedEpg(it)?.first(where: { ($0.start ?? .distantFuture) <= now && ($0.end ?? .distantPast) > now }), let a = x.start, let b = x.end {
                o["s"] = x.title; o["a"] = Self.ms(a); o["b"] = Self.ms(b)
            }
        } else if e.duration > 0 { o["pos"] = Int((e.position / 10).rounded()) * 10; o["dur"] = Int(e.duration) }
        return o
    }
    static func ms(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded()) }
    private static func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init) }

    private func item(_ k: String) -> (MediaKind, TVItem)? {
        guard let i = k.firstIndex(of: ":"), let kind = MediaKind(rawValue: String(k[..<i])), let id = Int(k[k.index(after: i)...]), let st = store,
              let it = st.items(kind).first(where: { $0.id == id }), !st.catLocked(kind, it.cat) else { return nil }
        return (kind, it)
    }

    /// nil = gehört nicht hierher · false = erledigt · true = danach den großen Stand neu schicken
    func second(_ t: String, _ k: String, _ o: [String: Any], _ src: String) -> Bool? {
        guard let st = store, let e = engine, let nav = nav else { return nil }
        let d = UserDefaults.standard
        switch t {
        case "key": key(k); soon(); return false
        case "play": play(k, src); soon(1.2); return false
        case "search": e.stop(); nav.reset(.home); nav.push(.search); soon(0.5); return false
        case "text": if HandyText.shared.open { HandyText.shared.incoming = String((o["v"] as? String ?? "").prefix(200)) }; return false
        case "sleep": let m = Self.num(o["v"]) ?? 0; e.sleepAt = m > 0 && m <= 600 ? Date().addingTimeInterval(m * 60) : nil; soon(); return false
        case "epg": epg(o["id"], k); return false
        case "film": film(o["id"], k); return false
        case "chans":
            let ids = Set(st.liveCats.filter { $0.name == k }.map(\.id)), h = st.hidden
            let l: [[Any]] = Parental.locked(.live, k) ? [] : st.live.filter { ids.contains($0.cat) }.prefix(1200).map { [String($0.id), String($0.name.prefix(80)), h.contains(src + "|" + String($0.id)) ? 1 : 0] }
            answer("chans", ["id": o["id"] ?? 0, "c": k, "l": l]); return false
        case "hch": st.setHidden(src + "|" + k, Self.flag(o["on"])); return true
        case "order":
            guard let l = o["l"] as? [String] else { return false }
            let all = st.favKeys(src), pre = k + ":", have = Set(all)
            var seen: Set<String> = []
            var want = l.filter { have.contains($0) && $0.hasPrefix(pre) && seen.insert($0).inserted }
            want += all.filter { $0.hasPrefix(pre) && !seen.contains($0) }
            var it = want.makeIterator()
            st.setFavKeys(src, all.map { $0.hasPrefix(pre) ? (it.next() ?? $0) : $0 }); ListSync.shared.changed(); st.objectWillChange.send()
            return true
        case "rem":
            guard let (_, ch) = item(k), let s = Self.num(o["s"]), s > 0 else { return false }
            let a = Date(timeIntervalSince1970: s / 1000)
            if Reminders.shared.has(ch, a) != Self.flag(o["on"]) { Reminders.shared.toggle(ch, EPGEntry(title: String((o["v"] as? String ?? "").prefix(120)), start: a, end: nil)) }
            return false
        case "lands": if let l = o["l"] as? [String] { st.lands = l.filter { Land.known($0) } }; return true
        case "tiles": if let l = o["l"] as? [String] { HomeTiles.own = Set(l).intersection(HomeTiles.all.map(\.id)); st.objectWillChange.send() }; return true
        case "color":
            guard let h = Self.num(o["h"]), let s = Self.num(o["s"]), let l = Self.num(o["v"]) else { return false }
            d.set(min(359, max(0, h)), forKey: "tv.themeH"); d.set(min(2, max(0, s)), forKey: "tv.themeS"); d.set(min(1.4, max(0.6, l)), forKey: "tv.themeL")
            Theme.currentId = "custom"; resume?.lookChanged(); return true
        case "prof":
            let n = String((o["v"] as? String ?? "").trimmingCharacters(in: .whitespaces).prefix(20))
            guard !n.isEmpty else { return false }
            var l = Profiles.list
            if let i = l.firstIndex(where: { $0.id == k }) { l[i].name = n }
            else if l.count < 8 { l.append(TVProfile(id: "p" + String(Int(Date().timeIntervalSince1970)), name: n, kids: Self.flag(o["on"]))) }
            Profiles.list = l; st.objectWillChange.send(); return true
        default: return nil
        }
    }

    private func key(_ k: String) {
        guard let e = engine, let nav = nav else { return }
        if k == "home" { e.stop(); nav.reset(.home); return }
        if nav.top == .player && SameAcc.shared.full == nil && ["up", "down", "left", "right", "ok"].contains(k) { e.remoteKey = PlayerEngine.RemoteKey(key: k); return }
        RemoteHelp.shared.run("key:" + k)
    }

    private func play(_ k: String, _ src: String) {
        guard let st = store, let e = engine, let nav = nav else { return }
        if k.hasPrefix("live:") { if let (_, it) = item(k) { CastRx.shared.play(["kind": "live", "id": it.id]) }; return }
        if let r = resume?.list(source: src).first(where: { $0.key == src + "|" + k }) {
            if r.kind == "series" {
                let s = st.series.first { $0.id == r.itemId } ?? r.item
                e.stop(); nav.reset(.home); nav.push(.seriesDetail(s))
                Task {
                    let eps = await st.episodes(s)
                    guard nav.top == .seriesDetail(s), let i = r.episodeIndex(in: eps) else { return }
                    e.item = s; e.kind = .series; e.episodes = eps
                    e.playEpisode(i, startAt: r.pos); nav.push(.player)
                }
                return
            }
            let m = st.vod.first { $0.id == r.itemId } ?? r.item
            if let u = st.url(m, .movie) { nav.reset(.home); e.play(u, item: m, kind: .movie, fallback: st.altURL(m), startAt: r.pos); nav.push(.player) }
            return
        }
        guard let (kind, it) = item(k) else { return }
        if kind == .series { e.stop(); nav.reset(.home); nav.push(.seriesDetail(it)); return }
        if let u = st.url(it, .movie) { nav.reset(.home); e.play(u, item: it, kind: .movie, fallback: st.altURL(it)); nav.push(.player) }
    }

    /// Programm der Favoriten (gespeichertes Programm; ohne dieses beim Anbieter nachfragen, dann nur die ersten 25)
    private func epg(_ id: Any?, _ when: String) {
        guard let st = store else { return }
        let favs = Array(st.favItems(.live).prefix(st.hasStoredEpg ? 80 : 25)), names = catNames(.live)
        Task { [weak self] in
            var out: [[Any]] = []
            let now = TVTime.now
            var cal = Calendar.current; cal.timeZone = TVTime.zone
            let eve = cal.date(bySettingHour: 20, minute: 0, second: 0, of: now) ?? now, to = eve.addingTimeInterval(3.75 * 3600), from = max(now, eve)
            for c in favs {
                let all = (await st.epg(c)).filter { $0.start != nil && ($0.end ?? .distantFuture) > now }
                let l: [EPGEntry]
                switch when {
                case "eve": l = Array(all.filter { $0.start! >= from && $0.start! < to }.prefix(4))
                case "next": l = Array(all.filter { $0.start! > now }.prefix(1))
                default: l = Array(all.filter { $0.start! <= now }.prefix(1))
                }
                for x in l { out.append([Handy.entry(.live, c, names), String(x.title.prefix(90)), Handy.ms(x.start!), Handy.ms(x.end ?? x.start!.addingTimeInterval(3600)), Reminders.shared.has(c, x.start) ? 1 : 0]) }
                await Task.yield()
            }
            self?.answer("epg", ["id": id ?? 0, "w": when, "l": out, "f": favs.count])
        }
    }

    private func film(_ id: Any?, _ k: String) {
        guard let st = store, let (kind, it) = item(k) else { return }
        var o: [String: Any] = ["id": id ?? 0, "k": k, "n": it.name, "i": Self.pic(it.art), "y": it.year.map(String.init) ?? "", "c": catNames(kind)[it.cat] ?? ""]
        if let r = resume?.entry(st.sourceName, kind, it.id), r.pos > 30 { o["r"] = Self.left(r) }
        Task { [weak self] in
            let i = kind == .series ? (await st.seriesDetails(it)).info : await st.movieInfo(it)
            o["p"] = String((i?.plot ?? "").prefix(1500)); o["g"] = String((i?.genre ?? "").prefix(80)); o["d"] = String((i?.duration ?? "").prefix(20))
            if let s = i?.score, s > 0 { o["s"] = String(format: "%.1f", s) }
            if it.year == nil, let y = i?.year { o["y"] = String(y.prefix(4)) }
            self?.answer("film", o)
        }
    }
}

/// Wann wurde eine Live-Kategorie zuletzt benutzt, welche Sender liefen zuletzt (nur auf diesem Gerät)
@MainActor
enum CatUse {
    private static let d = UserDefaults.standard
    private static var since: Double { if d.object(forKey: "tv.catUseAt") == nil { d.set(Date().timeIntervalSince1970, forKey: "tv.catUseAt") }; return d.double(forKey: "tv.catUseAt") }
    private static var map: [String: Double] { (d.dictionary(forKey: "tv.catUse") as? [String: Double]) ?? [:] }
    static var recent: [Int] { (d.array(forKey: "tv.recentLive") as? [Int]) ?? [] }

    /// Ein Sender lief 10 Sekunden
    static func note(_ it: TVItem, _ st: TVStore) {
        _ = since
        d.set(Array(([it.id] + recent.filter { $0 != it.id }).prefix(30)), forKey: "tv.recentLive")
        let c = st.catName(.live, it.cat)
        var m = map
        if !c.isEmpty, Date().timeIntervalSince1970 - (m[c] ?? 0) > 6 * 3600 { m[c] = Date().timeIntervalSince1970; d.set(m, forKey: "tv.catUse") }
    }

    /// Erst nach 30 Tagen: Kategorien, in denen nichts geschaut wurde und kein Favorit steht
    static func stale(_ st: TVStore) -> (from: Int64, list: [(String, Int)]) {
        let from = since + 30 * 86400, now = Date().timeIntervalSince1970
        guard now >= from else { return (Int64(from * 1000), []) }
        let used = map, hid = st.hiddenCats, off = st.landHidden(.live), fav = Set(st.favItems(.live).map(\.cat))
        var n: [String: Int] = [:]
        for it in st.live { n[it.cat, default: 0] += 1 }
        var out: [(String, Int)] = []
        for c in st.liveCats where out.count < 300 {
            guard let k = n[c.id], !fav.contains(c.id), !off.contains(c.id), !hid.contains("live:" + c.name), now - (used[c.name] ?? 0) > 30 * 86400 else { continue }
            out.append((c.name, k))
        }
        return (Int64(from * 1000), out)
    }
}

/// Textfeld am Apple TV, das sich vom Handy aus füllen lässt (Suche)
@MainActor
final class HandyText: ObservableObject {
    static let shared = HandyText()
    var open = false
    var value = ""
    @Published var incoming: String?
}

// MARK: - Fenster mit dem QR-Code

struct HandyScreen: View {
    @EnvironmentObject var nav: Nav
    @ObservedObject private var handy = Handy.shared
    @FocusState private var focus: String?
    @State private var qr: UIImage?

    private let points = ["Fernseher vom Sofa aus bedienen", "Favoriten hinzufügen, entfernen und ordnen", "Kategorien aus- und einblenden", "Die wichtigsten Einstellungen ändern"]
    private static func day(_ d: Date) -> String { let c = Calendar.current.dateComponents([.day, .month], from: d); return String(format: "%02d.%02d.", c.day ?? 1, c.month ?? 1) }
    private struct Phone: Identifiable { let id: String; let name: String; let at: Date }
    @State private var phones: [Phone]?

    private func load(_ remove: String? = nil) {
        let i = DeviceIdentity.load()
        Task {
            guard let d = try? await RemoteAPI.rpc("handy_liste", ["p_mac": i.mac, "p_key": i.key, "p_weg": remove as Any? ?? NSNull()]),
                  let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let l = o["list"] as? [[String: Any]] else { if phones == nil { phones = [] }; return }
            phones = l.map { Phone(id: $0["id"] as? String ?? "", name: $0["n"] as? String ?? "Handy", at: Date(timeIntervalSince1970: (($0["at"] as? NSNumber)?.doubleValue ?? 0) / 1000)) }
            if remove != nil { handy.stop(); focus = "zu" }
        }
    }

    var body: some View {
        if let l = phones { list(l) } else { code }
    }

    private func list(_ l: [Phone]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Gemerkte Handys").font(UI.font(42, .bold)).foregroundColor(UI.text)
            Text(l.isEmpty ? "Noch kein Handy gemerkt. Scanne den Code und tippe am Handy auf „Merken“." : "Diese Handys verbinden sich ohne QR-Code, solange ImperumTV offen ist. Drück auf eines, um es zu entfernen.")
                .font(UI.font(26)).foregroundColor(UI.gold2).fixedSize(horizontal: false, vertical: true).padding(.bottom, 14)
            ForEach(l) { p in button(p.id, p.name + " · zuletzt am " + Self.day(p.at)) { load(p.id) } }
            if handy.connected { button("off", "Verbindung trennen") { handy.stop(); nav.pop() } }
            button("zu", "Zurück") { phones = nil; if handy.token.isEmpty || !handy.active { handy.start(); qr = QRCodeView.make(handy.link) } }
        }
        .padding(54).frame(width: 1000, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 26).fill(LinearGradient(colors: [Color(rgb: 0x2a261e), Color(rgb: 0x181613)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(UI.gold.opacity(0.35), lineWidth: 1.5))
        .place(0, 0, 1920, 1080, alignment: .center)
        .defaultFocus($focus, "zu")
        .onExitCommand { phones = nil }
    }

    private var code: some View {
        VStack(alignment: .leading, spacing: 34) {
            HStack(alignment: .top, spacing: 60) {
                VStack(alignment: .leading, spacing: 0) {
                    Icon("phone", 38).foregroundColor(UI.gold).frame(width: 76, height: 76)
                        .background(Circle().fill(UI.tan(0.2))).overlay(Circle().stroke(UI.gold.opacity(0.45), lineWidth: 1))
                    Text("Am Handy bearbeiten").font(UI.font(42, .bold)).foregroundColor(UI.text).padding(.top, 20)
                    Text("Scanne den Code mit der Kamera. Dann ordnest du am Handy, was hier am Fernseher steht.")
                        .font(UI.font(27)).foregroundColor(UI.gold2).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(points, id: \.self) { p in
                            HStack(spacing: 18) {
                                Icon("check", 26).foregroundColor(UI.gold)
                                Text(p).font(UI.font(27, .semibold)).foregroundColor(UI.text)
                            }
                        }
                    }
                    .padding(.top, 34)
                }
                .frame(width: 760, alignment: .leading)
                VStack(spacing: 16) {
                    Group { if let q = qr { Image(uiImage: q).interpolation(.none).resizable().scaledToFit() } else { Color.white } }
                        .padding(18).frame(width: 340, height: 340).background(RoundedRectangle(cornerRadius: 18).fill(.white))
                    HStack(spacing: 12) {
                        Circle().fill(color).frame(width: 14, height: 14)
                        Text(handy.connected ? "Handy verbunden" : handy.bad ? "Gerade nicht erreichbar" : "Wartet auf dein Handy …").font(UI.font(25, .bold)).foregroundColor(UI.text)
                    }
                    Text(handy.connected ? "Du kannst dieses Fenster schließen und weiterschauen." : "Der Code gilt nur jetzt und enthält keine Zugangsdaten.")
                        .font(UI.font(21)).foregroundColor(UI.muted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 400)
            }
            HStack(spacing: 18) {
                button("ok", "Schließen") { nav.pop() }
                button("list", "Gemerkte Handys") { load() }
            }
            .focusSection()
        }
        .padding(.horizontal, 54).padding(.vertical, 46)
        .frame(width: 1328, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 26).fill(LinearGradient(colors: [Color(rgb: 0x2a261e), Color(rgb: 0x181613)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(UI.gold.opacity(0.35), lineWidth: 1.5))
        .compositingGroup()
        .shadow(color: .black.opacity(0.7), radius: 40, y: 20)
        .place(0, 0, 1920, 1080, alignment: .center)
        .defaultFocus($focus, "ok")
        .onAppear { handy.start(); handy.windowOpen = true; qr = QRCodeView.make(handy.link) }
        .onDisappear { handy.windowOpen = false; ListSync.shared.soon(force: true) }
    }

    private var color: Color { handy.connected ? Color(rgb: 0x7ee08a) : handy.bad ? Color(rgb: 0xff8a7a) : UI.gold }

    private func button(_ key: String, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).font(UI.font(28, .bold)).frame(maxWidth: .infinity).frame(height: 72) }
            .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.1), ring: false, solid: true))
            .remoteFocused($focus, equals: key)
    }
}
