import SwiftUI
import UIKit
import WebKit
import AVFoundation
import AVKit
import CoreImage
import VideoToolbox
import MobileVLCKit
import StoreKit

// =====================================================================
// ImperumTV fürs iPhone mit derselben Oberfläche wie Android/Fire TV:
// Die Oberfläche (app.js, style.css) läuft in einer WKWebView, darunter liegt der Player (AVPlayer oder VLC).
// Die Oberfläche spricht über window.AndroidBridge mit der App – hier nachgebaut (siehe bridgeScript).
// =====================================================================

struct WebRootView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> WebAppController { WebAppController() }
    func updateUIViewController(_ vc: WebAppController, context: Context) {}
}

/// Hält die WebView nicht fest (sonst gibt es nie frei)
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        target?.userContentController(c, didReceive: m)
    }
}

final class WebAppController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate {
    private var airPicker: AVRoutePickerView?
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    private let playerHost = UIView()
    private var web: WKWebView!
    private let scheme = AppScheme()
    private lazy var player = NativePlayer(host: playerHost)
    private var multi: MultiPlayer?
    private var stateTimer: Timer?
    private var lastState = ""

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { ProcessInfo.processInfo.isiOSAppOnMac ? .all : .landscape }

    /// Mac (iPad-App auf dem Mac): einmal beim Start ein breites 16:9-Fenster statt des iPad-Formats, kleinste Größe festlegen
    private var macSized = false
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Fensterfläche, die die App nicht bedeckt (z. B. unter der Titelleiste im Vollbild), schwarz statt grau
        view.window?.backgroundColor = .black
        view.superview?.backgroundColor = .black
        guard ProcessInfo.processInfo.isiOSAppOnMac, !macSized, let scene = view.window?.windowScene else { return }
        macSized = true
        scene.sizeRestrictions?.minimumSize = CGSize(width: 640, height: 360)
        scene.sizeRestrictions?.maximumSize = CGSize(width: 10000, height: 10000)
        if #available(iOS 16.0, *) {
            let screen = scene.screen.bounds.size
            let w = min(1600, max(960, screen.width * 0.8)), h = (w * 9 / 16).rounded()
            let frame = CGRect(x: ((screen.width - w) / 2).rounded(), y: ((screen.height - h) / 2).rounded(), width: w, height: h)
            scene.requestGeometryUpdate(.Mac(systemFrame: frame)) { err in NSLog("[ImperumTV-Web] Mac-Fenster: %@", err.localizedDescription) }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        playerHost.backgroundColor = .black
        playerHost.isUserInteractionEnabled = false
        playerHost.isHidden = true
        view.addSubview(playerHost)

        let cfg = WKWebViewConfiguration()
        cfg.setURLSchemeHandler(scheme, forURLScheme: AppScheme.name)
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let ucc = cfg.userContentController
        ucc.add(WeakHandler(self), name: "ab")
        ucc.addUserScript(WKUserScript(source: bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        #if DEBUG
        // Simulator-Test (IMPTV_TEST=1): mit der Demo-Liste starten
        if ProcessInfo.processInfo.environment["IMPTV_TEST"] == "1" {
            ucc.addUserScript(WKUserScript(source: """
            try { localStorage.setItem('imptv.playlistId', JSON.stringify('demo'));
              localStorage.setItem('imptv.account', JSON.stringify({ server: 'demo://imperumtv', username: 'demo', password: 'demo', demo: true }));
              localStorage.setItem('imptv.license', JSON.stringify({ activated: true, checked: Date.now() })); } catch (e) {}
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        #endif

        web = WKWebView(frame: view.bounds, configuration: cfg)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        // Fläche unterhalb der Seite: sonst hellgrau (fiel auf dem Mac als grauer Balken unten auf)
        if #available(iOS 15.0, *) { web.underPageBackgroundColor = .clear }
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        // Mac mit Maus: sonst zeigt macOS unten eine graue Bildlaufleiste (der „graue Balken“)
        web.scrollView.showsHorizontalScrollIndicator = false
        web.scrollView.showsVerticalScrollIndicator = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = self
        web.uiDelegate = self
        web.customUserAgent = "ImperumTV/1.0 (iPhone; iOS " + UIDevice.current.systemVersion + ")"
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if #available(iOS 16.4, *) { web.isInspectable = true }
        view.addSubview(web)

        // iPhone hat keine Zurück-Taste: vom linken Rand wischen = Zurück (wie die Zurück-Taste auf Android/Fire TV)
        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeBack(_:)))
        edge.edges = .left
        edge.delegate = self
        view.addGestureRecognizer(edge)   // am Bildschirmrand (neben der Oberfläche)

        // Mitlesen fürs „Gemeinsam schauen“ gilt nur, solange eine Runde läuft: blieb der Schalter an (App dabei beendet), erzwang er dauerhaft VLC
        SyncTap.enabled = false
        player.emit = { [weak self] name, value in self?.emit(name, value) }
        web.load(URLRequest(url: URL(string: AppScheme.name + "://app/index.html")!))

        stateTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.pushState() }
        #if DEBUG
        // Simulator-Test: nach 15 s den Zustand ins Protokoll und ein Foto der Oberfläche in „Dokumente“
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.debugSnapshot() }
        if ProcessInfo.processInfo.environment["IMPTV_TEST"] == "1" {
            // Demo-Filme und -Sender nacheinander abspielen (Skript legt der Simulator-Workflow nach www/demo-test.js)
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                let f = Bundle.main.bundleURL.appendingPathComponent("www/demo-test.js")
                guard let code = try? String(contentsOf: f, encoding: .utf8) else { NSLog("[ImperumTV-Web] TEST: kein Testskript"); return }
                self?.web.evaluateJavaScript(code) { r, e in NSLog("[ImperumTV-Web] TEST start: %@ %@", "\(r ?? "")", e?.localizedDescription ?? "") }
            }
        }
        #endif

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(toBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(toForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(audioInterrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(audioRouteChanged), name: AVAudioSession.routeChangeNotification, object: nil)
        Self.videoSession()
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        web.frame = contentArea
        player.relayout(in: contentArea, full: view.bounds)
        multi?.relayout(in: contentArea)
        macViewport()
    }

    /// Mac: Die Oberfläche ist für 1920 Pixel Breite gebaut (fester Viewport). Beim Ziehen des Fensters skaliert der Mac
    /// das aber nicht mit – Inhalt bliebe klein oder würde riesig. Deshalb dort die echte Fenstergröße melden;
    /// app.js rechnet die Oberfläche dann selbst passend (wie am PC).
    private var macVPWidth: CGFloat = 0
    private func macViewport(force: Bool = false) {
        guard ProcessInfo.processInfo.isiOSAppOnMac, web != nil else { return }
        let w = web.bounds.width.rounded()
        guard w > 100, force || w != macVPWidth else { return }
        macVPWidth = w
        js("(function(){var m=document.querySelector('meta[name=viewport]');if(m)m.setAttribute('content','width=\(safeInt(w)), initial-scale=1, maximum-scale=1, user-scalable=no');try{window.dispatchEvent(new Event('resize'));}catch(e){}})()")
        // nach dem Umstellen noch einmal nachmessen lassen (Fenster-Animation)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.js("try{window.dispatchEvent(new Event('resize'))}catch(e){}") }
    }

    /// Mac: Mauszeiger ausblenden, bis die Maus wieder bewegt wird (die Oberfläche meldet sich, wenn er beim Schauen 3 s ruht).
    /// macOS blendet ihn beim ersten Bewegen selbst wieder ein – kein Gegenstück nötig, er kann nicht verschwunden bleiben.
    /// NSCursor gehört zu AppKit: in der iPad-App nur zur Laufzeit erreichbar, auf iPhone/iPad gibt es die Klasse nicht.
    private func hideMacPointer() {
        guard ProcessInfo.processInfo.isiOSAppOnMac, UIApplication.shared.applicationState == .active,
              let cursor: AnyClass = NSClassFromString("NSCursor") else { return }
        let sel = NSSelectorFromString("setHiddenUntilMouseMoves:")
        guard let m = class_getClassMethod(cursor, sel) else { return }
        typealias Fn = @convention(c) (AnyClass, Selector, ObjCBool) -> Void
        unsafeBitCast(method_getImplementation(m), to: Fn.self)(cursor, sel, true)
    }

    /// Fläche für die Oberfläche: links/rechts nicht unter die Notch bzw. die runden Ecken
    private var contentArea: CGRect {
        let i = view.safeAreaInsets
        let side = max(i.left, i.right)
        return view.bounds.insetBy(dx: side, dy: 0)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        view.setNeedsLayout()
    }

    private func debugSnapshot() {
        NSLog("[ImperumTV-Web] Ansicht: view=%@ web=%@ hidden=%d alpha=%f", "\(view.bounds)", "\(web.frame)", web.isHidden ? 1 : 0, web.alpha)
        web.evaluateJavaScript("[document.body.className, (document.getElementById('app')||{}).innerHTML ? document.getElementById('app').innerHTML.length : -1, getComputedStyle(document.body).backgroundColor, (document.getElementById('stage')||{}).style ? document.getElementById('stage').style.transform : '', (document.getElementById('loader')||{}).className, document.title].join(' | ')") { r, e in
            NSLog("[ImperumTV-Web] Zustand: %@ %@", "\(r ?? "")", "\(e?.localizedDescription ?? "")")
        }
        web.takeSnapshot(with: nil) { img, err in
            if let d = img?.pngData(), let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                try? d.write(to: dir.appendingPathComponent("web.png"))
                NSLog("[ImperumTV-Web] Foto gespeichert %d Bytes", d.count)
            } else { NSLog("[ImperumTV-Web] Foto fehlgeschlagen %@", err?.localizedDescription ?? "") }
        }
    }

    #if DEBUG
    /// Simulator-Test: Bild der ganzen Ansicht in „Dokumente“
    private func debugShot(_ name: String) {
        let r = UIGraphicsImageRenderer(bounds: view.bounds)
        let img = r.image { _ in view.drawHierarchy(in: view.bounds, afterScreenUpdates: true) }
        if let d = img.pngData(), let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            try? d.write(to: dir.appendingPathComponent(name + ".png"))
        }
    }
    #endif

    @objc private func edgeBack(_ g: UIScreenEdgePanGestureRecognizer) {
        guard g.state == .ended else { return }
        let dx = g.translation(in: view).x
        if dx > 40 { js("window.__androidKey && window.__androidKey(10009, false, 0, 0)") }
    }

    /// AirPlay läuft auf dem Fernseher: iPhone sperren oder die App wechseln hält das Bild dort nicht an
    private var airplayKept = false
    @objc private func toBackground() {
        if player.onAirPlay { airplayKept = true; return }
        js("window.__androidLifecycle && window.__androidLifecycle('hidden')")
    }
    @objc private func toForeground() {
        js("window.__abSet && window.__abSet({ tz: \(TimeZone.current.secondsFromGMT() / 60) })")
        multi?.resumeAll()
        if airplayKept {
            airplayKept = false
            if player.isActive { return }                 // lief die ganze Zeit weiter: nicht neu öffnen
        }
        js("window.__androidLifecycle && window.__androidLifecycle('visible')")
    }

    /// Anruf, Siri, Wecker: danach weiterspielen, wenn es vorher lief
    private var cutOff = false
    @objc private func audioInterrupted(_ n: Notification) {
        let type = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
        let opt = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if type == .began { self.cutOff = self.player.pauseForInterruption() }
            else if type == .ended {
                try? AVAudioSession.sharedInstance().setActive(true)
                if self.cutOff && opt.contains(.shouldResume) { self.player.resumeAfterInterruption() }
                self.cutOff = false
            }
        }
    }

    /// „Langes Video“: iOS bietet Fernseher dann als Bild-Ziel an und nicht nur als Lautsprecher (wie Apples eigene Video-Apps)
    static func videoSession() {
        let a = AVAudioSession.sharedInstance()
        if !ProcessInfo.processInfo.isiOSAppOnMac, (try? a.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo, options: [])) != nil { return }
        try? a.setCategory(.playback, mode: .moviePlayback)
    }

    /// AirPlay ein- oder ausgeschaltet (auch übers Kontrollzentrum). VLC kann per AirPlay nur Ton schicken:
    /// kurz warten (beim Spiegeln des Bildschirms meldet iOS das erst danach), dann öffnet die Oberfläche mit dem Apple-Player neu.
    private var routeWork: DispatchWorkItem?
    @objc private func audioRouteChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.routeWork?.cancel()
            let w = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                let was = self.player.airVideo
                self.player.updateAir()
                if self.player.airVideo && !was { if self.player.vlcOnAir { self.emit("airroute", nil) } else { self.player.airCheck() } }
            }
            self.routeWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: w)
        }
    }

    // ---------- Oberfläche ↔ App ----------

    private func js(_ code: String) { web?.evaluateJavaScript(code, completionHandler: nil) }

    private func emit(_ name: String, _ value: Any?) {
        #if DEBUG
        if name != "time" { NSLog("[ImperumTV-Web] Player-Ereignis: %@ %@", name, "\(value ?? "")") }
        #endif
        var v = "null"
        if let b = value as? Bool { v = b ? "true" : "false" }
        else if let d = value as? Double { v = String(d) }
        else if let i = value as? Int { v = String(i) }
        else if let s = value as? String { v = Self.jsString(s) }
        js("window.__androidPlayerEvent && window.__androidPlayerEvent('\(name)', \(v))")
    }

    static func jsString(_ s: String) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]), let t = String(data: d, encoding: .utf8) else { return "\"\"" }
        return String(t.dropFirst().dropLast())
    }

    /// Mac: solange etwas läuft, weder Bildschirm noch Mac von selbst schlafen lassen. isIdleTimerDisabled wirkt dort nicht, und nur
    /// Apples Player hält den Bildschirm selbst wach – VLC nicht. Erst 20 s nach dem Ende bzw. bei Pause wieder freigeben (Umschalten).
    private var awakeToken: NSObjectProtocol?
    private var awakeLast = Date.distantPast
    private func macStayAwake(_ playing: Bool) {
        guard ProcessInfo.processInfo.isiOSAppOnMac else { return }
        if playing {
            awakeLast = Date()
            if awakeToken == nil {
                awakeToken = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "ImperumTV: Wiedergabe")
            }
        } else if let t = awakeToken, Date().timeIntervalSince(awakeLast) > 20 {
            ProcessInfo.processInfo.endActivity(t)
            awakeToken = nil
        }
    }

    /// Werte, die die Oberfläche jederzeit sofort abfragen darf (isPlaying, Position, Spuren …)
    private func pushState() {
        let s = player.state()
        macStayAwake((s["playing"] as? Bool) == true || multi != nil)
        guard let d = try? JSONSerialization.data(withJSONObject: s), let t = String(data: d, encoding: .utf8), t != lastState else { return }
        lastState = t
        js("window.__abSet && window.__abSet(\(t))")
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let m = body["m"] as? String else { return }
        let a = body["a"] as? [Any] ?? []
        func d(_ i: Int) -> Double { (a.count > i ? (a[i] as? NSNumber)?.doubleValue : nil) ?? 0 }
        func s(_ i: Int) -> String { a.count > i ? "\(a[i])" : "" }
        switch m {
        case "open": lastOpenURL = s(0); player.open(s(0), CGRect(x: d(1), y: d(2), width: d(3), height: d(4)), in: contentArea, full: view.bounds)
        case "setRect": player.place(CGRect(x: d(0), y: d(1), width: d(2), height: d(3)), in: contentArea, full: view.bounds)
        case "stop": lastOpenURL = ""; player.stop()
        case "setResume": resumeJSON = s(0)
        case "toggle": player.toggle()
        case "setResize": player.setResize(s(0))
        case "seekTo": player.seekTo(d(0))
        case "seekBy": player.seekBy(d(0))
        case "selectTrack": player.selectTrack(s(0), safeInt(d(1)))
        case "setAudioLangs": player.audioLangs = s(0).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        case "epgSync":
            // Programm (XMLTV) laden und auf dem Gerät speichern – Antwort an die Oberfläche wie bei Android
            EpgStore.shared.sync(url: s(0), account: s(1), ids: s(2)) { [weak self] state, info in
                if state == "done" { self?.js("window.__iosEpgLoaded && window.__iosEpgLoaded(" + info + ")") }
                else { self?.js("window.__iosEpgFailed && window.__iosEpgFailed(" + info + ")") }
            }
        case "setBuffer": UserDefaults.standard.set(s(0), forKey: "web.buffer")
        case "setLiveEngine": UserDefaults.standard.set(["vlc", "apple"].contains(s(0)) ? s(0) : "exo", forKey: "web.liveEngine")
        case "setVodEngine": UserDefaults.standard.set(["vlc", "apple"].contains(s(0)) ? s(0) : "exo", forKey: "web.vodEngine")
        case "setNextEngine": player.forceVLCNext = s(0) == "vlc"; player.forceAVNext = s(0) == "apple"
        case "setPtsProbe": SyncTap.enabled = (a.first as? Bool) ?? false; if SyncTap.enabled { SyncTap.shared.prewarm() } else { SyncTap.shared.stop() }
        case "videoFrame":
            player.grabFrame(width: safeInt(d(0)), quality: safeInt(d(1))) { [weak self] b64 in
                self?.js("window.__helpFrame && window.__helpFrame(" + Self.jsString(b64 ?? "") + ")")
            }
        case "keepAwake": UIApplication.shared.isIdleTimerDisabled = (a.first as? Bool) ?? true
        case "hidePointer": hideMacPointer()
        // Bitte um Sterne im App Store: Fenster von Apple. Ob es erscheint, entscheidet Apple (höchstens dreimal im Jahr).
        case "requestReview":
            if let sc = view.window?.windowScene, sc.activationState == .foregroundActive { StoreKit.AppStore.requestReview(in: sc) }   // „StoreKit.“: AppStore heißt hier auch unsere eigene Klasse
        case "openUrl": if let u = URL(string: s(0)) { UIApplication.shared.open(u) }
        case "liveCatchUp": player.catchUpLive()
        case "setVolume": player.setVolume(Float(max(0, min(1, d(0)))))
        case "setSpeed": player.setSpeed(Float(max(0.5, min(1.5, d(0)))))
        case "syncJump": player.syncJump(d(0))
        // TEST „Auf Fernseher“ (DLNA)
        case "castScan":
            TvCast.shared.scan(ip: s(0)) { [weak self] list in
                let arr = list.map { ["id": $0.id, "name": $0.name] }
                let t = (try? JSONSerialization.data(withJSONObject: arr)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
                self?.emit("castDevices", t)
            }
        case "castPlay":
            TvCast.shared.play(id: s(0), url: s(1), title: s(2)) { [weak self] ok, msg in
                let t = (try? JSONSerialization.data(withJSONObject: ["ok": ok, "msg": msg])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                self?.emit("castResult", t)
            }
        case "castStop": TvCast.shared.stop(id: s(0))
        // AirPlay-Auswahl von Apple öffnen (Smart-TVs mit AirPlay, Apple TV) – der AVPlayer schickt das Bild dann dorthin
        case "airplayPrep": player.airPrepUntil = Date().addingTimeInterval(45)
        case "airplayPick":
            player.airPrepUntil = Date().addingTimeInterval(45)
            airPicker?.removeFromSuperview()
            let rp = AVRoutePickerView(frame: CGRect(x: view.bounds.midX - 22, y: view.bounds.maxY - 120, width: 44, height: 44))
            rp.prioritizesVideoDevices = true
            rp.alpha = 0.02
            view.addSubview(rp)
            airPicker = rp
            if let b = rp.subviews.compactMap({ $0 as? UIButton }).first { b.sendActions(for: .touchUpInside) }
        case "mvOpen":
            player.stop()                       // normaler Player aus: Multi-View braucht die Leitung
            if multi == nil {
                let m = MultiPlayer(parent: view, below: web)
                m.event = { [weak self] i, ev, info in
                    guard let d = try? JSONSerialization.data(withJSONObject: ["i": i, "ev": ev, "info": info]),
                          let t = String(data: d, encoding: .utf8) else { return }
                    self?.js("window.__androidMv && window.__androidMv(\(t))")
                }
                multi = m
            }
            multi?.open(safeInt(d(0)), s(1), CGRect(x: d(2), y: d(3), width: d(4), height: d(5)), in: contentArea)
        case "mvRect": multi?.rect(safeInt(d(0)), CGRect(x: d(1), y: d(2), width: d(3), height: d(4)), in: contentArea)
        case "mvClose": multi?.close(safeInt(d(0)))
        case "mvAudio": multi?.setAudio(safeInt(d(0)))
        case "mvCloseAll": multi?.closeAll(); multi = nil
        case "openExternal":
            // Film/Folge in einem anderen Player öffnen (VLC, Infuse …); klappt es nicht, meldet die Oberfläche das
            let target = ExternalPlayers.link(pkg: s(1), url: s(0))
            if let u = target { UIApplication.shared.open(u) { [weak self] ok in self?.js("window.__androidExternal && window.__androidExternal(-1, 0, false, \(ok ? "false" : "true"))") } }
            else { js("window.__androidExternal && window.__androidExternal(-1, 0, false, true)") }
        case "log":
            NSLog("[ImperumTV-Web] %@", s(0))
            #if DEBUG
            if s(0).hasPrefix("SHOT ") { debugShot(String(s(0).dropFirst(5))) }
            #endif
        default: break
        }
        pushState()
    }

    // Links mit target=_blank: im Browser öffnen
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url { UIApplication.shared.open(u) }
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let u = navigationAction.request.url else { decisionHandler(.allow); return }
        if u.scheme == AppScheme.name || u.scheme == "about" || u.scheme == "blob" || u.scheme == "data" { decisionHandler(.allow); return }
        if navigationAction.targetFrame?.isMainFrame == true { UIApplication.shared.open(u); decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        macViewport(force: true)
        dropAttachScript()
        webView.evaluateJavaScript("location.href + ' | body=' + document.body.innerHTML.length + ' | app=' + (document.getElementById('app') ? document.getElementById('app').innerHTML.length : -1) + ' | w=' + innerWidth + 'x' + innerHeight") { r, e in
            NSLog("[ImperumTV-Web] geladen: %@ %@", "\(r ?? "")", "\(e?.localizedDescription ?? "")")
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("[ImperumTV-Web] didFail: %@", error.localizedDescription)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        NSLog("[ImperumTV-Web] didFailProvisional: %@", error.localizedDescription)
    }

    // Bricht der Web-Prozess ab (zu wenig Speicher): neu laden
    // Mac: läuft gerade ein Sender/Film, bleibt das Bild an – nur die Oberfläche lädt neu und hängt sich wieder an den Player
    private var lastOpenURL = ""
    private var resumeJSON = ""
    private var attachScript = false
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        multi?.closeAll(); multi = nil                    // Multi-View gehört zur alten Oberfläche: sonst bliebe der Ton an
        if ProcessInfo.processInfo.isiOSAppOnMac, player.isActive, !lastOpenURL.isEmpty, !resumeJSON.isEmpty {
            NSLog("[ImperumTV-Web] Web-Prozess beendet – Wiedergabe läuft weiter, Oberfläche lädt neu")
            let ucc = webView.configuration.userContentController
            ucc.removeAllUserScripts()
            ucc.addUserScript(WKUserScript(source: bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
            ucc.addUserScript(WKUserScript(source: "window.__macAttach = { url: \(Self.jsString(lastOpenURL)), state: \(Self.jsString(resumeJSON)) }; try { window.__abState.playing = true; } catch (e) {}",
                                           injectionTime: .atDocumentStart, forMainFrameOnly: true))
            attachScript = true
            webView.reload()
            return
        }
        player.stop()
        lastOpenURL = ""
        webView.reload()
    }
    /// Nach dem Neuladen: das Anhängen gilt nur für dieses eine Mal
    private func dropAttachScript() {
        guard attachScript else { return }
        attachScript = false
        let ucc = web.configuration.userContentController
        ucc.removeAllUserScripts()
        ucc.addUserScript(WKUserScript(source: bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    // ---------- window.AndroidBridge für die Oberfläche ----------

    private func bridgeScript() -> String {
        let ids = DeviceIdentity.load()
        let ver = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        // Genaues Modell (z. B. „iPad13,16“) für die Admin-Seite; im Simulator kommt „arm64“ → dann nur „iPad“/„iPhone“
        var sys = utsname(); uname(&sys)
        let ident = withUnsafePointer(to: &sys.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
        let device = (ident.hasPrefix("iPhone") || ident.hasPrefix("iPad") || ident.hasPrefix("iPod") ? ident : UIDevice.current.model) + " · iOS " + UIDevice.current.systemVersion
        // Geräte-Check: was das iPhone/iPad selbst kann (HEVC per Hardware, Bildschirm, HDR, Speicher)
        let ns = UIScreen.main.nativeBounds
        var capsObj: [String: Any] = ["avc": true, "hevc": VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC), "ac3": true, "eac3": true,
                                      "maxH": safeInt(min(ns.width, ns.height)), "ram": Int(ProcessInfo.processInfo.physicalMemory / 1_048_576)]
        if #available(iOS 13.0, *) { capsObj["hdr"] = AVPlayer.eligibleForHDRPlayback }
        let caps = (try? JSONSerialization.data(withJSONObject: capsObj)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let buffer = UserDefaults.standard.string(forKey: "web.buffer") ?? "normal"
        let engine = UserDefaults.standard.string(forKey: "web.liveEngine") ?? "vlc"
        let vodEngine = UserDefaults.standard.string(forKey: "web.vodEngine") ?? "exo"
        return """
        (function () {
          var S = window.__abState = { playing: false, pos: 0, dur: 0, kbps: 0, audio: '[]', text: '[]',
            version: \(ver), device: \(Self.jsString(device)), mk: \(Self.jsString(ids.mac + "|" + ids.key)),
            caps: \(Self.jsString(caps)), ext: \(Self.jsString(ExternalPlayers.installedJSON())), buffer: \(Self.jsString(buffer)), engine: \(Self.jsString(engine)), vodEngine: \(Self.jsString(vodEngine)), tz: \(TimeZone.current.secondsFromGMT() / 60) };
          function post(m, a) { try { window.webkit.messageHandlers.ab.postMessage({ m: m, a: a || [] }); } catch (e) {} }
          // Programmfehler der Oberfläche ins Protokoll der App (zum Prüfen im Simulator)
          window.addEventListener('error', function (e) { post('log', ['JS-Fehler: ' + e.message + ' @ ' + (e.filename || '') + ':' + e.lineno]); });
          var oe = console.error; console.error = function () { post('log', ['console.error: ' + Array.prototype.join.call(arguments, ' ')]); try { oe.apply(console, arguments); } catch (x) {} };
          function P(m) { return function () { post(m, Array.prototype.slice.call(arguments)); }; }
          window.__abSet = function (o) { for (var k in o) S[k] = o[k]; };
          function list(kind) { try { return JSON.parse(kind === 'text' ? S.text : S.audio) || []; } catch (e) { return []; } }
          window.AndroidBridge = {
            open: function (u, x, y, w, h) { S.playing = true; S.pos = 0; S.dur = 0; S.audio = '[]'; S.text = '[]'; post('open', [u, x, y, w, h]); },
            setRect: P('setRect'),
            stop: function () { S.playing = false; post('stop'); },
            toggle: function () { S.playing = !S.playing; post('toggle'); },
            isPlaying: function () { return !!S.playing; },
            position: function () { return S.pos || 0; },
            duration: function () { return S.dur || 0; },
            setResize: P('setResize'), seekTo: P('seekTo'), seekBy: P('seekBy'),
            tracks: function (kind) { return kind === 'text' ? S.text : S.audio; },
            selectTrack: function (kind, i) { post('selectTrack', [kind, i]); return true; },
            nextAudio: function () {
              var l = list('audio'), cur = 0, i;
              if (!l.length) return '';
              if (l.length === 1) return '=' + l[0].name;
              for (i = 0; i < l.length; i++) if (l[i].selected) cur = i;
              var n = (cur + 1) % l.length; post('selectTrack', ['audio', n]); return l[n].name;
            },
            nextSubtitle: function () {
              var l = list('text'), cur = -1, i;
              if (!l.length) return '';
              for (i = 0; i < l.length; i++) if (l[i].selected) cur = i;
              var n = cur + 1;
              if (n >= l.length) { post('selectTrack', ['text', -1]); return 'Aus'; }
              post('selectTrack', ['text', n]); return l[n].name;
            },
            setAudioLangs: P('setAudioLangs'),
            applyPrefs: function () {},
            appVersion: function () { return S.version; },
            deviceName: function () { return S.device; },
            deviceMacKey: function () { return S.mk; },
            usingVlc: function () { return !!S.vlcNow; },
            airOn: function () { return !!S.air; },
            airTv: function () { return S.airTv || ''; },
            codecCaps: function () { return S.caps || ''; },
            tzMinutes: function () { return S.tz; },
            netInfo: function () { return '{"kbps":' + (S.kbps || 0) + '}'; },
            videoInfo: function () { return S.vh > 0 && S.vw > 0 ? JSON.stringify({ w: S.vw, h: S.vh, fps: S.fps || 0 }) : ''; },
            getBuffer: function () { return S.buffer; },
            setBuffer: function (m) { S.buffer = m; post('setBuffer', [m]); },
            hasVlc: function () { return true; },
            getLiveEngine: function () { return S.engine; },
            setLiveEngine: function (m) { S.engine = m === 'vlc' || m === 'apple' ? m : 'exo'; post('setLiveEngine', [S.engine]); },
            getVodEngine: function () { return S.vodEngine; },
            setVodEngine: function (m) { S.vodEngine = m === 'vlc' || m === 'apple' ? m : 'exo'; post('setVodEngine', [S.vodEngine]); },
            setNextEngine: P('setNextEngine'),
            setResume: P('setResume'),
            // TEST „Gemeinsam schauen“: Sync-Messung
            setSpeed: function (v) { post('setSpeed', [+v || 1]); return true; },
            castAvailable: function () { return \(ProcessInfo.processInfo.isiOSAppOnMac ? "false" : "true"); },   // „Auf Fernseher“ nicht auf dem Mac
            castScan: function (ip) { post('castScan', [ip || '']); return true; },
            castPlay: function (id, url, title) { post('castPlay', [id, url, title || '']); return true; },
            castStop: function (id) { post('castStop', [id]); return true; },
            airplayPick: \(ProcessInfo.processInfo.isiOSAppOnMac ? "undefined" : "function () { post('airplayPick'); return true; }"),
            airplayPrep: \(ProcessInfo.processInfo.isiOSAppOnMac ? "undefined" : "function () { S.air = true; post('airplayPrep'); return true; }"),
            syncJump: function (p) { post('syncJump', [+p || 0]); S.pts = -1; return true; },
            syncRange1: function () { return S.rng1 >= 0 ? S.rng1 : -1; },
            setPtsProbe: function (on) { S.probe = !!on; post('setPtsProbe', [!!on]); },
            streamPtsMs: function () { if (!S.probe || !(S.pts >= 0)) return -1; return S.pts + (S.ptsRun ? Math.max(0, Date.now() - (S.ptsAt || Date.now())) : 0); },
            bufferedMs: function () { return S.buf >= 0 ? S.buf : -1; },
            syncMeta: function () { return S.syncMeta || ''; },
            videoFrame: function (w, q) { post('videoFrame', [w, q]); },
            keepAwake: P('keepAwake'),
            hidePointer: P('hidePointer'),
            requestReview: P('requestReview'),
            openUrl: P('openUrl'),
            liveBehindMs: function () { return S.lb || 0; },
            liveCatchUp: function () { if (!(S.lb > 0)) return false; S.lb = 0; post('liveCatchUp'); return true; },
            externalPlayers: function () { return S.ext || '[]'; },
            openExternal: P('openExternal'),
            mvAvailable: function () { return true; },
            setVolume: P('setVolume'),
            isMac: function () { return \(ProcessInfo.processInfo.isiOSAppOnMac ? "true" : "false"); },
            mvOpen: P('mvOpen'), mvRect: P('mvRect'), mvClose: P('mvClose'), mvAudio: P('mvAudio'), mvCloseAll: P('mvCloseAll')
          };
          // Anfragen an fremde Server (Anbieter, Fußball, Bilder-Listen) über die App: dort gibt es keine CORS-Sperre
          var of = window.fetch;
          window.fetch = function (input, init) {
            var u = typeof input === 'string' ? input : (input && input.url) || '';
            var m = String((init && init.method) || (input && input.method) || 'GET').toUpperCase();
            if (/^https?:/i.test(u) && m === 'GET' && !/supabase\\.co/i.test(u)) {
              return of.call(window, '\(AppScheme.name)://net/?u=' + encodeURIComponent(u), init && init.signal ? { signal: init.signal } : undefined);
            }
            return of.apply(window, arguments);
          };
        })();
        """
    }
}

// =====================================================================
// Eigenes Adress-Schema: imptv://app/… liefert die Oberfläche aus dem App-Paket,
// imptv://net/?u=… holt Daten von fremden Servern (ohne CORS-Sperre im Browser)
// =====================================================================

final class AppScheme: NSObject, WKURLSchemeHandler {
    static let name = "imptv"
    private var stopped = Set<ObjectIdentifier>()
    private let lock = NSLock()
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 25
        c.httpAdditionalHeaders = ["User-Agent": "ImperumTV/1.0 (iPhone)"]
        return URLSession(configuration: c)
    }()

    private func isStopped(_ t: WKURLSchemeTask) -> Bool { lock.lock(); defer { lock.unlock() }; return stopped.contains(ObjectIdentifier(t)) }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { task.didFailWithError(URLError(.badURL)); return }
        if url.host == "net" {
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "u" })?.value ?? ""
            guard let target = URL(string: q) else { task.didFailWithError(URLError(.badURL)); return }
            var req = URLRequest(url: target)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            session.dataTask(with: req) { [weak self] data, resp, err in
                DispatchQueue.main.async {
                    guard let self = self, !self.isStopped(task) else { return }
                    if let err = err { task.didFailWithError(err); return }
                    let http = resp as? HTTPURLResponse
                    var headers = ["Content-Type": http?.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream",
                                   "Access-Control-Allow-Origin": "*", "Cache-Control": "no-store"]
                    if let len = data?.count { headers["Content-Length"] = String(len) }
                    let r = HTTPURLResponse(url: url, statusCode: http?.statusCode ?? 200, httpVersion: "HTTP/1.1", headerFields: headers)!
                    task.didReceive(r)
                    task.didReceive(data ?? Data())
                    task.didFinish()
                }
            }.resume()
            return
        }
        // Gespeichertes Programm (EpgStore): gleiche Herkunft wie die Oberfläche, daher ohne CORS
        if url.path == "/__epg.json" {
            let data = (try? Data(contentsOf: EpgStore.fileURL)) ?? Data()
            let r = HTTPURLResponse(url: url, statusCode: data.isEmpty ? 404 : 200, httpVersion: "HTTP/1.1",
                                    headerFields: ["Content-Type": "application/json", "Content-Length": String(data.count), "Cache-Control": "no-store"])!
            task.didReceive(r); task.didReceive(data); task.didFinish()
            return
        }
        // Dateien der Oberfläche aus dem App-Paket (Ordner „www“)
        NSLog("[ImperumTV-Web] Datei: %@", url.path)
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        guard let base = Bundle.main.resourceURL?.appendingPathComponent("www"),
              let data = try? Data(contentsOf: base.appendingPathComponent(String(path.dropFirst()))) else {
            let r = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: [:])!
            task.didReceive(r); task.didReceive(Data()); task.didFinish()
            return
        }
        let ext = (path as NSString).pathExtension.lowercased()
        let types = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "css": "text/css; charset=utf-8",
                     "png": "image/png", "jpg": "image/jpeg", "webp": "image/webp", "svg": "image/svg+xml", "json": "application/json"]
        let r = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                headerFields: ["Content-Type": types[ext] ?? "application/octet-stream", "Content-Length": String(data.count)])!
        task.didReceive(r)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        lock.lock(); stopped.insert(ObjectIdentifier(task)); lock.unlock()
    }
}

// =====================================================================
// Player unter der Oberfläche: AVPlayer (HLS, MP4) oder VLC (TS, MKV, AVI …)
// =====================================================================

final class AVLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Kommazahl → ganze Zahl, ohne Absturz: „unendlich“, „keine Zahl“ und Riesenwerte ergeben 0 bzw. den Rand.
/// Swift beendet sonst die ganze App (31.12.2026 am Mac: VLC meldete beim Neuöffnen eines Senders eine unsinnige Datenrate).
func safeInt(_ v: Double, max top: Double = 2_000_000_000) -> Int {
    guard v.isFinite else { return 0 }
    return Int(Swift.min(top, Swift.max(-top, v)))
}
func safeInt(_ v: CGFloat) -> Int { safeInt(Double(v)) }
func safeInt(_ v: Float) -> Int { safeInt(Double(v)) }

final class NativePlayer {
    private let host: UIView
    private let avView = AVLayerView()
    private let vlcView = UIView()
    private let av = AVPlayer()
    private lazy var vlc = VLCMediaPlayer()
    var emit: ((String, Any?) -> Void)?
    var forceVLCNext = false
    var forceAVNext = false
    var audioLangs: [String] = []

    private var useVLC = false
    private var active = false
    /// läuft gerade etwas? (Mac: Oberfläche neu laden, ohne das Bild anzuhalten)
    var isActive: Bool { active }
    /// Bild läuft gerade per AirPlay auf einem Fernseher
    var onAirPlay: Bool { active && !useVLC && av.isExternalPlaybackActive }

    /// Ton geht gerade per AirPlay an ein anderes Gerät und der Bildschirm wird nicht gespiegelt (beim Spiegeln kommt auch das VLC-Bild an)
    private(set) var airVideo = false
    /// Name des Fernsehers, auf dem das Bild gerade läuft (leer = keiner) – dafür zeigt die Oberfläche die Fernbedienung
    var airName: String {
        guard onAirPlay, !UIScreen.main.isCaptured else { return "" }
        let out = AVAudioSession.sharedInstance().currentRoute.outputs.first { $0.portType == .airPlay }
        guard let o = out else { return "" }
        return o.portName.isEmpty ? "AirPlay" : o.portName
    }
    /// Gleich wird ein Fernseher ausgesucht: schon vorher mit dem Apple-Player öffnen, damit iOS ihn als Video erkennt
    var airPrepUntil = Date.distantPast
    var airWant: Bool { airVideo || airPrepUntil > Date() }
    func updateAir() {
        guard !ProcessInfo.processInfo.isiOSAppOnMac else { return }
        airVideo = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay } && !UIScreen.main.isCaptured
        if !airVideo { airBad.removeAll() }
    }
    /// Spielt VLC etwas, das der Apple-Player per AirPlay mit Bild schicken könnte?
    var vlcOnAir: Bool { active && useVLC && original.map { airCan($0) } == true }
    /// Adressen, die der Apple-Player bei AirPlay nicht öffnen konnte (dort bleibt es bei VLC, nur Ton)
    private var airBad = Set<URL>()
    private var airTries = 0
    /// Live-Sender auch ohne „/live/“ in der Adresse (Listen als Link: …/benutzer/passwort/123 oder …/123.ts)
    private func liveLike(_ u: URL) -> Bool {
        if isLive { return true }
        let p = u.path.lowercased(), ext = u.pathExtension.lowercased()
        if ["/movie/", "/series/", "/timeshift/"].contains(where: { p.contains($0) }) { return false }
        return ext == "ts" || ext == "m3u8" || (ext.isEmpty && Int(u.lastPathComponent) != nil)
    }
    /// Adresse für den Apple-Player: Live als HLS (.m3u8), alles andere unverändert
    private func avURL(_ u: URL) -> URL {
        let ext = u.pathExtension.lowercased()
        if ext == "ts" && (isLive || (airWant && liveLike(u))) { return Self.asHLS(u) }
        if ext.isEmpty && airWant && liveLike(u) { return u.appendingPathExtension("m3u8") }
        return u
    }
    private func airCan(_ u: URL) -> Bool {
        let ext = u.pathExtension.lowercased()
        if airBad.contains(u) || (isLive && SyncTap.enabled) { return false }
        return liveLike(u) || !["mkv", "avi", "wmv", "flv", "divx", "webm", "ts"].contains(ext)
    }

    // ---------- AirPlay: kommt das Bild wirklich am Fernseher an? ----------
    private var airKicked = false
    private var airWork: DispatchWorkItem?
    /// Nach 5 s nachsehen: Läuft nur der Ton extern, den Sender einmal neu anstoßen. Danach den Stand melden (ohne Adressen und Zugangsdaten).
    func airCheck() {
        airWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, self.active, self.airVideo else { return }
            self.emit?("airinfo", self.airInfo())
            guard !self.useVLC, !self.av.isExternalPlaybackActive, !self.airKicked, let u = self.original else { return }
            self.airKicked = true
            self.videoOut = nil
            self.av.pause(); self.av.replaceCurrentItem(with: nil)
            self.av.allowsExternalPlayback = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self = self else { return }
                self.av.allowsExternalPlayback = true
                guard self.active, !self.useVLC, self.original == u else { return }
                self.playAV(self.airLocal ?? self.avURL(u))
                self.airCheck()
            }
        }
        airWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
    }
    private func airInfo() -> String {
        func cc(_ c: FourCharCode) -> String { String([24, 16, 8, 0].map { Character(UnicodeScalar(UInt8((c >> UInt32($0)) & 255))) }) }
        let ses = AVAudioSession.sharedInstance(), it = av.currentItem
        let tr = (it?.tracks ?? []).compactMap { $0.assetTrack }.flatMap { $0.formatDescriptions }.map { cc(CMFormatDescriptionGetMediaSubType($0 as! CMFormatDescription)) }
        let er = it?.errorLog()?.events.suffix(3).map { "\($0.errorStatusCode) \($0.errorDomain)" }.joined(separator: ", ") ?? ""
        let ps = it?.presentationSize ?? .zero
        return "Player \(useVLC ? "VLC" : "Apple") · Bild extern \(av.isExternalPlaybackActive ? "ja" : "nein")\(airKicked ? " (nach Anstoß)" : "") · Status \(it?.status.rawValue ?? -1) · läuft \(av.timeControlStatus.rawValue)"
            + " · Größe \(safeInt(ps.width))x\(safeInt(ps.height)) · Spuren \(tr.joined(separator: ",")) · Regel \(ses.routeSharingPolicy.rawValue)"
            + " · Ausgang \(ses.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ",")) · gespiegelt \(UIScreen.main.isCaptured ? "ja" : "nein")"
            + " · Fehler \(((it?.error as NSError?).map { "\($0.domain) \($0.code)" }) ?? "-") · Protokoll \(er.isEmpty ? "-" : er) · " + AirHLS.shared.info + " · " + AirHLS.shared.times
    }

    /// Anruf/Siri: VLC selbst anhalten (den Apple-Player hält iOS an). true = es lief gerade etwas
    func pauseForInterruption() -> Bool {
        guard active else { return false }
        if useVLC { let on = vlc.isPlaying; if on { vlc.pause() }; return on }
        return av.timeControlStatus != .paused || lastPlayingAt.timeIntervalSinceNow > -2     // iOS hat evtl. schon angehalten
    }
    func resumeAfterInterruption() {
        guard active else { return }
        if useVLC { if !vlc.isPlaying { vlc.play() }; applyVolume() } else { av.play() }
    }
    private var lastPlayingAt = Date.distantPast
    private var isLive = false
    private var original: URL?
    private var triedVLC = false
    private var readySent = false
    private var buffering = false
    private var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    private var gravity = "fit"
    private var timeObs: Any?
    private var statusObs: NSKeyValueObservation?
    private var tcsObs: NSKeyValueObservation?
    private var vlcTimer: Timer?
    private var vlcLastT: Int32 = -1
    // Sync: VLC meldet seine Zeit nur stufenweise – merken, wann sie sich zuletzt geändert hat, und bis jetzt weiterrechnen
    private var vtLast: Double = -1
    private var vtAt: Double = 0
    private var langPicked = false
    private var videoOut: AVPlayerItemVideoOutput?
    private let ua = "ImperumTV/1.0 (iPhone)"

    init(host: UIView) {
        self.host = host
        avView.frame = host.bounds; avView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        vlcView.frame = host.bounds; vlcView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        avView.backgroundColor = .black; vlcView.backgroundColor = .black
        avView.isUserInteractionEnabled = false; vlcView.isUserInteractionEnabled = false
        host.addSubview(avView); host.addSubview(vlcView)
        avView.playerLayer.player = av
        av.allowsExternalPlayback = true                                  // AirPlay: Bild direkt zum Fernseher
        av.usesExternalPlaybackWhileExternalScreenIsActive = true
        avView.playerLayer.videoGravity = .resizeAspect
        av.automaticallyWaitsToMinimizeStalling = true
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] n in
            guard let self = self, (n.object as? AVPlayerItem) === self.av.currentItem, self.active, !self.useVLC else { return }
            self.emit?("end", nil)
        }
    }

    private var bufferMode: String { UserDefaults.standard.string(forKey: "web.buffer") ?? "normal" }
    /// „exo“ = automatisch (Apple-Player, bei Problemen VLC), „apple“ = nur Apple-Player, „vlc“ = immer VLC
    private var liveEngine: String { UserDefaults.standard.string(forKey: "web.liveEngine") ?? "vlc" }
    private var vodEngine: String { UserDefaults.standard.string(forKey: "web.vodEngine") ?? "exo" }

    // ---------- Fläche ----------

    func place(_ r: CGRect, in bounds: CGRect, full: CGRect) {
        if r.minX.isFinite, r.minY.isFinite, r.width.isFinite, r.height.isFinite { rect = r }
        relayout(in: bounds, full: full)
        host.isHidden = !active
    }

    /// Vollbild: ganzer Bildschirm (auch neben der Notch). Kleines Vorschaubild: innerhalb der Oberfläche.
    func relayout(in bounds: CGRect, full: CGRect) {
        if rect.minX <= 0.005 && rect.minY <= 0.005 && rect.width >= 0.99 && rect.height >= 0.99 { host.frame = full; return }
        host.frame = CGRect(x: bounds.minX + rect.minX * bounds.width, y: bounds.minY + rect.minY * bounds.height,
                            width: max(1, rect.width * bounds.width), height: max(1, rect.height * bounds.height))
    }

    // ---------- Abspielen ----------

    func open(_ s: String, _ r: CGRect, in bounds: CGRect, full: CGRect) {
        if let u = URL(string: s), airSwitch(u, live: s.contains("/live/")) { place(r, in: bounds, full: full); return }
        stop()
        guard let url = URL(string: s) else { emit?("error", "Ungültige Adresse"); return }
        active = true
        original = url
        isLive = s.contains("/live/")
        readySent = false; buffering = false; triedVLC = false; langPicked = false
        place(r, in: bounds, full: full)
        let ext = url.pathExtension.lowercased()
        let eng = isLive ? liveEngine : vodEngine
        // MKV, AVI usw. kann der Apple-Player gar nicht öffnen („Cannot Open“): Filme und Serien in diesen Formaten immer mit VLC
        let vlcOnly = !isLive && ["mkv", "avi", "wmv", "flv", "divx", "webm"].contains(ext)
        // TEST Sync-Messung: Live immer mit VLC über den Durchreicher (liest die Zeitmarken mit)
        let probe = isLive && SyncTap.enabled
        // AirPlay: nur der Apple-Player schickt auch das Bild zum Fernseher (VLC: nur Ton)
        updateAir()
        airTries = 0
        airKicked = false
        let air = airWant && airCan(url)
        let wantVLC = probe || vlcOnly || (!forceAVNext && !air && (forceVLCNext || eng == "vlc" || (!isLive && eng != "apple" && ext == "ts")))
        if !vlcOnly && !air && (forceAVNext || (eng == "apple" && !forceVLCNext)) { triedVLC = true }   // ausdrücklich Apple-Player: nicht still auf VLC wechseln
        if airWant && wantVLC {
            emit?("airinfo", "bleibt bei VLC · live \(isLive ? "ja" : "nein")/\(liveLike(url) ? "ja" : "nein") · Endung \(ext.isEmpty ? "keine" : ext) · Mitlesen \(SyncTap.enabled ? "an" : "aus") · schon gescheitert \(airBad.contains(url) ? "ja" : "nein")")
        }
        forceVLCNext = false; forceAVNext = false
        if wantVLC { playVLC(url) } else if air && liveLike(url) { playAirLive(url) } else { playAV(avURL(url)) }
    }

    /// Live-Sender: der iPhone-Player kann HLS (.m3u8), aber keinen direkten TS-Strom
    static func asHLS(_ url: URL) -> URL {
        URL(string: url.absoluteString.replacingOccurrences(of: #"\.ts$"#, with: ".m3u8", options: .regularExpression)) ?? url
    }

    private func setBuffering(_ b: Bool) {
        guard b != buffering else { return }
        buffering = b
        emit?("buffer", b)
    }

    private func sendReady() {
        guard !airBusy else { return }                     // Sender wird gerade am Fernseher getauscht
        setBuffering(false)
        if !readySent { readySent = true; emit?("ready", nil); if airVideo && !useVLC { airCheck() } }
    }

    private func playAV(_ url: URL) {
        useVLC = false
        av.volume = volume
        avView.isHidden = false; vlcView.isHidden = true
        // Bei AirPlay ohne eigene Kennung: der Fernseher holt das Video selbst und kann sie nicht mitschicken
        let asset = AVURLAsset(url: url, options: airWant ? nil : [AVURLAssetHTTPUserAgentKey: ua])
        let item = AVPlayerItem(asset: asset)
        videoOut = nil                       // Bildabgriff (Fernhilfe) erst auf Anfrage: ein angehängter Abgriff kann AirPlay-Bild verhindern
        item.preferredForwardBufferDuration = bufferMode == "small" ? 1 : bufferMode == "large" ? 8 : 3
        av.automaticallyWaitsToMinimizeStalling = true
        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            DispatchQueue.main.async {
                guard let self = self, self.active, !self.useVLC else { return }
                if it.status == .readyToPlay { self.sendReady(); self.pickLanguage() }
                else if it.status == .failed { self.avFailed(it.error?.localizedDescription ?? "Wiedergabe fehlgeschlagen") }
            }
        }
        tcsObs = av.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            DispatchQueue.main.async {
                guard let self = self, self.active, !self.useVLC else { return }
                if p.timeControlStatus == .waitingToPlayAtSpecifiedRate { self.setBuffering(true) }
                else if p.timeControlStatus == .playing { self.sendReady() }
            }
        }
        if timeObs == nil {
            timeObs = av.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
                guard let self = self, self.active, !self.useVLC, self.av.timeControlStatus == .playing else { return }
                self.lastPlayingAt = Date()
                self.emit?("time", t.seconds)
            }
        }
        av.replaceCurrentItem(with: item)
        av.play()
        setBuffering(true)
    }

    /// AirPlay, Live: Das iPhone holt den Sender und reicht ihn im WLAN an den Fernseher weiter (der kommt beim Anbieter selbst nicht durch)
    private var airLocal: URL?
    private func playAirLive(_ url: URL) {
        useVLC = false
        avView.isHidden = false; vlcView.isHidden = true
        av.pause(); av.replaceCurrentItem(with: nil)
        setBuffering(true)
        airLocal = nil
        var up = url                                  // immer der direkte TS-Strom, auch wenn HLS eingestellt ist
        if up.pathExtension.lowercased() == "m3u8" { up = URL(string: up.absoluteString.replacingOccurrences(of: #"\.m3u8$"#, with: ".ts", options: .regularExpression)) ?? up }
        AirHLS.shared.start(up, userAgent: ua) { [weak self] local in
            guard let self = self, self.active, !self.useVLC, self.original == url else { return }
            guard let l = local else {
                self.emit?("airinfo", "Weiterreichen klappt nicht · " + AirHLS.shared.info)
                self.airTries = 2; self.avFailed("Weiterreichen klappt nicht"); return
            }
            self.airLocal = l
            self.playAV(l)
        }
    }

    /// Senderwechsel, während das Bild schon per AirPlay läuft: dieselbe Übertragung weiternutzen und nur den Sender darin tauschen.
    /// Der Fernseher muss die Verbindung nicht neu aufbauen. Klappt das nicht, wird wie bisher ganz neu geöffnet.
    private var airChange = 0
    private var airBusy = false
    private func airSwitch(_ url: URL, live: Bool) -> Bool {
        updateAir()
        guard active, !useVLC, airVideo, av.isExternalPlaybackActive, let local = airLocal, let it = av.currentItem, it.status == .readyToPlay,
              !forceVLCNext, !SyncTap.enabled, original != url else { return false }
        let wasLive = isLive
        isLive = live
        guard liveLike(url), airCan(url) else { isLive = wasLive; return false }
        airWork?.cancel()
        original = url
        forceAVNext = false; airTries = 0; airKicked = true; readySent = false; triedVLC = false; langPicked = false
        buffering = false; setBuffering(true)
        airBusy = true
        airChange += 1
        let me = airChange
        var up = url
        if up.pathExtension.lowercased() == "m3u8" { up = URL(string: up.absoluteString.replacingOccurrences(of: #"\.m3u8$"#, with: ".ts", options: .regularExpression)) ?? up }
        AirHLS.shared.change(up) { [weak self] ok in
            guard let self = self, self.active, !self.useVLC, self.airChange == me, self.original == url else { return }
            guard let ok = ok else {
                self.emit?("airinfo", "Umschalten klappt nicht · " + AirHLS.shared.info)
                self.airBusy = false
                self.av.replaceCurrentItem(with: nil)
                self.playAirLive(url); return
            }
            if !ok { self.airBusy = false; self.playAV(local); return }              // anderes Bild- oder Tonformat: Fernseher neu öffnen lassen
            self.av.seek(to: .positiveInfinity)                                  // ans Ende der Liste = neuer Sender
            self.av.play()
            self.airSwitchWait(me, local, Date())
        }
        return true
    }
    /// Holt der Fernseher den neuen Sender wirklich ab? Sonst nach 6 s ganz neu öffnen
    private func airSwitchWait(_ me: Int, _ local: URL, _ since: Date) {
        guard active, !useVLC, airChange == me else { return }
        if AirHLS.shared.fetched.tv > 0 {
            airBusy = false; setBuffering(false)
            if !readySent { readySent = true; emit?("ready", nil) }
            if airNotes < 8 { airNotes += 1; emit?("airinfo", "Umgeschaltet · " + AirHLS.shared.times) }
            return
        }
        if Date().timeIntervalSince(since) > 6 {
            emit?("airinfo", "Umschalten: Fernseher holt nichts, neu geöffnet · " + AirHLS.shared.times)
            airBusy = false; playAV(local); return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.airSwitchWait(me, local, since) }
    }
    private var airNotes = 0

    /// Der iPhone-Player kann es nicht: einmal still mit VLC versuchen (VLC kann mehr Formate)
    private func avFailed(_ msg: String) {
        airBusy = false
        if airWant, let u = original, airCan(u) {
            // Oft ist nur die alte Verbindung beim Anbieter noch belegt: zweimal kurz warten und neu versuchen
            if airTries < 2 {
                airTries += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    guard let self = self, self.active, !self.useVLC, self.original == u else { return }
                    self.playAV(self.airLocal ?? self.avURL(u))
                }
                return
            }
            emit?("airinfo", airInfo())
            airBad.insert(u)
            playVLC(u)
            emit?("airfail", msg)
            return
        }
        if !triedVLC, let u = original {
            triedVLC = true
            playVLC(u)
            emit?("notice", "Sender läuft jetzt mit VLC")
            return
        }
        emit?("error", "AV: " + msg)
    }

    private func playVLC(_ url: URL) {
        useVLC = true
        airLocal = nil; AirHLS.shared.stop()
        triedVLC = true
        av.pause(); av.replaceCurrentItem(with: nil)
        avView.isHidden = true; vlcView.isHidden = false
        let media = VLCMedia(url: (isLive && SyncTap.enabled ? SyncTap.shared.localURL(for: url, userAgent: ua) : nil) ?? url)
        media.addOption(":http-user-agent=\(ua)")
        // Filme und Serien: viel größerer Vorrat als bei Live TV – bei langsamem Internet läuft der Film so länger durch, statt alle paar Sekunden zu stocken
        // Gemeinsam schauen / Sync-Messung: kleiner Vorrat → startet schneller (der Abgleich wartet ohnehin aufeinander)
        let cache = isLive && SyncTap.enabled ? "2000" : isLive ? (bufferMode == "small" ? "1000" : bufferMode == "large" ? "5000" : "2500")
                           : (bufferMode == "small" ? "3000" : bufferMode == "large" ? "20000" : "10000")
        media.addOption(":network-caching=" + cache)
        vlc.drawable = vlcView
        vlc.media = media
        applyGravity()
        vlc.rate = 1
        vlc.play()
        // Lautstärke: VLC übernimmt sie erst, wenn der Ton läuft
        for t in [0.8, 2.5] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.applyVolume() } }
        setBuffering(true)
        vlcTimer?.invalidate()
        vlcLastT = -1
        vlcTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.pollVLC() }
    }

    // ---------- Videobild für die Fernhilfe (kleines JPEG, Base64) ----------
    func grabFrame(width: Int, quality: Int, done: @escaping (String?) -> Void) {
        guard active else { done(nil); return }
        let w = max(160, min(960, width)), q = CGFloat(max(20, min(90, quality))) / 100
        if useVLC {
            // VLC wirft eine Objective-C-Ausnahme (= Absturz), wenn gerade kein Bild ausgegeben wird
            // (Sender startet noch, Pause, nur Ton). Dann lieber kein Bild schicken.
            let vs = vlc.videoSize
            guard vlc.hasVideoOut, vlc.isPlaying, vs.width > 0, vs.height > 0 else { done(nil); return }
            let path = NSTemporaryDirectory() + "help-frame.png"
            try? FileManager.default.removeItem(atPath: path)
            vlc.saveVideoSnapshot(at: path, withWidth: Int32(w), andHeight: 0)
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.35) {
                var res: String?
                if let img = UIImage(contentsOfFile: path), let d = img.jpegData(compressionQuality: q) { res = d.base64EncodedString() }
                try? FileManager.default.removeItem(atPath: path)
                DispatchQueue.main.async { done(res) }
            }
            return
        }
        guard !airWant, let item = av.currentItem else { done(nil); return }
        guard let out = videoOut else {
            let o = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            item.add(o); videoOut = o
            done(nil); return                // das erste Bild kommt mit der nächsten Anfrage
        }
        let t = item.currentTime()
        guard let pb = out.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) else { done(nil); return }
        DispatchQueue.global(qos: .utility).async {
            let ci = CIImage(cvPixelBuffer: pb)
            let sc = CGFloat(w) / max(1, ci.extent.width)
            let small = ci.transformed(by: CGAffineTransform(scaleX: sc, y: sc))
            var res: String?
            if let cg = CIContext(options: nil).createCGImage(small, from: small.extent),
               let d = UIImage(cgImage: cg).jpegData(compressionQuality: q) { res = d.base64EncodedString() }
            DispatchQueue.main.async { done(res) }
        }
    }

    private func pollVLC() {
        guard active, useVLC else { return }
        let st = vlc.state, t = vlc.time.intValue
        switch st {
        case .error: active = false; emit?("error", "VLC: Wiedergabe fehlgeschlagen")
        case .ended, .stopped: if readySent && Date().timeIntervalSince1970 > jumpUntil { active = false; emit?(isLive ? "error" : "end", isLive ? "VLC: Verbindung abgebrochen" : nil) }
        default:
            // VLC meldet bei manchen Dateien (v. a. MKV) dauerhaft „buffering“, obwohl das Bild längst läuft.
            // Dann zählt die weiterlaufende Zeit: sonst hält die App den Film für hängend und lädt ihn alle 15 s neu.
            let moving = vlc.isPlaying && t > 0 && t != vlcLastT
            if st == .playing || moving {
                vlcLastT = t
                sendReady(); emit?("time", Double(t) / 1000); pickLanguage()
            } else if (st == .buffering || st == .opening) && !readySent { setBuffering(true) }
        }
    }

    func stop() {
        active = false; airChange += 1; airBusy = false
        vlcTimer?.invalidate(); vlcTimer = nil
        statusObs = nil; tcsObs = nil
        av.pause(); av.replaceCurrentItem(with: nil)
        if useVLC { vlc.stop() }
        if SyncTap.enabled { SyncTap.shared.stop() }
        airLocal = nil; AirHLS.shared.stop()
        host.isHidden = true
    }

    func toggle() {
        if useVLC { if vlc.isPlaying { vlc.pause() } else { vlc.play() } }
        else { if av.timeControlStatus == .paused { av.play() } else { av.pause() } }
    }

    func setResize(_ mode: String) { gravity = mode; applyGravity() }

    private func applyGravity() {
        avView.playerLayer.videoGravity = gravity == "zoom" ? .resizeAspectFill : gravity == "fill" ? .resize : .resizeAspect
        if useVLC {
            let w = max(1, safeInt(host.bounds.width)), h = max(1, safeInt(host.bounds.height))
            vlc.videoAspectRatio = nil
            vlc.videoCropGeometry = nil
            if gravity == "fill" { vlc.videoAspectRatio = strdup("\(w):\(h)") }
            else if gravity == "zoom" { vlc.videoCropGeometry = strdup("\(w):\(h)") }
        }
    }

    /// Live (HLS): wie weit das Bild hinter dem neuesten Stand des Senders liegt
    func liveBehindMs() -> Int {
        guard active, isLive, !useVLC, let item = av.currentItem, let r = item.seekableTimeRanges.last?.timeRangeValue else { return 0 }
        let end = r.end.seconds, now = av.currentTime().seconds
        guard end.isFinite, now.isFinite, end > now else { return 0 }
        let behind = end - now - 6          // der Apple-Player bleibt von sich aus ein paar Sekunden hinter dem Ende
        return behind > 0 ? safeInt(behind * 1000) : 0
    }

    func catchUpLive() {
        guard active, isLive, !useVLC, let r = av.currentItem?.seekableTimeRanges.last?.timeRangeValue, r.end.seconds.isFinite else { return }
        av.seek(to: CMTime(seconds: max(0, r.end.seconds - 4), preferredTimescale: 600)) { [weak self] _ in self?.av.play() }
    }

    // ---------- Lautstärke (Mac: Regler in der Leiste) ----------
    private var volume: Float = (UserDefaults.standard.object(forKey: "web.volume") as? Float) ?? 1

    /// Gemeinsam schauen: minimal schneller/langsamer abspielen, um sich anzugleichen
    /// Gemeinsam schauen: VLC neu öffnen und ab dieser Zeitmarke abspielen (Daten kommen sofort aus dem Vorrat des Durchreichers)
    private var jumpUntil: Double = 0
    func syncJump(_ pts: Double) {
        guard active, useVLC, isLive, SyncTap.enabled, let u = SyncTap.shared.prepareJump(toPts: pts) else { return }
        jumpUntil = Date().timeIntervalSince1970 + 8
        let media = VLCMedia(url: u)
        media.addOption(":http-user-agent=\(ua)")
        media.addOption(":network-caching=1000")
        vlc.media = media
        applyGravity()
        vlc.rate = 1
        vlc.play()
        vtLast = -1; vlcLastT = -1
        for t in [0.5, 1.5, 3.0] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.applyVolume() } }
    }

    func setSpeed(_ v: Float) {
        guard active else { return }
        if useVLC {
            vlc.rate = v
            // VLC setzt beim Umschalten der Geschwindigkeit den Ton manchmal zurück – Lautstärke neu setzen
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.applyVolume() }
        } else if av.timeControlStatus != .paused { av.rate = v }
    }

    func setVolume(_ v: Float) {
        volume = v
        UserDefaults.standard.set(v, forKey: "web.volume")
        applyVolume()
    }

    private func applyVolume() {
        av.volume = volume
        if useVLC { vlc.audio?.volume = Int32(safeInt((volume * 100).rounded())) }
    }

    func seekTo(_ sec: Double) {
        if useVLC { vlc.time = VLCTime(int: Int32(safeInt(max(0, sec) * 1000))) }
        else { av.seek(to: CMTime(seconds: max(0, sec), preferredTimescale: 600)) }
    }

    func seekBy(_ sec: Double) {
        if useVLC { if sec >= 0 { vlc.jumpForward(Int32(safeInt(sec))) } else { vlc.jumpBackward(Int32(safeInt(-sec))) } }
        else { seekTo(av.currentTime().seconds + sec) }
    }

    // ---------- Ton und Untertitel ----------

    private struct Track { let name: String; let selected: Bool }

    private func tracks(_ kind: String) -> [Track] {
        if useVLC {
            let names = kind == "text" ? vlc.videoSubTitlesNames : vlc.audioTrackNames
            let idx = kind == "text" ? vlc.videoSubTitlesIndexes : vlc.audioTrackIndexes
            let cur = kind == "text" ? vlc.currentVideoSubTitleIndex : vlc.currentAudioTrackIndex
            var out: [Track] = []
            for (n, i) in zip(names, idx) {
                guard let v = (i as? NSNumber)?.int32Value, v >= 0 else { continue }
                out.append(Track(name: (n as? String) ?? "Spur \(v)", selected: v == cur))
            }
            return out
        }
        // Erst wenn der Film geladen ist: vorher wartet diese Abfrage aufs Netz und die App steht so lange
        guard let item = av.currentItem, item.status == .readyToPlay,
              let g = item.asset.mediaSelectionGroup(forMediaCharacteristic: kind == "text" ? .legible : .audible) else { return [] }
        let sel = item.currentMediaSelection.selectedMediaOption(in: g)
        return g.options.map { Track(name: $0.displayName, selected: $0 == sel) }
    }

    func selectTrack(_ kind: String, _ index: Int) {
        if useVLC {
            let idx = kind == "text" ? vlc.videoSubTitlesIndexes : vlc.audioTrackIndexes
            let valid = idx.compactMap { ($0 as? NSNumber)?.int32Value }.filter { $0 >= 0 }
            if kind == "text" { vlc.currentVideoSubTitleIndex = index >= 0 && index < valid.count ? valid[index] : -1 }
            else if index >= 0 && index < valid.count { vlc.currentAudioTrackIndex = valid[index] }
            return
        }
        guard let item = av.currentItem, item.status == .readyToPlay,
              let g = item.asset.mediaSelectionGroup(forMediaCharacteristic: kind == "text" ? .legible : .audible) else { return }
        if index < 0 || index >= g.options.count { if kind == "text" { item.select(nil, in: g) }; return }
        item.select(g.options[index], in: g)
    }

    /// Filme/Serien: einmal Deutsch, sonst Englisch nehmen (wie auf Android)
    private func pickLanguage() {
        guard !langPicked, !audioLangs.isEmpty else { return }
        let list = tracks("audio")
        guard list.count > 1 else { if !list.isEmpty { langPicked = true }; return }
        langPicked = true
        for want in audioLangs {
            let keys = want == "de" ? ["deutsch", "german", "ger", "deu", "de"] : want == "en" ? ["englisch", "english", "eng", "en"] : [want]
            if let i = list.firstIndex(where: { t in keys.contains(where: { t.name.lowercased().contains($0) }) }) {
                if !list[i].selected { selectTrack("audio", i) }
                return
            }
        }
    }

    // ---------- Zustand für die Oberfläche ----------

    func state() -> [String: Any] {
        func json(_ l: [Track]) -> String {
            let arr = l.enumerated().map { ["i": $0.offset, "name": $0.element.name, "detail": "", "selected": $0.element.selected] as [String: Any] }
            guard let d = try? JSONSerialization.data(withJSONObject: arr), let s = String(data: d, encoding: .utf8) else { return "[]" }
            return s
        }
        var pos = 0.0, dur = 0.0, kbps = 0, playing = false
        if active {
            if useVLC {
                pos = Double(max(0, vlc.time.intValue)) / 1000
                if !isLive, let l = vlc.media?.length.intValue, l > 0 { dur = Double(l) / 1000 }
                // manche Dateien melden die Länge erst spät: aus der Restzeit berechnen
                if !isLive, dur == 0, let r = vlc.remainingTime?.intValue, r < 0 { dur = pos + Double(-r) / 1000 }
                playing = vlc.isPlaying || buffering
                if let m = vlc.media, let st = (m as NSObject).value(forKey: "stats") as? [String: Any],
                   let b = (st["inputBitrate"] as? NSNumber)?.doubleValue, b.isFinite, b > 0, b < 125 { kbps = safeInt(b * 8000) }   // über 1 Gbit/s = Unsinn (Statistik noch leer)
            } else {
                pos = max(0, av.currentTime().seconds.isFinite ? av.currentTime().seconds : 0)
                if !isLive, let d = av.currentItem?.duration.seconds, d.isFinite, d > 0 { dur = d }
                playing = av.timeControlStatus != .paused
                if let e = av.currentItem?.accessLog()?.events.last, e.observedBitrate > 0 { kbps = safeInt(e.observedBitrate / 1000) }
            }
        }
        // Echte Bildgröße für das Schild im Player („1080p · 50 fps“)
        var vw = 0, vh = 0, fps = 0
        if active {
            if useVLC {
                if vlc.hasVideoOut { let vs = vlc.videoSize; vw = safeInt(vs.width); vh = safeInt(vs.height) }
            } else if let it = av.currentItem {
                let ps = it.presentationSize
                if ps.width.isFinite, ps.height.isFinite { vw = safeInt(ps.width); vh = safeInt(ps.height) }
                if let tr = it.tracks.first(where: { $0.assetTrack?.mediaType == .video }), let at = tr.assetTrack {
                    let f = at.nominalFrameRate
                    if f.isFinite, f > 1 { fps = safeInt(f.rounded()) }
                }
            }
        }
        var out: [String: Any] = ["vw": vw, "vh": vh, "fps": fps, "playing": playing, "pos": (pos * 10).rounded() / 10, "dur": dur.rounded(), "kbps": kbps, "vlcNow": active && useVLC, "air": airWant, "airTv": airName, "lb": liveBehindMs(),
                "audio": json(tracks("audio")), "text": json(tracks("text"))]
        // TEST Sync-Messung: Zeitmarke des gezeigten Bildes ≈ erste PCR + VLC-Zeit
        if SyncTap.enabled {
            var pts = -1.0, buf = -1.0, meta = ""
            if active && useVLC && isLive {
                let sn = SyncTap.shared.snapshot(), vt = Double(vlc.time.intValue), nowMs = Date().timeIntervalSince1970 * 1000
                if vt != vtLast { vtLast = vt; vtAt = nowMs }
                let ext = vlc.isPlaying ? min(1000, max(0, nowMs - vtAt)) : 0
                if sn.fpcr >= 0 && vt > 0 { pts = sn.fpcr + vt + ext; buf = sn.lpcr >= 0 ? sn.lpcr - pts : -1 }
                meta = "fpcr=\(safeInt(sn.fpcr, max: 9e15)) fpts=\(safeInt(sn.fpts, max: 9e15)) vt=\(safeInt(vt, max: 9e15)) lpcr=\(safeInt(sn.lpcr, max: 9e15)) lpts=\(safeInt(sn.lpts, max: 9e15)) kb=\(sn.bytes / 1024)"
            }
            let rg = SyncTap.shared.range(); out["rng0"] = rg.from; out["rng1"] = rg.to
            out["pts"] = pts; out["ptsAt"] = (Date().timeIntervalSince1970 * 1000).rounded(); out["ptsRun"] = vlc.isPlaying; out["buf"] = buf; out["syncMeta"] = meta
        }
        return out
    }
}


// =====================================================================
// Andere Player für Filme und Serien (wie auf Android): VLC, Infuse, Outplayer, nPlayer
// =====================================================================

enum ExternalPlayers {
    static let all: [(pkg: String, name: String, probe: String)] = [
        ("vlc", "VLC", "vlc-x-callback://"), ("infuse", "Infuse", "infuse://"),
        ("outplayer", "Outplayer", "outplayer://"), ("nplayer", "nPlayer", "nplayer-http://")
    ]

    static func installedJSON() -> String {
        let l = all.filter { p in URL(string: p.probe).map { UIApplication.shared.canOpenURL($0) } ?? false }.map { ["pkg": $0.pkg, "name": $0.name] }
        guard let d = try? JSONSerialization.data(withJSONObject: l), let s = String(data: d, encoding: .utf8) else { return "[]" }
        return s
    }

    static func link(pkg: String, url: String) -> URL? {
        let enc = url.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? url
        switch pkg {
        case "vlc": return URL(string: "vlc-x-callback://x-callback-url/stream?url=" + enc)
        case "infuse": return URL(string: "infuse://x-callback-url/play?url=" + enc)
        case "outplayer": return URL(string: "outplayer://" + url)
        case "nplayer": return URL(string: "nplayer-" + url)
        default: return nil
        }
    }
}

// =====================================================================
// Multi-View (wie auf Android): bis zu 4 Live-Sender gleichzeitig, Ton aus einem Fenster
// =====================================================================

final class MultiPlayer {
    private final class Slot {
        let view = AVLayerView()
        let player = AVPlayer()
        var rect = CGRect.zero
        var statusObs: NSKeyValueObservation?
        var tcsObs: NSKeyValueObservation?
        var endObs: Any?
        var url = ""
    }
    private weak var parent: UIView?
    private weak var below: UIView?
    private var slots: [Slot?] = [nil, nil, nil, nil]
    private var audio = 0
    var event: ((Int, String, String) -> Void)?

    init(parent: UIView, below: UIView) { self.parent = parent; self.below = below }

    private func slot(_ i: Int) -> Slot {
        if let s = slots[i] { return s }
        let s = Slot()
        s.view.backgroundColor = .black
        s.view.isUserInteractionEnabled = false
        s.view.playerLayer.player = s.player
        s.view.playerLayer.videoGravity = .resizeAspect
        s.player.automaticallyWaitsToMinimizeStalling = true
        if let p = parent, let b = below { p.insertSubview(s.view, belowSubview: b) }
        slots[i] = s
        return s
    }

    func open(_ i: Int, _ url: String, _ r: CGRect, in bounds: CGRect) {
        guard (0..<4).contains(i), var u = URL(string: url) else { event?(i, "error", "Ungültige Adresse"); return }
        if url.contains("/live/") && u.pathExtension.lowercased() == "ts" { u = NativePlayer.asHLS(u) }
        let s = slot(i)
        s.url = url; s.rect = r
        place(s, in: bounds)
        s.view.isHidden = false
        let item = AVPlayerItem(asset: AVURLAsset(url: u, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": "ImperumTV/1.0 (iPhone)"]]))
        item.preferredForwardBufferDuration = 6          // kleiner Vorrat je Fenster
        item.preferredPeakBitRate = 0
        s.statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            DispatchQueue.main.async {
                if it.status == .readyToPlay { self?.event?(i, "ready", ""); self?.event?(i, "frame", "") }
                else if it.status == .failed { self?.event?(i, "error", it.error?.localizedDescription ?? "") }
            }
        }
        s.tcsObs = s.player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            DispatchQueue.main.async {
                if p.timeControlStatus == .waitingToPlayAtSpecifiedRate { self?.event?(i, "buffer", "") }
                else if p.timeControlStatus == .playing { self?.event?(i, "frame", "") }
            }
        }
        if let o = s.endObs { NotificationCenter.default.removeObserver(o) }
        s.endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in self?.event?(i, "end", "") }
        s.player.replaceCurrentItem(with: item)
        s.player.isMuted = i != audio
        s.player.play()
    }

    private func place(_ s: Slot, in b: CGRect) {
        s.view.frame = CGRect(x: b.minX + s.rect.minX * b.width, y: b.minY + s.rect.minY * b.height,
                              width: max(1, s.rect.width * b.width), height: max(1, s.rect.height * b.height))
    }

    func rect(_ i: Int, _ r: CGRect, in bounds: CGRect) {
        guard (0..<4).contains(i), let s = slots[i] else { return }
        s.rect = r; place(s, in: bounds)
    }

    func relayout(in bounds: CGRect) { for s in slots.compactMap({ $0 }) { place(s, in: bounds) } }

    func close(_ i: Int) {
        guard (0..<4).contains(i), let s = slots[i] else { return }
        s.statusObs = nil; s.tcsObs = nil
        if let o = s.endObs { NotificationCenter.default.removeObserver(o); s.endObs = nil }
        s.player.pause(); s.player.replaceCurrentItem(with: nil)
        s.view.isHidden = true
        s.url = ""
    }

    func setAudio(_ i: Int) {
        audio = i
        for (k, s) in slots.enumerated() { s?.player.isMuted = k != i }
    }

    /// Zurück in der App: Fenster laufen weiter (iOS hält sie im Hintergrund an)
    func resumeAll() { for s in slots.compactMap({ $0 }) where !s.url.isEmpty { s.player.play() } }

    func closeAll() {
        for i in 0..<4 { close(i); slots[i]?.view.removeFromSuperview(); slots[i] = nil }
    }
}
