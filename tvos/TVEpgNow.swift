import SwiftUI

// MARK: - EPG „Was läuft“ wie auf Android (aufgebaut wie die Sport-Seite):
// links Zeit (Jetzt, Gleich, Heute Abend, Morgen) und Kategorien, rechts die Sendungen mit Logo, Restzeit und Balken.
// Das ganze Programm als Raster gibt es oben rechts („Ganzes Programm“).

struct EpgNowScreen: View {
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @EnvironmentObject var engine: PlayerEngine
    @ObservedObject private var reminders = Reminders.shared

    enum F: Hashable { case grid, all, slot(String), cat(String), row(String) }
    @FocusState private var focus: F?
    @AppStorage("tv.epgNowCat") private var cat = "all"
    @State private var slot = "now"
    @State private var rows: [Row] = []
    @State private var searching = false
    @State private var api: [Int: [EPGEntry]] = [:]        // ohne gespeichertes Programm: je Sender vom Anbieter
    @State private var tick = 0
    @State private var note: String?

    struct Row: Identifiable, Hashable {
        let id: String
        let ch: TVItem
        let idx: Int
        let e: EPGEntry?
        static func == (l: Row, r: Row) -> Bool { l.id == r.id }
        func hash(into h: inout Hasher) { h.combine(id) }
    }

    private var stored: Bool { store.hasStoredEpg }

    private var slots: [(String, String)] {
        guard stored else { return [("now", "Jetzt"), ("soon", "Danach")] }
        var out = [("now", "Jetzt"), ("soon", "Gleich · nächste Stunde")]
        if TVTime.now < at(20, 5, 0) { out.append(("eve", "Heute Abend · 20:15")) }
        out.append(("tom", "Morgen · 20:15"))
        return out
    }

    private var channels: [TVItem] {
        _ = store.unlockTick
        switch cat {
        case "all": return store.visible(.live)
        case "fav": return store.favItems(.live)
        default: return store.catLocked(.live, cat) ? [] : store.visible(.live).filter { $0.cat == cat }
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: "EPG · Was läuft")
            Button { nav.push(.epg) } label: {
                Text("▦  Ganzes Programm (Raster)").font(UI.font(24, .bold)).padding(.horizontal, 26).frame(height: 56)
            }
            .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.1), ring: false, solid: true))
            .remoteFocused($focus, equals: .grid)
            .place(1100, 30, 560, 60, alignment: .topTrailing)

            side.place(20, 100, 400, 970).focusSection()
            list.place(424, 100, 1470, 980).focusSection()

            if let n = note {
                Text(n).font(UI.font(26, .semibold)).foregroundColor(UI.text)
                    .padding(.horizontal, 30).padding(.vertical, 18)
                    .background(RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.85)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(UI.tan(0.5), lineWidth: 1.5))
                    .place(0, 960, 1920, 90, alignment: .center)
            }
        }
        .frame(width: 1920, height: 1080)
        .onAppear {
            if cat != "all", cat != "fav", !store.visibleCats(.live).contains(where: { $0.id == cat }) { cat = "all" }
        }
        .defaultFocus($focus, .slot("now"))
        .task(id: "\(slot)|\(cat)|\(tick)|\(store.epgVersion)|\(stored)") { await compute() }
        .task {
            // Balken und „noch … Min“ alle 30 Sekunden auffrischen
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { break }
                tick += 1
            }
        }
    }

    // MARK: Links: Zeit und Kategorien

    private var side: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 4) {
                CatRow(name: "● Jetzt läuft · alle", active: false, gold: true) { slot = "now"; cat = "all" }
                    .remoteFocused($focus, equals: .all)
                SectionHead(text: "Zeit").padding(.top, 6)
                ForEach(slots, id: \.0) { s in
                    CatRow(name: s.1, active: slot == s.0) { slot = s.0 }
                        .remoteFocused($focus, equals: .slot(s.0))
                }
                SectionHead(text: "Kategorien").padding(.top, 10)
                CatRow(name: "Alle", active: cat == "all") { cat = "all" }.remoteFocused($focus, equals: .cat("all"))
                CatRow(name: "★ Favoriten", active: cat == "fav") { cat = "fav" }.remoteFocused($focus, equals: .cat("fav"))
                ForEach(store.visibleCats(.live).filter { !store.catLocked(.live, $0.id) }) { c in
                    CatRow(name: c.name, active: cat == c.id) { cat = c.id }
                        .remoteFocused($focus, equals: .cat(c.id))
                }
            }
            .padding(.vertical, 20).padding(.horizontal, 10)
        }
    }

    // MARK: Rechts: Sendungen

    private var head: String {
        switch slot {
        case "now": return "Jetzt läuft · " + hhmm.string(from: TVTime.now)
        case "soon": return stored ? "Gleich · in der nächsten Stunde" : "Danach"
        case "eve": return "Heute Abend · um 20:15"
        default: return "Morgen Abend · um 20:15"
        }
    }

    private var list: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 6) {
                if searching && rows.isEmpty {
                    ProgressView().scaleEffect(1.6).tint(UI.gold).padding(60)
                } else if rows.isEmpty {
                    Text(channels.isEmpty ? (cat == "fav" ? "Noch keine Favoriten" : "Keine Sender in dieser Kategorie.")
                         : (slot == "soon" ? "In der nächsten Stunde beginnt hier nichts Neues." : "Kein Programm für diese Sender."))
                        .font(UI.font(28)).foregroundColor(UI.muted).padding(40)
                } else {
                    SectionHead(text: head + "  ·  \(rows.count)").padding(.top, 4)
                    ForEach(rows) { r in
                        row(r).remoteFocused($focus, equals: .row(r.id))
                    }
                }
            }
            .padding(.vertical, 20).padding(.horizontal, 12)
        }
    }

    private func row(_ r: Row) -> some View {
        let now = TVTime.now
        let e = r.e ?? pick(api[r.ch.id] ?? [], now)
        let running = e.map { ($0.start ?? .distantFuture) <= now && ($0.end ?? .distantPast) > now } ?? true
        let bell = e.map { reminders.has(r.ch, $0.start) } ?? false
        return Button { open(r.ch, e) } label: {
            HStack(spacing: 18) {
                Text(e?.start.map { hhmm.string(from: $0) } ?? "–")
                    .font(.system(size: 30, weight: .bold).monospacedDigit()).frame(width: 96, alignment: .leading)
                ArtView(art: r.ch.art).frame(width: 96, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
                Text(r.ch.name).font(UI.font(22)).foregroundColor(UI.muted).lineLimit(1).frame(width: 230, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    if let e = e {
                        Text(sub(e, running)).font(UI.font(19)).foregroundColor(UI.muted).lineLimit(1)
                        Text(e.title).font(UI.font(29, .bold)).lineLimit(1)
                        if running && (e.end ?? .distantPast) > (e.start ?? .distantFuture) { bar(e.progress) }
                    } else {
                        Text(api[r.ch.id] == nil ? "Programm wird geladen …" : "Kein Programm verfügbar").font(UI.font(26)).foregroundColor(UI.muted)
                    }
                }
                Spacer(minLength: 8)
                if let e = e {
                    if running {
                        Text("● LÄUFT").font(UI.font(20, .bold)).foregroundColor(Color(rgb: 0xff7b7f))
                    } else if let s = e.start, s > now, s.timeIntervalSince(now) <= 7200 {
                        Text("in \(max(1, Int(s.timeIntervalSince(now) / 60))) Min").font(UI.font(20, .bold)).foregroundColor(UI.muted)
                    }
                }
                Text(running ? "▶" : (bell ? "🔔 An" : "🔔"))
                    .font(UI.font(21, .bold)).foregroundColor(bell ? UI.gold : UI.text)
                    .padding(.horizontal, 16).frame(minWidth: 56, minHeight: 44)
                    .background(Capsule().fill(.white.opacity(0.08)))
            }
            .padding(.horizontal, 20).frame(height: 96)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 14)), normal: running && e != nil ? UI.tan(0.10) : .white.opacity(0.04)))
        .task(id: r.ch.id) {
            // ohne gespeichertes Programm: beim Anbieter nachfragen, sobald die Zeile erscheint
            if r.e == nil && !stored && api[r.ch.id] == nil { api[r.ch.id] = await store.epg(r.ch) }
        }
    }

    private func sub(_ e: EPGEntry, _ running: Bool) -> String {
        let t = (e.start.map { hhmm.string(from: $0) } ?? "") + (e.end.map { " – " + hhmm.string(from: $0) } ?? "")
        if running, let end = e.end {
            let left = Int(end.timeIntervalSince(TVTime.now) / 60)
            return t + "  ·  " + (left > 0 ? "noch \(left) Min" : "endet gerade")
        }
        if let s = e.start, let en = e.end, en > s {
            let m = Int(en.timeIntervalSince(s) / 60)
            return t + "  ·  " + (m < 60 ? "\(m) Min" : "\(m / 60) Std" + (m % 60 > 0 ? " \(m % 60) Min" : ""))
        }
        return t
    }

    private func bar(_ p: Double) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.12))
            Capsule().fill(UI.gold2).frame(width: 520 * min(max(p, 0), 1))
        }
        .frame(width: 520, height: 4).padding(.top, 6)
    }

    /// ohne gespeichertes Programm: laufende bzw. nächste Sendung aus den Einträgen des Anbieters
    private func pick(_ l: [EPGEntry], _ now: Date) -> EPGEntry? {
        if slot == "soon" { return l.first { ($0.start ?? .distantPast) > now } }
        return l.first { ($0.start ?? .distantFuture) <= now && ($0.end ?? .distantPast) > now }
    }

    // MARK: Rechnen

    /// Uhrzeit hh:mm heute (+ Tage) in der Zeitzone der App
    private func at(_ h: Int, _ m: Int, _ days: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TVTime.zone
        let d = cal.date(bySettingHour: h, minute: m, second: 0, of: TVTime.now) ?? TVTime.now
        return cal.date(byAdding: .day, value: days, to: d) ?? d
    }

    @MainActor private func compute() async {
        if !slots.contains(where: { $0.0 == slot }) { slot = "now" }
        let chs = channels
        guard stored else {
            // Programm noch nicht gespeichert: alle Sender zeigen, die Zeilen fragen selbst beim Anbieter
            rows = chs.enumerated().map { Row(id: "\($0.element.id)", ch: $0.element, idx: $0.offset, e: nil) }
            return
        }
        searching = true
        defer { searching = false }
        let now = TVTime.now
        let times: [Date]
        switch slot {
        case "now": times = [now]
        case "soon": times = [20, 40, 60].map { now.addingTimeInterval(Double($0) * 60) }
        case "eve": times = [at(20, 16, 0)]
        default: times = [at(20, 16, 1)]
        }
        var out: [Row] = []
        var seen = Set<String>()
        for (i, c) in chs.enumerated() {
            guard let l = store.storedEpg(c) else { continue }
            for t in times {
                guard let e = l.first(where: { ($0.start ?? .distantFuture) <= t && ($0.end ?? .distantPast) > t }), let s = e.start else { continue }
                if slot == "soon" && !(s > now && s <= now.addingTimeInterval(3600)) { continue }
                let key = c.epg + "|\(s.timeIntervalSince1970)|" + e.title
                if seen.contains(key) { continue }
                seen.insert(key)
                out.append(Row(id: "\(c.id)-\(Int(s.timeIntervalSince1970))", ch: c, idx: i, e: e))
            }
            if i % 400 == 399 { await Task.yield() }
            if Task.isCancelled { return }
        }
        if slot != "now" {
            out.sort { (($0.e?.start ?? .distantPast), $0.idx) < (($1.e?.start ?? .distantPast), $1.idx) }
        }
        rows = out
    }

    // MARK: OK

    private func open(_ c: TVItem, _ e: EPGEntry?) {
        let now = TVTime.now
        if let e = e, let s = e.start, s > now {
            let t = reminders.toggle(c, e)
            note = t
            Task { try? await Task.sleep(nanoseconds: 3_500_000_000); if note == t { note = nil } }
            return
        }
        let chs = channels
        if engine.item?.id != c.id || engine.kind != .live {
            guard let u = store.url(c, .live) else { return }
            engine.play(u, item: c, kind: .live)
        }
        engine.items = chs
        engine.index = chs.firstIndex(of: c) ?? 0
        nav.push(.player)
    }
}
