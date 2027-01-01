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
    private var find: [String: Any]?
    private var findId = 0
    private var since = Date()
    private var counts = -1

    var available: Bool {
        guard let st = store, !Profiles.isKids else { return false }
        if TVStore.testMode { return true }
        if case .demo = st.source { return false }
        return st.hasSource
    }
    var link: String { RemoteConfig.website + "handy#t=" + token + "&l=de" }

    private static func newToken() -> String {
        let a = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")
        var g = SystemRandomNumberGenerator()
        return String((0..<28).map { _ in a[Int.random(in: 0..<a.count, using: &g)] })
    }

    // MARK: Verbindung

    func start() {
        guard !on else { return }
        on = true; token = Self.newToken(); done = 0; phone = nil; fails = 0; missing = false; bad = false; connected = false
        sent = Data(); sentAt = .distantPast; dirty = true; find = nil; since = Date()
        guard !TVStore.testMode else { return }
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self = self, self.on else { return }
                let gap = await self.tick()
                if gap <= 0 { return }
                try? await Task.sleep(nanoseconds: UInt64(gap * 1_000_000_000))
            }
        }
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
        let alone = !windowOpen && !connected && Date().timeIntervalSince(since) > 60
        if Profiles.isKids || alone || Date().timeIntervalSince(since) > 7200 { stop(); return 0 }
        guard let st = store else { stop(); return 0 }
        var body: Any = NSNull()
        let now = st.live.count + st.vod.count + st.series.count
        let age = Date().timeIntervalSince(sentAt)
        if sent.isEmpty || now != counts || (dirty && age > 6) || age > 45 {
            let s = state()
            if let d = try? JSONSerialization.data(withJSONObject: s, options: [.sortedKeys]), d != sent { body = s; sent = d }
            sentAt = Date(); dirty = false; counts = now
        }
        let f = find, ids = DeviceIdentity.load()
        find = nil
        do {
            let d = try await RemoteAPI.rpc("handy_tv", ["p_mac": ids.mac, "p_key": ids.key, "p_tok": token, "p_state": body,
                                                         "p_find": f ?? NSNull(), "p_done": done, "p_end": false])
            guard on else { return 0 }
            let r = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]) ?? [:]
            if (r["ok"] as? Bool) != true {
                if (r["error"] as? String) == "neu" { sent = Data(); done = 0 }
                if find == nil { find = f }
                return failed()
            }
            fails = 0; if bad { bad = false }
            phone = (r["phone"] as? NSNumber)?.doubleValue
            var did = 0
            for o in (r["ops"] as? [[String: Any]]) ?? [] {
                let n = (o["n"] as? NSNumber)?.intValue ?? 0
                guard n > done else { continue }
                done = n
                run(o)
                if (o["t"] as? String) != "find" { did += 1 }
            }
            let c = (phone ?? 999) < 25
            if c != connected {
                connected = c
                if c { show("Handy verbunden") }
            }
            return did > 0 ? 0.25 : connected ? 1.3 : windowOpen ? 2 : 5
        } catch {
            if let e = error as? RemoteError, e.isMissingFunction { missing = true }
            if find == nil { find = f }
            return failed()
        }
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

    private func catNames(_ kind: MediaKind) -> [String: String] {
        Dictionary((store?.cats(kind) ?? []).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    }
    private static func pic(_ a: Art) -> String {
        if case .url(let u) = a, u.scheme == "https" { return u.absoluteString }
        return ""
    }
    private static func entry(_ kind: MediaKind, _ it: TVItem, _ names: [String: String]) -> [String: Any] {
        ["k": kind.rawValue + ":" + String(it.id), "n": it.name, "i": pic(it.art), "c": names[it.cat] ?? ""]
    }

    private func cats(_ kind: MediaKind) -> [[Any]] {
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

    private func sets() -> [[String: Any]] {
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
        return ["v": 1, "d": done, "dev": "Apple TV", "prof": Profiles.list.count > 1 ? Profiles.current.name : "", "pin": Parental.enabled ? 1 : 0,
                "favs": favs(), "cats": ["live": cats(.live), "movie": cats(.movie), "series": cats(.series)],
                "wait": ["movie": 0, "series": 0], "hid": hid, "res": res, "set": sets()]
    }
    private static func left(_ e: TVResumeEntry) -> String {
        guard e.dur > 0, e.pos > 0 else { return "" }
        return "noch \(max(1, Int(((e.dur - e.pos) / 60).rounded()))) Min."
    }

    // MARK: Wünsche vom Handy ausführen

    private static func split(_ k: String) -> (MediaKind, String)? {
        guard let i = k.firstIndex(of: ":"), let kind = MediaKind(rawValue: String(k[..<i])) else { return nil }
        let rest = String(k[k.index(after: i)...])
        return rest.isEmpty ? nil : (kind, rest)
    }
    private static func flag(_ v: Any?) -> Bool { (v as? NSNumber)?.boolValue ?? false }

    func run(_ o: [String: Any]) {
        guard let st = store else { return }
        let t = o["t"] as? String ?? "", k = (o["k"] as? String) ?? (o["k"] as? NSNumber)?.stringValue ?? "", src = st.sourceName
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
            self.find = ["q": q.lowercased(), "n": id ?? 0, "r": list]
        }
    }
}

// MARK: - Fenster mit dem QR-Code

struct HandyScreen: View {
    @EnvironmentObject var nav: Nav
    @ObservedObject private var handy = Handy.shared
    @FocusState private var focus: String?
    @State private var qr: UIImage?

    private let points = ["Favoriten hinzufügen, entfernen und ordnen", "Kategorien aus- und einblenden",
                          "„Weiterschauen“ aufräumen", "Die wichtigsten Einstellungen ändern"]

    var body: some View {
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
                if handy.connected { button("off", "Verbindung trennen") { handy.stop(); nav.pop() } }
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
