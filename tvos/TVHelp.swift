import SwiftUI
import UIKit

// MARK: - Fernhilfe (wie auf Android): der Support sieht ein Bild von ImperumTV und gibt einfache Befehle.
// Nur nach Zustimmung am Gerät, höchstens 60 Minuten, jederzeit beendbar.
// tvOS lässt keine Pfeil-/OK-Tasten von außen zu – deshalb Befehle wie „Zurück“, „Live TV öffnen“, „Pause“, „Sender +/−“.

@MainActor
final class RemoteHelp: ObservableObject {
    static let shared = RemoteHelp()

    @Published var on = false
    @Published var code = ""
    @Published var viewer = false
    /// Frage „Fernhilfe erlauben?“ anzeigen (true = vom Support angefragt)
    @Published var asking = false
    @Published var askingStop = false
    @Published var message: String?

    weak var nav: Nav?
    weak var engine: PlayerEngine?
    weak var store: TVStore?

    private var ack = 0
    private var lastSent: Data?
    private var lastSentAt = Date.distantPast
    private var task: Task<Void, Never>?
    /// Zeitpunkt der letzten Fokus-Änderung (Siri Remote) – dann eine Weile kein Foto
    private var lastFocusMove = Date.distantPast
    private var focusObs: NSObjectProtocol?

    var codeText: String { code.count == 6 ? String(code.prefix(3)) + " " + String(code.suffix(3)) : code }

    private var ids: (mac: String, key: String) { DeviceIdentity.load() }
    private var justRan = false
    private var lastCmdAt = Date.distantPast
    /// Befehl kam über die Live-Verbindung: Warteschleife sofort beenden und das neue Bild schicken
    private var wake = false
    private var ws: URLSessionWebSocketTask?
    private var wsBeat: Task<Void, Never>?
    private var wsRef = 1

    private func json(_ d: Data?) -> [String: Any]? {
        guard let d = d else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    func start() {
        Task {
            let d = try? await RemoteAPI.rpc("device_help_start", ["p_mac": ids.mac, "p_key": ids.key])
            guard let o = json(d), let c = o["code"] as? String else {
                // Schutz gegen Dauer-Anfragen (höchstens 3× am Tag, 10 Minuten Pause) – Text kommt vom Server
                message = (json(d)?["error"] as? String) ?? "Fernhilfe ließ sich nicht starten. Prüfe die Internetverbindung."
                return
            }
            code = c; ack = 0; lastSent = nil
            let mins = (o["minutes"] as? NSNumber)?.doubleValue ?? 60
            UserDefaults.standard.set(["code": c, "until": Date().addingTimeInterval(mins * 60).timeIntervalSince1970], forKey: "tv.help")
            on = true
            message = "Fernhilfe läuft · Dein Code: \(codeText)\nNenne ihn dem Support. Beenden: Einstellungen → Fernhilfe."
            loop()
        }
    }

    /// Nach einem Neustart der App weitermachen, wenn die Fernhilfe noch läuft
    func resume() {
        guard let d = UserDefaults.standard.dictionary(forKey: "tv.help"), let c = d["code"] as? String,
              let u = d["until"] as? Double, u > Date().timeIntervalSince1970 else { return }
        code = c; ack = 0; on = true
        loop()
    }

    func stop(tell: Bool) {
        on = false; viewer = false
        task?.cancel(); task = nil
        closeLive()
        UserDefaults.standard.removeObject(forKey: "tv.help")
        if tell {
            let i = ids
            Task.detached { _ = try? await RemoteAPI.rpc("device_help_end", ["p_mac": i.mac, "p_key": i.key]) }
        }
    }

    private func loop() {
        task?.cancel()
        if focusObs == nil {
            focusObs = NotificationCenter.default.addObserver(forName: UIFocusSystem.didUpdateNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in RemoteHelp.shared.lastFocusMove = Date() }
            }
        }
        listen()
        task = Task { [weak self] in
            var fails = 0
            while !Task.isCancelled {
                guard let self = self, self.on else { return }
                let ok = await self.tick()
                fails = ok ? 0 : fails + 1
                if fails > 150 { self.stop(tell: false); return }
                // Schneller: Support schaut zu → alle 0,5 s; gerade Befehl ausgeführt → gleich das neue Bild schicken
                let wait: UInt64 = self.justRan ? 300_000_000 : self.viewer ? 500_000_000 : 1_500_000_000
                self.justRan = false
                // In kleinen Schritten warten: kommt eine Taste über die Live-Verbindung, sofort weiter
                var slept: UInt64 = 0
                while slept < wait && !self.wake && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    slept += 50_000_000
                }
                if self.wake {
                    self.wake = false
                    try? await Task.sleep(nanoseconds: 220_000_000)    // Fokus-Animation abwarten, dann das neue Bild
                }
            }
        }
    }

    private func tick() async -> Bool {
        // Bild nur oft schicken, wenn der Support gerade zusieht (spart Datenvolumen)
        var snap: String?
        // Gerade mit der echten Fernbedienung bedient? Dann kein Foto – das Foto bremst sonst die Bedienung
        // (Bewegungen durch Befehle vom Support zählen nicht – sonst käme das neue Bild erst verspätet)
        let busy = Date().timeIntervalSince(lastFocusMove) < 1.2 && Date().timeIntervalSince(lastCmdAt) > 2
        if !busy, viewer || Date().timeIntervalSince(lastSentAt) > 10, let s = await snapshot() { snap = s }
        var body: [String: Any] = ["p_mac": ids.mac, "p_key": ids.key, "p_ack": ack]
        body["p_snap"] = snap ?? NSNull()
        guard let o = json(try? await RemoteAPI.rpc("device_help_push", body)) else { return false }
        if (o["active"] as? Bool) == false { stop(tell: false); return true }
        if snap != nil { lastSentAt = Date() }
        viewer = (o["viewer"] as? Bool) ?? false
        var ran = false
        for c in (o["cmds"] as? [[String: Any]]) ?? [] {
            let n = (c["n"] as? NSNumber)?.intValue ?? 0
            guard n > ack else { continue }
            ack = n; ran = true; lastCmdAt = Date()
            run(c["c"] as? String ?? "")
        }
        if ran { lastSent = nil; lastSentAt = .distantPast; justRan = true }
        return true
    }

    /// Bild des Bildschirms (ohne laufendes Video) als kleines JPEG.
    /// Nur das Abfotografieren läuft im Haupt-Thread; Verkleinern, JPEG und Base64 im Hintergrund,
    /// damit die Siri Remote während der Fernhilfe flüssig reagiert.
    private func snapshot() async -> String? {
        guard let win = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return nil }
        let size = CGSize(width: 800, height: 450)          // etwas kleiner: geht schneller hoch
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            win.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
        let isPlayer = nav?.top == .player
        let prev = lastSent
        let out: (Data, String)? = await Task.detached(priority: .utility) { () -> (Data, String)? in
            guard let jpg = img.jpegData(compressionQuality: 0.45), jpg != prev else { return nil }
            let obj: [String: Any] = ["tv": true, "img": "data:image/jpeg;base64," + jpg.base64EncodedString(), "p": isPlayer]
            guard let d = try? JSONSerialization.data(withJSONObject: obj), let s = String(data: d, encoding: .utf8) else { return nil }
            return (jpg, s)
        }.value
        guard let (jpg, s) = out else { return nil }
        lastSent = jpg
        return s
    }

    // MARK: Live-Verbindung (Supabase Realtime): Tasten vom Support kommen sofort, nicht erst beim nächsten Nachfragen

    private func listen() {
        guard ws == nil, on else { return }
        var base = RemoteConfig.supabaseURL
        while base.hasSuffix("/") { base.removeLast() }
        base = base.replacingOccurrences(of: "https://", with: "wss://").replacingOccurrences(of: "http://", with: "ws://")
        guard let key = RemoteConfig.supabaseKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: base + "/realtime/v1/websocket?apikey=" + key + "&vsn=1.0.0") else { return }
        let i = ids
        let mac = String(i.mac.lowercased().filter { "0123456789abcdef".contains($0) })
        let topic = "realtime:imp-" + mac + "-" + i.key.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = URLSession.shared.webSocketTask(with: url)
        ws = t
        t.resume()
        wsSend(t, ["topic": topic, "event": "phx_join",
                   "payload": ["config": ["broadcast": ["self": false], "private": false]]])
        wsBeat?.cancel()
        wsBeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard let self = self, self.ws === t else { return }
                self.wsSend(t, ["topic": "phoenix", "event": "heartbeat", "payload": [String: Any]()])
            }
        }
        receive(t, topic: topic)
    }

    private func wsSend(_ t: URLSessionWebSocketTask, _ o: [String: Any]) {
        var m = o
        m["ref"] = String(wsRef)
        wsRef += 1
        guard let d = try? JSONSerialization.data(withJSONObject: m), let s = String(data: d, encoding: .utf8) else { return }
        t.send(.string(s)) { _ in }
    }

    private func receive(_ t: URLSessionWebSocketTask, topic: String) {
        t.receive { [weak self] result in
            Task { @MainActor in
                guard let self = self, self.ws === t else { return }
                switch result {
                case .failure:
                    self.closeLive()
                    guard self.on else { return }
                    try? await Task.sleep(nanoseconds: 5_000_000_000)    // kurz warten, dann neu verbinden
                    if self.on { self.listen() }
                case .success(let msg):
                    var text: String?
                    switch msg {
                    case .string(let s): text = s
                    case .data(let d): text = String(data: d, encoding: .utf8)
                    @unknown default: text = nil
                    }
                    if let o = self.json(text?.data(using: .utf8)), (o["topic"] as? String) == topic,
                       (o["event"] as? String) == "broadcast", let p = o["payload"] as? [String: Any],
                       (p["event"] as? String) == "help", let q = p["payload"] as? [String: Any] {
                        self.pushed(q)
                    }
                    self.receive(t, topic: topic)
                }
            }
        }
    }

    private func closeLive() {
        wsBeat?.cancel(); wsBeat = nil
        ws?.cancel(with: .goingAway, reason: nil)
        ws = nil
    }

    /// Taste vom Support über die Live-Verbindung: sofort ausführen und gleich das neue Bild schicken
    private func pushed(_ q: [String: Any]) {
        guard on else { return }
        let n = (q["n"] as? NSNumber)?.intValue ?? 0
        guard n > ack else { return }
        ack = n
        lastCmdAt = Date()
        viewer = true
        run(q["c"] as? String ?? "")
        lastSent = nil; lastSentAt = .distantPast
        justRan = true
        wake = true
    }

    /// Sender nach Namen suchen und abspielen (Eingabe „Sender starten“ im Admin)
    private func playName(_ q: String) {
        guard let st = store, let e = engine, let nav = nav else { return }
        func fold(_ s: String) -> String {
            String(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().filter { $0.isLetter || $0.isNumber })
        }
        let nq = fold(q)
        guard !nq.isEmpty else { return }
        var hits: [(item: TVItem, rank: Int)] = []
        for c in st.live {
            let n = fold(c.name)
            guard n.contains(nq) else { continue }
            hits.append((item: c, rank: n == nq ? 0 : n.hasPrefix(nq) ? 1 : 2))
        }
        hits.sort { $0.rank != $1.rank ? $0.rank < $1.rank : $0.item.name.count < $1.item.name.count }
        let list = hits.prefix(40).map { $0.item }
        guard let first = list.first, let u = st.url(first, .live) else {
            message = "Kein Sender gefunden: „\(q)“"
            return
        }
        nav.reset(.home)
        e.items = Array(list)
        e.index = 0
        e.play(u, item: first, kind: .live)
        nav.push(.player)
    }

    /// Befehl vom Support ausführen
    private func run(_ c: String) {
        guard let nav = nav else { return }
        switch c {
        case "key:back":
            if nav.top == .player, let e = engine, e.kind != .live { e.stop() }
            if nav.top == .live || nav.top == .epg { engine?.stop() }
            nav.pop()
        case "key:play": engine?.toggle()
        case "key:ff": engine?.seek(by: 30)
        case "key:rw": engine?.seek(by: -30)
        case "key:chup", "key:chdown":
            guard let e = engine, e.kind == .live, !e.items.isEmpty, let st = store else { return }
            let n = (e.index + (c == "key:chup" ? 1 : -1) + e.items.count) % e.items.count
            e.index = n
            let it = e.items[n]
            if let u = st.url(it, .live) { e.play(u, item: it, kind: .live) }
        case "click:@home": engine?.stop(); nav.reset(.home)
        case "click:@live": nav.reset(.home); nav.push(.live)
        case "click:@epg": nav.reset(.home); nav.push(.epgNow)
        case "click:@movies": engine?.stop(); nav.reset(.home); nav.push(.movies)
        case "click:@series": engine?.stop(); nav.reset(.home); nav.push(.series)
        case "click:@settings": engine?.stop(); nav.reset(.home); nav.push(.settings)
        case "click:@playlists": engine?.stop(); nav.reset(.home); nav.push(.playlists)
        case "click:@nettest": nav.reset(.home); nav.push(.settings); nav.push(.nettest)
        case "click:@reload": if let st = store { Task { await st.reload() } }
        case "click:@cache": store?.clearCache()
        case "key:up", "key:down", "key:left", "key:right": FocusMover.move(String(c.dropFirst(4)))
        case "key:ok": FocusMover.activate()
        // Schnell-Knöpfe aus dem Admin (dieselben wie bei Android)
        case "go:home": engine?.stop(); nav.reset(.home)
        case "go:live": nav.reset(.home); nav.push(.live)
        case "go:movies": engine?.stop(); nav.reset(.home); nav.push(.movies)
        case "go:series": engine?.stop(); nav.reset(.home); nav.push(.series)
        case "go:settings": engine?.stop(); nav.reset(.home); nav.push(.settings)
        case "go:sport": engine?.stop(); nav.reset(.home); nav.push(.football)
        case "go:multiview": engine?.stop(); nav.reset(.home)          // gibt es auf Apple TV nicht
        case "do:reload": engine?.stop(); nav.reset(.home); if let st = store { Task { await st.reload() } }
        case "do:clearcache": store?.clearCache()
        default:
            if c.hasPrefix("play:") { playName(String(c.dropFirst(5))) }
        }
    }
}

/// Fernhilfe: Pfeile und OK. tvOS lässt keine Tastendrücke von außen zu – die App verschiebt deshalb selbst den Fokus
/// zum nächsten Knopf in der Richtung und löst den gewählten Knopf aus (wie die Bedienungshilfen).
@MainActor
enum FocusMover {
    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }

    /// Alle Elemente, die den Fokus bekommen können, mit Rahmen im Fenster
    private static func items(in win: UIWindow) -> [(item: UIFocusItem, frame: CGRect)] {
        var out: [(UIFocusItem, CGRect)] = []
        var seen = Set<ObjectIdentifier>()
        func walk(_ container: UIFocusItemContainer, depth: Int) {
            guard depth < 40 else { return }
            let space = container.coordinateSpace
            let area = space.convert(win.bounds, from: win)
            for it in container.focusItems(in: area) {
                let id = ObjectIdentifier(it as AnyObject)
                if seen.contains(id) { continue }
                seen.insert(id)
                let f = space.convert(it.frame, to: win)
                if it.canBecomeFocused, f.width > 4, f.height > 4, f.intersects(win.bounds) { out.append((it, f)) }
                if let sub = (it as? UIFocusEnvironment)?.focusItemContainer, sub !== container { walk(sub, depth: depth + 1) }
            }
        }
        if let c = win.focusItemContainer { walk(c, depth: 0) }
        return out
    }

    private static func frame(of item: UIFocusItem, in win: UIWindow) -> CGRect? {
        guard let env = item.parentFocusEnvironment, let c = env.focusItemContainer else { return nil }
        return c.coordinateSpace.convert(item.frame, to: win)
    }

    @discardableResult
    static func move(_ dir: String) -> Bool {
        guard let win = window, let fs = UIFocusSystem.focusSystem(for: win) else { NSLog("IMPTVFOCUS kein Fenster"); return false }
        let all = items(in: win)
        NSLog("IMPTVFOCUS move %@: %d Elemente, Fokus %@ %@", dir, all.count, String(describing: fs.focusedItem.map { type(of: $0) }),
              String(describing: fs.focusedItem.flatMap { frame(of: $0, in: win) }))
        guard !all.isEmpty else { return false }
        guard let cur = fs.focusedItem, let cf = frame(of: cur, in: win) ?? all.first(where: { $0.item === cur })?.frame else {
            fs.requestFocusUpdate(to: all[0].item); fs.updateFocusIfNeeded(); return true
        }
        let c = CGPoint(x: cf.midX, y: cf.midY)
        var best: (UIFocusItem, CGFloat)?
        for (it, f) in all where it !== cur {
            let p = CGPoint(x: f.midX, y: f.midY)
            let dx = p.x - c.x, dy = p.y - c.y
            let main: CGFloat, side: CGFloat
            switch dir {
            case "right": main = dx; side = abs(dy)
            case "left": main = -dx; side = abs(dy)
            case "down": main = dy; side = abs(dx)
            default: main = -dy; side = abs(dx)
            }
            guard main > 8 else { continue }
            let score = main + side * 2.2
            if best == nil || score < best!.1 { best = (it, score) }
        }
        guard let target = best?.0, let tf = all.first(where: { $0.item === target })?.frame else { NSLog("IMPTVFOCUS kein Ziel"); return false }
        fs.requestFocusUpdate(to: target)
        fs.updateFocusIfNeeded()
        // SwiftUI übernimmt Fokuswechsel von außen nicht: der Knopf an dieser Stelle setzt sich selbst (remoteFocused)
        RemoteFocus.shared.target = tf
        Task { @MainActor in try? await Task.sleep(nanoseconds: 400_000_000); RemoteFocus.shared.target = nil }
        NSLog("IMPTVFOCUS Ziel %@ → jetzt %@", String(describing: type(of: target)), String(describing: fs.focusedItem.map { type(of: $0) }))
        return true
    }

    /// OK: gewählten Knopf auslösen
    @discardableResult
    static func activate() -> Bool {
        guard let win = window, let fs = UIFocusSystem.focusSystem(for: win), let cur = fs.focusedItem else { return false }
        if let ctl = cur as? UIControl { ctl.sendActions(for: .primaryActionTriggered); return true }
        if let o = cur as? NSObject, o.accessibilityActivate() { return true }
        // Bedienungshilfen-Element an der Stelle des Fokus suchen und auslösen
        if let f = frame(of: cur, in: win) {
            let pt = CGPoint(x: f.midX, y: f.midY)
            func find(_ el: NSObject, depth: Int) -> NSObject? {
                guard depth < 30 else { return nil }
                let n = el.accessibilityElementCount()
                if n != NSNotFound, n > 0 {
                    for i in 0..<n {
                        guard let child = el.accessibilityElement(at: i) as? NSObject else { continue }
                        if child.accessibilityFrame.contains(win.convert(pt, to: nil)), let hit = find(child, depth: depth + 1) { return hit }
                    }
                }
                if let subs = (el as? UIView)?.subviews {
                    for v in subs.reversed() where !v.isHidden && v.frame.size.width > 0 {
                        if v.convert(v.bounds, to: win).contains(pt), let hit = find(v, depth: depth + 1) { return hit }
                    }
                }
                return el.isAccessibilityElement ? el : nil
            }
            if let hit = find(win, depth: 0), hit !== win, hit.accessibilityActivate() { return true }
        }
        return false
    }
}

/// Hinweis oben in der Mitte, solange die Fernhilfe läuft
struct HelpBanner: View {
    @ObservedObject var help = RemoteHelp.shared
    var body: some View {
        if help.on {
            Text("Fernhilfe " + (help.viewer ? "aktiv · Support sieht zu" : "bereit") + " · Code " + help.codeText)
                .font(UI.font(24, .semibold))
                .foregroundColor(Color(rgb: 0x1a1408))
                .padding(.horizontal, 26).frame(height: 50)
                .background(Capsule().fill(Color(rgb: 0xf4dc9e)))
                .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
                .allowsHitTesting(false)
        }
    }
}


/// Fernhilfe-Pfeile: Ziel-Rahmen, an dem sich der passende Knopf selbst den Fokus holt
@MainActor
final class RemoteFocus: ObservableObject {
    static let shared = RemoteFocus()
    @Published var target: CGRect?
}

extension View {
    /// Wie .focused(_:equals:), dazu hört der Knopf auf die Fernhilfe-Pfeile (setzt den Fokus selbst, wenn das Ziel hier liegt)
    func remoteFocused<V: Hashable>(_ binding: FocusState<V>.Binding, equals value: V) -> some View {
        self.focused(binding, equals: value)
            .background(RemoteFocusProbe(binding: binding, value: value))
    }
}

private struct RemoteFocusProbe<V: Hashable>: View {
    var binding: FocusState<V>.Binding
    let value: V
    var body: some View {
        GeometryReader { g in
            Color.clear.onReceive(RemoteFocus.shared.$target) { t in
                guard let t = t else { return }
                let f = g.frame(in: .global)
                if abs(f.midX - t.midX) < 16, abs(f.midY - t.midY) < 16 { binding.wrappedValue = value }
            }
        }
        .allowsHitTesting(false)
    }
}
