import SwiftUI
import CoreImage.CIFilterBuiltins

// MARK: - Wiedergabelisten (MAC-Adresse, Geräte-Schlüssel, QR-Code wie auf Android)

func qrImage(_ text: String) -> UIImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(text.utf8)
    f.correctionLevel = "M"
    guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 12, y: 12)),
          let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
    return UIImage(cgImage: cg)
}

struct PlaylistsScreen: View {
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @ObservedObject private var help = RemoteHelp.shared
    @State private var busy = false
    // Beim Öffnen steht die Auswahl auf der ersten Kachel (ohne Liste: „Demo“), nicht auf „Fernhilfe“.
    // So kommt man auch ohne eigene Wiedergabeliste mit einem Klick in die App (App-Prüfung 2.1).
    private enum Spot: Hashable { case list(String), demo }
    @FocusState private var focus: Spot?
    private var firstSpot: Spot { store.lists.first.map { .list($0.id) } ?? .demo }

    private var link: String {
        RemoteConfig.website + "?mac=" + store.device.mac.lowercased() + "&key=" + store.device.key + "&app=apple"
    }

    var body: some View {
        Group {
            if store.lists.isEmpty { startView } else { listView }
        }
        .frame(width: 1920, height: 1080)
        .defaultFocus($focus, firstSpot)
        .onAppear { focus = firstSpot }
        .task {
            // Liste auf der Website eingetragen? Alle 15 s nachsehen, solange dieser Bildschirm offen ist
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { break }
                await store.refreshLists()
            }
        }
    }

    private var helpButton: some View {
        Button { if help.on { help.askingStop = true } else { help.asking = true } } label: {
            HStack(spacing: 10) {
                Icon("user", 28)
                Text(help.on ? "Fernhilfe · Code \(help.codeText)" : "Fernhilfe").font(UI.font(24, .bold))
            }
            .padding(.horizontal, 24).frame(height: 56)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .black.opacity(0.45), ring: false, solid: true))
    }

    // MARK: Erster Start (noch keine Wiedergabeliste): drei Schritte, Code groß, Erklärung zur eigenen Liste

    private var startView: some View {
        let soft = Color(rgb: 0xcfc5b6), gray = Color(rgb: 0xa89f92), warm = Color(rgb: 0xf0cf7e)
        return ZStack(alignment: .topLeading) {
            HStack {
                Spacer()
                helpButton
            }
                .focusSection()
                .place(1000, 22, 660, 60)

            HStack(spacing: 0) {
                step(1, "Scannen", on: true)
                Rectangle().fill(.white.opacity(0.12)).frame(width: 150, height: 2).padding(.horizontal, 24)
                step(2, "Eigene Liste eintragen", on: false)
                Rectangle().fill(.white.opacity(0.12)).frame(width: 150, height: 2).padding(.horizontal, 24)
                step(3, "Fertig", on: false)
            }
            .place(0, 96, 1920, 50, alignment: .center)

            Text("Scanne den Code mit deinem Handy").font(UI.font(58, .bold)).foregroundColor(.white)
                .place(80, 166, 1760, 72, alignment: .center)
            Text("Auf der Seite trägst du dann deine eigene Wiedergabeliste ein – deine Gerätedaten sind schon drin.")
                .font(UI.font(26)).foregroundColor(gray).multilineTextAlignment(.center)
                .place(160, 244, 1600, 40, alignment: .center)
            if let m = store.message {
                Text(m).font(UI.font(22)).foregroundColor(Color(rgb: 0xff8a7a)).lineLimit(1)
                    .place(160, 288, 1600, 34, alignment: .center)
            }

            HStack(spacing: 80) {
                if let img = qrImage(link) {
                    Image(uiImage: img).interpolation(.none).resizable()
                        .frame(width: 316, height: 316).padding(24)
                        .background(RoundedRectangle(cornerRadius: 32).fill(.white))
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 40).fill(LinearGradient(
                            colors: [warm, warm.opacity(0.15), Color(rgb: 0xc99a42), warm],
                            startPoint: .topTrailing, endPoint: .bottomLeading)))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("MAC-Adresse").font(UI.font(22)).foregroundColor(gray)
                    Text(store.device.mac.uppercased()).font(.system(size: 54, weight: .bold, design: .monospaced))
                        .foregroundColor(UI.gold).lineLimit(1).minimumScaleFactor(0.6).padding(.bottom, 18)
                    Text("Geräte-Schlüssel").font(UI.font(22)).foregroundColor(gray)
                    Text(spacedKey).font(.system(size: 54, weight: .bold, design: .monospaced))
                        .foregroundColor(UI.gold).padding(.bottom, 18)
                    (Text("Kein Handy zur Hand? Öffne ") + Text(RemoteConfig.websiteHost).foregroundColor(warm).bold()
                        + Text(" und tippe die beiden Werte ein."))
                        .font(UI.font(24)).foregroundColor(soft).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                    Text(store.listsLoaded ? "Dein Gerät ist verbunden." : "Gerät wird angemeldet …")
                        .font(UI.font(21)).foregroundColor(Color(rgb: 0x9fd8a9)).padding(.top, 12)
                }
                .frame(width: 680, alignment: .leading)
            }
            .place(0, 330, 1920, 390, alignment: .center)

            HStack(alignment: .top, spacing: 22) {
                Text("i").font(UI.font(26, .heavy)).foregroundColor(Color(rgb: 0x1b150b))
                    .frame(width: 46, height: 46).background(Circle().fill(warm))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Du brauchst deine eigene Wiedergabeliste").font(UI.font(26, .bold)).foregroundColor(.white)
                    (Text("ImperumTV ist nur der Player und verkauft keine Inhalte. Die Liste bekommst du von deinem Anbieter – als ")
                        + Text("Link (M3U)").foregroundColor(warm) + Text(" oder als ")
                        + Text("Zugang mit Server, Benutzername und Passwort").foregroundColor(warm) + Text("."))
                        .font(UI.font(22)).foregroundColor(soft).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 28).padding(.vertical, 22)
            .frame(width: 1260, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 22).fill(warm.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(warm.opacity(0.35), lineWidth: 1))
            .place(330, 735, 1260, 160)

            HStack(spacing: 16) {
                Button { Task { busy = true; await store.refreshLists(); busy = false } } label: {
                    Text(busy ? "Lädt …" : "Aktualisieren").font(UI.font(24, .bold)).padding(.horizontal, 30).frame(height: 62)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.08), ring: false, solid: true))
                Button { Task { await choose { store.useDemo() } } } label: {
                    Text("Demo ansehen").font(UI.font(24, .bold)).padding(.horizontal, 30).frame(height: 62)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.08), ring: false, solid: true))
                .remoteFocused($focus, equals: .demo)
            }
            .focusSection()
            .place(0, 915, 1920, 72, alignment: .center)

            Text("ImperumTV ist ein Player für deine eigenen Wiedergabelisten · ImperumTV verkauft keine Inhalte")
                .font(UI.font(19)).foregroundColor(UI.muted).place(0, 1024, 1920, 34, alignment: .center)
        }
    }

    private var spacedKey: String {
        let k = store.device.key
        guard k.count == 6 else { return k }
        return String(k.prefix(3)) + " " + String(k.suffix(3))
    }

    private func step(_ n: Int, _ title: String, on: Bool) -> some View {
        HStack(spacing: 14) {
            Text("\(n)").font(UI.font(24, .heavy))
                .foregroundColor(on ? Color(rgb: 0x1b150b) : Color(rgb: 0x8f877a))
                .frame(width: 48, height: 48)
                .background(Circle().fill(on ? Color(rgb: 0xf0cf7e) : .clear))
                .overlay(Circle().stroke(on ? Color(rgb: 0xf0cf7e) : .white.opacity(0.2), lineWidth: 2))
                .background(Circle().fill(Color(rgb: 0xf0cf7e).opacity(on ? 0.16 : 0)).padding(-7))
            Text(LocalizedStringKey(title)).font(UI.font(24, .semibold)).foregroundColor(on ? .white : Color(rgb: 0x8f877a))
        }
    }

    // MARK: Mit Wiedergabelisten (wie bisher)

    private var listView: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 22) {
                Image("Logo").resizable().scaledToFit().themedLogo().frame(height: 60)
                Text("Wiedergabelisten").font(UI.font(40, .bold))
                Button { if help.on { help.askingStop = true } else { help.asking = true } } label: {
                    HStack(spacing: 10) {
                        Icon("shield", 28)
                        Text(help.on ? "Fernhilfe · Code \(help.codeText)" : "Fernhilfe").font(UI.font(24, .bold))
                    }
                    .padding(.horizontal, 24).frame(height: 56)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .black.opacity(0.45), ring: false, solid: true))
                .padding(.leading, 30)
            }
            .focusSection()
            .place(70, 34, 1300, 70)

            if store.lists.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Noch keine Wiedergabeliste").font(UI.font(32, .bold)).foregroundColor(UI.gold)
                    Text("Scanne den QR-Code unten mit dem Handy oder öffne die Website und gib dort MAC-Adresse und Geräte-Schlüssel ein. Die Wiedergabeliste erscheint danach hier von selbst.")
                        .font(UI.font(25)).foregroundColor(Color(rgb: 0xd6d1c6)).lineSpacing(6)
                }
                .place(100, 200, 980, 230)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 30) {
                    ForEach(store.lists) { l in
                        card(l.name, l.address, active: store.savedId == l.id, spot: .list(l.id)) { Task { await choose { await store.use(l) } } }
                    }
                    card("Demo", "Freie Testvideos ansehen", active: store.source == .demo, spot: .demo) { Task { await choose { store.useDemo() } } }
                }
                .padding(20)
            }
            .focusSection()
            .place(store.lists.isEmpty ? 1100 : 80, store.lists.isEmpty ? 180 : 160, store.lists.isEmpty ? 780 : 1760, 240)

            if let m = store.message {
                Text(m).font(UI.font(24)).foregroundColor(Color(rgb: 0xff8a7a)).place(100, 430, 1720, 70)
            }

            // QR-Code und Gerätedaten
            HStack(spacing: 50) {
                if let img = qrImage(link) {
                    Image(uiImage: img).interpolation(.none).resizable()
                        .frame(width: 220, height: 220).padding(14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(.white))
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text("Scanne den QR-Code, um eine Wiedergabeliste hinzuzufügen.").font(UI.font(25)).foregroundColor(UI.gold)
                    Text(store.listsLoaded ? "Dein Gerät ist verbunden." : "Gerät wird angemeldet …").font(UI.font(28, .bold))
                    Text(RemoteConfig.websiteHost).font(UI.font(21, .semibold)).foregroundColor(UI.gold2)
                }
                .frame(width: 560, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    Text("MAC-Adresse").font(UI.font(24))
                    Text(store.device.mac.lowercased()).font(.system(size: 32, weight: .bold, design: .monospaced)).foregroundColor(UI.gold)
                    Text("Geräte-Schlüssel").font(UI.font(24)).padding(.top, 10)
                    Text(store.device.key).font(.system(size: 32, weight: .bold, design: .monospaced)).foregroundColor(UI.gold)
                }
                Spacer()
                Button { Task { busy = true; await store.refreshLists(); busy = false } } label: {
                    Text(busy ? "Lädt …" : "Aktualisieren").font(UI.font(26, .bold)).padding(.horizontal, 40).frame(height: 64)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.08), ring: false, solid: true))
            }
            .padding(.horizontal, 50)
            .focusSection()
            .frame(width: 1720, height: 330)
            .background(RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.35)))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.15), lineWidth: 1.5))
            .place(100, 520, 1720, 330)

            Text("ImperumTV ist ein Player für deine eigenen Wiedergabelisten · ImperumTV verkauft keine Inhalte")
                .font(UI.font(21)).foregroundColor(UI.muted).place(0, 960, 1920, 40, alignment: .center)
        }
    }

    private func card(_ title: String, _ sub: String, active: Bool, spot: Spot, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                Text(title).font(UI.font(34, .bold)).foregroundColor(UI.gold).lineLimit(1)
                Text(sub).font(UI.font(23)).foregroundColor(UI.text.opacity(0.85)).lineLimit(2)
                Spacer(minLength: 0)
                if active { Text("● Aktiv").font(UI.font(20, .bold)).foregroundColor(UI.gold2) }
            }
            .padding(24)
            .frame(width: 400, height: 190, alignment: .topLeading)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 14)), normal: .black.opacity(0.4),
                               focusFill: UI.tan(0.42), border: .white.opacity(0.15), borderWidth: 1.5, scale: 1.04))
        .remoteFocused($focus, equals: spot)
    }

    private func choose(_ f: () async -> Void) async {
        await f()
        if store.hasSource && store.message == nil { nav.reset(.home) }
    }
}

// MARK: - Favoriten

struct FavoritesScreen: View {
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @EnvironmentObject var engine: PlayerEngine

    var body: some View {
        let live = store.live.filter { store.isFav($0, .live) }
        let movies = store.vod.filter { store.isFav($0, .movie) }
        let series = store.series.filter { store.isFav($0, .series) }
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: "Favoriten")
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    if live.isEmpty && movies.isEmpty && series.isEmpty {
                        Text("Noch keine Favoriten. In Live TV „★ Favorit“ drücken, bei Filmen und Serien OK lange drücken.")
                            .font(UI.font(28)).foregroundColor(UI.muted).padding(.top, 40)
                    }
                    ResultRows(title: "Sender", items: live, kind: .live)
                    ResultRows(title: "Filme", items: movies, kind: .movie)
                    ResultRows(title: "Serien", items: series, kind: .series)
                }
                .padding(30)
            }
            .place(40, 100, 1840, 980)
        }
        .frame(width: 1920, height: 1080)
    }
}

/// Waagerechte Reihe mit Ergebnissen (Favoriten, Suche)
struct ResultRows: View {
    let title: String
    let items: [TVItem]
    let kind: MediaKind
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var resume: ResumeBook
    @State private var chooseFor: DupGroup? = nil
    private var dups: MovieDups { MovieDups.shared }

    /// Filme: doppelte Fassungen (Qualität/Sprache) nur einmal
    private var shown: [TVItem] {
        guard kind == .movie || kind == .series, dups.on else { return items }
        let cats = kind == .series ? store.seriesCats : store.vodCats
        _ = dups.groups(store.items(kind), kind: kind) { id in cats.first { $0.id == id }?.name ?? "" }
        return dups.collapse(items, kind)
    }

    var body: some View {
        let items = shown
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHead(text: "\(title) · \(items.count)")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 22) {
                        ForEach(items.prefix(60)) { it in
                            if kind == .live {
                                Button { open(it) } label: {
                                    VStack(spacing: 10) {
                                        ArtView(art: it.art).frame(width: 220, height: 124).clipShape(RoundedRectangle(cornerRadius: 8))
                                        Text(it.name).font(UI.font(22, .medium)).lineLimit(2).frame(width: 220, height: 56, alignment: .top)
                                    }
                                    .padding(10)
                                }
                                .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 12)), scale: 1.05))
                            } else {
                                let dg = dups.group(it, kind)
                                PosterCard(item: it, fav: store.isFav(it, kind), tags: dg.map { dups.badges($0) } ?? [],
                                           title: dg.map { dups.title($0) }) { open(it) }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .confirmationDialog(chooseFor.map { dups.title($0) } ?? "", isPresented: Binding(get: { chooseFor != nil }, set: { if !$0 { chooseFor = nil } }),
                                titleVisibility: .visible) {
                if let g = chooseFor {
                    ForEach(options(g)) { o in
                        Button(o.label) { chooseFor = nil; dups.remember(o.info); nav.push(kind == .series ? .seriesDetail(o.item) : .movieDetail(o.item)) }
                    }
                    Button("Abbrechen", role: .cancel) { chooseFor = nil }
                }
            } message: {
                Text((kind == .series ? "Diese Serie" : "Diesen Film") + " gibt es \(chooseFor?.items.count ?? 0)× in deiner Liste. Welche Fassung möchtest du schauen?")
            }
        }
    }

    private func options(_ g: DupGroup) -> [DupOption] {
        let src = store.sourceName
        return dups.options(g, series: kind == .series) { id in resume.entry(src, kind, id).flatMap { e -> (pos: Double, at: Double)? in (kind == .series || e.pos >= 30) ? (pos: e.pos, at: e.at) : nil } }
    }

    private func open(_ it: TVItem) {
        switch kind {
        case .series, .movie:
            if let g = dups.group(it, kind) {
                if dups.mode == .auto, let o = options(g).first { dups.remember(o.info); nav.push(kind == .series ? .seriesDetail(o.item) : .movieDetail(o.item)); return }
                chooseFor = g
                return
            }
            nav.push(kind == .series ? .seriesDetail(it) : .movieDetail(it))
        case .live:
            guard let u = store.url(it, kind) else { return }
            if kind == .live { engine.items = items; engine.index = items.firstIndex(of: it) ?? 0 }
            engine.play(u, item: it, kind: kind, fallback: kind == .movie ? store.altURL(it) : nil)
            nav.push(.player)
        }
    }
}

// MARK: - Suche über Sender, Filme und Serien

struct SearchScreen: View {
    @EnvironmentObject var store: TVStore
    @State private var query = ""
    @FocusState private var fieldFocus: Bool

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let live = q.count < 2 ? [] : store.visible(.live).filter { $0.name.lowercased().contains(q) }
        let movies = q.count < 2 ? [] : store.visible(.movie).filter { $0.name.lowercased().contains(q) }
        let series = q.count < 2 ? [] : store.visible(.series).filter { $0.name.lowercased().contains(q) }
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: "Suche")
            TextField("Sender, Filme oder Serien suchen", text: $query)
                .font(UI.font(30, .medium))
                .focused($fieldFocus)
                .place(70, 110, 1000, 80)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    if q.count >= 2 && live.isEmpty && movies.isEmpty && series.isEmpty {
                        Text("Nichts gefunden für „\(query)“").font(UI.font(28)).foregroundColor(UI.muted)
                    }
                    ResultRows(title: "Sender", items: live, kind: .live)
                    ResultRows(title: "Filme", items: movies, kind: .movie)
                    ResultRows(title: "Serien", items: series, kind: .series)
                }
                .padding(30)
            }
            .place(40, 200, 1840, 880)
        }
        .frame(width: 1920, height: 1080)
        .onAppear { fieldFocus = true }
    }
}

