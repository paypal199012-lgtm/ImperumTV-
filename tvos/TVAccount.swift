import SwiftUI

// MARK: - Konto: aktive Liste mit Abo-Restzeit, Zahlen als Kacheln, Gerätedaten (wie Android/iPhone)

struct AccountScreen: View {
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @State private var cons = "…"
    @State private var busy = false

    private let warm = Color(rgb: 0xf0cf7e)
    private let gray = Color(rgb: 0xa89f92)

    private var host: String {
        if case .xtream(let acc, _) = store.source {
            var s = acc.server
            if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
            if let i = s.firstIndex(where: { $0 == "/" || $0 == "?" }) { s = String(s[..<i]) }
            return s + " · Benutzer " + acc.username
        }
        if case .m3u(_, let link) = store.source {
            var s = link
            if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
            if let i = s.firstIndex(where: { $0 == "/" || $0 == "?" }) { s = String(s[..<i]) }
            return s
        }
        return store.source == .demo ? "Freie Testvideos" : ""
    }

    private var daysLeft: Int? {
        guard let e = store.expiry else { return nil }
        return Int(ceil(e.timeIntervalSinceNow / 86400))
    }

    private var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") + " ("
            + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1") + ")"
    }

    private var spacedKey: String {
        let k = store.device.key
        guard k.count == 6 else { return k }
        return String(k.prefix(3)) + " " + String(k.suffix(3))
    }

    private func fmt(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "de_DE")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: "Konto")
            Text("Deine Liste, dein Abo und dieses Gerät auf einen Blick").font(UI.font(24)).foregroundColor(gray)
                .place(700, 44, 960, 40, alignment: .trailing)

            // aktive Liste mit Abo-Restzeit
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    Circle().fill(Color(rgb: 0x7ee08a)).frame(width: 11, height: 11)
                    Text("Aktiv – läuft gerade").font(UI.font(20, .bold)).foregroundColor(Color(rgb: 0x9fe0a9))
                }
                Text(store.sourceName.isEmpty ? "Deine Liste" : store.sourceName).font(UI.font(62, .bold)).foregroundColor(.white)
                    .lineLimit(1).padding(.top, 12)
                Text(host).font(UI.font(24)).foregroundColor(gray).lineLimit(1).padding(.top, 4)
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    if let d = daysLeft, let e = store.expiry {
                        Text(d < 0 ? "abgelaufen" : (d == 1 ? "noch 1 Tag" : "noch \(d) Tage"))
                            .font(UI.font(40, .heavy)).foregroundColor(d <= 7 ? Color(rgb: 0xffb07a) : UI.gold)
                        Text("Abo beim Anbieter bis " + e.formatted(.dateTime.day().month(.wide).year()))
                            .font(UI.font(21)).foregroundColor(gray)
                    } else {
                        Text("ohne Ablaufdatum").font(UI.font(40, .heavy)).foregroundColor(UI.gold)
                        Text("Der Anbieter nennt kein Ende für dein Abo.").font(UI.font(21)).foregroundColor(gray)
                    }
                }
            }
            .padding(.horizontal, 46).padding(.vertical, 40)
            .frame(width: 1000, height: 330, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 32).fill(LinearGradient(
                colors: [warm.opacity(0.22), .white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 32).stroke(warm, lineWidth: 2))
            .place(100, 150, 1000, 330)

            // Zahlen
            VStack(spacing: 18) {
                HStack(spacing: 18) { tile(fmt(store.live.count), "Live-Sender"); tile(fmt(store.vod.count), "Filme") }
                HStack(spacing: 18) { tile(fmt(store.series.count), "Serien"); tile(cons, "Verbindungen") }
            }
            .place(1140, 150, 680, 330)

            // dieses Gerät
            VStack(alignment: .leading, spacing: 18) {
                Text("Dieses Gerät").font(UI.font(26, .bold)).foregroundColor(Color(rgb: 0xcdb27a))
                HStack(spacing: 16) {
                    cell("MAC-Adresse", store.device.mac.uppercased(), mono: true)
                    cell("Geräte-Schlüssel", spacedKey, mono: true)
                    cell("ImperumTV", "Kostenlos auf Apple TV")
                }
                HStack(spacing: 16) {
                    cell("App-Version", version)
                    cell("Gerät", "Apple TV")
                    cell("Favoriten", fmt(store.favorites.count))
                }
            }
            .padding(.horizontal, 40).padding(.vertical, 30)
            .frame(width: 1720, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 28).fill(.white.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 28).stroke(.white.opacity(0.09), lineWidth: 1))
            .place(100, 510, 1720, 330)

            HStack(spacing: 14) {
                Spacer()
                Button { Task { busy = true; await store.reload(); busy = false } } label: {
                    Text(busy ? "Lädt …" : "↻  Neu laden").font(UI.font(23, .bold)).padding(.horizontal, 28).frame(height: 60)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: warm.opacity(0.25), ring: false, solid: true))
                Button { nav.push(.playlists) } label: {
                    Text("Wiedergabelisten").font(UI.font(23, .bold)).padding(.horizontal, 28).frame(height: 60)
                }
                .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.08), ring: false, solid: true))
            }
            .focusSection()
            .place(1000, 930, 820, 72)
        }
        .frame(width: 1920, height: 1080)
        .task { await loadConnections() }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(UI.font(46, .bold)).foregroundColor(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(LocalizedStringKey(label)).font(UI.font(21)).foregroundColor(gray)
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .frame(width: 331, height: 156, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 24).fill(.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.08), lineWidth: 1))
    }

    private func cell(_ label: String, _ value: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(label)).font(UI.font(19)).foregroundColor(gray)
            Text(value).font(mono ? .system(size: 27, weight: .bold, design: .monospaced) : UI.font(27, .bold))
                .foregroundColor(mono ? UI.gold : .white).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 22).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(.black.opacity(0.3)))
    }

    /// Verbindungen beim Anbieter nachfragen (belegt / erlaubt)
    private func loadConnections() async {
        guard case .xtream(let acc, _) = store.source,
              let url = XtreamAPI(account: acc, userAgent: TVStore.userAgent).accountURL else { cons = "–"; return }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(TVStore.userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let u = json["user_info"] as? [String: Any] else { cons = "–"; return }
        let maxC = Int("\(u["max_connections"] ?? "0")") ?? 0
        let act = Int("\(u["active_cons"] ?? "0")") ?? 0
        cons = maxC > 0 ? "\(act) / \(maxC)" : "–"
    }
}
