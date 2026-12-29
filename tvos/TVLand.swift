import SwiftUI

// MARK: - Länder wählen (wie Android): nur Kategorien der angehakten Länder zeigen (Live TV, Filme, Serien)

/// Das Land steht im Kategorie-Namen („DE | Nachrichten“, „[TR] Haber“, „Filme Deutsch“, 🇩🇪). Nicht erkannt = kein Land = bleibt immer sichtbar.
@MainActor
enum Land {
    /// Kürzel, Name, weitere Kürzel, Wörter (ohne Akzente) – dieselbe Tabelle wie in app.js
    private static let table: [(String, String, String, String)] = [
        ("DE", "Deutschland", "GER DEU", "DEUTSCHLAND GERMANY GERMAN DEUTSCH DEUTSCHE DEUTSCHER DEUTSCHES ALLEMAGNE ALMANYA"),
        ("AT", "Österreich", "AUT", "OSTERREICH OESTERREICH AUSTRIA"),
        ("CH", "Schweiz", "SUI CHE", "SCHWEIZ SWITZERLAND SUISSE SVIZZERA SWISS"),
        ("TR", "Türkei", "TUR", "TURKEI TURKEY TURKIYE TURKISH TURKISCH TURKCE TURK TURQUIE"),
        ("GR", "Griechenland", "GRE GRC", "GRIECHENLAND GREECE GREEK GRIECHISCH"),
        ("CY", "Zypern", "CYP", "ZYPERN CYPRUS"),
        ("IT", "Italien", "ITA", "ITALIEN ITALY ITALIAN ITALIENISCH ITALIA ITALIANO"),
        ("FR", "Frankreich", "FRA FRE", "FRANKREICH FRANCE FRENCH FRANZOSISCH FRANCAIS"),
        ("BE", "Belgien", "BEL", "BELGIEN BELGIUM BELGIQUE BELGIE"),
        ("NL", "Niederlande", "NED HOL NLD", "NIEDERLANDE NETHERLANDS NEDERLAND HOLLAND DUTCH"),
        ("LU", "Luxemburg", "LUX", "LUXEMBURG LUXEMBOURG"),
        ("UK", "England", "GB GBR", "GROSSBRITANNIEN ENGLAND BRITISH BRITAIN"),
        ("IE", "Irland", "IRL", "IRLAND IRELAND IRISH"),
        ("US", "USA", "USA", "USA"),
        ("CA", "Kanada", "CAN", "KANADA CANADA CANADIAN"),
        ("EN", "Englisch", "ENG", "ENGLISH ENGLISCH"),
        ("ES", "Spanien", "ESP SPA", "SPANIEN SPAIN SPANISH SPANISCH ESPANA ESPANOL"),
        ("PT", "Portugal", "POR PRT", "PORTUGAL PORTUGUESE PORTUGIESISCH"),
        ("BR", "Brasilien", "BRA", "BRASILIEN BRAZIL BRASIL"),
        ("LA", "Lateinamerika", "LAT LATAM", "LATINO LATIN LATEINAMERIKA"),
        ("MX", "Mexiko", "MEX", "MEXIKO MEXICO"),
        ("AL", "Albanien", "ALB", "ALBANIEN ALBANIA ALBANIAN ALBANISCH SHQIP"),
        ("XK", "Kosovo", "KOS", "KOSOVO KOSOVA"),
        ("EX", "Ex-Jugoslawien", "EXYU YU", "EXYU BALKAN JUGOSLAWIEN YUGOSLAVIA"),
        ("RS", "Serbien", "SRB SR SER", "SERBIEN SERBIA SERBIAN SERBISCH SRBIJA"),
        ("HR", "Kroatien", "CRO HRV", "KROATIEN CROATIA CROATIAN KROATISCH HRVATSKA"),
        ("BA", "Bosnien", "BIH BOS", "BOSNIEN BOSNIA BOSNIAN BOSNISCH BOSNA"),
        ("SI", "Slowenien", "SLO SVN", "SLOWENIEN SLOVENIA SLOVENIJA"),
        ("MK", "Nordmazedonien", "MKD", "MAZEDONIEN NORDMAZEDONIEN MACEDONIA MAKEDONIJA"),
        ("BG", "Bulgarien", "BUL BGR", "BULGARIEN BULGARIA BULGARIAN BULGARISCH"),
        ("RO", "Rumänien", "ROU ROM", "RUMANIEN ROMANIA ROMANIAN RUMANISCH"),
        ("HU", "Ungarn", "HUN", "UNGARN HUNGARY HUNGARIAN UNGARISCH MAGYAR"),
        ("CZ", "Tschechien", "CZE", "TSCHECHIEN CZECH CZECHIA"),
        ("SK", "Slowakei", "SVK", "SLOWAKEI SLOVAKIA SLOVENSKO"),
        ("PL", "Polen", "POL", "POLEN POLAND POLISH POLNISCH POLSKA"),
        ("UA", "Ukraine", "UKR", "UKRAINE UKRAINIAN UKRAINISCH"),
        ("RU", "Russland", "RUS", "RUSSLAND RUSSIA RUSSIAN RUSSISCH"),
        ("DK", "Dänemark", "DEN DNK", "DANEMARK DENMARK DANISH DANISCH DANMARK"),
        ("SE", "Schweden", "SWE", "SCHWEDEN SWEDEN SWEDISH SCHWEDISCH SVERIGE"),
        ("NO", "Norwegen", "NOR", "NORWEGEN NORWAY NORWEGIAN NORWEGISCH NORGE"),
        ("FI", "Finnland", "FIN", "FINNLAND FINLAND FINNISH FINNISCH SUOMI"),
        ("AR", "Arabisch", "ARA ARAB", "ARABIC ARABISCH ARAB ARABE"),
        ("MA", "Marokko", "MAR", "MAROKKO MOROCCO MAROC"),
        ("DZ", "Algerien", "ALG DZA", "ALGERIEN ALGERIA ALGERIE"),
        ("TN", "Tunesien", "TUN", "TUNESIEN TUNISIA TUNISIE"),
        ("EG", "Ägypten", "EGY", "AGYPTEN EGYPT EGYPTE"),
        ("LB", "Libanon", "LBN", "LIBANON LEBANON LIBAN"),
        ("SY", "Syrien", "SYR", "SYRIEN SYRIA"),
        ("IQ", "Irak", "IRQ", "IRAK IRAQ"),
        ("KU", "Kurdisch", "KUR KURD", "KURDISH KURDISCH KURDISTAN KURDI"),
        ("IR", "Iran", "IRN", "IRAN PERSIAN PERSISCH FARSI"),
        ("IL", "Israel", "ISR", "ISRAEL HEBREW"),
        ("AF", "Afghanistan", "AFG", "AFGHANISTAN AFGHAN"),
        ("PK", "Pakistan", "PAK", "PAKISTAN PAKISTANI"),
        ("IN", "Indien", "IND", "INDIEN INDIA INDIAN HINDI"),
        ("AZ", "Aserbaidschan", "AZE", "ASERBAIDSCHAN AZERBAIJAN"),
        ("AM", "Armenien", "ARM", "ARMENIEN ARMENIA ARMENIAN"),
        ("AO", "Afrika", "AFR", "AFRIKA AFRICA AFRICAN AFRIQUE"),
        ("CN", "China", "CHN", "CHINA CHINESE"),
        ("JP", "Japan", "JPN", "JAPAN JAPANESE"),
        ("KR", "Korea", "KOR", "KOREA KOREAN"),
        ("PH", "Philippinen", "PHI PHL", "PHILIPPINEN PHILIPPINES FILIPINO"),
        ("AU", "Australien", "AUS", "AUSTRALIEN AUSTRALIA")
    ]
    /// Sammel-Kürzel: gehört zu mehreren Ländern (sichtbar, sobald eines davon gewählt ist)
    private static let multi: [String: [String]] = [
        "DACH": ["DE", "AT", "CH"], "BENELUX": ["BE", "NL", "LU"], "NORDIC": ["DK", "SE", "NO", "FI"],
        "SCANDINAVIA": ["DK", "SE", "NO", "FI"], "SKANDINAVIEN": ["DK", "SE", "NO", "FI"]
    ]
    /// Zählen auch ohne Trennzeichen („DE NACHRICHTEN“) – andere wären normale Wörter („IT“, „NO“, „AT HOME“)
    private static let safe: Set<String> = ["DE", "GER", "TR", "UK", "FR", "GR", "PL", "NL", "PT", "BG", "HU", "CZ", "HR", "RS", "DK"]
    /// „FRENCH OPEN“, „SPANISH LEAGUE“: Wettbewerb, kein Land
    private static let cups: Set<String> = ["OPEN", "LEAGUE", "LIGA", "CUP", "GRAND", "PRIX", "GP", "MASTERS", "CHAMPIONSHIP", "SERIE", "SUPERLIG", "PREMIERSHIP"]

    private static let names: [String: String] = {
        var m: [String: String] = [:]
        for e in table { m[e.0] = e.1 }
        return m
    }()
    private static let codes: [String: [String]] = {
        var m: [String: [String]] = [:]
        for e in table {
            m[e.0] = [e.0]
            for c in e.2.split(separator: " ") { m[String(c)] = [e.0] }
        }
        for (k, v) in multi { m[k] = v }
        return m
    }()
    private static let words: [String: [String]] = {
        var m: [String: [String]] = [:]
        for e in table { for w in e.3.split(separator: " ") { m[String(w)] = [e.0] } }
        for (k, v) in multi { m[k] = v }
        return m
    }()

    static func name(_ code: String) -> String { names[code] ?? code }
    static func known(_ code: String) -> Bool { names[code] != nil }

    private static func rx(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    private static let exYu = rx(#"^[\s|\[(]*EX[\s\-]?YU\b"#, [.caseInsensitive])
    private static let front = rx(#"^[\s|\[(\u2022\u25CF\u2503\u2502#*=\-]*([A-Z]{2,8}(?:[/,&+\- ][A-Z]{2,8}){0,3})\s*(?:[|:\])\u2022\u25CF\u00B7\u2503\u2502\u00BB>\u2605_]|\s[\-\u2013\u2014]\s)"#)
    private static let only = rx(#"^\s*([A-Z]{2,4})\s*$"#)
    private static let back = rx(#"[|\[(:\u2022\u00B7]\s*([A-Z]{2,4}(?:[/,&+][A-Z]{2,4}){0,3})\s*[\])|]*\s*$"#)
    private static let frontWord = rx(#"^\s*([A-Z]{2,3})\s+\S"#)
    private static let backWord = rx(#"\S\s+([A-Z]{2,3})\s*$"#)

    private static func hit(_ r: NSRegularExpression, _ s: String) -> Bool {
        r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    private static func group(_ r: NSRegularExpression, _ s: String) -> String? {
        guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
              let g = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[g])
    }

    /// „DE“, „DE/AT/CH“ → Länder; nil, sobald ein Teil kein Kürzel ist
    private static func list(_ t: String) -> [String]? {
        var out: [String] = []
        for p in t.split(whereSeparator: { "/,&+- ".contains($0) }) {
            guard let c = codes[String(p)] else { return nil }
            for x in c where !out.contains(x) { out.append(x) }
        }
        return out.isEmpty ? nil : out
    }

    private static var memo: [String: [String]] = [:]

    /// Länder einer Kategorie (leer = kein Land erkannt)
    static func of(_ cat: String) -> [String] {
        if let r = memo[cat] { return r }
        if memo.count > 5000 { memo = [:] }
        let r = find(cat)
        memo[cat] = r
        return r
    }

    private static func find(_ t: String) -> [String] {
        // Flagge 🇩🇪: zwei Zeichen aus dem Bereich der Länder-Buchstaben
        var flag = ""
        for u in t.unicodeScalars {
            if u.value >= 0x1F1E6 && u.value <= 0x1F1FF, let s = Unicode.Scalar(u.value - 0x1F1E6 + 65) {
                flag.unicodeScalars.append(s)
                if flag.count == 2 { break }
            } else { flag = "" }
        }
        if flag.count == 2, let c = codes[flag] { return c }
        if hit(exYu, t) { return ["EX"] }
        if let g = group(front, t), let r = list(g) { return r }
        if let g = group(only, t), let r = list(g) { return r }
        if let g = group(back, t), let r = list(g) { return r }
        if let g = group(frontWord, t), safe.contains(g), let c = codes[g] { return c }
        if let g = group(backWord, t), safe.contains(g), let c = codes[g] { return c }
        // ausgeschrieben: „Germany HD“, „Filme Deutsch“
        let plain = t.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US")).uppercased()
        let parts = plain.split(whereSeparator: { !("A"..."Z").contains($0) }).map(String.init)
        if parts.contains(where: { cups.contains($0) }) { return [] }
        for p in parts { if let c = words[p] { return c } }
        return []
    }
}

struct LandCount: Identifiable {
    let id: String              // Kürzel
    var live = 0
    var vod = 0
}

extension TVStore {
    /// Kategorien (Kennungen), die wegen der Länder-Auswahl nicht gezeigt werden.
    /// Gibt es in dieser Liste keins der gewählten Länder, wird nicht gefiltert – sonst wäre sie leer.
    func landHidden(_ kind: MediaKind) -> Set<String> {
        guard !lands.isEmpty else { return [] }
        let key = "\(landGen)|\(lands.joined(separator: ","))|\(Profiles.currentId)"
        if let m = landMemo[kind], m.key == key { return m.hidden }
        let sel = Set(lands)
        var hidden: Set<String> = [], any = false
        for c in cats(kind) {
            let l = Land.of(c.name)
            if l.isEmpty { continue }
            if l.contains(where: { sel.contains($0) }) {
                if !(Profiles.isKids && Parental.protected(kind, c.name)) { any = true }
            } else { hidden.insert(c.id) }
        }
        if !any { hidden = [] }
        let list = hidden.isEmpty ? [] : items(kind).filter { !hidden.contains($0.cat) }
        landMemo[kind] = (key: key, hidden: hidden, items: list)
        return hidden
    }

    /// Alle Einträge der gewählten Länder (gemerkt, solange sich Liste und Auswahl nicht ändern)
    func landItems(_ kind: MediaKind) -> [TVItem] {
        landHidden(kind).isEmpty ? items(kind) : (landMemo[kind]?.items ?? items(kind))
    }

    /// Favoriten bleiben, auch wenn ihr Land nicht gewählt ist (Kindersicherung und ausgeblendete Sender gelten weiter)
    func favItems(_ kind: MediaKind) -> [TVItem] {
        let fav = items(kind).filter { isFav($0, kind) }
        let blocked: Set<String> = Parental.enabled ? Set(cats(kind).filter { Parental.locked(kind, $0.name) }.map(\.id)) : []
        return fav.filter { !blocked.contains($0.cat) && !(kind == .live && isHidden($0)) }
    }

    /// Länder der geladenen Listen: eigene zuerst (DE, AT, CH), dann nach Zahl der Sender
    func landCounts() -> [LandCount] {
        var by: [String: LandCount] = [:]
        for kind in [MediaKind.live, .movie, .series] {
            var n: [String: Int] = [:]
            for it in items(kind) { n[it.cat, default: 0] += 1 }
            for c in cats(kind) {
                guard let k = n[c.id] else { continue }
                for l in Land.of(c.name) {
                    var e = by[l] ?? LandCount(id: l)
                    if kind == .live { e.live += k } else { e.vod += k }
                    by[l] = e
                }
            }
        }
        let top = ["DE": 0, "AT": 1, "CH": 2]
        return by.values.sorted { a, b in
            let x = top[a.id] ?? 9, y = top[b.id] ?? 9
            if x != y { return x < y }
            if a.live != b.live { return a.live > b.live }
            if a.vod != b.vod { return a.vod > b.vod }
            return a.id < b.id
        }
    }

    var landLabel: String {
        if lands.isEmpty { return "Alle" }
        return lands.count <= 4 ? lands.joined(separator: ", ") : "\(lands.count) Länder"
    }
}

// MARK: - Fenster zum Anhaken (Länder und kleine Kacheln)

/// Kasten wie die Fenster auf Android: dunkel, goldener Rahmen, oben eine helle Linie
private struct PickBox<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.horizontal, 48).padding(.top, 38).padding(.bottom, 32)
            .frame(width: 1400, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 26).fill(LinearGradient(colors: [Color(rgb: 0x2a261e), Color(rgb: 0x181613)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(UI.gold.opacity(0.35), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.7), radius: 40, y: 20)
            .place(0, 0, 1920, 1080, alignment: .center)
    }
}

private struct PickCheck: View {
    var lock = false
    var body: some View {
        ZStack {
            Circle().fill(lock ? Color(rgb: 0x4a4333) : UI.gold)
            Icon(lock ? "lock" : "check", 20).foregroundColor(lock ? UI.gold : UI.dark)
        }
        .frame(width: 36, height: 36).offset(x: 10, y: -12)
    }
}

private func pickButton(_ title: String, gold: Bool, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(title).font(UI.font(27, .bold)).padding(.horizontal, 36).frame(height: 62) }
        .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: gold ? UI.tan(0.55) : .white.opacity(0.1), ring: false, solid: true))
}

struct LandsScreen: View {
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @FocusState private var focus: String?
    @State private var list: [LandCount] = []

    private var summary: String {
        _ = store.unlockTick
        let all = store.live.count
        let n = store.landItems(.live).count
        return n == all ? "Alle \(num(all)) Sender" : "\(num(n)) von \(num(all)) Sendern"
    }

    var body: some View {
        PickBox {
            Text("Welche Länder schaust du?").font(UI.font(40, .bold)).foregroundColor(UI.text)
            Text("Gilt für Live TV, Filme und Serien. Ohne Haken wird alles gezeigt.")
                .font(UI.font(26)).foregroundColor(UI.gold2).padding(.top, 8).padding(.bottom, 10)
            if list.isEmpty {
                Text("In dieser Liste steht kein Land in den Kategorien.").font(UI.font(26)).foregroundColor(UI.muted).padding(.vertical, 40)
            }
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(304), spacing: 22), count: 4), alignment: .leading, spacing: 22) {
                    ForEach(list) { e in cell(e) }
                }
                .padding(.vertical, 18).padding(.horizontal, 6)
            }
            .frame(height: CGFloat(min(4, max(1, (list.count + 3) / 4))) * 124 + 14)
            .focusSection()
            HStack(spacing: 18) {
                pickButton("Fertig", gold: true) { nav.pop() }.remoteFocused($focus, equals: "ok")
                pickButton("Alle anzeigen", gold: false) { store.lands = [] }.remoteFocused($focus, equals: "alle")
                Spacer(minLength: 10)
                Text(summary).font(UI.font(27, .bold)).foregroundColor(UI.gold)
            }
            .padding(.top, 14)
            .focusSection()
            Text("Kategorien ohne Land im Namen und deine Favoriten bleiben immer sichtbar.")
                .font(UI.font(21)).foregroundColor(UI.muted).padding(.top, 20)
        }
        .frame(width: 1920, height: 1080)
        .defaultFocus($focus, "land-" + (list.first?.id ?? "DE"))
        .onAppear {
            list = store.landCounts()
            if let f = list.first?.id { DispatchQueue.main.async { focus = "land-" + f } }
        }
    }

    private func cell(_ e: LandCount) -> some View {
        let on = store.lands.contains(e.id)
        return Button {
            if let i = store.lands.firstIndex(of: e.id) { store.lands.remove(at: i) } else { store.lands.append(e.id) }
        } label: {
            HStack(spacing: 12) {
                Text(e.id).font(UI.font(21, .bold)).foregroundColor(on ? UI.dark : UI.text.opacity(0.8))
                    .frame(width: 52, height: 42)
                    .background(RoundedRectangle(cornerRadius: 8).fill(on ? UI.gold : Color(rgb: 0x2b2b31)))
                Text(Land.name(e.id)).font(UI.font(23, .bold)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Text(e.live > 0 ? num(e.live) : "Filme").font(UI.font(19)).foregroundColor(UI.text.opacity(0.75)).lineLimit(1)
            }
            .padding(.horizontal, 14).frame(width: 304, height: 102)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 14)), normal: Color(rgb: 0x101013), focusFill: UI.tan(0.4),
                               border: on ? UI.gold2 : .white.opacity(0.2), borderWidth: 2))
        .overlay(alignment: .topTrailing) { if on { PickCheck() } }
        .remoteFocused($focus, equals: "land-" + e.id)
    }

    private func num(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "de_DE")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

// MARK: - Kleine Kacheln der Startseite selbst wählen (je Profil)

struct HomeTile: Identifiable {
    let id: String
    let icon: String
    let label: String
    let route: TVRoute
}

/// Ohne eigene Auswahl ist alles wie immer. „Einstellungen“ bleibt immer. Im Kinderprofil nicht änderbar.
@MainActor
enum HomeTiles {
    static let standard: Set<String> = ["continue", "favs", "football", "settings"]
    static let all: [HomeTile] = [
        HomeTile(id: "continue", icon: "resume", label: "WEITERSCHAUEN", route: .continueWatching),
        HomeTile(id: "favs", icon: "star", label: "FAVORITEN", route: .favorites),
        HomeTile(id: "football", icon: "ball", label: "SPORT", route: .football),
        HomeTile(id: "search", icon: "search", label: "SUCHEN", route: .search),
        HomeTile(id: "profiles", icon: "users", label: "PROFILE", route: .profiles),
        HomeTile(id: "settings", icon: "gear", label: "EINSTELLUNGEN", route: .settings)
    ]
    private static var key: String { Profiles.currentId == "p0" ? "tv.homeTiles" : "tv.homeTiles." + Profiles.currentId }
    static var can: Bool { !Profiles.isKids }
    /// Eigene Auswahl oder nil (wie am Anfang)
    static var own: Set<String>? {
        get { can ? UserDefaults.standard.stringArray(forKey: key).map { Set($0) } : nil }
        set {
            if let v = newValue, v.union(["settings"]) != standard { UserDefaults.standard.set(Array(v.union(["settings"])), forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }
    static var current: Set<String> { (own ?? standard).union(["settings"]) }
    static var label: String { own == nil ? "Standard" : "Eigene · \(current.count)" }
}

struct HomeTilesScreen: View {
    @EnvironmentObject var nav: Nav
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var resume: ResumeBook
    @FocusState private var focus: String?
    @State private var on: Set<String> = HomeTiles.current
    @State private var note: String?

    var body: some View {
        PickBox {
            HStack {
                Text("Kleine Kacheln wählen").font(UI.font(40, .bold)).foregroundColor(UI.text)
                Spacer(minLength: 10)
                Text("\(on.count) von \(HomeTiles.all.count)").font(UI.font(27, .bold)).foregroundColor(UI.gold)
            }
            Text("Welche Kacheln möchtest du auf der Startseite sehen? Die großen Kreise bleiben immer gleich.")
                .font(UI.font(26)).foregroundColor(UI.gold2).padding(.top, 8).padding(.bottom, 24)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(243), spacing: 22), count: 5), alignment: .leading, spacing: 22) {
                ForEach(HomeTiles.all) { t in cell(t) }
            }
            .focusSection()
            HStack(spacing: 18) {
                pickButton("Fertig", gold: true) { nav.pop() }.remoteFocused($focus, equals: "ok")
                pickButton("Wie am Anfang", gold: false) { HomeTiles.own = nil; on = HomeTiles.current }.remoteFocused($focus, equals: "std")
                Spacer(minLength: 10)
            }
            .padding(.top, 30)
            .focusSection()
            Text(note ?? "„Einstellungen“ bleibt immer da, damit du alles wieder ändern kannst.")
                .font(UI.font(21)).foregroundColor(note == nil ? UI.muted : UI.gold).padding(.top, 20)
        }
        .frame(width: 1920, height: 1080)
        .defaultFocus($focus, "ht-favs")
        .onAppear { DispatchQueue.main.async { focus = "ht-favs" } }
    }

    private func cell(_ t: HomeTile) -> some View {
        let active = on.contains(t.id), fixed = t.id == "settings"
        return Button {
            if fixed { note = "„Einstellungen“ bleibt immer da, damit du alles wieder ändern kannst."; return }
            note = nil
            if active { on.remove(t.id) } else {
                on.insert(t.id)
                if t.id == "continue" && resume.list(source: store.sourceName).isEmpty { note = "„Weiterschauen“ erscheint, sobald du etwas angefangen hast." }
            }
            HomeTiles.own = on
        } label: {
            VStack(spacing: 12) {
                Icon(t.icon, 46).foregroundColor(active ? UI.gold : UI.text.opacity(0.6))
                Text(t.label).font(UI.font(20, .bold)).lineLimit(1).foregroundColor(active ? UI.text : UI.text.opacity(0.6))
            }
            .frame(width: 243, height: 152)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 14)), normal: Color(rgb: 0x101013), focusFill: UI.tan(0.4),
                               border: active ? UI.gold2 : .white.opacity(0.2), borderWidth: 2))
        .overlay(alignment: .topTrailing) { if active { PickCheck(lock: fixed) } }
        .remoteFocused($focus, equals: "ht-" + t.id)
    }
}

// MARK: - Lange drücken auf einen Knopf (ohne das Menü des Systems)

/// Wie GoldStyle, meldet aber zusätzlich, wenn der Knopf länger gehalten wird
struct HoldGoldStyle: ButtonStyle {
    let base: GoldStyle
    let onHold: () -> Void
    func makeBody(configuration: Configuration) -> some View {
        base.makeBody(configuration: configuration).modifier(HoldWatch(pressed: configuration.isPressed, onHold: onHold))
    }
}

private struct HoldWatch: ViewModifier {
    let pressed: Bool
    let onHold: () -> Void
    @State private var task: Task<Void, Never>?
    func body(content: Content) -> some View {
        content
            .onChange(of: pressed) { _, p in
                task?.cancel(); task = nil
                guard p else { return }
                task = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 650_000_000)
                    if !Task.isCancelled { onHold() }
                }
            }
            .onDisappear { task?.cancel(); task = nil }
    }
}
