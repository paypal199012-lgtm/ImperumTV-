import SwiftUI

// MARK: - Auswahl-Fenster (wie auf Android: Titel, kurze Erklärung, jede Möglichkeit mit einem Satz, Haken beim jetzigen Wert)

struct ChoiceOption: Identifiable {
    let id: String
    var label: String
    var sub: String = ""
    var note: String = ""
    var on: Bool = false
    var action: () -> Void

    init(_ label: String, sub: String = "", note: String = "", on: Bool = false, _ action: @escaping () -> Void) {
        self.id = label; self.label = label; self.sub = sub; self.note = note; self.on = on; self.action = action
    }
}

struct Choice {
    var icon: String
    var title: String
    var text: String = ""
    var options: [ChoiceOption]
    /// gleich große Felder nebeneinander (Farben, Zeiten) statt Zeilen untereinander
    var columns: Int = 1
    /// breite Zeilen unter den Feldern
    var wide: [ChoiceOption] = []
}

struct ChoiceBox: View {
    let choice: Choice
    let close: () -> Void
    @FocusState private var focus: String?

    var body: some View {
        ZStack {
            Color.black.opacity(0.66)
            VStack(alignment: .leading, spacing: 0) {
                Icon(choice.icon, 38).foregroundColor(UI.gold).frame(width: 76, height: 76)
                    .background(Circle().fill(UI.tan(0.2))).overlay(Circle().stroke(UI.gold.opacity(0.45), lineWidth: 1))
                    .padding(.bottom, 18)
                Text(choice.title).font(UI.font(40, .bold)).foregroundColor(UI.text)
                if !choice.text.isEmpty {
                    Text(choice.text).font(UI.font(26)).foregroundColor(UI.gold2).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                }
                VStack(spacing: 12) {
                    if choice.columns > 1 {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: choice.columns), spacing: 14) {
                            ForEach(choice.options) { o in cell(o) }
                        }
                    } else {
                        ForEach(choice.options) { o in line(o) }
                    }
                    ForEach(choice.wide) { o in centered(o.label, o.on, o.id) { close(); o.action() } }
                    centered("Abbrechen", false, "-zu") { close() }
                }
                .padding(.top, 26)
            }
            .padding(.horizontal, 48).padding(.top, 40).padding(.bottom, 40)
            .frame(width: 980, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 26).fill(LinearGradient(colors: [Color(rgb: 0x2a261e), Color(rgb: 0x181613)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 26).stroke(UI.gold.opacity(0.35), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.7), radius: 40, y: 20)
        }
        .frame(width: 1920, height: 1080)
        .focusSection()
        .onAppear {
            let first = (choice.options + choice.wide).first { $0.on }?.id ?? choice.options.first?.id ?? "-zu"
            Task { @MainActor in try? await Task.sleep(nanoseconds: 60_000_000); focus = first }
        }
        .onExitCommand { close() }
    }

    private func line(_ o: ChoiceOption) -> some View {
        Button { close(); if !o.on { o.action() } } label: {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(o.label).font(UI.font(28, .bold))
                        if !o.note.isEmpty { Text(o.note).font(UI.font(20, .semibold)).opacity(0.75) }
                    }
                    if !o.sub.isEmpty { Text(o.sub).font(UI.font(21)).opacity(0.8).lineLimit(1) }
                }
                Spacer(minLength: 8)
                if o.on { Icon("check", 30) }
            }
            .padding(.horizontal, 30).frame(width: 884, height: o.sub.isEmpty ? 66 : 80)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: .white.opacity(0.1), ring: false, solid: true))
        .remoteFocused($focus, equals: o.id)
    }

    private func cell(_ o: ChoiceOption) -> some View {
        Button { close(); if !o.on { o.action() } } label: {
            VStack(spacing: 2) {
                Text(o.label).font(UI.font(27, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                if !o.sub.isEmpty { Text(o.sub).font(UI.font(20)).opacity(0.8) }
            }
            .padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: o.sub.isEmpty ? 74 : 88)
        }
        .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: o.on ? UI.tan(0.4) : .white.opacity(0.1), ring: false, solid: true))
        .remoteFocused($focus, equals: o.id)
    }

    private func centered(_ label: String, _ on: Bool, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(label).font(UI.font(28, .bold)).frame(width: 884, height: 72) }
            .buttonStyle(GoldStyle(shape: AnyShape(Capsule()), normal: on ? UI.tan(0.4) : .white.opacity(0.1), ring: false, solid: true))
            .remoteFocused($focus, equals: id)
    }
}
