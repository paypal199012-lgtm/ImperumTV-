import SwiftUI

// MARK: - Erinnerungen (wie auf Android): im Programm eine spätere Sendung mit OK merken.
// Beginnt sie, fragt ImperumTV, ob umgeschaltet werden soll (solange die App läuft).

struct Reminder: Codable, Hashable {
    let ch: Int
    let chName: String
    let title: String
    let start: Double        // Sekunden seit 1970 (so, wie angezeigt)
}

@MainActor
final class Reminders: ObservableObject {
    static let shared = Reminders()
    @Published private(set) var list: [Reminder] = []
    /// Sendung beginnt gerade: Frage anzeigen
    @Published var due: Reminder?
    private var loop: Task<Void, Never>?

    init() {
        if let d = UserDefaults.standard.data(forKey: "tv.reminders"), let l = try? JSONDecoder().decode([Reminder].self, from: d) {
            list = l.filter { $0.start > Date().timeIntervalSince1970 - 3600 }
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: "tv.reminders") }
    }

    func has(_ ch: TVItem, _ start: Date?) -> Bool {
        guard let s = start?.timeIntervalSince1970 else { return false }
        return list.contains { $0.ch == ch.id && abs($0.start - s) < 60 }
    }

    /// Ein/aus; gibt den Hinweistext zurück
    @discardableResult
    func toggle(_ ch: TVItem, _ e: EPGEntry) -> String {
        guard let s = e.start?.timeIntervalSince1970 else { return "" }
        if has(ch, e.start) {
            list.removeAll { $0.ch == ch.id && abs($0.start - s) < 60 }
            save()
            return "Erinnerung entfernt"
        }
        list.append(Reminder(ch: ch.id, chName: ch.name, title: e.title, start: s))
        list.sort { $0.start < $1.start }
        save()
        start()
        return "🔔 Erinnerung an: „\(e.title)“"
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.check()
                try? await Task.sleep(nanoseconds: 20_000_000_000)
            }
        }
    }

    private func check() {
        let now = TVTime.now.timeIntervalSince1970
        // verpasst (Gerät war aus): still entfernen
        let old = list.filter { $0.start < now - 15 * 60 }
        if !old.isEmpty { list.removeAll { old.contains($0) }; save() }
        guard due == nil, let r = list.first(where: { $0.start <= now + 60 }) else { return }
        list.removeAll { $0 == r }
        save()
        due = r
    }
}
