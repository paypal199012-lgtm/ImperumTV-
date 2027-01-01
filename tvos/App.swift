import SwiftUI

enum TVRoute: Hashable {
    case home, live, epg, epgNow, movies, series, seriesDetail(TVItem), movieDetail(TVItem), continueWatching, player, playlists, settings, favorites, search, football, profiles, nettest, lockCats, backup, guide, devcheck(Bool), chat, catchup(TVItem), account, lands, landsAsk, homeTiles, hidden, ownColor, handy
}

/// Bildschirm-Stapel wie auf Android: Menü-Taste der Fernbedienung = Zurück
@MainActor
final class Nav: ObservableObject {
    @Published var stack: [TVRoute] = [.home]
    var top: TVRoute { stack.last ?? .home }
    /// zuletzt fokussierte Elemente je Bildschirm (damit Zurück an derselben Stelle landet)
    var lastFocus: [String: String] = [:]

    func push(_ r: TVRoute) { stack.append(r) }
    func pop() { if stack.count > 1 { stack.removeLast() } }
    func reset(_ r: TVRoute) { stack = [r] }
}

@main
struct ImperumTVApp: App {
    @StateObject private var store = TVStore()
    @StateObject private var nav = Nav()
    @StateObject private var engine = PlayerEngine()
    @StateObject private var resume = ResumeBook()

    init() { Task { @MainActor in TVRemote.shared.start() } }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(nav)
                .environmentObject(engine)
                .environmentObject(resume)
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @EnvironmentObject var engine: PlayerEngine
    @EnvironmentObject var resume: ResumeBook
    @AppStorage("tv.theme") private var theme = "gold"
    // Eigene Farbe: ändert sich ein Regler, färbt sich die ganze App sofort um
    @AppStorage("tv.themeH") private var themeH = 40.0
    @AppStorage("tv.themeS") private var themeS = 1.0
    @AppStorage("tv.themeL") private var themeL = 1.0
    @State private var started = false
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var help = RemoteHelp.shared
    @ObservedObject private var backup = Backup.shared
    @ObservedObject private var reminders = Reminders.shared
    @ObservedObject private var handy = Handy.shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            if nav.top != .player { AppBackground() }
            screen
            if nav.top != .player {
                ClockView().place(1400, 24, 480, 70, alignment: .topTrailing)
            }
            HelpBanner().place(460, 14, 1000, 56, alignment: .top)
            if let f = handy.flash {
                Text(f).font(UI.font(26, .semibold)).padding(.horizontal, 30).padding(.vertical, 16)
                    .background(Capsule().fill(.black.opacity(0.85))).overlay(Capsule().stroke(UI.tan(0.5), lineWidth: 1.5))
                    .place(0, 990, 1920, 70, alignment: .center)
            }
            if nav.top != .chat { ChatBanner().place(360, 84, 1200, 60, alignment: .top) }
            // Übertragene Sicherung (Auswahl) und Meldungen der Sicherung außerhalb des Sicherungs-Bildschirms
            if nav.top != .backup {
                if let c = backup.choice { BackupChooser(choice: c) }
                if let m = backup.message {
                    Text(m).font(UI.font(26, .semibold)).padding(.horizontal, 30).padding(.vertical, 16)
                        .background(Capsule().fill(.black.opacity(0.85))).overlay(Capsule().stroke(UI.tan(0.5), lineWidth: 1.5))
                        .place(0, 960, 1920, 70, alignment: .center)
                        .task(id: m) { try? await Task.sleep(nanoseconds: 5_000_000_000); if backup.message == m { backup.message = nil } }
                }
            }
            if store.loading {
                VStack(spacing: 24) {
                    ProgressView().scaleEffect(2).tint(UI.gold)
                    Text(store.loadingText).font(UI.font(30, .bold)).foregroundColor(UI.gold)
                }
                .place(0, 0, 1920, 1080, alignment: .center)
                .background(Color.black.opacity(0.6))
            }
        }
        .frame(width: 1920, height: 1080)
        .foregroundColor(UI.text)
        .id(theme)                    // Farbthema gewechselt: alles neu zeichnen
        .ignoresSafeArea()
        .onExitCommand(perform: nav.stack.count > 1 ? { leave() } : nil)
        .alert("Fernhilfe starten?", isPresented: $help.asking) {
            Button("Erlauben") { help.start() }
            Button("Nein, danke", role: .cancel) {}
        } message: {
            Text("Wofür ist die Fernhilfe? Wenn du in ImperumTV nicht weiterkommst – z.\u{00a0}B. deine Liste lädt nicht oder du findest eine Einstellung nicht –, sieht der Support ein Bild von ImperumTV auf deinem Bildschirm und kann die App mit einfachen Befehlen bedienen (z.\u{00a0}B. Zurück, Live TV öffnen, Pause). Andere Apps bleiben unberührt. Die Fernhilfe endet nach spätestens 60 Minuten – oder wenn du sie beendest.\n\nBitte nur starten, wenn du wirklich Hilfe brauchst: höchstens 3× am Tag und frühestens 10 Minuten nach dem letzten Mal.")
        }
        .alert("Fernhilfe läuft", isPresented: $help.askingStop) {
            Button("Fernhilfe beenden", role: .destructive) { help.stop(tell: true) }
            Button("Weiter laufen lassen", role: .cancel) {}
        } message: {
            Text("Dein Code: \(help.codeText)" + (help.viewer ? "\nDer Support sieht gerade deinen Bildschirm." : ""))
        }
        .alert("Sicherung übertragen", isPresented: $backup.askPending) {
            Button("Ansehen und übernehmen") { Task { await backup.takePending() } }
            Button("Nicht übernehmen", role: .destructive) { backup.dismissPending() }
            Button("Später", role: .cancel) {}
        } message: {
            Text("Für dieses Apple TV wurde die Sicherung von \((backup.pendingFrom ?? "").lowercased()) bereitgestellt. Jetzt übernehmen?")
        }
        .alert(help.message ?? "", isPresented: Binding(get: { help.message != nil }, set: { if !$0 { help.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .alert("Jetzt: \(reminders.due?.title ?? "")", isPresented: Binding(get: { reminders.due != nil }, set: { if !$0 { reminders.due = nil } })) {
            Button("Umschalten") { if let r = reminders.due { switchTo(r) } }
            Button("Nein, danke", role: .cancel) {}
        } message: {
            Text("Beginnt gerade auf \(reminders.due?.chName ?? "").")
        }
        // Nach der einmaligen Frage „Welche Länder schaust du?“: zeigen, wo man es später ändert
        .alert(store.lands.isEmpty ? "Alles bleibt, wie es ist" : "Deine Länder sind gespeichert", isPresented: $store.landNote) {
            Button("Verstanden", role: .cancel) {}
            Button("Einstellung zeigen") { nav.lastFocus["settings"] = "Länder"; nav.push(.settings) }
        } message: {
            Text(LandAsk.text(store.lands))
        }
        // Abgleich „Weiterschauen/Gesehen“: App wieder vorn, Startseite, Weiterschauen (höchstens einmal pro Minute)
        .onChange(of: phase) { _, p in
            if p == .active { engine.toForeground() } else if p == .background { engine.toBackground() }
            if p == .active { resume.syncSoon(); ListSync.shared.soon(); Task { await TVTime.check(); await TVTime.detect(store) } } else if p == .background { resume.syncSoon(force: true, delay: 0) }
        }
        .onChange(of: nav.top) { _, t in
            if t == .home || t == .continueWatching { resume.syncSoon() }
            if t == .home || t == .favorites { ListSync.shared.soon() }
        }
        .task {
            guard !started else { return }
            started = true
            // Player: Ersatzsender, Adressen, Hänger melden, Schlaf-Timer
            engine.altProvider = { [weak store] it in store?.alternatives(it) ?? [] }
            engine.urlProvider = { [weak store] it in store?.url(it, .live) }
            engine.onStall = { it, what in Report.stall(it.name, what) }
            engine.variantsProvider = { [weak store] it in store?.variants(of: it) ?? [it] }
            engine.qualityName = { [weak store] it in store?.qualityLabel(it) ?? "" }
            engine.onChooseVariant = { [weak store] it in store?.choose(it) }
            engine.onSleep = { [weak nav] in nav?.reset(.home) }
            help.nav = nav; help.engine = engine; help.store = store
            CastRx.shared.start(nav: nav, engine: engine, store: store)   // „Auf Fernseher“ vom Handy (gleiche Wiedergabeliste)
            if !TVStore.testMode { help.resume() }
            TVTime.load()
            SameAcc.shared.store = store; SameAcc.shared.engine = engine
            ListSync.shared.store = store
            Handy.shared.store = store; Handy.shared.resume = resume; Handy.shared.engine = engine; Handy.shared.nav = nav
            SupportChat.shared.start()                 // Antworten vom Support melden
            Reminders.shared.start()                   // gemerkte Sendungen: beim Start fragen, ob umgeschaltet wird
            RemoteFlags.start(nav: nav, store: store)   // Befehle aus dem Admin schon während des Ladens abholen
            await store.start()
            // Uhrzeit und Programm prüfen (falsche Uhr, UTC-Zeitzone, verschobenes Anbieter-Programm)
            Task { await TVTime.check(); await TVTime.detect(store) }
            // Weiterschauen/Gesehen mit iPhone, Fire TV, Android … abgleichen (gleiche Zugangsdaten)
            resume.syncHost = { [weak store] in store?.syncAccount }
            resume.syncSoon(force: true)
            // Favoriten und Ausgeblendetes ebenso
            ListSync.shared.soon(force: true)
            // Neue Folgen bei Favoriten und angefangenen Serien
            let src = store.sourceName
            let favIds = store.series.filter { store.isFav($0, .series) }.map(\.id)
            let resIds = resume.list(source: src).filter { $0.kind == "series" }.map(\.itemId)
            Task { await store.checkNewEpisodes(Array(Set(favIds + resIds))) }
            if !store.hasSource { nav.reset(.playlists) }
            DevCheck.firstRun(nav: nav, store: store)   // Geräte-Check einmal nach dem ersten Laden
            GenreBook.shared.start(store)
            Backup.shared.startup(store: store, resume: resume)
            testSetup()
        }
    }

    @ViewBuilder private var screen: some View {
        switch nav.top {
        case .home: HomeScreen()
        case .live: LiveScreen()
        case .epg: EpgScreen()
        case .epgNow: EpgNowScreen()
        case .movies: VodScreen(kind: .movie)
        case .series: VodScreen(kind: .series)
        case .seriesDetail(let s): SeriesScreen(series: s)
        case .player: PlayerScreen()
        case .playlists: PlaylistsScreen()
        case .settings: SettingsScreen()
        case .favorites: FavoritesScreen()
        case .search: SearchScreen()
        case .football: FootballScreen()
        case .movieDetail(let m): MovieDetailScreen(movie: m)
        case .continueWatching: ContinueScreen()
        case .profiles: ProfilesScreen()
        case .nettest: NetTestScreen()
        case .lockCats: LockCatsScreen()
        case .backup: BackupScreen()
        case .guide: GuideScreen()
        case .devcheck(let f): DevCheckScreen(first: f)
        case .chat: ChatScreen()
        case .catchup(let ch): CatchupScreen(channel: ch)
        case .account: AccountScreen()
        case .lands: LandsScreen()
        case .landsAsk: LandsScreen(ask: true)
        case .homeTiles: HomeTilesScreen()
        case .hidden: HiddenScreen()
        case .ownColor: OwnColorScreen()
        case .handy: HandyScreen()
        }
    }

    private func switchTo(_ r: Reminder) {
        reminders.due = nil
        guard let ch = store.live.first(where: { $0.id == r.ch }), let u = store.url(ch, .live) else { return }
        engine.items = [ch]; engine.index = 0
        engine.play(u, item: ch, kind: .live)
        if nav.top != .player { nav.push(.player) }
    }

    private func leave() {
        // Aus Live TV zurück zur Startseite: Vorschau anhalten
        if nav.top == .live || nav.top == .epg { engine.stop() }
        nav.pop()
    }

    /// Simulator-Test: direkt einen Bildschirm öffnen (IMPTV_SCREEN), damit GitHub Bildschirmfotos machen kann
    private func testSetup() {
        guard TVStore.testMode, let s = TVStore.env["IMPTV_SCREEN"] else { return }
        switch s {
        case "live", "merge":
            nav.reset(.home); nav.push(.live)
            if let it = store.live.first, let u = store.url(it, .live) {
                engine.items = store.live; engine.index = 0
                engine.play(u, item: it, kind: .live)
            }
        case "player", "player2", "player3", "player4", "playerbar":
            nav.reset(.home); nav.push(.movies)
            let n = s == "player" || s == "playerbar" ? 0 : (Int(s.dropFirst(6)) ?? 1) - 1
            if store.vod.indices.contains(n), case let it = store.vod[n], let u = store.url(it, .movie) {
                engine.play(u, item: it, kind: .movie, fallback: store.altURL(it))
                nav.push(.player)
            }
        case "movies": nav.reset(.home); nav.push(.movies)
        case "series": nav.reset(.home); nav.push(.series)
        case "seriesdetail": if let s = store.series.first { nav.reset(.home); nav.push(.series); nav.push(.seriesDetail(s)) }
        case "epg": nav.reset(.home); nav.push(.epgNow)
        case "playlists": nav.reset(.playlists)
        case "account": nav.reset(.home); nav.push(.settings); nav.push(.account)
        case "settings": nav.reset(.home); nav.push(.settings)
        case "handyliste": HandyScreen.probe = true; nav.reset(.home); nav.push(.settings); nav.push(.handy)
        case "playerpruef": TVTest2.run(store, resume, engine, nav)
        case "playerpruef2": TVTest2.zwei(store, resume, engine, nav)
        case "handy": nav.reset(.home); nav.push(.settings); nav.push(.handy)
        case "nettest": nav.reset(.home); nav.push(.settings); nav.push(.nettest)
        case _ where s.hasPrefix("wahl"):                 // Auswahl-Fenster einer Zeile, z. B. „wahlbuffer“
            nav.reset(.home); SettingsScreen.testChoice = String(s.dropFirst(4)); nav.push(.settings)
        case "sameacc":
            nav.reset(.home); nav.push(.live)
            if let it = store.live.first, let u = store.url(it, .live) {
                engine.items = store.live; engine.index = 0
                engine.play(u, item: it, kind: .live); nav.push(.player)
                Task { @MainActor in try? await Task.sleep(nanoseconds: 2_000_000_000); SameAcc.shared.full = SameAcc.Full(max: 1) }
            }
        case "samehint":
            nav.reset(.home); nav.push(.live)
            if let it = store.live.first, let u = store.url(it, .live) {
                engine.items = store.live; engine.index = 0
                engine.play(u, item: it, kind: .live); nav.push(.player)
                Task { @MainActor in try? await Task.sleep(nanoseconds: 2_000_000_000); SameAcc.shared.hint = "2 von 2 Geräten auf deinem Zugang sind belegt" }
            }
        case "guide": nav.reset(.home); nav.push(.settings); nav.push(.guide)
        case "lands": store.lands = []; nav.reset(.home); nav.push(.settings); nav.push(.lands)
        case "landsan": store.lands = ["DE", "AT", "TR"]; nav.reset(.home); nav.push(.settings); nav.push(.lands)
        case "landsask": store.lands = []; nav.reset(.home); nav.push(.landsAsk)
        case "landsnote": store.lands = ["DE", "AT"]; nav.reset(.home); store.landNote = true
        case "landsset": nav.reset(.home); nav.lastFocus["settings"] = "Länder"; nav.push(.settings)
        case "landslive": store.lands = ["DE", "AT", "TR"]; nav.reset(.home); nav.push(.live)
        case "hidden":
            store.lands = []
            for c in store.liveCats.prefix(2) { store.hideCat(.live, c) }
            for ch in store.live.suffix(3) { store.hide(ch) }
            nav.reset(.home); nav.push(.settings); nav.push(.hidden)
        case "hiddenlive": nav.reset(.home); nav.push(.live)
        case "hiddennone": store.unhideAll(); nav.reset(.home); nav.push(.settings); nav.push(.hidden)
        case "owncolor": Theme.currentId = "custom"; nav.reset(.home); nav.push(.settings); nav.push(.ownColor)
        case "ownset": Theme.currentId = "custom"; nav.reset(.home); nav.push(.settings)
        case "hometiles": HomeTiles.own = nil; nav.reset(.home); nav.push(.homeTiles)
        case "homeown": HomeTiles.own = ["favs", "search", "settings"]; nav.reset(.home); nav.push(.settings); nav.pop()
        case "backup": nav.reset(.home); nav.push(.settings); nav.push(.backup)
        case "backupchoose": nav.reset(.home); nav.push(.settings); Backup.shared.testChoice()
        case "backupqr": nav.reset(.home); nav.push(.settings); nav.push(.backup)
        case "genres": nav.reset(.home); nav.push(.movies)
        case "search": nav.reset(.home); nav.push(.search)
        case "devcheck": nav.reset(.home); nav.push(.devcheck(true))
        case "pfeile", "pfeileok":                     // Fernhilfe-Test: Fokus 2× nach rechts (FILME), bei „pfeileok“ auch OK
            nav.reset(.home)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                FocusMover.move("right"); try? await Task.sleep(nanoseconds: 600_000_000)
                FocusMover.move("right"); try? await Task.sleep(nanoseconds: 600_000_000)
                if s == "pfeileok" { FocusMover.activate() }
            }
        case "favorites": nav.reset(.home); nav.push(.favorites)
        case "football": nav.reset(.home); nav.push(.football)
        case "chat", "chatantwort", "chatantwort2", "chatschreiben":
            if let ch = store.live.first { LastLive.item = ch; LastLive.at = Date() }
            if s.hasPrefix("chatantwort") { SupportChat.shared.testMessages() }
            nav.reset(.home); nav.push(.chat)
        case "profiles": nav.reset(.home); nav.push(.profiles)
        case "moviedetail": if let m = store.vod.first { nav.reset(.home); nav.push(.movies); nav.push(.movieDetail(m)) }
        default: nav.reset(.home)
        }
    }
}

/// Bildschirmtitel oben links (gold)
struct ScreenTitle: View {
    let text: String
    var body: some View {
        Text(text).font(UI.font(40, .bold)).foregroundColor(UI.gold).place(70, 34, 900, 56)
    }
}
