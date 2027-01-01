import Foundation
import CryptoKit

// MARK: - Favoriten und Ausgeblendetes auf allen Geräten gleich halten
// Gleiche Regeln und gleiches Format wie FavSync und PrefSync in app.js (Android, iPhone, LG, Windows):
// { keys, add, del, ord } je Zugangsdaten, die jeweils neuere Änderung gewinnt. Eigene Änderungen erkennt die App am Vergleich
// mit dem zuletzt abgeglichenen Stand („last“). Nur das Hauptprofil, nur Listen mit Zugangsdaten.

@MainActor
final class ListSync {
    static let shared = ListSync()
    weak var store: TVStore?
    private var busy = false
    private var last = Date.distantPast
    private var task: Task<Void, Never>?
    private var markTask: Task<Void, Never>?
    private var again = false
    private var applying = false

    struct Meta: Codable {
        var add: [String: Double] = [:]
        var del: [String: Double] = [:]
        var ord: Double = 0
        var last: [String]?
        var rev: Int = -1
    }
    struct Bag {
        var keys: [String] = []
        var add: [String: Double] = [:]
        var del: [String: Double] = [:]
        var ord: Double = 0
        var nm: [String: String] = [:]
    }

    // Als Datei, nicht in den Einstellungen: dort erlaubt das Apple TV insgesamt nur 500 KB
    private func metaFile(_ kind: String, _ src: String) -> URL? {
        let h = SHA256.hash(data: Data((kind + "|" + src).utf8)).prefix(10).map { String(format: "%02x", $0) }.joined()
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("abgleich-" + h + ".json")
    }
    private func load(_ kind: String, _ src: String) -> Meta {
        guard let f = metaFile(kind, src), let d = try? Data(contentsOf: f), let m = try? JSONDecoder().decode(Meta.self, from: d) else { return Meta() }
        return m
    }
    private func save(_ m: Meta, _ kind: String, _ src: String) {
        if let f = metaFile(kind, src), let d = try? JSONEncoder().encode(m) { try? d.write(to: f, options: .atomic) }
    }
    private static func now() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }
    private static func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }

    /// Hier wurde etwas geändert: kurz danach abgleichen
    func changed() {
        if applying { return }
        soon(force: true, delay: 3)
        // Uhrzeit gleich festhalten, auch ohne Internet: sonst gälte eine alte Änderung beim nächsten Abgleich als die neueste
        markTask?.cancel()
        markTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self = self, !self.busy, Profiles.currentId == "p0", let src = self.store?.syncAccount?.source else { return }
            _ = self.local("fav", src); _ = self.local("prefs", src)
        }
    }

    /// Start, Startseite, App wieder vorn (ohne force höchstens einmal pro Minute)
    func soon(force: Bool = false, delay: Double = 1.5) {
        if !force && Date().timeIntervalSince(last) < 60 { return }
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            await self?.run()
        }
    }

    func run() async {
        if busy { again = true; return }                 // läuft gerade: gleich danach noch einmal
        guard Profiles.currentId == "p0", let st = store, let host = st.syncAccount else { return }
        busy = true; last = Date()
        await sync("fav", host.acc, host.source)
        await sync("prefs", host.acc, host.source)
        busy = false
        if again { again = false; soon(force: true, delay: 3) }
    }

    // MARK: Zusammenführen (wie FavSync.merge)

    static func merge(_ L: Bag, _ R: Bag) -> Bag {
        var add: [String: Double] = [:], del: [String: Double] = [:]
        for x in [L, R] {
            for (k, v) in x.add where v > (add[k] ?? 0) { add[k] = v }
            for (k, v) in x.del where v > (del[k] ?? 0) { del[k] = v }
        }
        func on(_ k: String) -> Bool { (add[k] ?? 0) > (del[k] ?? 0) }
        let rFirst = R.ord > L.ord
        let first = rFirst ? R : L, second = rFirst ? L : R
        var keys: [String] = [], seen: Set<String> = []
        for k in first.keys + second.keys + add.keys.sorted() where !seen.contains(k) && on(k) { seen.insert(k); keys.append(k) }
        var M = Bag()
        M.keys = keys
        for k in keys { M.add[k] = add[k] }
        let gone = del.filter { !on($0.key) }.sorted { $0.value > $1.value }.prefix(800)
        for (k, v) in gone { M.del[k] = v }
        M.ord = max(L.ord, R.ord)
        return M
    }

    func local(_ kind: String, _ src: String) -> (Bag, Meta) {
        guard let st = store else { return (Bag(), Meta()) }
        var m = load(kind, src)
        let keys = kind == "fav" ? st.favKeys(src) : st.hiddenKeys(src)
        let have = Set(keys), t = Self.now()
        if let old = m.last {
            let was = Set(old)
            for k in old where !have.contains(k) { m.del[k] = t; m.add[k] = nil }
            for k in keys where !was.contains(k) { m.add[k] = t; m.del[k] = nil }
            if kind == "fav", old.filter({ have.contains($0) }) != keys.filter({ was.contains($0) }) { m.ord = t }   // nur die Reihenfolge geändert
        }
        for k in keys where m.add[k] == nil { m.add[k] = 1 }
        m.last = keys
        save(m, kind, src)
        var b = Bag()
        b.keys = keys; b.add = m.add; b.del = m.del; b.ord = m.ord
        if kind == "prefs" {
            let names = Dictionary(st.live.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            for k in keys where k.hasPrefix("s:") { if let id = Int(k.dropFirst(2)), let n = names[id] { b.nm[String(id)] = String(n.prefix(80)) } }
        }
        return (b, m)
    }

    static func bag(_ o: [String: Any]) -> Bag {
        var b = Bag()
        b.keys = (o["keys"] as? [String]) ?? []
        for (k, v) in (o["add"] as? [String: Any]) ?? [:] { b.add[k] = num(v) }
        for (k, v) in (o["del"] as? [String: Any]) ?? [:] { b.del[k] = num(v) }
        b.ord = num(o["ord"])
        for (k, v) in (o["nm"] as? [String: Any]) ?? [:] { if let s = v as? String { b.nm[k] = s } }
        return b
    }
    private static func json(_ b: Bag, names: Bool) -> [String: Any] {
        var o: [String: Any] = ["keys": b.keys, "add": b.add.mapValues { Int64($0) }, "del": b.del.mapValues { Int64($0) }, "ord": Int64(b.ord)]
        if names { o["nm"] = b.nm }
        return o
    }
    private func rpc(_ name: String, _ body: [String: Any]) async -> [String: Any]? {
        guard let d = try? await RemoteAPI.rpc(name, body) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    private func sync(_ kind: String, _ acc: String, _ src: String, tries: Int = 0) async {
        let ids = DeviceIdentity.load()
        let base: [String: Any] = ["p_mac": ids.mac, "p_key": ids.key, "p_acc": acc]
        let fav = kind == "fav"
        let r: [String: Any]?
        if fav { r = await rpc("fav_get", base) }
        else { r = await rpc("sync_get", base.merging(["p_kind": kind, "p_have": -1]) { a, _ in a }) }
        guard let r = r, (r["ok"] as? Bool) != false, let st = store, st.syncAccount?.source == src, Profiles.currentId == "p0" else { return }
        let rev = Int(Self.num(r["rev"]))
        let raw = r["data"] as? [String: Any]
        let R = raw.map(Self.bag) ?? Bag()
        let (L, _) = local(kind, src)
        var M = Self.merge(L, R)
        if M.keys.count > 6000 { M.keys = Array(M.keys.prefix(6000)) }
        if !fav {
            for k in M.keys where k.hasPrefix("s:") { let id = String(k.dropFirst(2)); M.nm[id] = L.nm[id] ?? R.nm[id] ?? "" }
        }
        applying = true
        if fav { st.setFavKeys(src, M.keys) } else { st.setHiddenKeys(src, M.keys) }
        applying = false
        var m = Meta()
        m.add = M.add; m.del = M.del; m.ord = M.ord; m.last = M.keys; m.rev = rev
        save(m, kind, src)
        let same = raw != nil && (fav ? M.keys == R.keys : Set(M.keys) == Set(R.keys)) && M.del == R.del
            && M.add.allSatisfy { R.add[$0.key] == $0.value }          // auch nur neuere Uhrzeiten müssen hoch
        if same || (raw == nil && M.keys.isEmpty && M.del.isEmpty) { return }
        var put = base
        put["p_data"] = Self.json(M, names: !fav); put["p_rev"] = rev
        if !fav { put["p_kind"] = kind }
        let w = await rpc(fav ? "fav_put" : "sync_put", put)
        if (w?["conflict"] as? Bool) == true && tries < 3 {
            try? await Task.sleep(nanoseconds: 400_000_000)
            await sync(kind, acc, src, tries: tries + 1)
        }
    }
}

// MARK: - Zugriff auf Favoriten und Ausgeblendetes im Format der anderen Geräte

extension TVStore {
    private static let orderKey = "tv.favOrder"
    private func savedOrder(_ src: String) -> [String] {
        (UserDefaults.standard.dictionary(forKey: Self.orderKey) as? [String: [String]])?[src] ?? []
    }
    private func saveOrder(_ src: String, _ keys: [String]) {
        var d = (UserDefaults.standard.dictionary(forKey: Self.orderKey) as? [String: [String]]) ?? [:]
        d[src] = keys
        UserDefaults.standard.set(d, forKey: Self.orderKey)
    }

    /// Favoriten dieser Liste in der eigenen Reihenfolge („live:123“, „movie:45“); neue hinten
    func favKeys(_ src: String) -> [String] {
        let pre = src + "|"
        let have = Set(favorites.filter { $0.hasPrefix(pre) }.map { String($0.dropFirst(pre.count)) })
        let first = savedOrder(src).filter { have.contains($0) }
        let known = Set(first)
        let rest = have.subtracting(known)
        if rest.isEmpty { return first }
        // noch ohne eigenen Platz: so, wie sie in der Liste des Anbieters stehen
        var order: [String] = []
        if src == sourceName {
            for (kind, list) in [(MediaKind.live, live), (.movie, vod), (.series, series)] where rest.contains(where: { $0.hasPrefix(kind.rawValue + ":") }) {
                for it in list { let k = kind.rawValue + ":" + String(it.id); if rest.contains(k) { order.append(k) } }
            }
        }
        let found = Set(order)
        var seen: Set<String> = []
        return first + order.filter { seen.insert($0).inserted } + rest.subtracting(found).sorted()
    }
    func setFavKeys(_ src: String, _ keys: [String]) {
        let pre = src + "|"
        saveOrder(src, keys)
        favOrderGen += 1
        let next = favorites.filter { !$0.hasPrefix(pre) }.union(keys.map { pre + $0 })
        if next != favorites { replaceFavorites(next) }
    }
    /// Favorit direkt hinter „after“ setzen (nil = ganz nach vorn)
    func moveFav(_ key: String, after: String?) {
        let src = sourceName
        var k = favKeys(src).filter { $0 != key }
        let at = after.flatMap { k.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        k.insert(key, at: at)
        setFavKeys(src, k)
        ListSync.shared.changed()
    }
    /// Platz jedes Favoriten (für die Sortierung der Listen)
    func favRank(_ kind: MediaKind) -> [Int: Int] {
        var r: [Int: Int] = [:]
        let pre = kind.rawValue + ":"
        for (i, k) in savedOrder(sourceName).enumerated() where k.hasPrefix(pre) { if let id = Int(k.dropFirst(pre.count)) { r[id] = i } }
        return r
    }

    /// Ausgeblendetes dieser Liste: „c:live:Nachrichten“ (Kategorie) und „s:123“ (Sender)
    func hiddenKeys(_ src: String) -> [String] {
        let pre = src + "|"
        return hiddenCats.sorted().map { "c:" + $0 } + hidden.filter { $0.hasPrefix(pre) }.map { "s:" + $0.dropFirst(pre.count) }.sorted()
    }
    func setHiddenKeys(_ src: String, _ keys: [String]) {
        guard Set(keys) != Set(hiddenKeys(src)) else { return }
        let pre = src + "|"
        let cats = Set(keys.filter { $0.hasPrefix("c:") }.map { String($0.dropFirst(2)) })
        let chans = Set(keys.filter { $0.hasPrefix("s:") }.map { pre + $0.dropFirst(2) })
        replaceHidden(chans.union(hidden.filter { !$0.hasPrefix(pre) }), cats)
    }
}
