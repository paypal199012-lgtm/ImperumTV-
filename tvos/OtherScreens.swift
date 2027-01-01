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
    @State private var addHint = false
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

    // MARK: Erster Start (noch keine Wiedergabeliste): zwei Wege nebeneinander, Erklärung zur eigenen Liste

    private var startView: some View {
        let soft = Color(rgb: 0xcfc5b6), gray = Color(rgb: 0xa89f92), warm = Color(rgb: 0xf0cf7e)
        return ZStack(alignment: .topLeading) {
            HStack {
                Spacer()
                helpButton
            }
            .focusSection()
            .place(1000, 22, 660, 60)

            HStack(spacing: 30) {
                Image("Logo").resizable().scaledToFit().themedLogo().frame(height: 92)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Willkommen! Füge deine eigene Liste hinzu.").font(UI.font(54, .bold)).foregroundColor(.white).lineLimit(1)
                    Text("Such dir einen Weg aus – beide dauern etwa eine Minute.").font(UI.font(25)).foregroundColor(gray)
                }
                Spacer(minLength: 0)
            }
            .place(100, 84, 1720, 110)

            HStack(alignment: .top, spacing: 40) {
                // links: mit dem Handy scannen
                VStack(alignment: .leading, spacing: 0) {
                    tag("Am schnellsten", gold: true)
                    Text("Mit dem Handy scannen").font(UI.font(38, .bold)).foregroundColor(.white).padding(.top, 16)
                    HStack(spacing: 40) {
                        if let img = qrImage(link) {
                            Image(uiImage: img).interpolation(.none).resizable()
                                .frame(width: 254, height: 254).padding(18)
                                .background(RoundedRectangle(cornerRadius: 24).fill(.white))
                        }
                        (Text("Kamera auf den Code halten.\n\nDie Seite öffnet sich – ")
                            + Text("deine Gerätedaten sind schon eingetragen.").foregroundColor(warm).bold()
                            + Text(" Dann trägst du dort deine eigene Wiedergabeliste ein."))
                            .font(UI.font(25)).foregroundColor(soft).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 28)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 46).padding(.vertical, 40)
                .frame(width: 840, height: 490, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 32).fill(LinearGradient(
                    colors: [warm.opacity(0.14), .white.opacity(0.02)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(RoundedRectangle(cornerRadius: 32).stroke(warm, lineWidth: 2))

                // rechts: im Browser eintippen
                VStack(alignment: .leading, spacing: 0) {
                    tag("Oder im Browser", gold: false)
                    Text("Website öffnen, Daten eintippen").font(UI.font(38, .bold)).foregroundColor(.white).padding(.top, 16)
                    Text(RemoteConfig.websiteHost).font(UI.font(46, .heavy)).foregroundColor(warm).padding(.top, 20)
                    codeRow("MAC-Adresse", store.device.mac.uppercased()).padding(.top, 20)
                    codeRow("Geräte-Schlüssel", spacedKey).padding(.top, 14)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 46).padding(.vertical, 40)
                .frame(width: 840, height: 490, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 32).fill(.white.opacity(0.035)))
                .overlay(RoundedRectangle(cornerRadius: 32).stroke(.white.opacity(0.09), lineWidth: 1))
            }
            .place(100, 250, 1720, 490)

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
            .frame(width: 1720, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 22).fill(warm.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(warm.opacity(0.35), lineWidth: 1))
            .place(100, 770, 1720, 140)

            HStack(spacing: 18) {
                Circle().fill(store.message == nil ? warm : Color(rgb: 0xff8a7a)).frame(width: 16, height: 16)
                    .background(Circle().fill((store.message == nil ? warm : Color(rgb: 0xff8a7a)).opacity(0.18)).padding(-8))
                Text(store.message ?? (store.listsLoaded ? "Warte auf deine Liste – sie erscheint hier von selbst." : "Gerät wird angemeldet …"))
                    .font(UI.font(25)).foregroundColor(store.message == nil ? Color(rgb: 0xe8dcc4) : Color(rgb: 0xff8a7a)).lineLimit(1)
            }
            .place(108, 945, 900, 50)

            HStack(spacing: 14) {
                Spacer()
                Button { Task { busy = true; await store.refreshLists(); busy = false } } label: {
                    Text(busy ? "Lädt …" : "Aktualisieren").font(UI.font(23, .bold)).padding(.horizontal, 28).frame(height: 60)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.08), ring: false, solid: true))
                Button { Task { await choose { store.useDemo() } } } label: {
                    Text("Demo ansehen").font(UI.font(23, .bold)).padding(.horizontal, 28).frame(height: 60)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.08), ring: false, solid: true))
                .remoteFocused($focus, equals: .demo)
            }
            .focusSection()
            .place(1000, 930, 820, 72)

            Text("ImperumTV ist ein Player für deine eigenen Wiedergabelisten · ImperumTV verkauft keine Inhalte")
                .font(UI.font(19)).foregroundColor(UI.muted).place(0, 1024, 1920, 34, alignment: .center)
        }
    }

    private func tag(_ t: String, gold: Bool) -> some View {
        Text(LocalizedStringKey(t)).font(UI.font(20, .bold))
            .foregroundColor(gold ? Color(rgb: 0x1b150b) : Color(rgb: 0xdddddd))
            .padding(.horizontal, 16).padding(.vertical, 6)
            .background(Capsule().fill(gold ? Color(rgb: 0xf0cf7e) : .white.opacity(0.1)))
    }

    private func codeRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(LocalizedStringKey(label)).font(UI.font(21)).foregroundColor(Color(rgb: 0xa89f92))
            Spacer(minLength: 16)
            Text(value).font(.system(size: 40, weight: .bold, design: .monospaced)).foregroundColor(UI.gold)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 22).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.32)))
    }

    private var spacedKey: String {
        let k = store.device.key
        guard k.count == 6 else { return k }
        return String(k.prefix(3)) + " " + String(k.suffix(3))
    }

    // MARK: Mit Wiedergabelisten: Karten nebeneinander, „Weitere Liste hinzufügen“, Gerätedaten darunter

    private var listView: some View {
        let soft = Color(rgb: 0xcfc5b6), gray = Color(rgb: 0xa89f92), warm = Color(rgb: 0xf0cf7e)
        return ZStack(alignment: .topLeading) {
            HStack {
                Spacer()
                helpButton
            }
            .focusSection()
            .place(1000, 22, 660, 60)

            HStack(spacing: 30) {
                Image("Logo").resizable().scaledToFit().themedLogo().frame(height: 92)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Deine Wiedergabelisten").font(UI.font(54, .bold)).foregroundColor(.white)
                    Text("Wähle eine Liste – oder füge eine weitere hinzu.").font(UI.font(25)).foregroundColor(gray)
                }
                Spacer(minLength: 0)
            }
            .place(100, 84, 1720, 110)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 28) {
                    ForEach(Array(store.lists.enumerated()), id: \.element.id) { i, l in
                        listCard(l.name, host(l.address), tag: "Liste \(i + 1)", active: store.savedId == l.id, spot: .list(l.id)) {
                            Task { await choose { await store.use(l) } }
                        }
                    }
                    listCard("Demo", "Freie Testvideos ansehen", tag: "Demo", active: store.source == .demo, spot: .demo) {
                        Task { await choose { store.useDemo() } }
                    }
                    Button { addHint = true } label: {
                        VStack(spacing: 0) {
                            Text("+").font(UI.font(52, .light)).foregroundColor(warm)
                                .frame(width: 76, height: 76).background(Circle().fill(warm.opacity(0.15)))
                            Text("Weitere Liste hinzufügen").font(UI.font(30, .bold)).foregroundColor(.white)
                                .multilineTextAlignment(.center).padding(.top, 18)
                            Text("QR-Code unten scannen").font(UI.font(21)).foregroundColor(gray).padding(.top, 8)
                        }
                        .frame(width: 400, height: 300)
                    }
                    .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 28)), normal: warm.opacity(0.03),
                                           focusFill: UI.tan(0.30), border: warm.opacity(0.45), borderWidth: 2, scale: 1.04))
                }
                .padding(20)
            }
            .focusSection()
            .place(80, 222, 1760, 360)

            if let m = store.message {
                Text(m).font(UI.font(22)).foregroundColor(Color(rgb: 0xff8a7a)).lineLimit(1).place(110, 574, 1700, 30)
            }

            HStack(spacing: 44) {
                if let img = qrImage(link) {
                    Image(uiImage: img).interpolation(.none).resizable()
                        .frame(width: 202, height: 202).padding(14)
                        .background(RoundedRectangle(cornerRadius: 20).fill(.white))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Neue Liste hinzufügen").font(UI.font(34, .bold)).foregroundColor(.white)
                    (Text("Code mit dem Handy scannen oder ") + Text(RemoteConfig.websiteHost).foregroundColor(warm).bold()
                        + Text(" öffnen – deine Gerätedaten sind schon drin."))
                        .font(UI.font(23)).foregroundColor(soft).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                VStack(spacing: 14) {
                    codeRow("MAC-Adresse", store.device.mac.uppercased())
                    codeRow("Geräte-Schlüssel", spacedKey)
                }
                .frame(width: 540)
            }
            .padding(.horizontal, 44)
            .frame(width: 1720, height: 310)
            .background(RoundedRectangle(cornerRadius: 28).fill(addHint ? warm.opacity(0.08) : .white.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(addHint ? warm : .white.opacity(0.09), lineWidth: addHint ? 2 : 1))
            .place(100, 600, 1720, 310)

            HStack(spacing: 14) {
                Spacer()
                Button { Task { busy = true; await store.refreshLists(); busy = false } } label: {
                    Text(busy ? "Lädt …" : "Aktualisieren").font(UI.font(23, .bold)).padding(.horizontal, 28).frame(height: 60)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.08), ring: false, solid: true))
            }
            .focusSection()
            .place(1000, 935, 820, 72)

            Text("ImperumTV ist ein Player für deine eigenen Wiedergabelisten · ImperumTV verkauft keine Inhalte")
                .font(UI.font(19)).foregroundColor(UI.muted).place(0, 1024, 1920, 34, alignment: .center)
        }
    }

    private func host(_ address: String) -> String {
        var s = address
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        if let i = s.firstIndex(where: { $0 == "/" || $0 == "?" }) { s = String(s[..<i]) }
        return s
    }

    private func listCard(_ title: String, _ sub: String, tag: String, active: Bool, spot: Spot, _ action: @escaping () -> Void) -> some View {
        let warm = Color(rgb: 0xf0cf7e)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                if active {
                    HStack(spacing: 9) {
                        Circle().fill(Color(rgb: 0x7ee08a)).frame(width: 11, height: 11)
                        Text("Verbunden").font(UI.font(20, .bold)).foregroundColor(Color(rgb: 0x9fe0a9))
                    }
                } else {
                    self.tag(tag, gold: false)
                }
                Text(title).font(UI.font(40, .bold)).foregroundColor(.white).lineLimit(1).padding(.top, 14)
                Text(sub).font(UI.font(21)).foregroundColor(Color(rgb: 0xa89f92)).lineLimit(1).padding(.top, 6)
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    sy(active ? "▶ Öffnen" : "Wechseln").font(UI.font(21, .bold)).foregroundColor(warm)
                }
            }
            .padding(.horizontal, 32).padding(.vertical, 30)
            .frame(width: 400, height: 300, alignment: .topLeading)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 28)),
                               normal: active ? warm.opacity(0.14) : .white.opacity(0.045),
                               focusFill: UI.tan(0.42), border: active ? warm : .white.opacity(0.12),
                               borderWidth: active ? 2 : 1, scale: 1.04))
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
        let _ = store.unlockTick
        let live = store.favItems(.live)
        let movies = store.favItems(.movie)
        let series = store.favItems(.series)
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
        .onAppear { fieldFocus = true; HandyText.shared.open = true; HandyText.shared.value = query }
        .onDisappear { HandyText.shared.open = false }
        .onChange(of: query) { _, v in HandyText.shared.value = v }
        .onReceive(HandyText.shared.$incoming) { v in if let v = v, v != query { query = v } }
    }
}

