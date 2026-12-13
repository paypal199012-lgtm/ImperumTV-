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
                let wait: UInt64 = self.open || Date() < self.fastUntil ? 8 : 30
                try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
            }
        }
    }

    private var lastId: Int { msgs.last?.id ?? 0 }

    func poll(markRead: Bool) async {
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
        if !fromSupport.isEmpty && !open && !markRead { show("💬 Neue Nachricht vom Support – unter Einstellungen → Support-Chat") }
    }

    /// Kunde bewertet die letzte Support-Antwort
    func rate(_ id: Int, good: Bool) {
        rated = max(rated, id)
        UserDefaults.standard.set(rated, forKey: "tv.chatRated")
        Task { _ = try? await RemoteAPI.rpc("device_chat_rate", ["p_mac": ids.mac, "p_key": ids.key, "p_msg": id, "p_good": good]) }
    }

    func send(_ text: String) async -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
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

struct ChatScreen: View {
    @ObservedObject private var chat = SupportChat.shared
    @State private var text = ""
    @State private var note: String?
    @State private var thanks: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: "Support-Chat")
            Text("Schreib uns – die Antwort erscheint hier.").font(UI.font(24)).foregroundColor(UI.muted)
                .place(1000, 44, 670, 34, alignment: .topTrailing)

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if chat.msgs.isEmpty {
                            Text("Noch keine Nachrichten. Du hast eine Frage oder ein Problem? Schreib uns einfach.")
                                .font(UI.font(28)).foregroundColor(UI.muted).padding(40)
                        }
                        ForEach(chat.msgs) { m in bubble(m).id(m.id) }
                        if let last = chat.msgs.last, last.fromSupport, last.id > chat.rated {
                            rateRow(last.id).id(-1)
                        } else if let t = thanks {
                            Text(t).font(UI.font(26, .semibold)).foregroundColor(UI.gold).padding(.horizontal, 24).padding(.vertical, 12)
                        }
                    }
                    .padding(.vertical, 20).padding(.horizontal, 30)
                }
                .onChange(of: chat.msgs.last?.id) { _, id in if let id = id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } } }
                .onAppear { if let id = chat.msgs.last?.id { proxy.scrollTo(id, anchor: .bottom) } }
            }
            .place(120, 110, 1680, 790)

            HStack(spacing: 20) {
                TextField("Nachricht schreiben …", text: $text)
                    .font(UI.font(28))
                    .onSubmit { send() }
                    .frame(width: 1300)
                Button { send() } label: {
                    Text(chat.sending ? "Wird gesendet …" : "Senden").font(UI.font(28, .bold)).padding(.horizontal, 40).frame(height: 70)
                }
                .buttonStyle(GoldStyle(normal: UI.tan(0.22)))
                .disabled(chat.sending)
            }
            .place(120, 930, 1680, 90)

            if let n = note {
                Text(n).font(UI.font(26, .semibold)).padding(.horizontal, 30).padding(.vertical, 16)
                    .background(Capsule().fill(.black.opacity(0.85))).overlay(Capsule().stroke(UI.tan(0.5), lineWidth: 1.5))
                    .place(0, 840, 1920, 70, alignment: .center)
            }
        }
        .frame(width: 1920, height: 1080)
        .onAppear { chat.open = true; chat.banner = nil; Task { await chat.poll(markRead: true) } }
        .onDisappear { chat.open = false }
    }

    /// „War die Hilfe gut?“ mit 👍/👎 unter der letzten Support-Antwort
    private func rateRow(_ id: Int) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("War die Hilfe gut?").font(UI.font(27, .bold)).foregroundColor(UI.text)
                Text("Deine Antwort sieht nur der Support.").font(UI.font(20)).foregroundColor(UI.muted)
            }
            Spacer()
            Button { chat.rate(id, good: true); thanks = "Danke für deine Rückmeldung! 👍" } label: {
                Text("👍 Ja").font(UI.font(26, .bold)).padding(.horizontal, 34).frame(height: 66)
            }.buttonStyle(GoldStyle(normal: UI.tan(0.22)))
            Button { chat.rate(id, good: false); thanks = "Danke! Schreib uns gern, was noch nicht passt." } label: {
                Text("👎 Nein").font(UI.font(26, .bold)).padding(.horizontal, 34).frame(height: 66)
            }.buttonStyle(GoldStyle(normal: .white.opacity(0.08)))
        }
        .padding(.horizontal, 26).padding(.vertical, 16)
        .frame(maxWidth: 1400)
        .background(RoundedRectangle(cornerRadius: 18).fill(UI.tan(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(UI.tan(0.3), lineWidth: 1))
    }

    private func bubble(_ m: ChatMsg) -> some View {
        HStack {
            if !m.fromSupport { Spacer(minLength: 300) }
            Button {} label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text((m.fromSupport ? "Support" : "Du") + " · " + SupportChat.time(m.at) + (!m.fromSupport && m.read ? " · gelesen" : ""))
                        .font(UI.font(19, .semibold)).foregroundColor(m.fromSupport ? UI.gold : UI.muted)
                    Text(m.text).font(UI.font(27)).foregroundColor(UI.text).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 24).padding(.vertical, 16)
                .frame(maxWidth: 1100, alignment: .leading)
            }
            .buttonStyle(GoldStyle(normal: m.fromSupport ? UI.tan(0.18) : .white.opacity(0.07)))
            if m.fromSupport { Spacer(minLength: 300) }
        }
    }

    private func send() {
        let t = text
        guard !t.trimmingCharacters(in: .whitespaces).isEmpty, !chat.sending else { return }
        Task {
            if let err = await chat.send(t) { show(err) } else { text = ""; show("Gesendet ✓") }
        }
    }

    private func show(_ t: String) {
        note = t
        Task { try? await Task.sleep(nanoseconds: 4_000_000_000); if note == t { note = nil } }
    }
}
