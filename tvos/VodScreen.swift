import SwiftUI

/// Plakat mit Bewertung und Titel (Filme, Serien)
struct PosterCard: View {
    let item: TVItem
    var fav = false
    var badge: String? = nil
    /// Doppelte Filme: Sprachen/Qualitäten (DE, EN, 4K …) und Titel ohne Zusätze
    var tags: [String] = []
    var title: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                ArtView(art: item.art, poster: true)
                    .frame(width: 200, height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topLeading) {
                        if item.rating > 0 {
                            Text("★ " + String(format: "%.1f", item.rating))
                                .font(UI.font(21, .semibold)).foregroundColor(UI.gold)
                                .padding(.horizontal, 10).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.7)))
                                .padding(8)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if fav { Text("★").font(UI.font(26)).foregroundColor(UI.gold2).padding(10) }
                    }
                    .overlay(alignment: .bottomLeading) {
                        if !tags.isEmpty {
                            HStack(spacing: 5) {
                                ForEach(Array(tags.prefix(badge == nil ? 4 : 3).enumerated()), id: \.offset) { _, t in
                                    Text(t).font(UI.font(16, .heavy)).foregroundColor(UI.gold2)
                                        .padding(.horizontal, 7).padding(.vertical, 4)
                                        .background(RoundedRectangle(cornerRadius: 7).fill(.black.opacity(0.82)))
                                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(UI.gold.opacity(0.75), lineWidth: 1.5))
                                }
                            }
                            .padding(8)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if let b = badge {
                            Text(b).font(UI.font(18, .heavy)).foregroundColor(UI.dark)
                                .padding(.horizontal, 10).padding(.vertical, 3)
                                .background(Capsule().fill(UI.gold)).padding(8)
                        }
                    }
                Text(title ?? item.name).font(UI.font(24)).lineLimit(2).multilineTextAlignment(.leading)
                    .frame(width: 200, height: 62, alignment: .topLeading)
            }
            .padding(10)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 12)), scale: 1.05, menu: true))
    }
}

struct VodScreen: View {
    let kind: MediaKind
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var resume: ResumeBook
    @ObservedObject private var genres = GenreBook.shared

    enum F: Hashable { case search, sort, cat(String), item(Int) }
    @FocusState private var focus: F?
    @State private var cat = "all"
    @State private var query = ""
    @State private var sort = 0
    @State private var askPin = false
    @State private var chooseFor: DupGroup? = nil
    private var dups: MovieDups { MovieDups.shared }

    /// Jahre mit eigener Kategorie (wie iPhone und Android): das laufende. Rund um den Jahreswechsel zwei (31. Dezember bis Ende März) –
    /// das neue oben, das alte darunter, sonst wäre die Liste an Neujahr fast leer.
    static func years(_ now: Date = Date()) -> [Int] {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
        let y = c.year ?? 2027, m = c.month ?? 1
        return m == 12 && c.day == 31 ? [y + 1, y] : m < 4 ? [y, y - 1] : [y]
    }

    private static let sorts = ["Standard", "Neueste", "A–Z", "Bewertung"]
    private var title: String { kind == .movie ? "Filme" : "Serien" }

    private var src: String { store.sourceName }
    private var started: Set<Int> {
        Set(resume.list(source: src).filter { $0.kind == (kind == .movie ? "movie" : "series") }.map(\.itemId))
    }

    private var items: [TVItem] {
        _ = store.unlockTick
        let all = store.visible(kind)
        var l: [TVItem]
        switch cat {
        case "all": l = all
        case "fav": l = store.favItems(kind)
        case "resume": let s = started; l = all.filter { s.contains($0.id) }
        case "seen": l = all.filter { resume.isSeen(src, movie: $0.id) }
        case "unseen": l = all.filter { !resume.isSeen(src, movie: $0.id) }
        case "neweps": l = all.filter { store.newEpisodes.contains($0.id) }
        case "new":   // immer 150 verschiedene (doppelte Filme zählen einmal)
            prepDups()
            l = Array(dups.collapse(all.sorted { $0.added > $1.added }, kind).prefix(150))
        case let c where c.hasPrefix("y:"): let y = Int(c.dropFirst(2)) ?? 0; l = all.filter { $0.year == y }
        case let c where c.hasPrefix("g:"):
            let bit = 1 << (Int(c.dropFirst(2)) ?? 0)
            l = all.filter { genres.mask($0, kind, store) & bit != 0 }
        default: l = store.catLocked(kind, cat) ? [] : store.items(kind).filter { $0.cat == cat }
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { l = l.filter { $0.name.lowercased().contains(q) } }
        switch sort {
        case 1: l.sort { $0.added > $1.added }
        case 2: l.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case 3: l.sort { $0.rating > $1.rating }
        default: break
        }
        prepDups(); l = dups.collapse(l, kind)
        return l
    }

    /// Gruppen der doppelten Filme (einmal je Liste)
    private func prepDups() {
        guard kind == .movie || kind == .series, dups.on else { return }
        let cats = kind == .series ? store.seriesCats : store.vodCats
        _ = dups.groups(store.items(kind), kind: kind) { id in cats.first { $0.id == id }?.name ?? "" }
    }
    private func movieCount(_ l: [TVItem]) -> Int { dups.collapse(l, kind).count }

    var body: some View {
        let list = items
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: title)
            Text(cat == "neweps" ? "OK: Öffnen · lange drücken: Entfernen / Favorit" : "OK: Öffnen · lange drücken: Favorit").font(UI.font(24)).foregroundColor(UI.muted)
                .place(1100, 44, 570, 34, alignment: .topTrailing)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 4) {
                    TextField("Suchen", text: $query).font(UI.font(27, .medium)).remoteFocused($focus, equals: .search)
                    CatRow(name: "Sortieren: \(Self.sorts[sort])", icon: nil, gold: true) { sort = (sort + 1) % Self.sorts.count }
                        .remoteFocused($focus, equals: .sort)
                    SectionHead(text: "Für dich")
                    let vis = store.visible(kind), st = started
                    row("all", "☰ Alle", movieCount(vis))
                    row("fav", "★ Favoriten", movieCount(store.favItems(kind)))
                    row("resume", "▶ Weiter ansehen", movieCount(vis.filter { st.contains($0.id) }))
                    if kind == .movie {
                        row("seen", "✓ Gesehen", movieCount(vis.filter { resume.isSeen(src, movie: $0.id) }))
                    }
                    SectionHead(text: "Neu & Stöbern")
                    if kind == .series { row("neweps", "● Neue Folgen", movieCount(vis.filter { store.newEpisodes.contains($0.id) })) }
                    row("new", "Zuletzt hinzugefügt", nil)
                    if kind == .movie {
                        ForEach(Self.years(), id: \.self) { y in row("y:\(y)", "Filme \(String(y))", movieCount(vis.filter { $0.year == y })) }
                        row("unseen", "Nicht gesehen", nil)
                    }
                    let gc = genres.counts(kind, store.visible(kind), store)
                    if gc.contains(where: { $0 > 0 }) || !genres.progressText.isEmpty {
                        SectionHead(text: "Genres" + (kind == .movie && !genres.progressText.isEmpty ? " · wird ergänzt " + genres.progressText : ""))
                        ForEach(Array(GenreMask.names.enumerated()).filter { gc[$0.offset] > 0 }, id: \.offset) { i, n in
                            row("g:\(i)", n, gc[i])
                        }
                    }
                    SectionHead(text: "Kategorien")
                    ForEach(store.visibleCats(kind)) { c in
                        row(c.id, (store.catLocked(kind, c.id) ? "🔒 " : "") + c.name, nil)
                            .contextMenu {
                                if store.canHideCats {
                                    Button("Kategorie ausblenden", role: .destructive) { if cat == c.id { cat = "all" }; store.hideCat(kind, c) }
                                }
                            }
                    }
                }
                .padding(.vertical, 20).padding(.horizontal, 10)
            }
            .place(4, 100, 416, 970)

            ScrollView(.vertical, showsIndicators: false) {
                if list.isEmpty {
                    Text(store.catLocked(kind, cat) ? "🔒 Diese Kategorie ist gesperrt. Links auf die Kategorie drücken und PIN eingeben."
                         : cat == "fav" ? "Noch keine Favoriten. Auf einem Plakat OK lange drücken."
                         : cat.hasPrefix("y:") && query.isEmpty ? "Dein Anbieter hat keine Filme mit dem Jahr \(String(cat.dropFirst(2))) gekennzeichnet." : "Nichts gefunden")
                        .font(UI.font(28)).foregroundColor(UI.muted).padding(40)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(220), spacing: 22), count: 6), alignment: .leading, spacing: 26) {
                    ForEach(list) { it in
                        let dg = dups.group(it, kind)
                        PosterCard(item: it, fav: dg.map { g in g.items.contains { store.isFav($0, kind) } } ?? store.isFav(it, kind),
                                   badge: kind == .series && store.newEpisodes.contains(it.id) ? "NEU" : (kind == .movie && resume.isSeen(src, movie: it.id) ? "✓" : nil),
                                   tags: dg.map { dups.badges($0) } ?? [], title: dg.map { dups.title($0) }) { open(it) }
                            .contextMenu {
                                if kind == .series && store.newEpisodes.contains(it.id) {
                                    Button("Aus „Neue Folgen“ entfernen") { Task { await store.dismissNewEpisodes(it) } }
                                }
                                Button(store.isFav(it, kind) ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen") { store.toggleFav(it, kind) }
                                if kind == .movie {
                                    Button(resume.isSeen(src, movie: it.id) ? "Als nicht gesehen markieren" : "Als gesehen markieren") { resume.toggleSeen(src, movie: it.id) }
                                }
                            }
                            .remoteFocused($focus, equals: .item(it.id))
                    }
                }
                .padding(.vertical, 20).padding(.horizontal, 14)
            }
            .place(424, 100, 1470, 980)

            if askPin {
                PinPrompt(title: "PIN eingeben") { pin in
                    askPin = false
                    if let p = pin, Parental.check(p) { store.unlock() }
                }
            }
        }
        .confirmationDialog(chooseFor.map { dups.title($0) } ?? "", isPresented: Binding(get: { chooseFor != nil }, set: { if !$0 { chooseFor = nil } }),
                            titleVisibility: .visible) {
            if let g = chooseFor {
                ForEach(dupOptions(g)) { o in
                    Button(o.label) { chooseFor = nil; dups.remember(o.info); nav.push(kind == .series ? .seriesDetail(o.item) : .movieDetail(o.item)) }
                }
                Button("Abbrechen", role: .cancel) { chooseFor = nil }
            }
        } message: {
            Text((kind == .series ? "Diese Serie" : "Diesen Film") + " gibt es \(chooseFor?.items.count ?? 0)× in deiner Liste. Welche Fassung möchtest du schauen?")
        }
        .frame(width: 1920, height: 1080)
        .defaultFocus($focus, nav.lastFocus[title].flatMap { Int($0) }.map { F.item($0) } ?? .item(list.first?.id ?? 0))
        .onChange(of: focus) { _, f in
            switch f {
            case .cat(let c)?: cat = c
            case .item(let id)?: nav.lastFocus[title] = String(id)
            default: break
            }
        }
    }

    private func row(_ id: String, _ name: String, _ count: Int?) -> some View {
        CatRow(name: name, count: count, active: cat == id, size: 28) {
            cat = id
            if store.catLocked(kind, id) { askPin = true }
        }
            .remoteFocused($focus, equals: .cat(id))
    }

    private func dupOptions(_ g: DupGroup) -> [DupOption] {
        dups.options(g, series: kind == .series) { id in resume.entry(src, kind, id).flatMap { e -> (pos: Double, at: Double)? in (kind == .series || e.pos >= 30) ? (pos: e.pos, at: e.at) : nil } }
    }

    private func open(_ it: TVItem) {
        // Film/Serie mehrfach vorhanden (andere Qualität/Sprache): Fassung wählen (bei „Weiter ansehen“ direkt die angefangene)
        if cat != "resume" && cat != "neweps", let g = dups.group(it, kind) {
            if dups.mode == .auto, let o = dupOptions(g).first { dups.remember(o.info); nav.push(kind == .series ? .seriesDetail(o.item) : .movieDetail(o.item)); return }
            chooseFor = g
            return
        }
        // Serien in die Serien-Ansicht (vorher landeten Serien ohne zweite Fassung in der Film-Ansicht und starteten nicht)
        nav.push(kind == .series ? .seriesDetail(it) : .movieDetail(it))
    }
}

// MARK: - Serie: wie auf Android – Plakat, Titel, Bewertung, Beschreibung, Staffeln, Folgen als Kacheln

struct SeriesScreen: View {
    let series: TVItem
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var resume: ResumeBook
    @State private var episodes: [Episode] = []
    @State private var info: MediaInfo?
    @State private var season = 1
    @State private var loading = true
    enum F: Hashable { case resume, fav, season(Int), ep(String) }
    @FocusState private var focus: F?

    private static let colors: [UInt32] = [0x2f5070, 0x4c6a2c, 0x5c2f72, 0x6f5530, 0x7a2f3a, 0x2f6a66]
    private var seasons: [Int] { Array(Set(episodes.map(\.season))).sorted() }
    private var current: [Episode] { episodes.filter { $0.season == season }.sorted { $0.number < $1.number } }
    private var sortedAll: [Episode] { episodes.sorted { ($0.season, $0.number) < ($1.season, $1.number) } }

    var body: some View {
        let saved = resume.entry(store.sourceName, .series, series.id)
        ZStack(alignment: .topLeading) {
            // großer, blasser Titel im Hintergrund
            Text(series.name)
                .font(.system(size: 230, weight: .heavy))
                .foregroundColor(.white.opacity(0.045))
                .lineLimit(2).minimumScaleFactor(0.5).multilineTextAlignment(.center)
                .place(300, 150, 1560, 620, alignment: .center)

            ArtView(art: info?.cover.map { .url($0) } ?? series.art, poster: true)
                .frame(width: 304, height: 444).clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(UI.tan(0.45), lineWidth: 2))
                .shadow(color: .black.opacity(0.6), radius: 18)
                .place(90, 130, 304, 444)

            VStack(alignment: .leading, spacing: 10) {
                Text(series.name).font(UI.font(60, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                HStack(spacing: 18) {
                    let score = series.rating > 0 ? series.rating : (info?.score ?? 0)
                    if score > 0 { Text("★ " + String(format: "%.1f", score)).font(UI.font(28, .bold)).foregroundColor(UI.gold2) }
                    let meta = [info?.year ?? series.year.map { String($0) }, info?.genre].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                    if !meta.isEmpty { Text(meta).font(UI.font(28)).foregroundColor(UI.gold).lineLimit(1) }
                    let added = loading ? "" : AddedText.series(series, episodes)
                    if !added.isEmpty {
                        Text(added).font(UI.font(28)).foregroundColor(.white.opacity(0.7)).lineLimit(1).fixedSize()
                    }
                }
                if let p = info?.plot, !p.isEmpty {
                    Text(p).font(UI.font(24)).foregroundColor(.white.opacity(0.85)).lineLimit(2)
                        .frame(maxWidth: 1400, alignment: .leading)
                }
                HStack(spacing: 18) {
                    if let s = saved, let ep = s.episodeIndex(in: sortedAll) {
                        Button { play(sortedAll[ep], startAt: s.pos) } label: {
                            pill("▶ Weiter: " + (s.episodeTitle ?? "Folge \(ep + 1)") + (s.pos > 30 ? " ab \(timeText(s.pos))" : ""))
                        }
                        .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: UI.gold, ring: false, solid: true))
                        .remoteFocused($focus, equals: .resume)
                    }
                    Button { store.toggleFav(series, .series) } label: {
                        pill(store.isFav(series, .series) ? "★  Favorit entfernen" : "☆  Zu Favoriten")
                    }
                    .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.08), ring: false, solid: true))
                    .remoteFocused($focus, equals: .fav)
                }
                .padding(.top, 6)
            }
            .place(430, 130, 1440, 300)

            // Besetzung mit Fotos (wie in der Android-App)
            let castNames = CastNames.parse(info?.cast, max: 9)
            if !castNames.isEmpty {
                CastRow(names: castNames, photo: 80).place(430, 412, 1440, 176)
            }

            if loading {
                ProgressView().scaleEffect(1.6).tint(UI.gold).place(90, 620, 300, 100)
            } else {
                // Staffeln
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(seasons, id: \.self) { s in
                            Button { season = s } label: {
                                Text("Staffel \(s)").font(UI.font(26)).padding(.horizontal, 26).frame(height: 55)
                            }
                            .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: s == season ? UI.tan(0.45) : .white.opacity(0.08), ring: false, solid: true))
                            .remoteFocused($focus, equals: .season(s))
                        }
                    }
                    .padding(.horizontal, 4).padding(.vertical, 8)
                }
                .place(86, 590, 1760, 72)

                // Folgen als Kacheln
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 22) {
                        ForEach(Array(current.enumerated()), id: \.element.id) { i, e in
                            EpisodeCard(ep: e, color: Self.colors[(e.number - 1 + Self.colors.count * 10) % Self.colors.count],
                                        minutes: store.episodeMinutes(e), seen: resume.isSeen(store.sourceName, episode: e.id)) { play(e) }
                                .remoteFocused($focus, equals: .ep(e.id))
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 14)
                }
                .place(82, 666, 1838, 300)
            }
        }
        .frame(width: 1920, height: 1080)
        .defaultFocus($focus, saved != nil ? .resume : .ep(current.first?.id ?? ""))
        .onChange(of: focus) { _, f in if case .season(let s)? = f { season = s } }
        .task {
            let r = await store.seriesDetails(series)
            episodes = r.episodes; info = r.info
            if let i = r.info { GenreBook.shared.learn(.series, series.id, genre: i.genre, plot: i.plot) }
            store.markSeriesOpened(series, count: r.episodes.count)
            if let s = saved, let ep = s.episodeIndex(in: sortedAll) { season = sortedAll[ep].season } else { season = seasons.first ?? 1 }
            loading = false
        }
    }

    private func pill(_ t: String) -> some View {
        Text(t).font(UI.font(30, .bold)).lineLimit(1).padding(.horizontal, 40).frame(height: 72)
    }

    private func play(_ e: Episode, startAt: Double = 0) {
        let all = sortedAll
        engine.episodes = all
        engine.item = series
        engine.index = all.firstIndex(of: e) ?? 0
        let book = resume, src = store.sourceName, eng = engine
        engine.onEpisodeEnd = { eng.saveResume(book, source: src) }
        engine.playEpisode(engine.index, startAt: startAt)
        nav.push(.player)
    }
}

/// Folge als Kachel: Bild (oder Farbfläche mit „F1“), darunter „1. Titel“ und Länge
private struct EpisodeCard: View {
    let ep: Episode
    let color: UInt32
    let minutes: Int?
    var seen = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { CardBody(ep: ep, color: color, minutes: minutes, seen: seen) }
            .buttonStyle(PlainPress())
    }

    private struct CardBody: View {
        let ep: Episode
        let color: UInt32
        let minutes: Int?
        let seen: Bool
        @Environment(\.isFocused) private var focused

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    if let u = ep.image {
                        AsyncImage(url: u) { img in img.resizable().aspectRatio(contentMode: .fill) } placeholder: { tile }
                    } else { tile }
                }
                .frame(width: 340, height: 190)
                .overlay(alignment: .topTrailing) {
                    if seen {
                        Text("✓ Gesehen").font(UI.font(16, .heavy)).foregroundColor(UI.dark)
                            .padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(UI.gold)).padding(8)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(focused ? UI.gold : .white.opacity(0.08), lineWidth: focused ? 5 : 1).padding(focused ? -3 : 0))
                .shadow(color: focused ? UI.gold.opacity(0.45) : .clear, radius: 14)
                Text("\(ep.number). \(ep.title)")
                    .font(UI.font(24, focused ? .bold : .regular))
                    .foregroundColor(focused ? UI.gold : UI.text)
                    .lineLimit(1).frame(width: 340, alignment: .leading)
                    .padding(.top, 4)
                if let m = minutes {
                    Text("\(m) Min").font(UI.font(19)).foregroundColor(UI.muted)
                }
            }
            .scaleEffect(focused ? 1.04 : 1)
            .animation(.easeOut(duration: 0.12), value: focused)
        }

        private var tile: some View {
            ZStack {
                LinearGradient(colors: [Color(rgb: color), Color(rgb: 0x111418)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text("F\(ep.number)").font(.system(size: 48, weight: .heavy)).foregroundColor(.white)
                    .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
            }
        }
    }
}
