import SwiftUI

// MARK: - „Es schaut schon jemand“ (gleiche Regeln wie SameAcc in app.js)
// Quelle ist der Anbieter selbst (belegte / erlaubte Verbindungen), dazu unser Server: läuft derselbe Zugang auf einem anderen ImperumTV-Gerät?
// Kommt kein Bild, wird zuerst hier geklärt, ob es am vollen Zugang oder am Sender liegt – erst dann wird auf einen Ersatzsender gewechselt.

@MainActor
final class SameAcc: ObservableObject {
    static let shared = SameAcc()
    weak var store: TVStore?
    weak var engine: PlayerEngine?

    struct Full: Equatable { var max: Int }
    /// Zugang voll: Fenster im Player bzw. Hinweis in der Vorschau
    @Published var full: Full?
    /// Bild läuft, aber auf demselben Zugang schaut noch jemand: kurzer Hinweis (zweite Zeile)
    @Published var hint: String?

    private var ownAt: Date = (UserDefaults.standard.object(forKey: "tv.ownPlayAt") as? Date) ?? .distantPast
    private var shownAt = Date.distantPast
    private var watchTask: Task<Void, Never>?
    private var waitTask: Task<Void, Never>?

    enum Verdict { case full, maybe, free, unknown }
    /// no = weiter wie bisher · again = Platz ist frei, noch einmal versuchen · handled = Fenster steht oder hat sich erledigt
    enum Gate { case no, again, handled }

    private var account: Account? {
        guard let st = store, case .xtream(let a, _) = st.source else { return nil }
        return a
    }
    /// Hier lief zuletzt ein Bild (der Anbieter zählt eine beendete Verbindung noch eine Weile mit)
    func mark() { ownAt = Date(); UserDefaults.standard.set(ownAt, forKey: "tv.ownPlayAt") }

    private func ask() async -> (n: Int, max: Int)? {
        guard let a = account, let url = XtreamAPI(account: a, userAgent: TVStore.userAgent).accountURL else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        req.setValue(TVStore.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let u = json["user_info"] as? [String: Any], let act = Int("\(u["active_cons"] ?? "")") else { return nil }
        return (act, Int("\(u["max_connections"] ?? "0")") ?? 0)
    }
    /// Andere ImperumTV-Geräte, die gerade mit demselben Zugang schauen. −1 = unbekannt
    private func others() async -> Int {
        guard let acc = store?.syncAccount?.acc else { return -1 }
        let ids = DeviceIdentity.load()
        guard let d = try? await RemoteAPI.rpc("acc_watch", ["p_mac": ids.mac, "p_key": ids.key, "p_acc": acc]),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], (o["ok"] as? Bool) == true else { return -1 }
        return (o["n"] as? NSNumber)?.intValue ?? 0
    }
    private var onAt = Date.distantPast
    private var onAcc = ""
    private var beatTask: Task<Void, Never>?
    /// Unserem Server nur sagen, DASS mit diesem Zugang gerade etwas läuft (nie, was) – sonst sehen andere ImperumTV-Geräte dieses hier nicht.
    /// Alle 4 Minuten erneuert, beim Ausschalten zurückgenommen, sonst vergisst es der Server nach 6 Minuten.
    private func beat(_ eng: PlayerEngine, _ gen: Int) {
        beatTask?.cancel()
        beatTask = Task { [weak self, weak eng] in
            while let self = self, self.alive(eng, gen) {
                if let acc = self.store?.syncAccount?.acc, acc != self.onAcc || Date().timeIntervalSince(self.onAt) >= 235 {
                    self.onAt = Date(); self.onAcc = acc
                    let ids = DeviceIdentity.load()
                    _ = try? await RemoteAPI.rpc("acc_on", ["p_mac": ids.mac, "p_key": ids.key, "p_acc": acc, "p_on": true])
                }
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }
    private func beatOff() {
        beatTask?.cancel()
        guard !onAcc.isEmpty else { return }
        beatTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)                // nur umgeschaltet: nicht erst ab- und wieder anmelden
            guard let self = self, !Task.isCancelled else { return }
            self.onAcc = ""; self.onAt = .distantPast
            let ids = DeviceIdentity.load()
            _ = try? await RemoteAPI.rpc("acc_on", ["p_mac": ids.mac, "p_key": ids.key, "p_acc": "", "p_on": false])
        }
    }
    private func look() async -> (v: Verdict, max: Int) {
        async let a = ask()
        async let b = others()
        let x = await a, w = await b
        guard let p = x else { return (w > 0 ? .full : .unknown, 0) }
        if p.max <= 0 { return (w > 0 && p.n > 0 ? .full : .free, 0) }
        if p.n < p.max { return (.free, p.max) }
        return (w > 0 ? .full : .maybe, p.max)
    }

    /// Kein Bild: liegt es am vollen Zugang?
    func blocked(_ eng: PlayerEngine) async -> Gate {
        guard !TVStore.testMode, account != nil else { return .no }
        let gen = eng.playGen
        let ago = Date().timeIntervalSince(ownAt)
        let r = await look()
        guard gen == eng.playGen, !eng.gotPicture else { return .handled }         // inzwischen umgeschaltet oder Bild da: nichts mehr tun
        switch r.v {
        case .free, .unknown: return .no
        case .full: show(eng, r.max); return .handled
        case .maybe:
            if ago < 15 { return .no }                                       // eben hatten noch wir selbst den Platz
            // Unklar, ob der eigene Versuch mitzählt: loslassen und noch einmal fragen
            eng.halt()
            eng.notice("Kein Bild – die App prüft gerade, woran es liegt …")
            var left = ago >= 60 ? 2 : 5
            while left > 0 {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard gen == eng.playGen else { return .handled }
                let y = await look()
                guard gen == eng.playGen else { return .handled }
                if y.v == .free || y.v == .unknown { return .again }
                if y.v == .full { break }
                left -= 1
            }
            show(eng, r.max)
            return .handled
        }
    }

    private func show(_ eng: PlayerEngine, _ max: Int) {
        eng.halt()
        eng.notice = nil
        hint = nil
        full = Full(max: max)
        let gen = eng.playGen, t0 = Date()
        waitTask?.cancel()
        // Alle 10 s nachsehen; sobald ein Platz frei ist, geht es von selbst los (höchstens 30 Minuten)
        waitTask = Task { [weak self, weak eng] in
            while !Task.isCancelled, Date().timeIntervalSince(t0) < 1800 {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self = self, let eng = eng, !Task.isCancelled, self.full != nil, eng.playGen == gen else { return }
                guard UIApplication.shared.applicationState == .active else { continue }
                if await self.look().v == .free {
                    guard !Task.isCancelled, self.full != nil, eng.playGen == gen else { return }
                    eng.replay()
                    eng.notice("Jetzt ist ein Platz frei – es geht los …")
                    return
                }
            }
        }
    }

    /// Neue Wiedergabe begonnen oder angehalten
    func started() {
        waitTask?.cancel(); watchTask?.cancel()
        beatOff()
        if full != nil { full = nil }
        if hint != nil { hint = nil }
    }

    /// Bild ist da: nachsehen, ob auf demselben Zugang noch jemand schaut (zwei gleiche Messungen zählen)
    func picture(_ eng: PlayerEngine) {
        guard !TVStore.testMode, account != nil else { return }
        let gen = eng.playGen, clean = Date().timeIntervalSince(ownAt) >= 60
        mark()
        beat(eng, gen)
        watchTask?.cancel()
        watchTask = Task { [weak self, weak eng] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard let self = self, self.alive(eng, gen) else { return }
            let w = await self.others()
            guard self.alive(eng, gen) else { return }
            if w > 0 { let x = await self.ask(); guard self.alive(eng, gen) else { return }; self.tell(w, x?.max ?? 0) }
            else {
                try? await Task.sleep(nanoseconds: clean ? 5_000_000_000 : 66_000_000_000)
                guard self.alive(eng, gen), let a = await self.ask(), self.alive(eng, gen) else { return }
                if a.n > 1 {
                    try? await Task.sleep(nanoseconds: 12_000_000_000)
                    guard self.alive(eng, gen), let b = await self.ask(), self.alive(eng, gen) else { return }
                    if b.n > 1 { self.tell(b.n - 1, b.max) }
                }
            }
            while self.alive(eng, gen) {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                if self.alive(eng, gen) { self.mark() }
            }
        }
    }

    private func alive(_ eng: PlayerEngine?, _ gen: Int) -> Bool {
        guard !Task.isCancelled, let e = eng else { return false }
        return e.playGen == gen && e.item != nil
    }

    private func tell(_ others: Int, _ max: Int) {
        guard Date().timeIntervalSince(shownAt) > 60 else { return }
        shownAt = Date()
        let t = max == 1 ? "Dein Anbieter erlaubt nur 1 Gerät gleichzeitig." : max > 0 ? "\(min(others + 1, max)) von \(max) Geräten auf deinem Zugang sind belegt"
            : "Dein Zugang läuft gerade noch auf einem anderen Gerät"
        hint = t
        Task { [weak self] in try? await Task.sleep(nanoseconds: 10_000_000_000); if self?.hint == t { self?.hint = nil } }
    }

    static func only(_ max: Int) -> String {
        max <= 0 ? "Deshalb kommt hier gerade kein Bild." : max == 1 ? "Dein Anbieter erlaubt nur 1 Gerät gleichzeitig." : "Dein Anbieter erlaubt nur \(max) Geräte gleichzeitig."
    }
}

/// Fenster im Player
struct SameAccBox: View {
    let full: SameAcc.Full
    let retry: () -> Void
    let back: () -> Void
    @FocusState private var focus: String?

    var body: some View {
        ZStack {
            Color.black.opacity(0.66)
            VStack(alignment: .leading, spacing: 0) {
                Icon("users", 38).foregroundColor(UI.gold).frame(width: 76, height: 76)
                    .background(Circle().fill(UI.tan(0.2))).overlay(Circle().stroke(UI.gold.opacity(0.45), lineWidth: 1))
                Text("Es schaut schon jemand").font(UI.font(40, .bold)).foregroundColor(UI.text).padding(.top, 18)
                Text("Mit deinen Zugangsdaten läuft gerade schon ein anderes Gerät. " + SameAcc.only(full.max))
                    .font(UI.font(27)).foregroundColor(UI.text.opacity(0.9)).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                Text("Sobald dort ausgemacht wird, geht es hier von selbst los.")
                    .font(UI.font(27)).foregroundColor(UI.gold2).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                VStack(spacing: 14) {
                    button("again", "Noch einmal versuchen", retry)
                    button("back", "Zurück", back)
                }
                .padding(.top, 30)
            }
            .padding(48)
            .frame(width: 900, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 26).fill(LinearGradient(colors: [Color(rgb: 0x2a261e), Color(rgb: 0x181613)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(UI.gold.opacity(0.35), lineWidth: 1.5))
        }
        .frame(width: 1920, height: 1080)
        .focusSection()
        .onAppear { Task { @MainActor in try? await Task.sleep(nanoseconds: 80_000_000); focus = "again" } }
        .onExitCommand(perform: back)
    }

    private func button(_ key: String, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).font(UI.font(28, .bold)).frame(width: 804, height: 74) }
            .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.1), ring: false, solid: true))
            .remoteFocused($focus, equals: key)
    }
}

/// Hinweis im Bild, verschwindet von selbst
struct SameAccHint: View {
    let text: String
    var body: some View {
        HStack(spacing: 20) {
            Icon("users", 38).foregroundColor(UI.gold)
            VStack(alignment: .leading, spacing: 4) {
                Text("Mit deinen Zugangsdaten schaut gerade schon jemand").font(UI.font(27, .bold)).foregroundColor(UI.text)
                Text(text).font(UI.font(22)).foregroundColor(UI.text.opacity(0.75))
            }
        }
        .padding(.horizontal, 30).padding(.vertical, 18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color(rgb: 0x0c0c0e, opacity: 0.92)))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(UI.tan(0.5), lineWidth: 1.5))
    }
}
