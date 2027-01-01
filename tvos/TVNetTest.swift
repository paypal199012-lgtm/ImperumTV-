import SwiftUI

// MARK: - Verbindungstest: ein Weg mit vier Stationen (Internet → Geschwindigkeit → Anbieter → Sender). So sieht man sofort, wo es hakt.

struct NetTestScreen: View {
    enum St { case wait, run, ok, warn, bad, skip }
    struct Station { var title: String; var icon: String; var st: St = .wait; var value = "–"; var sub = "wartet …" }

    @EnvironmentObject var store: TVStore
    @State private var way: [Station] = NetTestScreen.fresh
    @State private var result = ""
    @State private var tip = ""
    @State private var lines: [String] = []
    @State private var running = false
    @State private var sentNote: String?
    @FocusState private var focus: String?

    private static var fresh: [Station] {
        [Station(title: "Internet", icon: "globe"), Station(title: "Geschwindigkeit", icon: "speed"),
         Station(title: "Server deines Anbieters", icon: "server"), Station(title: "Test-Sender", icon: "tv")]
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: "Verbindungstest")
            Text("Dauert etwa 15 Sekunden").font(UI.font(24)).foregroundColor(UI.muted).place(70, 92, 900, 40)
            HStack(alignment: .top, spacing: 0) {
                ForEach(0..<4, id: \.self) { i in station(i) }
            }
            .place(70, 190, 1780, 440)
            if !result.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Ergebnis").font(UI.font(26, .bold)).foregroundColor(UI.gold)
                    Text(result).font(UI.font(30, .semibold)).foregroundColor(UI.text).fixedSize(horizontal: false, vertical: true)
                    if !tip.isEmpty { Text(tip).font(UI.font(24)).foregroundColor(UI.muted).fixedSize(horizontal: false, vertical: true) }
                    HStack(spacing: 20) {
                        button("again", "Erneut testen") { Task { await run() } }
                        button("send", sentNote ?? "Ergebnis an Support senden") { send() }
                    }
                    .padding(.top, 16)
                }
                .padding(.horizontal, 34).padding(.vertical, 28)
                .frame(width: 1780, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(UI.tan(0.1)))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(UI.tan(0.7), lineWidth: 2))
                .place(70, 680, 1780, 340)
            }
        }
        .frame(width: 1920, height: 1080)
        .task { await run() }
    }

    private func color(_ s: St) -> Color {
        switch s {
        case .ok, .run: return UI.gold
        case .warn: return Color(rgb: 0xf0c25a)
        case .bad: return Color(rgb: 0xf07070)
        case .wait, .skip: return Color(rgb: 0x8d8675)
        }
    }

    private func station(_ i: Int) -> some View {
        let s = way[i], c = color(s.st), lit = s.st != .wait && s.st != .skip
        let edge: Color = !lit ? Color(rgb: 0x5d5647) : s.st == .run ? c.opacity(0.35) : c
        return VStack(spacing: 0) {
            ZStack {
                if i > 0 { Rectangle().fill(lit ? UI.gold2 : Color.white.opacity(0.14)).frame(width: 245, height: 6).offset(x: -222.5) }
                Circle().fill(Color(rgb: 0x17140f)).frame(width: 196, height: 196)
                Circle().stroke(edge, lineWidth: 5).frame(width: 196, height: 196)
                Icon(s.icon, 84).foregroundColor(c)
                badge(s.st, c)
            }
            .frame(width: 445, height: 206)
            Text(s.value).font(UI.font(42, .bold)).foregroundColor(s.st == .ok || s.st == .run ? UI.text : c).lineLimit(1).minimumScaleFactor(0.7).padding(.top, 14)
            Text(s.title).font(UI.font(27, .bold)).foregroundColor(UI.gold).lineLimit(1).minimumScaleFactor(0.8)
            Text(s.sub).font(UI.font(23)).foregroundColor(Color(rgb: 0xb9b3a6)).multilineTextAlignment(.center).lineLimit(3).padding(.top, 6).padding(.horizontal, 18)
        }
        .frame(width: 445)
    }

    @ViewBuilder private func badge(_ st: St, _ c: Color) -> some View {
        if st == .run {
            ProgressView().tint(UI.gold).frame(width: 54, height: 54).background(Circle().fill(Color(rgb: 0x17140f))).offset(x: 72, y: 72)
        } else if st == .ok || st == .warn || st == .bad {
            Text(st == .ok ? "✓" : st == .warn ? "!" : "✕").font(UI.font(30, .heavy)).foregroundColor(Color(rgb: 0x17140f))
                .frame(width: 54, height: 54).background(Circle().fill(st == .ok ? Color(rgb: 0x5dca7a) : c)).offset(x: 72, y: 72)
        }
    }

    private func button(_ key: String, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).font(UI.font(26, .bold)).frame(width: 520, height: 68) }
            .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.1), ring: false, solid: true))
            .remoteFocused($focus, equals: key)
    }

    private func set(_ i: Int, _ st: St, _ sub: String, _ value: String = "") {
        way[i].st = st; way[i].sub = sub; way[i].value = value.isEmpty ? (st == .run ? "…" : "–") : value
    }

    private static func num(_ v: Double, _ d: Int = 1) -> String { String(format: "%.\(d)f", v).replacingOccurrences(of: ".", with: ",") }

    private static func request(_ url: URL, _ max: Double) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: max)
        r.setValue(TVStore.userAgent, forHTTPHeaderField: "User-Agent")
        return r
    }

    /// Sender kurz öffnen: Antwort und Zeit bis zu den ersten Bilddaten (dann gleich wieder zu)
    private static func firstData(_ url: URL, _ max: Double) async -> (status: Int, first: Double)? {
        let t0 = Date()
        guard let (stream, resp) = try? await URLSession.shared.bytes(for: request(url, max)) else { return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        defer { stream.task.cancel() }
        var n = 0
        do { for try await _ in stream { n += 1; if n >= 188 { break } } } catch { /* zählt als keine Daten */ }
        return (code, n > 0 ? Date().timeIntervalSince(t0) : 0)
    }

    private func run() async {
        guard !running else { return }
        running = true; result = ""; tip = ""; sentNote = nil; lines = []; way = Self.fresh
        defer { running = false }
        var full = false, inactive = false, serverBad = false, slow = false
        var mbit = 0.0

        // 1. Internet
        set(0, .run, "prüft …")
        let t0 = Date()
        let net = (try? await URLSession.shared.data(for: Self.request(URL(string: RemoteConfig.website + "robots.txt?t=\(Int(t0.timeIntervalSince1970))")!, 6))) != nil
        if Task.isCancelled { return }
        if !net {
            set(0, .bad, "Keine Antwort aus dem Internet", "Fehler")
            for i in 1..<4 { set(i, .skip, "") }
            lines.append("Internet: keine Verbindung")
            finish("Das Gerät hat gerade keine Internetverbindung.", "Tipp: WLAN oder Netzwerkkabel prüfen, Router kurz neu starten.")
            return
        }
        let ms0 = Int(Date().timeIntervalSince(t0) * 1000)
        set(0, .ok, "Verbunden", "\(ms0) ms"); lines.append("Internet: verbunden, \(ms0) ms")

        // 2. Geschwindigkeit (8 MB laden)
        set(1, .run, "misst …")
        let t1 = Date()
        if let res = try? await URLSession.shared.data(for: Self.request(URL(string: "https://speed.cloudflare.com/__down?bytes=8000000")!, 15)), res.0.count > 100_000 {
            mbit = Double(res.0.count) * 8 / max(0.05, Date().timeIntervalSince(t1)) / 1_000_000
            let t = mbit >= 25 ? "Reicht auch für 4K" : mbit >= 10 ? "Reicht für HD (für 4K etwa 25 Mbit/s nötig)" : mbit >= 5 ? "Reicht knapp für HD" : "Zu langsam für flüssiges HD"
            set(1, mbit >= 10 ? .ok : mbit >= 5 ? .warn : .bad, t, Self.num(mbit, mbit >= 10 ? 0 : 1) + " Mbit/s")
            lines.append("Geschwindigkeit: \(Self.num(mbit)) Mbit/s")
        } else { set(1, .skip, "Messung hat nicht geklappt"); lines.append("Geschwindigkeit: nicht messbar") }
        if Task.isCancelled { return }

        // 3. Server des Anbieters
        var demo = false
        if case .demo = store.source { demo = true }
        if case .xtream(let acc, _) = store.source, let url = XtreamAPI(account: acc, userAgent: TVStore.userAgent).accountURL {
            set(2, .run, "prüft …")
            let t2 = Date()
            let res = try? await URLSession.shared.data(for: Self.request(url, 10))
            let ms = Int(Date().timeIntervalSince(t2) * 1000)
            let code = (res?.1 as? HTTPURLResponse)?.statusCode ?? 0
            var info: [String: Any]?
            if let d = res?.0, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { info = o["user_info"] as? [String: Any] }
            if let u = info {
                let maxC = Int("\(u["max_connections"] ?? "0")") ?? 0, act = Int("\(u["active_cons"] ?? "0")") ?? 0
                let status = "\(u["status"] ?? "?")"
                let cons = maxC > 0 ? "\(act) von \(maxC) Verbindungen belegt" : ""
                inactive = status.lowercased() != "active"; full = maxC > 0 && act >= maxC
                let st: St = inactive ? .bad : (full || ms > 2000) ? .warn : .ok
                let word = inactive ? "Gesperrt" : ms > 2000 ? "Langsam" : "Erreichbar"
                set(2, st, cons.isEmpty ? word : word + " · " + cons, "\(ms) ms")
                lines.append("Server: \(ms) ms, " + (cons.isEmpty ? "" : cons + ", ") + "Status " + status)
            } else {
                serverBad = true
                set(2, .bad, code > 0 ? "Server meldet HTTP \(code)" : "Server nicht erreichbar", "Fehler")
                lines.append("Server: Fehler " + (code > 0 ? String(code) : "keine Antwort"))
            }
        } else {
            set(2, .skip, demo ? "Demo-Liste" : "Nur mit Zugangsdaten (Xtream) prüfbar")
            lines.append("Server: nicht geprüft")
        }
        if Task.isCancelled { return }

        // 4. Test-Sender: wie schnell kommen Bilddaten?
        if !demo, let ch = LastLive.item ?? store.live.first, let u = store.url(ch, .live) {
            set(3, .run, ch.name + " · prüft …")
            let r = await Self.firstData(u, 6)
            if let r = r, r.first > 0, r.status < 400 {
                slow = r.first >= 2
                let st: St = r.first < 2 ? .ok : r.first < 4.5 ? .warn : .bad
                let word = st == .ok ? "Schnell" : (st == .warn ? "Langsam" : "Sehr langsam") + " (normal: unter 2 s)"
                set(3, st, word + " · " + ch.name, Self.num(r.first) + " s")
                lines.append("Sender \(ch.name): erste Daten nach \(Self.num(r.first)) s")
            } else {
                slow = true
                set(3, .bad, ch.name + " · keine Bilddaten", "Fehler")
                lines.append("Sender \(ch.name): keine Daten (HTTP \(r?.status ?? 0))")
            }
        } else { set(3, .skip, demo ? "Demo-Liste" : "Keine Sender in der Liste"); lines.append("Sender: nicht geprüft") }
        if Task.isCancelled { return }

        if inactive { finish("Dein Zugang beim Anbieter ist nicht aktiv (abgelaufen oder gesperrt).", "Tipp: Beim Anbieter nachfragen.") }
        else if serverBad { finish("Dein Internet funktioniert, aber der Server deines Anbieters antwortet nicht richtig.", "Tipp: Später noch einmal probieren oder beim Anbieter nachfragen.") }
        else if full { finish("Alle Verbindungen deines Zugangs sind belegt.", "Tipp: Auf anderen Geräten die Wiedergabe beenden, dann geht es hier wieder.") }
        else if mbit > 0 && mbit < 5 { finish("Dein Internet ist zu langsam für flüssiges Fernsehen (\(Self.num(mbit)) Mbit/s).", "Tipp: Router näher stellen, 5-GHz-WLAN oder ein Netzwerkkabel nutzen, andere Downloads beenden.") }
        else if slow { finish("Dein Internet ist schnell genug, aber der Sender startet langsam. Das liegt wahrscheinlich am Server deines Anbieters.", "Tipp: Später noch einmal probieren oder in den Einstellungen das Live-Format (TS/HLS) wechseln.") }
        else { finish("Alles in Ordnung.", "Wenn ein einzelner Sender trotzdem hängt, liegt es meist an diesem Sender beim Anbieter.") }
    }

    private func finish(_ text: String, _ t: String) {
        result = text; tip = t
        Task { @MainActor in try? await Task.sleep(nanoseconds: 80_000_000); focus = "again" }
    }

    private func send() {
        guard !result.isEmpty, sentNote == nil else { return }
        Report.send("verbindungstest", result + "\n" + lines.joined(separator: "\n") + "\nLive-Format: " + store.liveExt)
        sentNote = "Ergebnis gesendet"
    }
}
