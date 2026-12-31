// Copyright © 2026 Hemal Modi. All rights reserved.

import AVKit
import SwiftUI

/// An optional call-style Picture in Picture window. iOS chooses where it
/// rests; apps can't place it. It is off by default because it appears in the
/// screenshots Opalo sends and can cover a control that needs a tap.
@MainActor final class FloatingWindow: NSObject, @preconcurrency AVPictureInPictureControllerDelegate {
    static let preference = "floating.window"
    let anchor = UIView()
    private var controller: AVPictureInPictureController?
    private var content: FloatingOpal?

    var isShowing: Bool { controller?.isPictureInPictureActive == true }

    override init() {
        super.init()
        anchor.isUserInteractionEnabled = false
        anchor.backgroundColor = .clear
    }

    func begin() {
        guard controller == nil, UserDefaults.standard.object(forKey:Self.preference) as? Bool ?? true,
              AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let content = FloatingOpal()
        content.loadViewIfNeeded()
        let source = AVPictureInPictureController.ContentSource(
            activeVideoCallSourceView:anchor,contentViewController:content)
        let controller = AVPictureInPictureController(contentSource:source)
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = self
        self.content = content
        self.controller = controller
    }

    func end() {
        controller?.stopPictureInPicture()
        controller?.contentSource = nil
        controller = nil
        content = nil
    }

    private var lines = ("Opalo","")
    /// A picture of the screen can still show the words from a moment ago.
    private var recent = [String]()
    /// The loudest microphone bar, 0 to 1, for the stone on the main screen.
    private(set) var voice: Float = 0

    func show(_ lines: (String,String), levels: [Int]) {
        if lines != self.lines { recent = ([self.lines.0,self.lines.1] + recent).prefix(6).map { $0 } }
        self.lines = lines
        voice = Float(levels.max() ?? 0)/8
        content?.show(lines,level:levels.max() ?? 0)
    }

    static func lines(for state: SkydiveAttributes.ContentState) -> (String,String) {
        if let issue = state.issue { return (issue.title,issue.hint) }
        guard let note = state.feedbackNote else { return (state.title,state.phase == .sharing ? "Say what you need" : "") }
        switch note.kind {
        case .progress:
            let parts = note.text.split(separator:"\n",maxSplits:1).map(String.init)
            return (parts.first ?? state.title,parts.count > 1 ? parts[1] : "")
        case .help: return (state.title,note.preview.text)
        case .reply: return ("Answer ready","Open Opalo to read it")
        case .done: return (state.title,"Say what you need next")
        }
    }

    /// True for this window’s own words, so “Next: tap Send” is never taken for a button.
    func says(_ text: String) -> Bool {
        guard isShowing else { return false }
        let seen = text.plain
        if seen.hasPrefix("next ") && ([lines.1] + recent).contains(where:{ $0.hasPrefix("Next:") }) { return true }
        return ([lines.0,lines.1] + recent).contains { line in
            let line = line.plain
            // A long line is cut short with “…” in the window.
            return !line.isEmpty && (seen == line || (seen.count > 9 && line.hasPrefix(String(seen.dropLast(2)))))
        }
    }

    /// The part of the screen under this window, found from its words.
    func place(among items: [ScreenItem]) -> CGRect {
        guard isShowing, let size = content?.view.bounds.size, let label = content?.textFrame, let screen = content?.view.window?.windowScene?.screen.bounds.size ?? Self.screen,
              let top = items.first(where:{ says($0.text) }) else { return .null }
        let isSecond = top.text.plain.hasPrefix("next ") || top.text.plain != lines.0.plain && lines.1.plain.hasPrefix(String(top.text.plain.dropLast(2)))
        let first = isSecond ? top.frame.minY - 24/screen.height : top.frame.minY
        return CGRect(x:top.frame.minX-label.minX/screen.width,y:first-label.minY/screen.height,
                      width:size.width/screen.width,height:size.height/screen.height).insetBy(dx:-0.015,dy:-0.01)
    }

    private static var screen: CGSize? {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds.size
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        content?.float()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        done(true)
    }
}

/// Core Animation keeps this moving while the app is in the background, where
/// Metal is not allowed to draw. Two stills of the opal, dim and lit, fade into each other.
private final class FloatingOpal: AVPictureInPictureVideoCallViewController {
    private let stone = UIView()
    private let base = UIImageView()
    private let glow = UIImageView()
    private var mood = OpalMood.ready
    private let label = UILabel()
    private let nextLabel = UILabel()
    var textFrame: CGRect { label.frame.union(nextLabel.isHidden ? label.frame : nextLabel.frame) }
    private var level = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        preferredContentSize = CGSize(width:300,height:80)
        // iOS always draws this window on a solid card, so keep it small and match the card.
        view.backgroundColor = UIColor(red:0.07,green:0.08,blue:0.1,alpha:1)
        [base,glow].forEach(stone.addSubview)
        dress()
        OpalFrames.shared.prepare { [weak self] in self?.turn() }
        label.font = .systemFont(ofSize:16,weight:.semibold)
        nextLabel.font = .systemFont(ofSize:14)
        nextLabel.textColor = UIColor(white:1,alpha:0.78)
        nextLabel.isHidden = true
        label.textColor = .white
        label.textAlignment = .natural
        for line in [label,nextLabel] {
            line.adjustsFontSizeToFitWidth = true
            line.minimumScaleFactor = 0.85
            line.lineBreakMode = .byTruncatingTail
        }
        label.text = "Opalo"
        [stone,label,nextLabel].forEach(view.addSubview)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let box = view.bounds
        let side = min(box.height*0.56,44)
        let middle = CGPoint(x:14+side/2,y:box.midY)
        stone.bounds = CGRect(x:0,y:0,width:side,height:side)
        stone.center = middle
        let spill = -side*(SkydiveEmblem.spread-1)/2
        for picture in [base,glow] { picture.frame = stone.bounds.insetBy(dx:spill,dy:spill) }
        let left = side+26, width = box.width-left-14
        if nextLabel.isHidden { label.frame = CGRect(x:left,y:box.midY-11,width:width,height:22) }
        else {
            label.frame = CGRect(x:left,y:box.midY-22,width:width,height:22)
            nextLabel.frame = CGRect(x:left,y:box.midY+1,width:width,height:20)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        float()
    }

    /// The window only gets words, so the words decide the colour.
    private static func mood(for lines: (String,String)) -> OpalMood {
        typealias Phase = SkydiveAttributes.Phase
        switch lines.0 {
        case "Opalo", Phase.ready.title, ControlIssue.screen.title, ControlIssue.touch.title: return .ready
        case Phase.sharing.title, ControlIssue.silent.title: return .listening
        case Phase.paused.title, ControlIssue.muted.title, ControlIssue.interrupted.title,
             ControlIssue.disconnected.title, ControlIssue.service.title: return .offline
        case "Needs help", ControlIssue.orientation.title, ControlIssue.safety.title, ControlIssue.confirmation.title: return .asking
        case let words where words == "Your turn to sign in": return .asking
        case "Done", "Answer ready": return .done
        default: return .working
        }
    }

    private func dress() {
        base.image = UIImage(named:mood.image)
        glow.image = mood.litImage.flatMap { UIImage(named:$0) }
        turn()
        light()
    }

    /// Both pictures share one clock, so the stone keeps its place when the state changes.
    private func turn() {
        for (picture,name) in [(base,mood.image),(glow,mood.litImage)] {
            picture.layer.removeAnimation(forKey:"turn")
            guard !UIAccessibility.isReduceMotionEnabled, let name, let frames = OpalFrames.shared.pictures[name] else { continue }
            let a = CAKeyframeAnimation(keyPath:"contents")
            a.values = frames + [frames[0]]
            a.duration = CFTimeInterval(OpalLook.turn)
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false
            a.beginTime = 1
            picture.layer.add(a,forKey:"turn")
        }
    }

    /// Each state's own light. Listening follows the voice instead.
    private func light() {
        glow.layer.removeAnimation(forKey:"light")
        let still = UIAccessibility.isReduceMotionEnabled
        glow.alpha = mood == .listening && !still ? CGFloat(level)/8 : (still && mood != .working ? 0.6 : 0)
        guard !still else { return }
        let a = CAKeyframeAnimation(keyPath:"opacity")
        switch mood {
        case .ready: a.values = [0,0.7,0]; a.duration = 5
        case .working: a.values = [0,0,1,1,0]; a.keyTimes = [0,0.12,0.5,0.62,1]; a.duration = 2.9
        case .asking: a.values = [0.25,1,0.25]; a.duration = 3.4
        case .done: a.values = [0,1,0]; a.keyTimes = [0,0.14,1]; a.duration = 1.9
        case .listening, .offline: return
        }
        a.timingFunctions = Array(repeating:CAMediaTimingFunction(name:.easeInEaseOut),count:a.values!.count-1)
        a.repeatCount = mood == .done ? 1 : .infinity
        a.isRemovedOnCompletion = mood == .done
        glow.layer.add(a,forKey:"light")
    }

    func float() {
        if base.layer.animation(forKey:"turn") == nil { OpalFrames.shared.prepare { [weak self] in self?.turn() } }
        if glow.layer.animation(forKey:"light") == nil && mood != .done { light() }
        guard !UIAccessibility.isReduceMotionEnabled else { return stone.layer.removeAllAnimations() }
        guard stone.layer.animation(forKey:"float") == nil else { return }
        let side = stone.bounds.width
        let poses = FloatPose.path + [FloatPose.path[0]]
        func track(_ key: String, _ values: [CGFloat]) -> CAKeyframeAnimation {
            let a = CAKeyframeAnimation(keyPath:key)
            a.values = values
            a.timingFunctions = Array(repeating:CAMediaTimingFunction(name:.easeInEaseOut),count:values.count-1)
            return a
        }
        let group = CAAnimationGroup()
        group.animations = [
            track("transform.translation.x",poses.map { $0.x*side }),
            track("transform.translation.y",poses.map { $0.y*side }),
            track("transform.rotation.z",poses.map { $0.tilt * .pi/180 }),
            track("transform.scale",poses.map(\.scale))
        ]
        group.duration = FloatPose.leg*Double(poses.count-1)
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false
        stone.layer.add(group,forKey:"float")
    }

    func show(_ lines: (String,String), level: Int) {
        guard isViewLoaded else { return }
        if label.text != lines.0 || nextLabel.text != lines.1 {
            let change = { [self] in
                label.text = lines.0
                nextLabel.text = lines.1
                nextLabel.isHidden = lines.1.isEmpty
                view.setNeedsLayout()
                view.layoutIfNeeded()
            }
            if UIAccessibility.isReduceMotionEnabled { change() }
            else { UIView.transition(with:view,duration:0.2,options:[.transitionCrossDissolve,.allowUserInteraction],animations:change) }
        }
        let mood = Self.mood(for:lines)
        let louder = level > self.level
        let moved = level != self.level
        self.level = level
        if mood != self.mood {
            self.mood = mood
            if UIAccessibility.isReduceMotionEnabled { dress() }
            else { UIView.transition(with:stone,duration:0.35,options:[.transitionCrossDissolve,.allowUserInteraction]) { self.dress() } }
        } else if moved && mood == .listening && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration:louder ? 0.08 : 0.24,delay:0,options:[.curveEaseOut,.beginFromCurrentState]) {
                self.glow.alpha = CGFloat(level)/8
            }
        }
    }
}

struct FloatingAnchor: UIViewRepresentable {
    let window: FloatingWindow
    func makeUIView(context: Context) -> UIView { window.anchor }
    func updateUIView(_ view: UIView, context: Context) {}
}

struct FloatingPreferences: View {
    @AppStorage(FloatingWindow.preference) private var on = true
    var body: some View {
        if AVPictureInPictureController.isPictureInPictureSupported() {
            Section {
                Toggle("Floating window",isOn:$on)
            } footer: {
                Text("Shows a small window over other apps during your next session. It’s part of the screen Opalo sees and can cover buttons, so drag it to a corner or off the edge if a tap misses.")
            }
        }
    }
}
