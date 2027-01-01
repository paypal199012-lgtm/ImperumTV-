import Foundation
#if DEBUG
// nur vorübergehend: Prüfung im Simulator
@MainActor enum TVTest2 {
    static func run(_ st: TVStore, _ rb: ResumeBook, _ e: PlayerEngine, _ nav: Nav) {
        var bad = 0, n = 0
        func ck(_ ok: Bool, _ t: String) { n += 1; if !ok { bad += 1; NSLog("PRUEF FEHLER %@", t) } }
        func w(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        let src = st.sourceName, h = Handy.shared
        Task {
            nav.reset(.home); h.start()
            let s = h.state(), c = s["can"] as? [String: Int] ?? [:]
            ck(JSONSerialization.isValidJSONObject(s), "JSON")
            NSLog("PRUEF can %@", "\(c.keys.sorted())")
            for k in ["profs", "recent", "stale", "staleAt", "color", "colorOn", "tiles", "tmax", "set", "cats", "favs"] { ck(s[k] != nil, "fehlt " + k) }
            NSLog("PRUEF live %@ cats %@ vod %@ series %@", "\(st.live.prefix(3).map { $0.id })", "\(st.liveCats.map(\.name))", "\(st.vod.prefix(3).map { $0.id })", "\(st.series.prefix(3).map { $0.id })")
            let L = st.live, a = L[0], b = L.count > 1 ? L[1] : L[0]
            // Favoriten ordnen
            st.setFavKeys(src, ["live:\(a.id)", "movie:\(st.vod[0].id)", "live:\(b.id)"])
            h.perform(["t": "order", "k": "live", "l": ["live:\(b.id)", "live:\(a.id)", "live:99999"]])
            ck(st.favKeys(src) == ["live:\(b.id)", "movie:\(st.vod[0].id)", "live:\(a.id)"], "order \(st.favKeys(src))")
            // Sender aus- und einblenden
            h.perform(["t": "hch", "k": "\(a.id)", "v": a.name, "on": 1]); ck(st.hidden.contains(src + "|\(a.id)"), "hch an")
            let cat = st.liveCats.first { $0.id == a.cat }?.name ?? ""
            h.perform(["t": "chans", "k": cat, "id": 7])
            let ch = h.short["chans"] as? [String: Any]; ck((ch?["l"] as? [[Any]])?.contains { ($0[0] as? String) == "\(a.id)" && ($0[2] as? Int) == 1 } == true, "chans")
            h.perform(["t": "hch", "k": "\(a.id)", "v": a.name, "on": 0]); ck(!st.hidden.contains(src + "|\(a.id)"), "hch aus")
            // Sender starten, Tasten
            h.perform(["t": "play", "k": "live:\(a.id)"]); await w(2)
            ck(nav.top == .player && e.item?.id == a.id, "play live \(nav.top)")
            ck((h.nowPlaying()?["kind"] as? String) == "live", "now")
            let i0 = e.index
            h.perform(["t": "key", "k": "chup"]); await w(1); ck(e.items.count < 2 || e.index != i0, "chup")
            h.perform(["t": "key", "k": "ok"]); await w(1); h.perform(["t": "key", "k": "left"]); await w(0.5); h.perform(["t": "key", "k": "right"]); await w(0.5)
            h.perform(["t": "key", "k": "back"]); await w(1); ck(nav.top != .player, "back \(nav.top)")
            h.perform(["t": "key", "k": "home"]); await w(1); ck(nav.top == .home, "home")
            h.perform(["t": "key", "k": "down"]); await w(0.7); h.perform(["t": "key", "k": "right"]); await w(0.7)
            h.perform(["t": "key", "k": "ok"]); await w(1.2); NSLog("PRUEF nach runter/rechts/OK: %@", "\(nav.top)"); ck(nav.top != .home, "OK auf der Startseite")
            NSLog("PRUEF Teil 1 FERTIG %d von %d gut", n - bad, n)
        }
    }
    static func zwei(_ st: TVStore, _ rb: ResumeBook, _ e: PlayerEngine, _ nav: Nav) {
        var bad = 0, n = 0
        func ck(_ ok: Bool, _ t: String) { n += 1; if !ok { bad += 1; NSLog("PRUEF FEHLER %@", t) } }
        func w(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
        let src = st.sourceName, h = Handy.shared, a = st.live[0], cat = st.liveCats.first { $0.id == a.cat }?.name ?? ""
        Task {
            nav.reset(.home); h.start()
            // Film starten, pausieren, spulen
            let m = st.vod[0]
            h.perform(["t": "play", "k": "movie:\(m.id)"]); await w(4)
            ck(nav.top == .player && e.kind == .movie, "play film")
            let p0 = e.playing; h.perform(["t": "key", "k": "play"]); await w(0.8); ck(e.playing != p0, "pause"); h.perform(["t": "key", "k": "play"]); await w(0.5)
            let q = e.position; h.perform(["t": "key", "k": "ff"]); await w(2); NSLog("PRUEF ff %f -> %f von %f", q, e.position, e.duration)
            h.perform(["t": "play", "k": "series:\(st.series[0].id)"]); await w(1); ck(nav.top == .seriesDetail(st.series[0]), "serie \(nav.top)")
            // Suche
            h.perform(["t": "search"]); await w(1.5); ck(nav.top == .search && HandyText.shared.open, "suche offen")
            h.perform(["t": "text", "v": "demo"]); await w(1); ck(HandyText.shared.value == "demo", "text \(HandyText.shared.value)")
            h.perform(["t": "key", "k": "home"]); await w(1); ck(!HandyText.shared.open, "suche zu")
            // Schlaf-Timer
            h.perform(["t": "sleep", "v": 45]); ck(abs((e.sleepAt?.timeIntervalSinceNow ?? 0) - 2700) < 5, "sleep"); h.perform(["t": "sleep", "v": 0]); ck(e.sleepAt == nil, "sleep aus")
            // Filmseite und Programm
            h.perform(["t": "film", "k": "movie:\(m.id)", "id": 9]); await w(1.5); ck((h.short["film"] as? [String: Any])?["id"] as? Int == 9, "film")
            h.perform(["t": "epg", "k": "now", "id": 11]); await w(2); ck((h.short["epg"] as? [String: Any])?["id"] as? Int == 11, "epg")
            ck(JSONSerialization.isValidJSONObject(h.short), "kurz JSON")
            NSLog("PRUEF epg %@", "\(h.short["epg"] ?? "-")".prefix(300).description)
            // Erinnerung
            let t = (Date().timeIntervalSince1970 + 7200).rounded() * 1000
            h.perform(["t": "rem", "k": "live:\(a.id)", "s": t, "v": "Test", "on": 1]); ck(Reminders.shared.has(a, Date(timeIntervalSince1970: t / 1000)), "rem an")
            h.perform(["t": "rem", "k": "live:\(a.id)", "s": t, "v": "Test", "on": 1]); ck(Reminders.shared.has(a, Date(timeIntervalSince1970: t / 1000)), "rem doppelt")
            h.perform(["t": "rem", "k": "live:\(a.id)", "s": t, "v": "Test", "on": 0]); ck(!Reminders.shared.has(a, Date(timeIntervalSince1970: t / 1000)), "rem aus")
            // Farbe, Startseite, Profile
            let th = Theme.currentId
            h.perform(["t": "color", "h": 210, "s": 1, "v": 1]); ck(Theme.currentId == "custom" && (h.state()["colorOn"] as? Int) == 1, "farbe"); Theme.currentId = th; rb.lookChanged()
            let own = HomeTiles.own; h.perform(["t": "tiles", "l": [HomeTiles.all[0].id]]); ck(HomeTiles.current.count <= 1, "tiles \(HomeTiles.current)"); HomeTiles.own = own
            let pl = Profiles.list; h.perform(["t": "prof", "k": "", "v": "Pruefung", "on": 0]); ck(Profiles.list.count == pl.count + 1, "profil"); Profiles.list = pl
            // Benutzung
            CatUse.note(a, st); ck(CatUse.recent.first == a.id, "recent"); ck(CatUse.stale(st).list.isEmpty, "stale erst nach 30 Tagen")
            // Kinderschutz: gemerktes Handy ohne PIN
            h.stop(); h.start(locked: true)
            let z = h.state(); ck((z["need"] as? Int) == 1 && z["favs"] == nil && z["cats"] == nil, "gesperrt")
            h.perform(["t": "hide", "k": "live:" + cat, "on": 1]); ck(st.hiddenCats.isEmpty, "gesperrt: nichts ändern")
            h.perform(["t": "pin", "v": "9x9x"]); ck((h.state()["bad"] as? Int) == 1, "PIN falsch")
            for _ in 0..<6 { h.perform(["t": "pin", "v": "0y0y"]) }; ck((h.state()["bad"] as? Int) == 5, "PIN höchstens 5")
            h.start(); ck(h.state()["favs"] != nil, "am Fernseher geöffnet: frei")
            h.stop(); st.setFavKeys(src, []); st.replaceHidden([], []); e.stop(); nav.reset(.home)
            NSLog("PRUEF Teil 2 FERTIG %d von %d gut", n - bad, n)
        }
    }
}
#endif
