import SwiftUI

// MARK: - Support-Chat (wie auf Android/iPhone): Nachrichten mit dem Support lesen und schreiben.
// Läuft im Hintergrund mit: kommt eine Antwort vom Support, erscheint oben ein Hinweis.

struct ChatMsg: Identifiable, Equatable {
    let id: Int
    let fromSupport: Bool
    var read: Bool
    let text: String
    let at: Date?

    init?(_ o: [String: Any]) {
        guard let i = (o["id"] as? NSNumber)?.intValue else { return nil }
        id = i
        fromSupport = (o["a"] as? Bool) ?? ((o["a"] as? NSNumber)?.boolValue ?? false)
        read = (o["r"] as? Bool) ?? ((o["r"] as? NSNumber)?.boolValue ?? false)
        text = (o["t"] as? String) ?? ""
        let s = (o["at"] as? String) ?? ""
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        at = f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}

@MainActor
final class SupportChat: ObservableObject {
    static let shared = SupportChat()

    @Published var msgs: [ChatMsg] = []
    @Published var unread = 0
    @Published var banner: String?
    @Published var sending = false
    /// Höchste schon bewertete Support-Antwort (👍/👎)
    @Published var rated = UserDefaults.standard.integer(forKey: "tv.chatRated")
    /// Chat-Bildschirm offen: schneller nachsehen, keinen Hinweis zeigen
    var open = false
    private var loop: Task<Void, Never>?
    private var fastUntil = Date.distantPast

    private var ids: (mac: String, key: String) { DeviceIdentity.load() }

    func start() {
        guard loop == nil, !TVStore.testMode else { return }
        loop = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            while !Task.isCancelled {
                guard let self = self else { return }
                await self.poll(markRead: self.open)
                let wait: UInt64 = self.open ? 5 : Date() < self.fastUntil ? 8 : 30
                try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
            }
        }
    }

    private var lastId: Int { msgs.last?.id ?? 0 }

    func poll(markRead: Bool) async {
        if TVStore.testMode { return }
        let body: [String: Any] = ["p_mac": ids.mac, "p_key": ids.key, "p_after": markRead ? 0 : lastId, "p_read": markRead]
        guard let d = try? await RemoteAPI.rpc("device_chat_get", body),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], (o["ok"] as? Bool) != false else { return }
        let list = ((o["msgs"] as? [[String: Any]]) ?? []).compactMap(ChatMsg.init)
        var have = Dictionary(uniqueKeysWithValues: msgs.map { ($0.id, $0) })
        var added: [ChatMsg] = []
        for m in list {
            if var old = have[m.id] { old.read = m.read; have[m.id] = old } else { have[m.id] = m; added.append(m) }
        }
        var all = Array(have.values).sorted { $0.id < $1.id }
        // im Admin gelöschte Nachrichten auch hier entfernen
        if let keep = o["ids"] as? [NSNumber] {
            let k = Set(keep.map(\.intValue))
            all = all.filter { k.contains($0.id) }
        }
        if all.count > 80 { all = Array(all.suffix(80)) }
        if all != msgs { msgs = all }
        unread = (o["unread"] as? NSNumber)?.intValue ?? 0
        if let r = (o["rated"] as? NSNumber)?.intValue, r > rated { rated = r; UserDefaults.standard.set(r, forKey: "tv.chatRated") }
        let fromSupport = added.filter { $0.fromSupport && !$0.read }
        if !fromSupport.isEmpty { fastUntil = Date().addingTimeInterval(300) }
        if !fromSupport.isEmpty && !open && !markRead { show("Neue Nachricht vom Support – unter Einstellungen → Support-Chat") }
    }

    /// Kunde bewertet die letzte Support-Antwort
    func rate(_ id: Int, good: Bool) {
        rated = max(rated, id)
        UserDefaults.standard.set(rated, forKey: "tv.chatRated")
        Task { _ = try? await RemoteAPI.rpc("device_chat_rate", ["p_mac": ids.mac, "p_key": ids.key, "p_msg": id, "p_good": good]) }
    }

    func send(_ text: String) async -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !sending else { return nil }
        // gleiche Nachricht nicht doppelt schicken
        if let l = msgs.last, !l.fromSupport, l.text == t, let at = l.at, Date().timeIntervalSince(at) < 3600 { return "Deine Anfrage ist schon da – wir melden uns hier im Chat." }
        sending = true
        defer { sending = false }
        guard let d = try? await RemoteAPI.rpc("device_chat_send", ["p_mac": ids.mac, "p_key": ids.key, "p_text": String(t.prefix(1000))]),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return "Keine Verbindung – Nachricht nicht gesendet." }
        if (o["ok"] as? Bool) == true {
            fastUntil = Date().addingTimeInterval(300)
            await poll(markRead: true)
            return nil
        }
        return "Nicht gesendet: " + ((o["error"] as? String) ?? "unbekannter Fehler")
    }

    /// Handy-Seite mit demselben Chat. Der Zugang steht hinter dem # und landet in keinem Server-Protokoll.
    /// Nie beim Zeichnen `ids` benutzen: DeviceIdentity.load() speichert dabei und löst sofort neues Zeichnen aus (Endlosschleife).
    static func phoneLink(mac: String, key: String) -> String {
        let hex = String(mac.lowercased().filter { "0123456789abcdef".contains($0) })
        return RemoteConfig.website + "chat#m=" + hex + "&k=" + key.trimmingCharacters(in: .whitespaces) + "&l=de&a=1"
    }

    /// Passende fertige Antworten zur letzten Nachricht vom Support
    static func quick(_ t: String) -> [String] {
        t.range(of: "freigeschaltet", options: .caseInsensitive) != nil
            ? ["Danke!"] : ["Ja, jetzt klappt es.", "Nein, geht noch nicht.", "Danke!"]
    }

    /// Nur für Bildschirmfotos im Simulator
    func testMessages() {
        let iso = ISO8601DateFormatter()
        msgs = [["id": 1, "a": false, "r": true, "t": "Ich habe keinen Ton. Zuletzt geschaut: Demo 1", "at": iso.string(from: Date().addingTimeInterval(-600))],
                ["id": 2, "a": true, "r": true, "t": "Hallo! Starte dein Gerät bitte einmal neu. Schreib mir kurz, ob es dann klappt.", "at": iso.string(from: Date().addingTimeInterval(-60))]]
            .compactMap(ChatMsg.init)
        rated = 0
    }

    private func show(_ t: String) {
        banner = t
        Task { try? await Task.sleep(nanoseconds: 8_000_000_000); if banner == t { banner = nil } }
    }

    static func time(_ d: Date?) -> String {
        guard let d = d else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.timeZone = TVTime.zone
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "d.M. HH:mm"
        return f.string(from: d)
    }
}

/// Hinweis oben, wenn der Support geantwortet hat
struct ChatBanner: View {
    @ObservedObject private var chat = SupportChat.shared
    var body: some View {
        if let b = chat.banner {
            Text(b).font(UI.font(24, .semibold)).foregroundColor(UI.text).lineLimit(1)
                .padding(.horizontal, 26).padding(.vertical, 12)
                .background(Capsule().fill(.black.opacity(0.88)))
                .overlay(Capsule().stroke(UI.gold, lineWidth: 1.5))
        }
    }
}

/// Zuletzt geschauter Sender (nur im Speicher, solange die App läuft)
enum LastLive {
    static var item: TVItem?
    static var at = Date.distantPast
}

/// Support-Chat ohne Tippen: Thema auswählen, nach einer Antwort mit fertigen Sätzen antworten –
/// oder den Code scannen und am Handy schreiben. Aussehen wie auf Android.
struct ChatScreen: View {
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @ObservedObject private var chat = SupportChat.shared
    private enum Mode { case topics, talk, write }
    @State private var mode = Mode.topics
    @State private var chosen = false            // Kunde hat selbst gewechselt: nicht mehr automatisch umschalten
    @State private var openedAt = Date()
    @State private var text = ""
    @State private var note: String?
    @State private var thanks: String?
    @State private var listH: CGFloat = 200
    @State private var qr: UIImage?              // einmal erzeugen, nicht bei jedem Zeichnen
    @FocusState private var focus: String?

    private var last: ChatMsg? { chat.msgs.last }
    private var canRate: Bool { mode == .talk && last?.fromSupport == true && (last?.id ?? 0) > chat.rated }

    var body: some View {
        ZStack {
            HStack(alignment: .top, spacing: 44) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Support-Chat").font(UI.font(42, .bold)).foregroundColor(UI.text)
                    Text(subtitle).font(UI.font(26)).foregroundColor(UI.gold2).padding(.top, 8).padding(.bottom, 26)
                    switch mode {
                    case .topics: topics
                    case .talk: talk
                    case .write: write
                    }
                }
                .frame(width: 1130, alignment: .leading)
                phone
            }
            .padding(.horizontal, 46).padding(.top, 38).padding(.bottom, 74)
            .overlay(alignment: .bottom) {
                Text("Für den Support: Gerät \(store.device.mac.lowercased()) · Version \(version)")
                    .font(UI.font(20)).foregroundColor(UI.muted).padding(.bottom, 26)
            }
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(rgb: 0x16140f).opacity(0.94)))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(UI.tan(0.45), lineWidth: 1.5))

            if let n = note {
                sy(n).font(UI.font(26, .semibold)).padding(.horizontal, 30).padding(.vertical, 16)
                    .background(Capsule().fill(.black.opacity(0.9))).overlay(Capsule().stroke(UI.tan(0.5), lineWidth: 1.5))
                    .place(0, 990, 1920, 70, alignment: .center)
            }
        }
        .frame(width: 1920, height: 1080)
        .onAppear {
            chat.open = true; chat.banner = nil; openedAt = Date()
            if qr == nil { qr = QRCodeView.make(SupportChat.phoneLink(mac: store.device.mac, key: store.device.key)) }
            decide(); aim()
            if TVStore.testMode, ["chatschreiben", "chatantwort2"].contains(TVStore.env["IMPTV_SCREEN"] ?? "") { go(.write); return }
            Task { await chat.poll(markRead: true); if !chosen { decide(); aim() } }
        }
        .onDisappear { chat.open = false }
        .onChange(of: chat.msgs.last?.id) { old, _ in
            // Neue Nachricht, während der Chat offen ist: Verlauf zeigen und gleich auf die erste Schnellantwort
            guard old != nil || chosen, mode != .write else { return }
            thanks = nil
            if last?.fromSupport == true || mode == .talk { mode = .talk; aim() }
        }
    }

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    private var subtitle: String {
        switch mode {
        case .topics: return "Worum geht es? Ein Druck auf OK schickt die Nachricht ab."
        case .write: return "Schreib uns deine Nachricht."
        case .talk: return last?.fromSupport == true ? "Der Support hat geantwortet." : "Deine Nachricht ist angekommen. Die Antwort kommt hier in der App."
        }
    }

    /// Verlauf nur, wenn die letzte Nachricht höchstens 3 Tage alt ist – sonst gleich die Themen
    private func decide() {
        let fresh = last?.at.map { Date().timeIntervalSince($0) < 3 * 86400 } ?? false
        mode = fresh ? .talk : .topics
    }

    /// Markierung auf den ersten sinnvollen Knopf
    private func aim() {
        let key = mode == .topics ? "ruck" : mode == .write ? "text" : last?.fromSupport == true ? "q0" : "own"
        Task { try? await Task.sleep(nanoseconds: 150_000_000); focus = key }
    }

    private func go(_ m: Mode) { chosen = true; mode = m; aim() }

    /// Zuletzt geschauter Sender (nie aus gesperrten oder Erwachsenen-Kategorien)
    private var seen: String {
        guard let it = LastLive.item, Date().timeIntervalSince(LastLive.at) < 6 * 3600 else { return "" }
        let cat = store.catName(.live, it.cat)
        if Parental.isAdult(cat) || Parental.isAdult(it.name) || Parental.protected(.live, cat) { return "" }
        return "Zuletzt geschaut: " + it.name
    }

    // MARK: Themen

    private var topics: some View {
        let s = seen, add = s.isEmpty ? "" : " " + s
        return VStack(spacing: 18) {
            HStack(spacing: 18) {
                tile("ruck", "speed", "Es ruckelt oder hängt", s.isEmpty ? "Das Bild stockt oder bleibt stehen." : s) { send("Es ruckelt oder hängt." + add) }
                tile("chan", "tv", "Sender geht nicht", s.isEmpty ? "Ein Sender startet nicht." : s) { send("Ein Sender geht nicht." + add) }
                tile("vod", "film", "Film oder Serie lädt nicht", "Der Titel startet nicht.") { send("Ein Film oder eine Serie lädt nicht.") }
            }
            HStack(spacing: 18) {
                tile("tone", "mute", "Kein Ton", s.isEmpty ? "Das Bild läuft, aber man hört nichts." : s) { send("Ich habe keinen Ton." + add) }
                tile("else", "msg", "Etwas anderes", "Schreib mit der Fernbedienung.") { go(.write) }
            }
            if last != nil { wide("back", "Letzte Nachrichten") { go(.talk) } }
            wide("close", "Schließen") { nav.pop() }
        }
    }

    private func tile(_ key: String, _ icon: String, _ title: String, _ sub: String, _ act: @escaping () -> Void) -> some View {
        Button { press(act) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Icon(icon, 34).frame(width: 64, height: 64).background(Circle().fill(Color.gray.opacity(0.28)))
                Text(title).font(UI.font(28, .bold)).lineLimit(1).minimumScaleFactor(0.75).padding(.top, 16)
                Text(sub).font(UI.font(21)).opacity(0.75).lineLimit(2).multilineTextAlignment(.leading).padding(.top, 6)
                Spacer(minLength: 0)
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading).frame(height: 240)
        }
        .buttonStyle(GoldStyle(shape: Self.big, normal: .white.opacity(0.09), solid: true))
        .focused($focus, equals: key)
    }

    private static let big = AnyShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

    private func wide(_ key: String, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button { press(act) } label: { Text(title).font(UI.font(27, .bold)).frame(maxWidth: .infinity).frame(height: 70) }
            .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.09), solid: true))
            .focused($focus, equals: key)
    }

    /// Doppelter Druck beim Öffnen darf nichts verschicken
    private func press(_ act: () -> Void) { if Date().timeIntervalSince(openedAt) > 0.7 { act() } }

    // MARK: Verlauf

    private var talk: some View {
        let answered = last?.fromSupport == true
        return VStack(alignment: .leading, spacing: 18) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(chat.msgs.suffix(8)) { m in bubble(m).id(m.id) }
                    }
                    .padding(6)
                    .background(GeometryReader { g in Color.clear.preference(key: ListHeight.self, value: g.size.height) })
                }
                .onPreferenceChange(ListHeight.self) { listH = $0 }
                .frame(height: min(max(listH, 90), canRate ? 330 : 450))
                .onChange(of: chat.msgs.last?.id) { _, id in if let id = id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } } }
                .onChange(of: listH) { _, _ in if let id = last?.id { proxy.scrollTo(id, anchor: .bottom) } }
            }
            if canRate, let l = last { rateRow(l.id) }
            else if let t = thanks { Text(t).font(UI.font(24, .semibold)).foregroundColor(UI.gold) }
            if answered {
                let q = SupportChat.quick(last?.text ?? "")
                HStack(spacing: 18) {
                    ForEach(Array(q.enumerated()), id: \.offset) { i, t in
                        Button { press { send(t) } } label: {
                            HStack(spacing: 14) {
                                Icon(t.hasPrefix("Nein") ? "refresh" : t.hasPrefix("Danke") ? "star" : "check", 26)
                                    .frame(width: 48, height: 48).background(Circle().fill(Color.gray.opacity(0.28)))
                                Text(t.hasSuffix(".") ? String(t.dropLast()) : t).font(UI.font(25, .bold)).lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .padding(.horizontal, 18).frame(maxWidth: .infinity, alignment: .leading).frame(height: 84)
                        }
                        .buttonStyle(GoldStyle(shape: Self.big, normal: .white.opacity(0.09), solid: true))
                        .focused($focus, equals: "q\(i)")
                    }
                }
            }
            HStack(spacing: 18) {
                wide("own", "Selbst schreiben") { go(.write) }
                wide("new", "Anderes Thema") { go(.topics) }
            }
            wide("close", "Schließen") { nav.pop() }
        }
    }

    // MARK: Selbst schreiben

    private var write: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Worauf antworte ich? Die letzte Antwort des Supports bleibt beim Schreiben stehen
            if let m = last, m.fromSupport {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Support · " + SupportChat.time(m.at)).font(UI.font(19, .semibold)).foregroundColor(UI.gold2)
                    Text(m.text).font(UI.font(25)).foregroundColor(UI.text).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 22).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.07)))
            }
            TextField("Nachricht schreiben …", text: $text).font(UI.font(28)).onSubmit { send(text) }.focused($focus, equals: "text")
            Text("Mit dem Handy geht es schneller: Scanne den Code rechts.").font(UI.font(23)).foregroundColor(UI.muted)
            wide("send", chat.sending ? "Wird gesendet …" : "Senden") { send(text) }
            wide("cancel", "Abbrechen") { go(last == nil ? .topics : .talk) }
        }
    }

    // MARK: Handy

    private var phone: some View {
        VStack(spacing: 0) {
            Group {
                if let q = qr { Image(uiImage: q).interpolation(.none).resizable().scaledToFit() } else { Color.white }
            }
            .padding(16).frame(width: 264, height: 264)
                .background(RoundedRectangle(cornerRadius: 16).fill(.white))
            Text("Am Handy schreiben").font(UI.font(26, .bold)).foregroundColor(UI.text).padding(.top, 20)
            Text("Scanne den Code mit der Handy-Kamera und tippe dort ganz normal.").font(UI.font(21)).foregroundColor(UI.muted)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
        }
        .padding(.horizontal, 20).padding(.vertical, 26).frame(width: 310)
        .background(RoundedRectangle(cornerRadius: 20).fill(.white.opacity(0.06)))
    }

    /// „War die Hilfe gut?“ mit 👍/👎 unter der letzten Support-Antwort
    private func rateRow(_ id: Int) -> some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("War die Hilfe gut?").font(UI.font(25, .bold)).foregroundColor(UI.text)
                Text("Deine Antwort sieht nur der Support.").font(UI.font(19)).foregroundColor(UI.muted)
            }
            Spacer()
            rateButton("up", "👍 Ja") { chat.rate(id, good: true); thanks = "Danke für deine Rückmeldung!"; aim() }
            rateButton("dn", "👎 Nein") { chat.rate(id, good: false); thanks = "Danke! Schreib uns gern, was noch nicht passt."; aim() }
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 18).fill(UI.tan(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(UI.tan(0.3), lineWidth: 1))
    }

    private func rateButton(_ key: String, _ title: String, _ act: @escaping () -> Void) -> some View {
        Button { press(act) } label: { sy(title).font(UI.font(25, .bold)).padding(.horizontal, 34).frame(height: 62) }
            .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.09), solid: true))
            .focused($focus, equals: key)
    }

    private func bubble(_ m: ChatMsg) -> some View {
        HStack {
            if !m.fromSupport { Spacer(minLength: 160) }
            Button {} label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text((m.fromSupport ? "Support" : "Du") + " · " + SupportChat.time(m.at) + (!m.fromSupport && m.read ? " · gelesen" : ""))
                        .font(UI.font(18, .semibold)).foregroundColor(UI.muted)
                    Text(m.text).font(UI.font(25)).foregroundColor(UI.text).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 22).padding(.vertical, 14)
            }
            .buttonStyle(GoldStyle(shape: Self.big, normal: m.fromSupport ? .white.opacity(0.09) : UI.tan(0.25)))
            if m.fromSupport { Spacer(minLength: 160) }
        }
    }

    private func send(_ t: String) {
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty, !chat.sending else { return }
        chosen = true
        Task {
            if let err = await chat.send(t) { show(err) } else { text = ""; mode = .talk; aim(); show("Gesendet ✓") }
        }
    }

    private func show(_ t: String) {
        note = t
        Task { try? await Task.sleep(nanoseconds: 4_000_000_000); if note == t { note = nil } }
    }
}

private struct ListHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
