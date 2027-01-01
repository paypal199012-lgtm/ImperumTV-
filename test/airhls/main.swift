import Foundation
import AVFoundation
setbuf(stdout, nil)
let base = CommandLine.arguments[1]
var t0 = Date(), want = "rot", switches = 0, seen = true, res: [Double] = []
var first = ""
let player = AVPlayer(); var out: AVPlayerItemVideoOutput?
func el() -> Double { Date().timeIntervalSince(t0) }
AirHLS.shared.start(URL(string: base + "/live/a/b/1.ts")!, userAgent: "x") { u in
    print(String(format: "bereit %.2f", el()), u != nil, AirHLS.shared.info, AirHLS.shared.times)
    guard let u = u else { exit(1) }; first = u.absoluteString
    let it = AVPlayerItem(url: u); let o = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]); it.add(o); out = o
    player.replaceCurrentItem(with: it); player.play(); seen = false
}
func colour(_ b: CVPixelBuffer) -> String {
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    let p = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self), i = CVPixelBufferGetBytesPerRow(b) * (CVPixelBufferGetHeight(b) / 2) + 400
    return p[i + 2] > p[i] ? "rot" : "blau"
}
func change() {
    switches += 1; want = switches % 2 == 1 ? "blau" : "rot"; t0 = Date(); seen = false
    AirHLS.shared.change(URL(string: base + "/live/a/b/\(switches % 2 == 1 ? 2 : 1).ts")!) { ok in
        print(String(format: "  Wechsel bereit %.2f", el()), ok)
        let it = AVPlayerItem(url: URL(string: first + "?v=\(switches)")!); let o = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]); it.add(o); out = o
        if switches > 2 { it.preferredForwardBufferDuration = 1 }
        player.replaceCurrentItem(with: it); player.play()
    }
}
Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
    guard let o = out, let it = player.currentItem, o.hasNewPixelBuffer(forItemTime: it.currentTime()), let b = o.copyPixelBuffer(forItemTime: it.currentTime(), itemTimeForDisplay: nil) else { return }
    if !seen && colour(b) == want {
        seen = true; res.append(el()); print(String(format: "Bild %@ nach %.2f s", want, el()), AirHLS.shared.times, AirHLS.shared.fetched)
        if switches == 4 {
            let a = player.currentTime().seconds
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { print("läuft weiter:", player.currentTime().seconds - a, it.errorLog()?.events.count ?? 0, it.error as Any); exit(player.currentTime().seconds - a > 25 ? 0 : 1) }
        } else { DispatchQueue.main.asyncAfter(deadline: .now() + 9) { change() } }
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 170) { print("Zeit um", want, seen, player.currentItem?.error as Any, AirHLS.shared.info); exit(1) }
RunLoop.main.run()
