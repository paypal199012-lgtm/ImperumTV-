import SwiftUI

// MARK: - Leitfaden „Was kann ImperumTV?“ (wie in der Android-App): alle Funktionen kurz erklärt und wo man sie findet

/// `icon` = Name eines Linien-Symbols aus Assets.xcassets („ic-“ + Name), dieselben wie in der Android-App
private struct GuideItem: Hashable { let icon: String; let title: String; let text: String; let path: String }

// Je Bereich eine eigene Liste mit festem Typ – eine einzige große Liste überfordert den Swift-Compiler
private let guideLive: [GuideItem] = [
    GuideItem(icon: "tv", title: "Vorschau und Vollbild", text: "Drück auf einen Sender, dann siehst du ihn rechts klein. Noch einmal drücken zeigt ihn im Vollbild.", path: "Startseite → LIVE TV"),
    GuideItem(icon: "epg", title: "Programm (EPG)", text: "Was läuft jetzt, gleich und heute Abend? Links wählst du Zeit oder Kategorie, oben rechts öffnest du das ganze Programm.", path: "Startseite → EPG"),
    GuideItem(icon: "bell", title: "Erinnern", text: "Drück im Programm auf eine spätere Sendung. Kurz vor Beginn fragt dich die App, ob sie umschalten soll. Dafür muss sie offen sein.", path: "Startseite → EPG"),
    GuideItem(icon: "resume", title: "Sendung verpasst?", text: "Bei Sendern mit Aufzeichnung beim Anbieter: Sendungen der letzten Tage von Anfang an schauen.", path: "Live TV → ↺ Verpasst?"),
    GuideItem(icon: "refresh", title: "Ersatzsender", text: "Zeigt ein Sender kein Bild, wechselt die App von selbst auf eine andere Qualität desselben Senders.", path: "Einstellungen → Ersatzsender"),
    GuideItem(icon: "merge", title: "Sender zusammenfassen", text: "Gibt es einen Sender in HD, Full HD und 4K, siehst du ihn nur einmal. Drück lange auf den Sender und wähle die Qualität.", path: "Einstellungen → Sender zusammenfassen"),
    GuideItem(icon: "ball", title: "Sport", text: "Welche Spiele heute laufen und auf welchem Sender – Fußball, Formel 1, Eishockey und mehr.", path: "Startseite → SPORT")
]

private let guideMovies: [GuideItem] = [
    GuideItem(icon: "device", title: "Weiterschauen auf allen Geräten", text: "Am Fernseher angefangen, am Handy weiter. Das geht im Hauptprofil auf allen Geräten mit derselben Wiedergabeliste.", path: "Filme / Serien → Weiter ansehen"),
    GuideItem(icon: "film", title: "Doppelte Filme & Serien", text: "Gibt es einen Titel mehrmals (4K, HD, Deutsch, Englisch …), siehst du ihn nur einmal. Beim Öffnen wählst du die Fassung.", path: "Einstellungen → Doppelte Filme & Serien"),
    GuideItem(icon: "user", title: "Schauspieler", text: "Bei Serien siehst du die Besetzung mit Fotos, bei Filmen die Namen.", path: "Film oder Serie öffnen"),
    GuideItem(icon: "spark", title: "Neue Folgen", text: "Gibt es neue Folgen einer Serie, die du schaust oder als Favorit hast, steht sie hier. Lange drücken entfernt sie aus der Liste.", path: "Serien → Neue Folgen"),
    GuideItem(icon: "check", title: "Gesehen", text: "Fertig geschaute Filme und Folgen bekommen einen Haken. Einen Film kannst du auch selbst markieren: lange drücken.", path: "Filme → Gesehen"),
    GuideItem(icon: "ff", title: "Nächste Folge", text: "Am Ende einer Folge startet die nächste von selbst. Mit „Zurück“ brichst du das ab.", path: "Einstellungen → Nächste Folge"),
    GuideItem(icon: "next", title: "Intro überspringen", text: "Am Anfang einer Folge springst du mit einem Druck 20 Sekunden weiter.", path: "Einstellungen → Intro überspringen"),
    GuideItem(icon: "sort", title: "Genres und Sortieren", text: "Filme und Serien nach Genre ansehen und nach Neuheit, Bewertung oder A–Z sortieren.", path: "Filme / Serien → Genres, Sortieren"),
    GuideItem(icon: "star", title: "Favoriten", text: "Drück lange auf einen Sender, einen Film oder eine Serie und füge sie zu deinen Favoriten hinzu.", path: "Startseite → FAVORITEN")
]

private let guideControl: [GuideItem] = [
    GuideItem(icon: "search", title: "Suche", text: "Sender, Filme und Serien auf einmal finden.", path: "Startseite → Suchen"),
    GuideItem(icon: "refresh", title: "Aktualisieren", text: "Holt neue Sender, Filme und Serien von deinem Anbieter. Darunter siehst du, wann das zuletzt war.", path: "Startseite → Aktualisieren"),
    GuideItem(icon: "home", title: "Startseite selbst einrichten", text: "Drück auf der Startseite lange auf eine kleine Kachel und wähle, welche du sehen möchtest.", path: "Startseite → lange drücken"),
    GuideItem(icon: "flag", title: "Länder wählen", text: "Zeig nur die Länder, die du schaust – für Live TV, Filme und Serien.", path: "Einstellungen → Länder"),
    GuideItem(icon: "eyeoff", title: "Sender und Kategorien ausblenden", text: "Drück lange auf einen Sender oder links auf eine Kategorie. In den Einstellungen siehst du alles Ausgeblendete und holst es zurück.", path: "Einstellungen → Ausgeblendet"),
    GuideItem(icon: "drop", title: "Farbthema", text: "Gold, Roségold, Saphir und mehr für die ganze App. Oder du mischst dir deine eigene Farbe.", path: "Einstellungen → Farbthema"),
    GuideItem(icon: "moon", title: "Schlaf-Timer", text: "Die Wiedergabe stoppt nach der gewählten Zeit – praktisch zum Einschlafen.", path: "Einstellungen → Schlaf-Timer"),
    GuideItem(icon: "tv", title: "Vom Handy auf den Fernseher", text: "Schick einen Sender oder Film vom Handy auf dein Apple TV. Beide brauchen dieselbe Wiedergabeliste und die App muss hier offen sein.", path: "Am Handy im Player → Auf Fernseher")
]

private let guideFamily: [GuideItem] = [
    GuideItem(icon: "users", title: "Profile", text: "Jedes Familienmitglied mit eigenen Favoriten und eigenem Weiterschauen.", path: "Einstellungen → Profile"),
    GuideItem(icon: "lock", title: "Kinderschutz", text: "Kategorien mit einer PIN sperren. Ein Kinderprofil zeigt gesperrte Kategorien gar nicht erst an.", path: "Einstellungen → Kinderschutz"),
    GuideItem(icon: "list", title: "Wiedergabelisten", text: "Mehrere Listen speichern und wechseln. Neue Liste: QR-Code scannen und auf der Website eintragen.", path: "Einstellungen → Wiedergabelisten"),
    GuideItem(icon: "save", title: "Sicherung", text: "Favoriten, Profile und Einstellungen werden gesichert. Auf einem neuen Apple TV holst du sie wieder zurück.", path: "Einstellungen → Sicherung"),
    GuideItem(icon: "user", title: "Konto", text: "Abo-Restzeit, Sender, Filme, Serien und Verbindungen auf einen Blick.", path: "Einstellungen → Konto")
]

private let guideHelp: [GuideItem] = [
    GuideItem(icon: "user", title: "Support-Chat", text: "Schreib uns direkt aus der App. Die Antwort kommt hier an.", path: "Einstellungen → Support-Chat"),
    GuideItem(icon: "shield", title: "Fernhilfe", text: "Kommst du nicht weiter, sieht der Support ImperumTV auf deinem Bildschirm und hilft dir.", path: "Einstellungen → Fernhilfe"),
    GuideItem(icon: "speed", title: "Verbindungstest", text: "Prüft Internet, Geschwindigkeit und den Server deines Anbieters.", path: "Einstellungen → Verbindungstest"),
    GuideItem(icon: "device", title: "Gerät prüfen", text: "Schaut nach Bildschirm, Ton, Leistung und Internet und wählt danach 4K oder Full HD für dich.", path: "Einstellungen → Gerät prüfen")
]

private let guideSections: [(String, String, [GuideItem])] = [
    ("Live TV", "tv", guideLive),
    ("Filme & Serien", "film", guideMovies),
    ("Bedienung", "search", guideControl),
    ("Familie & Konto", "users", guideFamily),
    ("Hilfe", "shield", guideHelp)
]

struct GuideScreen: View {
    @State private var sec = 0
    @FocusState private var focus: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ScreenTitle(text: "Was kann ImperumTV?")
            Text("Links Bereich wählen · rechts blättern").font(UI.font(24)).foregroundColor(UI.muted)
                .place(1100, 44, 570, 34, alignment: .topTrailing)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(guideSections.enumerated()), id: \.offset) { i, s in
                    CatRow(name: s.0, icon: s.1, count: s.2.count, active: sec == i, size: 28) { sec = i }
                        .remoteFocused($focus, equals: "sec\(i)")
                }
            }
            .padding(.vertical, 20).padding(.horizontal, 10)
            .place(4, 100, 416, 970)
            .focusSection()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.fixed(680), spacing: 24), GridItem(.fixed(680), spacing: 24)], alignment: .leading, spacing: 24) {
                    ForEach(guideSections[sec].2, id: \.self) { it in
                        Button {} label: {
                            HStack(alignment: .top, spacing: 20) {
                                Icon(it.icon, 34).foregroundColor(UI.text)
                                    .frame(width: 64, height: 64)
                                    .background(Circle().fill(UI.tan(0.2)))
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(it.title).font(UI.font(30, .bold)).foregroundColor(UI.gold2)
                                    Text(it.text).font(UI.font(24)).foregroundColor(UI.text).fixedSize(horizontal: false, vertical: true)
                                    HStack(spacing: 8) {
                                        Icon("pin", 20).foregroundColor(UI.gold2)
                                        Text(it.path).font(UI.font(21)).foregroundColor(UI.muted)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(24).frame(width: 680, alignment: .topLeading)
                        }
                        .buttonStyle(GoldStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 16)), normal: .white.opacity(0.05), scale: 1.02))
                    }
                }
                .padding(.vertical, 20).padding(.horizontal, 14)
            }
            .place(440, 100, 1460, 980)
            .focusSection()
        }
        .frame(width: 1920, height: 1080)
        .onChange(of: focus) { _, f in
            if let f = f, f.hasPrefix("sec"), let i = Int(f.dropFirst(3)) { sec = i }
        }
    }
}
