import SwiftUI

// MARK: - Was hinter den Zeilen der Einstellungen steht: je Zeile ein Fenster mit Erklärung (wie auf Android)

extension SettingsScreen {
    private func onOff(_ on: Bool, _ yes: String, _ no: String, note: String = "", yesLabel: String = "An", noLabel: String = "Aus",
                       _ set: @escaping (Bool) -> Void) -> [ChoiceOption] {
        [ChoiceOption(yesLabel, sub: yes, note: note, on: on) { set(true) }, ChoiceOption(noLabel, sub: no, on: !on) { set(false) }]
    }

    private func players(_ cur: String, _ set: @escaping (String) -> Void) -> [ChoiceOption] {
        [ChoiceOption("Automatisch", sub: "Apple-Player, bei Problemen von selbst VLC", note: "empfohlen", on: cur != "apple" && cur != "vlc") { set("auto") },
         ChoiceOption("Apple-Player", sub: "Nur der Player von Apple, ohne Wechsel zu VLC", on: cur == "apple") { set("apple") },
         ChoiceOption("VLC", sub: "Hilft, wenn etwas ruckelt oder nicht startet", on: cur == "vlc") { set("vlc") }]
    }

    /// Fenster zu einer Zeile, dazu der Name der Zeile (für die Markierung danach)
    func menu(_ id: String) -> (Choice, String)? { playMenu(id) ?? lookMenu(id) }

    private func playMenu(_ id: String) -> (Choice, String)? {
        switch id {
        case "format":
            let ts = store.liveExt == "ts"
            return (Choice(icon: "sliders", title: "Live-Format", text: "Laufen deine Sender? Dann musst du hier nichts ändern.", options: [
                ChoiceOption("HLS", sub: "Passt am besten zum Apple-Player", on: !ts) { store.liveExt = "m3u8" },
                ChoiceOption("TS", sub: "Wenn viele Sender mit HLS gar nicht starten", on: ts) { store.liveExt = "ts" }
            ]), "Live-Format")
        case "live":
            return (Choice(icon: "playc", title: "Player Live TV", text: "Gilt nur für Live-Sender, ab dem nächsten Start.",
                           options: players(engine.liveEngine) { engine.liveEngine = $0 }), "Player Live TV")
        case "vod":
            return (Choice(icon: "series", title: "Player Filme & Serien", text: "Gilt für Filme und Folgen, ab dem nächsten Start.",
                           options: players(engine.vodEngine) { engine.vodEngine = $0 }), "Player Filme & Serien")
        case "merge":
            return (Choice(icon: "merge", title: "Sender zusammenfassen", text: "Viele Sender gibt es mehrmals, in HD, Full HD und 4K.",
                           options: onOff(store.mergeOn, "Jeder Sender steht nur einmal in der Liste", "HD, FHD und 4K stehen einzeln in der Liste", note: "empfohlen") { store.mergeOn = $0 }),
                    "Sender zusammenfassen")
        case "alt":
            let cur = engine.autoAlt ? engine.altWait : 0
            func o(_ s: Double, _ l: String, _ sub: String = "", _ note: String = "") -> ChoiceOption {
                ChoiceOption(l, sub: sub, note: note, on: cur == s) { engine.autoAlt = s > 0; if s > 0 { engine.altWait = s } }
            }
            let opts = [o(1, "Nach 1 s", "Springt am schnellsten", "empfohlen"), o(1.5, "Nach 1,5 s"), o(2, "Nach 2 s"),
                        o(3, "Nach 3 s", "Wartet kurze Aussetzer ab"), o(0, "Aus", "Der Sender bleibt, auch wenn er hängt")]
            return (Choice(icon: "swap", title: "Ersatzsender", text: "Hängt ein Sender, springt die App auf denselben Sender in anderer Qualität. Wie lange soll sie warten?",
                           options: opts), "Ersatzsender")
        case "buffer":
            func o(_ m: String, _ sub: String, _ note: String = "") -> ChoiceOption {
                ChoiceOption(Self.bufferName(m), sub: sub, note: note, on: engine.bufferMode == m) { engine.bufferMode = m }
            }
            return (Choice(icon: "drop", title: "Puffer", text: "So viel lädt die App, bevor das Bild startet.", options: [
                o("small", "Startet am schnellsten"), o("normal", "Schneller Start und ruhiges Bild", "empfohlen"),
                o("large", "Ruhiges Bild, startet etwas später", "bei schwachem Internet")
            ]), "Puffer")
        case "next":
            return (Choice(icon: "next", title: "Nächste Folge", text: "Was passiert, wenn eine Folge zu Ende ist?",
                           options: onOff(autoNext, "Die nächste Folge startet nach 10 Sekunden von selbst", "Es startet nichts von selbst", yesLabel: "An · 10 s") { autoNext = $0 }),
                    "Nächste Folge")
        case "intro":
            return (Choice(icon: "ff", title: "Intro überspringen", text: "Am Anfang einer Folge erscheint kurz ein Knopf zum Überspringen.",
                           options: onOff(introBtn, "Der Knopf steht kurz nach dem Start im Bild", "Es erscheint kein Knopf") { introBtn = $0 }), "Intro überspringen")
        case "swipe":
            return (Choice(icon: "full", title: "Vollbild: Wischen", text: "Was soll leichtes Wischen auf der Fernbedienung beim Schauen tun?", options: [
                ChoiceOption("Aus · nur Drücken", sub: "Umschalten und Spulen nur mit einem richtigen Druck", note: "empfohlen", on: clickZap) { clickZap = true; TVRemote.clickOnly = true },
                ChoiceOption("Schaltet um", sub: "Schon leichtes Wischen wechselt den Sender", on: !clickZap) { clickZap = false; TVRemote.clickOnly = false }
            ]), "Vollbild: Wischen")
        case "sleep":
            func o(_ m: Int) -> ChoiceOption {
                let f = DateFormatter(); f.dateFormat = "HH:mm"
                return ChoiceOption("\(m) Min", sub: "bis " + f.string(from: Date().addingTimeInterval(Double(m) * 60))) { engine.sleepAt = Date().addingTimeInterval(Double(m) * 60) }
            }
            let left = engine.sleepAt.map { max(1, Int($0.timeIntervalSinceNow / 60)) }
            return (Choice(icon: "moon", title: "Schlaf-Timer", text: left.map { "Läuft noch \($0) Minuten." } ?? "Danach hält die App an und geht zur Startseite.",
                           options: [15, 30, 45, 60, 90, 120].map { o($0) }, columns: 3,
                           wide: left == nil ? [] : [ChoiceOption("Ausschalten") { engine.sleepAt = nil }]), "Schlaf-Timer")
        default: return nil
        }
    }

    private func lookMenu(_ id: String) -> (Choice, String)? {
        switch id {
        case "genres":
            return (Choice(icon: "tag", title: "Genres sammeln", text: "Damit du Filme und Serien nach Genre ansehen kannst.",
                           options: onOff(genres.on, "Die App ergänzt fehlende Genres nach und nach", "Es werden keine weiteren Genres geladen", note: "empfohlen") { genres.on = $0 }),
                    "Genres sammeln")
        case "dups":
            let m = MovieDups.shared.mode
            func o(_ x: MovieDups.Mode, _ l: String, _ sub: String, _ note: String = "") -> ChoiceOption {
                ChoiceOption(l, sub: sub, note: note, on: m == x) { MovieDups.shared.mode = x; store.objectWillChange.send() }
            }
            return (Choice(icon: "copy", title: "Doppelte Filme & Serien", text: "Denselben Film gibt es oft in mehreren Fassungen, zum Beispiel 4K oder Englisch.", options: [
                o(.ask, "Eine Kachel, du wählst", "Beim Öffnen fragt die App nach der Fassung", "empfohlen"),
                o(.auto, "Eine Kachel, beste zuerst", "Startet sofort in der besten Fassung"),
                o(.off, "Alle einzeln zeigen", "Jede Fassung hat ihre eigene Kachel")
            ]), "Doppelte Filme & Serien")
        case "theme":
            let cur = Theme.currentId
            func set(_ t: String) {
                nav.lastFocus["settings"] = "Farbthema"           // die Oberfläche wird neu gezeichnet
                Theme.currentId = t; theme = t
                resume.lookChanged()
            }
            return (Choice(icon: "paint", title: "Farbthema", text: "Farbe der Oberfläche auf diesem Gerät. Senderlogos, Cover und das Bild bleiben unverändert.",
                           options: Theme.all.map { t in ChoiceOption(t.name, on: cur == t.id) { set(t.id) } }, columns: 4,
                           wide: [ChoiceOption("Eigene Farbe …", on: cur == "custom") { if Theme.currentId != "custom" { set("custom") }; nav.push(.ownColor) }]), "Farbthema")
        case "clock":
            return (Choice(icon: "clock", title: "Uhrzeit oben rechts", text: "So steht die Uhr auf dem Bildschirm.", options: [
                ChoiceOption("Mit Sekunden", sub: "20:15:30", on: clock == "sec") { clock = "sec" },
                ChoiceOption("Ohne Sekunden", sub: "20:15", on: clock == "min") { clock = "min" },
                ChoiceOption("Aus", sub: "Es wird keine Uhr gezeigt", on: clock == "off") { clock = "off" }
            ]), "Uhrzeit oben rechts")
        case "netq":
            return (Choice(icon: "bars", title: "Verbindungsanzeige", text: "Zeigt beim Schauen, wie gut deine Verbindung ist.", options: [
                ChoiceOption("Immer", sub: "Erscheint mit der Leiste im Player", on: netq == "always") { netq = "always" },
                ChoiceOption("Nur bei Problemen", sub: "Erscheint erst, wenn es hakt", on: netq == "problems") { netq = "problems" },
                ChoiceOption("Aus", sub: "Wird nicht gezeigt", on: netq == "off") { netq = "off" }
            ]), "Verbindungsanzeige")
        case "delres":
            return (Choice(icon: "resume", title: "Weiterschauen löschen?", text: "Alle gemerkten Stellen und „Gesehen“ verschwinden, auch auf deinen anderen Geräten mit derselben Liste.", options: [
                ChoiceOption("Alles löschen") { resume.clearAll(); show("Weiterschauen und Gesehen gelöscht") }
            ]), "Weiterschauen löschen")
        case "delfav":
            return (Choice(icon: "star", title: "Favoriten löschen?", text: "Alle Favoriten verschwinden, auch auf deinen anderen Geräten mit derselben Liste.", options: [
                ChoiceOption("Alle löschen") { store.clearFavorites(); show("Favoriten gelöscht") }
            ]), "Favoriten löschen")
        default: return nil
        }
    }
}
