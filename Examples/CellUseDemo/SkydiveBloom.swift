// Copyright © 2026 Hemal Modi. All rights reserved.

import MetalKit
import SwiftUI

/// What a finger is doing to the stone. The drawing loop reads it on every frame.
@MainActor final class OpalTouch {
    var held = false
    /// Movement not drawn yet, in radians: across, then up and down.
    var moved = SIMD2<Float>.zero
    /// Set when the finger lifts: how fast the stone keeps spinning.
    var thrown: Float?
    var tapped = false
    fileprivate var last = CGSize.zero
}

struct SkydiveBloom: View {
    let size: CGFloat
    let mood: OpalMood
    let visible: Bool
    /// The microphone level, 0 to 1. Read on every frame.
    let level: () -> Float
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var fallback = false
    @State private var touch = OpalTouch()
    @Environment(\.dynamicTypeSize) private var textSize
    /// With the largest text this screen scrolls, so a drag has to belong to the page.
    private var isTouchable: Bool { visible && !reduceMotion && !fallback && !textSize.isAccessibilitySize }

    /// The surface follows the finger, then keeps the finger’s speed.
    private var handle: some Gesture {
        DragGesture(minimumDistance:0)
            .onChanged { value in
                let grip = Float(2/max(size,1))
                touch.held = true
                touch.moved += [-Float(value.translation.width-touch.last.width)*grip,Float(value.translation.height-touch.last.height)*grip]
                touch.last = value.translation
            }
            .onEnded { value in
                let grip = Float(2/max(size,1)), isTap = hypot(value.translation.width,value.translation.height) < 8
                touch.held = false
                touch.last = .zero
                touch.tapped = isTap
                touch.thrown = isTap ? 5 : min(16,max(-16,-Float(value.velocity.width)*grip))
            }
    }

    var body: some View {
        Group {
            if fallback {
                if mood == .ready {
                    Image("SkydiveHero").resizable().frame(width:size*OpalView.spread,height:size*OpalView.spread)
                } else { SkydiveEmblem(size:size,mood:mood,lit:mood != .working) }
            } else {
                OpalView(animated:visible && phase == .active && !reduceMotion,
                         mood:mood, level:level, touch:touch, fallback:$fallback)
                    .frame(width:size*OpalView.spread,height:size*OpalView.spread)
            }
        }
        .frame(width:size,height:size*1.2)
        // The light reaches past the stone. Only the stone itself takes touches.
        .allowsHitTesting(false)
        .overlay { Color.clear.contentShape(Circle()).gesture(handle,isEnabled:isTouchable).allowsHitTesting(isTouchable) }
        .onChange(of:isTouchable) { touch.held = false; touch.last = .zero; touch.moved = .zero }
        .accessibilityHidden(true)
    }
}

extension OpalMood {
    /// The still picture of each state. Motion is added to this.
    var look: OpalLook {
        var look = OpalLook()
        switch self {
        case .ready:
            look.lit = [0.5,0.5]
        case .listening:
            look.lit = [0.7,0.7]; look.color = [0.58,1,0.10]; look.amount = 0.84
        case .working:
            look.lit = [0.85,0.2]; look.color = [0.52,0.26,1]; look.amount = 0.84; look.gap = 0.07
        case .asking:
            look.lit = [0.95,0.95]; look.color = [1,0.27,0.05]; look.amount = 0.84; look.gap = 0.09
        case .done:
            look.lit = [0.75,0.75]; look.color = [1,0.72,0.16]; look.amount = 0.8; look.gap = -0.012
        case .offline:
            look.lit = .zero; look.drain = 1
        }
        return look
    }

    /// The look `age` seconds after the state began.
    func look(at time: Float, age: Float, level: Float, spin: Float) -> OpalLook {
        var look = look
        look.time = time
        look.tilt = OpalLook.turned(spin)
        // Two slow waves that never line up, so the glow breathes without a beat.
        let breath = 1 + 0.05*sin(time*1.3) + 0.03*sin(time*2.17+0.6)
        switch self {
        case .ready: look.lit *= breath
        case .listening: look.lit = SIMD2(repeating:0.6+1.1*level)*breath
        case .working:
            let w = 0.5+0.5*cos(age*2.2)
            look.lit = SIMD2(0.2+0.7*w,0.9-0.7*w)
        case .asking:
            look.lit *= breath
            // It turns to face the owner and sways a little while it waits.
            look.tilt = [0.12+0.22*sin(time*0.8),-0.12]
        case .done:
            let pulse = min(1,age*5)*exp(-max(0,age-0.2)*1.9)
            look.lit += SIMD2(repeating:0.95*pulse)
            look.amount += 0.1*pulse
        case .offline: look.tilt = [0.18,-0.12]
        }
        if self != .offline && self != .ready { look.lit *= Self.strike(age) }
        return look
    }

    /// Gas catching: two uneven dips in the first half second, then steady.
    static func strike(_ age: Float) -> Float {
        guard age < 0.6 else { return 1 }
        func dip(_ at: Float, _ width: Float, _ depth: Float) -> Float {
            let d = (age-at)/width
            return depth*exp(-d*d)
        }
        return 1 - dip(0.07,0.035,0.45) - dip(0.24,0.06,0.22)
    }
}

private struct OpalView: UIViewRepresentable {
    /// Canvas width over stone width. The rest is room for the light to fade out.
    static let spread = 2.12
    let animated: Bool
    let mood: OpalMood
    let level: () -> Float
    let touch: OpalTouch
    @Binding var fallback: Bool

    func makeCoordinator() -> Driver { Driver(mood,touch) }

    func makeUIView(context:Context) -> MTKView {
        let view = MTKView(frame:.zero,device:MTLCreateSystemDefaultDevice())
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColorMake(0,0,0,0)
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 30
        view.contentScaleFactor = 2
        view.isPaused = true
        guard let device = view.device else {
            Task { @MainActor in fallback = true }
            return view
        }
        let driver = context.coordinator
        view.delegate = driver
        driver.setup = Task {
            do {
                let glass = try await SkydiveGlass.load(device:device)
                guard !Task.isCancelled else { return }
                driver.glass = glass
                view.isPaused = !driver.animated
                view.draw()
            } catch {
                if !Task.isCancelled { fallback = true }
            }
        }
        return view
    }

    func updateUIView(_ view:MTKView,context:Context) {
        let driver = context.coordinator
        driver.animated = animated
        driver.level = level
        let changed = driver.set(mood)
        view.isPaused = !animated || driver.glass == nil
        if view.isPaused && changed && driver.glass != nil { view.draw() }
    }

    static func dismantleUIView(_ view:MTKView, coordinator:Driver) {
        view.isPaused = true
        view.delegate = nil
        coordinator.setup?.cancel()
        coordinator.glass = nil
    }

    @MainActor final class Driver: NSObject, MTKViewDelegate {
        var animated = false
        var level: () -> Float = { 0 }
        var glass: SkydiveGlass?
        var setup: Task<Void,Never>?
        private var mood: OpalMood
        private var last: CFTimeInterval?
        private var time: Float = 0
        private var age: Float = 10
        private var voice: Float = 0
        private var now: OpalLook
        private let touch: OpalTouch
        /// The slow spin’s place, in full turns.
        private var spin: Float = 0
        /// Radians a second while a flick runs out, nil while the slow spin is in charge.
        private var coasting: Float?
        private var flare: Float = 0
        private var ticked: Float = 0
        private let tick = UISelectionFeedbackGenerator()
        private let knock = UIImpactFeedbackGenerator(style:.soft)

        init(_ mood: OpalMood, _ touch: OpalTouch) {
            self.touch = touch
            self.mood = mood
            now = mood.look
        }

        func set(_ mood: OpalMood) -> Bool {
            guard mood != self.mood else { return false }
            self.mood = mood
            age = 0
            return true
        }

        /// Turns the stone by hand. False means the slow spin should carry on.
        private func handled(_ dt: Float) -> Bool {
            if touch.tapped { touch.tapped = false; flare = 1; knock.impactOccurred() }
            if let speed = touch.thrown { touch.thrown = nil; coasting = speed }
            flare *= exp(-dt*2.4)
            if touch.held {
                coasting = nil
                flare = max(flare,0.35)
                now.tilt.x += touch.moved.x
                now.tilt.y = min(0.75,max(-0.75,now.tilt.y+touch.moved.y))
                touch.moved = .zero
            } else if let speed = coasting {
                touch.moved = .zero
                now.tilt.x += speed*dt
                now.tilt.y += (-0.10-now.tilt.y)*(1-exp(-dt*3))
                // Hand over once it is about as slow as the usual spin.
                coasting = abs(speed) < 0.4 ? nil : speed*exp(-dt*1.5)
                if coasting == nil { spin = OpalLook.turn(facing:now.tilt.x) }
            } else { return false }
            // A click for every twelfth of a turn, like a dial.
            if abs(now.tilt.x-ticked) > .pi/6 { ticked = now.tilt.x; tick.selectionChanged() }
            return true
        }

        func mtkView(_ view:MTKView, drawableSizeWillChange size:CGSize) {
            if view.isPaused && glass != nil { view.draw() }
        }

        func draw(in view:MTKView) {
            // iOS stops an app that draws with Metal in the background.
            guard UIApplication.shared.applicationState != .background,
                  let glass, let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable, let buffer = glass.queue.makeCommandBuffer(),
                  let encoder = buffer.makeRenderCommandEncoder(descriptor:pass) else { return }
            let clock = CACurrentMediaTime()
            let dt = Float(min(0.05,clock-(last ?? clock)))
            last = clock
            if animated {
                time += dt
                age += dt
                // Quick to rise and slower to fall, the way a voice sounds.
                let heard = min(1,max(0,level()))
                voice += (heard-voice)*min(1,dt*(heard > voice ? 18 : 6))
                var goal = mood.look(at:time,age:age,level:voice,spin:spin)
                goal.tilt.x = OpalLook.nearest(goal.tilt.x,to:now.tilt.x)
                let isHandled = handled(dt)
                if !isHandled { spin += dt/OpalLook.turn }
                goal.lit += SIMD2(repeating:0.9*flare)
                let k = 1-exp(-dt*6.5), fast = 1-exp(-dt*26)
                now.time = time
                if !isHandled { now.tilt += (goal.tilt-now.tilt)*k; ticked = now.tilt.x }
                now.color += (goal.color-now.color)*k
                now.amount += (goal.amount-now.amount)*k
                now.gap += (goal.gap-now.gap)*k
                now.drain += (goal.drain-now.drain)*k
                now.lit += (goal.lit-now.lit)*fast
            } else { now = mood.look }
            let size = view.drawableSize
            glass.draw(encoder,look:now,size:[Float(size.width),Float(size.height)])
            buffer.present(drawable)
            buffer.commit()
        }
    }
}
