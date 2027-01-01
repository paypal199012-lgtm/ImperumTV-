import Foundation

// MARK: - „Auf Fernseher“: iPhone, iPad oder Android-Handy mit derselben Wiedergabeliste schickt Sender und Filme
// an dieses Apple TV (wie auf Fire TV). Das Apple TV holt den Stream selbst – volle Qualität, das Handy ist nur Fernbedienung.
// Befehle kommen sofort über die Live-Verbindung (Supabase Realtime, Kanal des Geräts), Antworten gehen über „cast_send“.

@MainActor
final class CastRx {
    static let shared = CastRx()

    weak var nav: Nav?
    weak var engine: PlayerEngine?
    weak var store: TVStore?

    private var ws: URLSessionWebSocketTask?
    private var beat: Task<Void, Never>?
    private var ref = 1
    private var tries = 0
    /// Gerät, das gerade steuert (bekommt den Stand zurück)
    private var ctl = ""

    func start(nav: Nav, engine: PlayerEngine, store: TVStore) {
        self.nav = nav; self.engine = engine; self.store = store
        listen()
    }

    // MARK: Live-Verbindung

    private func listen() {
        guard ws == nil else { return }
        let i = DeviceIdentity.load()
        let mac = String(i.mac.lowercased().filter { "0123456789abcdef".contains($0) })
        let key = i.key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard mac.count == 12, !key.isEmpty else { return }
        var base = RemoteConfig.supabaseURL
        while base.hasSuffix("/") { base.removeLast() }
        base = base.replacingOccurrences(of: "https://", with: "wss://").replacingOccurrences(of: "http://", with: "ws://")
        guard let k = RemoteConfig.supabaseKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: base + "/realtime/v1/websocket?apikey=" + k + "&vsn=1.0.0") else { return }
        let topic = "realtime:imp-" + mac + "-" + key
        let t = URLSession.shared.webSocketTask(with: url)
        ws = t
        t.resume()
        wsSend(t, ["topic": topic, "event": "phx_join", "payload": ["config": ["broadcast": ["self": false], "private": false]]])
        beat?.cancel()
        beat = Task { [weak self] in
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
        m["ref"] = String(ref)
        ref += 1
        guard let d = try? JSONSerialization.data(withJSONObject: m), let s = String(data: d, encoding: .utf8) else { return }
        t.send(.string(s)) { _ in }
    }

    private func receive(_ t: URLSessionWebSocketTask, topic: String) {
        t.receive { [weak self] result in
            Task { @MainActor in
                guard let self = self, self.ws === t else { return }
                switch result {
                case .failure:
                    self.beat?.cancel(); self.beat = nil
                    self.ws?.cancel(with: .goingAway, reason: nil); self.ws = nil
                    let wait = min(300.0, 15.0 * pow(2.0, Double(min(self.tries, 5))))
                    self.tries += 1
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                    self.listen()
                case .success(let msg):
                    self.tries = 0
                    var text: String?
                    switch msg {
                    case .string(let s): text = s
                    case .data(let d): text = String(data: d, encoding: .utf8)
                    @unknown default: text = nil
                    }
                    if let d = text?.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                       (o["topic"] as? String) == topic, (o["event"] as? String) == "broadcast",
                       let p = o["payload"] as? [String: Any], (p["event"] as? String) == "cast",
                       let q = p["payload"] as? [String: Any] {
                        self.handle(q)
                    }
                    self.receive(t, topic: topic)
                }
            }
        }
    }

    // MARK: Befehle

    private func handle(_ p: [String: Any]) {
        guard let from = p["from"] as? String, !from.isEmpty, let c = p["c"] as? [String: Any], let k = c["k"] as? String else { return }
        if from == "handy" { Handy.shared.push(k); return }        // Handy-Seite (gemerktes Handy oder neuer Wunsch)
        switch k {
        case "ping": send(from, ["k": "pong", "n": "Apple TV", "st": state() ?? NSNull()])
        case "play": ctl = from; play(c)
        case "key": ctl = from; key(c["key"] as? String ?? "")
        case "stop":
            ctl = from
            let st = state()
            if nav?.top == .player { engine?.stop(); nav?.pop() }
            send(from, ["k": "state", "st": st ?? NSNull(), "stopped": true])
        default: break
        }
    }

    private func state() -> [String: Any]? {
        guard nav?.top == .player, let e = engine, let it = e.item else { return nil }
        return ["t": it.name, "kind": e.kind == .live ? "live" : "movie", "pos": Int(e.position)]
    }

    private func send(_ to: String, _ c: [String: Any]) {
        guard let acc = store?.syncAccount?.acc else { return }
        let i = DeviceIdentity.load()
        Task { _ = try? await RemoteAPI.rpc("cast_send", ["p_mac": i.mac, "p_key": i.key, "p_acc": acc, "p_to": to, "p_cmd": c]) }
    }

    /// Stand ans Handy melden (kurz nach dem Start, damit der Titel stimmt)
    private func report(err: Bool = false) {
        let to = ctl
        guard !to.isEmpty else { return }
        if err { send(to, ["k": "state", "err": true]); return }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self = self else { return }
            self.send(to, ["k": "state", "st": self.state() ?? NSNull()])
        }
    }

    private func key(_ k: String) {
        guard let e = engine else { return }
        switch k {
        case "play": e.toggle()
        case "ff": e.seek(by: 10)
        case "rw": e.seek(by: -10)
        case "chup", "chdown":
            guard e.kind == .live, !e.items.isEmpty, let st = store else { return }
            let n = (e.index + (k == "chup" ? 1 : -1) + e.items.count) % e.items.count
            e.index = n
            if let u = st.url(e.items[n], .live) { e.play(u, item: e.items[n], kind: .live) }
            report()
        default: break
        }
    }

    func play(_ c: [String: Any]) {
        guard let st = store, let e = engine, let nav = nav else { return }
        let kind = c["kind"] as? String ?? "live"
        if kind == "live" {
            let id = (c["id"] as? NSNumber)?.intValue ?? Int("\(c["id"] ?? "")") ?? -1
            // läuft schon ein Sender aus derselben Liste: nur umschalten
            if nav.top == .player, e.kind == .live, let n = e.items.firstIndex(where: { $0.id == id }) {
                e.index = n
                if let u = st.url(e.items[n], .live) { e.play(u, item: e.items[n], kind: .live) }
                report(); return
            }
            guard let ch = st.live.first(where: { $0.id == id }), let u = st.url(ch, .live) else { report(err: true); return }
            var list = st.live.filter { $0.cat == ch.cat }
            if list.count > 3000 { list = [ch] }
            nav.reset(.home)
            e.items = list
            e.index = list.firstIndex(of: ch) ?? 0
            e.play(u, item: ch, kind: .live)
            nav.push(.player)
            report()
            return
        }
        // Film oder Folge: Einträge kommen vom Handy mit
        guard let arr = c["items"] as? [[String: Any]], !arr.isEmpty, case .xtream(let acc, _) = st.source else { report(err: true); return }
        let i = max(0, min(arr.count - 1, (c["i"] as? NSNumber)?.intValue ?? 0))
        let o = arr[i]
        let idStr = "\(o["id"] ?? "")"
        let ext = (o["ext"] as? String) ?? (o["container_extension"] as? String) ?? "mp4"
        let name = (o["name"] as? String) ?? (o["title"] as? String) ?? ""
        let pos = (c["pos"] as? NSNumber)?.doubleValue ?? 0
        let api = st.client(acc)
        let url = kind == "episode" ? api.episodeURL(id: idStr, ext: ext) : api.movieURL(id: Int(idStr) ?? 0, ext: ext)
        guard let u = url else { report(err: true); return }
        let it = TVItem(id: Int(idStr) ?? 0, name: name, cat: "", art: .none, ext: ext)
        nav.reset(.home)
        e.play(u, item: it, kind: .movie, startAt: pos > 5 ? pos : 0)
        if kind == "episode" { e.noResume = true }        // Folge nicht als Film unter „Weiterschauen“ merken
        nav.push(.player)
        report()
    }
}
