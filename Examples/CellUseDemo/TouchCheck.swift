// Copyright © 2026 Hemal Modi. All rights reserved.

#if DEBUG
import CellUse
import CellUseRuntime
import DeviceHubCore
import DeviceHubMedia
import SwiftUI
import UIKit

/// Taps known places on Opalo’s own blank page and records where they landed:
/// launch with -page touch. Touches nothing outside Opalo.
struct TouchCheck: View {
    @State private var model = ProbeModel()
    @State private var log = [String]()
    /// Where the last touch came down, as fractions of the whole screen.
    @State private var landing: CGPoint?
    var body: some View {
        TouchPad { place, area in
            landing = CGPoint(x:place.x/area.width,y:place.y/area.height)
        }
        .overlay { Text(log.suffix(8).joined(separator:"\n")).font(.body.monospaced()).allowsHitTesting(false) }
        .ignoresSafeArea()
        .task { await run() }
    }

    private static func displays() -> String {
        var bytes = [UInt8](repeating:0,count:4000)
        let size = skydive_display_note(&bytes,bytes.count)
        return String(decoding:bytes.prefix(size),as:UTF8.self)
    }

    private static func standing() -> String {
        switch UIApplication.shared.applicationState { case .active: "in front"; case .inactive: "covered"; default: "away" }
    }

    private func say(_ line: String) { log.append(line); SessionTrace.add(line) }

    private func reach() async {
        let start = Date()
        say("connecting…")
        do { try await model.restorePhone(); say(String(format:"connected in %.1f s. Hold a pose.",Date().timeIntervalSince(start))) }
        catch {
            say("no connection: \(error) \(String(describing:model.lastFailure)) after \(Int(Date().timeIntervalSince(start))) s, \(model.message)")
            if !model.closing { await model.stop() }
        }
    }

    /// Checks every new way the phone is held until two minutes pass.
    private func run() async {
        SessionTrace.add("touch check begins")
        await reach()
        var done = Set<String>()
        var misses = [String:Int]()
        let end = Date().addingTimeInterval(Double(max(20,UserDefaults.standard.integer(forKey:"seconds"))))
        while Date() < end {
            try? await Task.sleep(for:.milliseconds(800))
            if !model.hasSession, !model.connecting { SessionTrace.add("connection lost: \(String(describing:model.lastFailure))"); await reach() }
            let pose = Self.displays().split(separator:"|").first.map(String.init) ?? ""
            guard let frame = model.latestFrame, let session = model.session, frame.metadata.receivedAt.timeIntervalSinceNow > -1.5 else { continue }
            let key = "\(pose)\(frame.image.width)x\(frame.image.height)"
            guard !done.contains(key) else { continue }
            // Let the fold finish before tapping.
            try? await Task.sleep(for:.seconds(1.2))
            guard Self.displays().hasPrefix(pose), let frame = model.latestFrame, "\(pose)\(frame.image.width)x\(frame.image.height)" == key else { continue }
            say("pose \(key)")
            var hits = 0
            // The Duo's cover screen keeps its clock and battery down the right side. Touching them opens Control Center.
            for (x,y) in [(0.25,0.32),(0.7,0.36),(0.5,0.5),(0.25,0.72),(0.7,0.7)] {
                guard UIApplication.shared.applicationState == .active else { SessionTrace.add("  Opalo is covered, not touching"); break }
                landing = nil
                do { try await session.command(CellUseRuntime.nativeCommand(.tap(x:x,y:y),width:frame.image.width,height:frame.image.height)) }
                catch { SessionTrace.add("tap failed \(error)") }
                for _ in 0..<12 where landing == nil { try? await Task.sleep(for:.milliseconds(60)) }
                let near = landing.map { abs($0.x-x) < 0.02 && abs($0.y-y) < 0.02 } ?? false
                if near { hits += 1 }
                SessionTrace.add("  asked \(x),\(y) landed \(landing.map { String(format:"%.3f,%.3f",$0.x,$0.y) } ?? "nowhere, app \(Self.standing())")")
            }
            let now = Self.displays().split(separator:"|").first.map(String.init) ?? ""
            guard now == pose, let after = model.latestFrame, after.image.width == frame.image.width, after.image.height == frame.image.height else {
                say("moved during the test. Hold still, trying again.")
                continue
            }
            guard hits < 5 else { say("all 5 taps landed. Try another pose."); done.insert(key); continue }
            misses[key,default:0] += 1
            say("only \(hits) of 5 landed, try \(misses[key]!), app \(Self.standing())")
            // A hand on the screen or a lock can spoil one try, so a miss counts only when it repeats.
            if misses[key]! == 4 { done.insert(key) }
        }
        await model.stop()
        say("touch check ends")
    }
}

private struct TouchPad: UIViewRepresentable {
    let landed: (CGPoint,CGSize) -> Void
    final class Pad: UIView {
        var landed: ((CGPoint,CGSize) -> Void)?
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let touch = touches.first else { return }
            let space = window?.windowScene?.screen.coordinateSpace
            landed?(space.map { convert(touch.location(in:self),to:$0) } ?? touch.location(in:self),space?.bounds.size ?? bounds.size)
        }
    }
    func makeUIView(context: Context) -> Pad { let pad = Pad(); pad.backgroundColor = .systemBackground; pad.landed = landed; return pad }
    func updateUIView(_ pad: Pad, context: Context) { pad.landed = landed }
}
#endif
