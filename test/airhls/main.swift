import Foundation
import AVFoundation
setbuf(stdout, nil)
let src = URL(string: CommandLine.arguments[1])!
print("IP", AirHLS.wifiIP() ?? "keine")
let t0 = Date(); let player = AVPlayer(); var out: AVPlayerItemVideoOutput?; var frames = 0
AirHLS.shared.start(src, userAgent: "ImperumTV/1.0 (iPhone)") { u in
    print(String(format: "bereit nach %.1f s:", Date().timeIntervalSince(t0)), u != nil, AirHLS.shared.info)
    guard let u = u else { exit(1) }
    if let s = try? String(contentsOf: u, encoding: .utf8) { print(s) }
    let it = AVPlayerItem(url: u); let o = AVPlayerItemVideoOutput(pixelBufferAttributes: nil); it.add(o); out = o
    player.replaceCurrentItem(with: it); player.play()
}
Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { _ in
    if let o = out, let it = player.currentItem, o.hasNewPixelBuffer(forItemTime: it.currentTime()), o.copyPixelBuffer(forItemTime: it.currentTime(), itemTimeForDisplay: nil) != nil { frames += 1 }
}
Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
    let it = player.currentItem
    print(String(format: "%.0f s", Date().timeIntervalSince(t0)), "Status", it?.status.rawValue ?? -1, "Zeit", String(format: "%.1f", player.currentTime().seconds), "Bilder", frames, "Groesse", it?.presentationSize ?? .zero, "Fehler", it?.error.map { ($0 as NSError).code } ?? 0, (it?.errorLog()?.events ?? []).map { $0.errorStatusCode }, AirHLS.shared.info)
    if Date().timeIntervalSince(t0) > 95 { exit(frames > 1000 && player.currentTime().seconds > 60 ? 0 : 1) }
}
RunLoop.main.run()
