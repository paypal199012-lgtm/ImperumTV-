import SwiftUI

// MARK: - „Verpasst?“: Sendungen der letzten Tage von Anfang an schauen (Sender mit Aufzeichnung beim Anbieter)

struct CatchupScreen: View {
    let channel: TVItem
    @EnvironmentObject var store: TVStore
    @EnvironmentObject var nav: Nav
    @EnvironmentObject var engine: PlayerEngine
    @State private var list: [ArchiveEntry]?
    @State private var failed = false

    private var days: [(String, [ArchiveEntry])] {
        let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEEE, d. MMMM"; f.timeZone = TVTime.zone
        var cal = Calendar.current; cal.timeZone = TVTime.zone
        var out: [(String, [ArchiveEntry])] = []
        for e in list ?? [] {
            let d = shown(e.start)
            let key = cal.isDateInToday(d) ? "Heute" : cal.isDateInYesterday(d) ? "Gestern" : f.string(from: d)
            if let i = out.firstIndex(where: { $0.0 == key }) { out[i].1.append(e) } else { out.append((key, [e])) }
        }
        return out
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: channel.name + " · Verpasst?")
            Text(channel.arch <= 1 ? "Sendungen von gestern und heute" : "Sendungen der letzten \(channel.arch) Tage")
                .font(UI.font(24)).foregroundColor(UI.muted)
                .place(1000, 44, 670, 34, alignment: .topTrailing)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if list == nil && !failed {
                        ProgressView().scaleEffect(1.6).tint(UI.gold).padding(60)
                    } else if failed {
                        Text("Das Programm zum Nachschauen konnte nicht geladen werden.").font(UI.font(28)).foregroundColor(UI.muted).padding(40)
                    } else if (list ?? []).isEmpty {
                        Text("Für diesen Sender gibt es gerade keine Sendungen zum Nachschauen.").font(UI.font(28)).foregroundColor(UI.muted).padding(40)
                    }
                    ForEach(days, id: \.0) { day in
                        SectionHead(text: day.0).padding(.top, 10)
                        ForEach(day.1) { e in row(e) }
                    }
                }
                .padding(.vertical, 20).padding(.horizontal, 12)
            }
            .place(100, 100, 1720, 980)
        }
        .frame(width: 1920, height: 1080)
        .task {
            if let l = await store.archive(channel) { list = l } else { failed = true }
        }
    }

    private func shown(_ d: Date) -> Date { d.addingTimeInterval(TVTime.epgShift) }

    private func row(_ e: ArchiveEntry) -> some View {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.timeZone = TVTime.zone
        return Button { play(e) } label: {
            HStack(alignment: .top, spacing: 22) {
                Text(f.string(from: shown(e.start)) + " – " + f.string(from: shown(e.end)))
                    .font(.system(size: 24, weight: .bold).monospacedDigit()).foregroundColor(UI.gold).frame(width: 190, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text(e.title).font(UI.font(26, .semibold)).lineLimit(1)
                    if !e.desc.isEmpty { Text(e.desc).font(UI.font(19)).foregroundColor(UI.muted).lineLimit(1) }
                }
                Spacer(minLength: 0)
                Text("▶").font(UI.font(24, .bold)).foregroundColor(UI.gold)
            }
            .padding(.horizontal, 22).padding(.vertical, 14)
        }
        .buttonStyle(GoldStyle(normal: .black.opacity(0.3)))
    }

    private func play(_ e: ArchiveEntry) {
        guard let u = store.archiveURL(channel, e) else { return }
        engine.items = [channel]
        engine.index = 0
        engine.play(u, item: channel, kind: .movie, title: channel.name + " · " + e.title)
        engine.noResume = true
        nav.push(.player)
    }
}
