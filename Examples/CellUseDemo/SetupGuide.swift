// Copyright © 2026 Hemal Modi. All rights reserved.

import AVKit
import SwiftUI

/// A short looping film of what to tap in Settings, with the real pairing code in it.
/// Core Animation plays it, so it keeps moving in the floating window while Settings is open.
final class GuideFilm: UIView {
    private static let size = CGSize(width:320,height:240)
    private static let scene = 2.6
    private static let steps: [(caption: String, rows: [(String,String,UIColor)], target: Int)] = [
        ("Tap ‹ until you see Settings",[("Go back","chevron.left",.systemGray2)],0),
        ("Scroll down, tap Privacy & Security",[("Camera","camera.fill",.systemGray),("Privacy & Security","hand.raised.fill",.systemBlue)],1),
        ("Scroll down, tap Developer Mode",[("Lockdown Mode","lock.fill",.systemGray),("Developer Mode","hammer.fill",.systemGray2)],1),
        ("Tap Pair with Opalo",[("Developer Mode","hammer.fill",.systemGray2),("Pair with Opalo","link",.systemBlue)],1),
        ("Type or paste this code",[],0)
    ]
    private let stage = UIView(), codeLabel = UILabel(), title = UILabel(), done = UILabel()
    private var scenes: [UIView] = [], digits: [UILabel] = [], glows: [UIView] = []
    private let finger = UIView()

    var code: String? { didSet { if code != oldValue { showCode() } } }
    var isPaired = false { didSet { if isPaired != oldValue { showCode() } } }

    override init(frame: CGRect) {
        super.init(frame:frame)
        backgroundColor = UIColor(red:0.07,green:0.08,blue:0.1,alpha:1)
        clipsToBounds = true
        isAccessibilityElement = true
        accessibilityTraits = .image
        stage.bounds = CGRect(origin:.zero,size:Self.size)
        addSubview(stage)
        let strip = UIView(frame:CGRect(x:0,y:0,width:320,height:72))
        strip.backgroundColor = UIColor(red:0.875,green:0.961,blue:0.549,alpha:1)
        label(title,CGRect(x:14,y:0,width:92,height:72),19,.semibold,.black,.natural)
        title.numberOfLines = 2
        label(codeLabel,CGRect(x:100,y:0,width:208,height:72),46,.heavy,.black,.right)
        codeLabel.font = .monospacedDigitSystemFont(ofSize:46,weight:.heavy)
        [title,codeLabel].forEach(strip.addSubview)
        for (index,step) in Self.steps.enumerated() { scenes.append(scene(index,step)) }
        label(done,CGRect(x:20,y:88,width:280,height:136),30,.bold,.white,.center)
        done.numberOfLines = 3
        done.text = "Paired.\nGo back to Opalo."
        finger.frame = CGRect(x:0,y:0,width:46,height:46)
        finger.layer.cornerRadius = 23
        finger.backgroundColor = UIColor(white:1,alpha:0.55)
        finger.layer.borderColor = UIColor.white.cgColor
        finger.layer.borderWidth = 2
        ([strip] + scenes + [finger,done]).forEach(stage.addSubview)
        showCode()
    }

    required init?(coder: NSCoder) { nil }

    private func label(_ label: UILabel, _ frame: CGRect, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor, _ align: NSTextAlignment) {
        label.frame = frame
        label.font = .systemFont(ofSize:size,weight:weight)
        label.textColor = color
        label.textAlignment = align
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.contentScaleFactor = 6
    }

    private func scene(_ index: Int, _ step: (caption: String, rows: [(String,String,UIColor)], target: Int)) -> UIView {
        let view = UIView(frame:CGRect(x:0,y:72,width:320,height:168))
        let caption = UILabel()
        label(caption,CGRect(x:14,y:124,width:292,height:38),21,.semibold,.white,.center)
        caption.text = "\(index+1). \(step.caption)"
        view.addSubview(caption)
        for (place,row) in step.rows.enumerated() {
            let card = UIView(frame:CGRect(x:14,y:12+CGFloat(place)*56,width:292,height:50))
            card.backgroundColor = UIColor(white:0.17,alpha:1)
            card.layer.cornerRadius = 14
            if place == step.target {
                let glow = UIView(frame:card.bounds)
                glow.backgroundColor = UIColor(red:0.42,green:0.2,blue:0.92,alpha:1)
                glow.layer.cornerRadius = 14
                glow.alpha = 0
                card.addSubview(glow)
                glows.append(glow)
            }
            let icon = UIImageView(image:UIImage(systemName:row.1,withConfiguration:UIImage.SymbolConfiguration(pointSize:17,weight:.semibold)))
            icon.frame = CGRect(x:12,y:10,width:30,height:30)
            icon.contentMode = .center
            icon.tintColor = .white
            icon.backgroundColor = row.2
            icon.layer.cornerRadius = 7
            let name = UILabel()
            label(name,CGRect(x:54,y:0,width:206,height:50),21,.medium,.white,.natural)
            name.text = row.0
            let arrow = UIImageView(image:UIImage(systemName:"chevron.right"))
            arrow.frame = CGRect(x:266,y:17,width:11,height:16)
            arrow.tintColor = UIColor(white:1,alpha:0.4)
            [icon,name,arrow].forEach(card.addSubview)
            view.addSubview(card)
        }
        if step.rows.isEmpty {
            for place in 0..<6 {
                let box = UIView(frame:CGRect(x:16+CGFloat(place)*49,y:30,width:43,height:62))
                box.backgroundColor = UIColor(white:0.17,alpha:1)
                box.layer.cornerRadius = 11
                let digit = UILabel()
                label(digit,box.bounds,34,.bold,.white,.center)
                box.addSubview(digit)
                digits.append(digit)
                view.addSubview(box)
            }
        }
        return view
    }

    private func showCode() {
        let numbers = Array(code ?? "")
        title.text = isPaired ? "Done" : "Your code"
        codeLabel.text = isPaired ? "✓" : numbers.count == 6 ? "\(String(numbers[0...2])) \(String(numbers[3...5]))" : "••• •••"
        for (place,digit) in digits.enumerated() { digit.text = numbers.indices.contains(place) ? String(numbers[place]) : "•" }
        done.isHidden = !isPaired
        for view in scenes + [finger] { view.isHidden = isPaired }
        accessibilityLabel = isPaired ? "Paired. Go back to Opalo." : "Guide. In Settings, tap Back until you see the main list, then tap Privacy and Security, then Developer Mode, then Pair with Opalo, and enter the code."
            + (code.map { " Your code is " + $0.map(String.init).joined(separator:" ") + "." } ?? "")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = min(bounds.width/Self.size.width,bounds.height/Self.size.height)
        stage.transform = CGAffineTransform(scaleX:scale,y:scale)
        stage.center = CGPoint(x:bounds.midX,y:bounds.midY)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { play() }
    }

    func play() {
        let whole = Self.scene*Double(scenes.count), still = UIAccessibility.isReduceMotionEnabled
        func loop(_ layer: CALayer, _ key: String, _ values: [Any], _ times: [Double], smooth: Bool = true) {
            let a = CAKeyframeAnimation(keyPath:key)
            a.values = values
            a.keyTimes = times.map { NSNumber(value:min(1,max(0,$0/whole))) }
            if smooth { a.timingFunctions = Array(repeating:CAMediaTimingFunction(name:.easeInEaseOut),count:values.count-1) }
            a.duration = whole
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false
            a.beginTime = 1
            layer.add(a,forKey:key)
        }
        var path: [CGPoint] = [], pathTimes: [Double] = [], press: [CGFloat] = [], pressTimes: [Double] = []
        for (index,view) in scenes.enumerated() {
            let from = Double(index)*Self.scene, to = from+Self.scene, isFirst = index == 0, isLast = index == scenes.count-1
            loop(view.layer,"opacity",isFirst ? [1,1,0,0,1] : [0,0,1,1,isLast ? 0 : 0,0],
                 isFirst ? [0,to-0.2,to,whole-0.2,whole] : [0,from-0.2,from,to-0.2,to,whole])
            guard !Self.steps[index].rows.isEmpty else { continue }
            let target = CGPoint(x:226,y:72+12+CGFloat(Self.steps[index].target)*56+27)
            path += [CGPoint(x:290,y:310),target,target,CGPoint(x:290,y:310)]
            pathTimes += [from+0.15,from+1.1,to-0.5,to-0.05]
            press += [1,1,0.72,1,1]
            pressTimes += [from+0.05,from+1.15,from+1.4,from+1.65,to-0.02]
            loop(glows[index].layer,"opacity",[0,0,0.75,0.75,0,0],[0,from+1.3,from+1.45,to-0.1,to,whole+0.001])
        }
        for (place,digit) in digits.enumerated() {
            let at = Self.scene*Double(Self.steps.count-1)+0.3+Double(place)*0.2
            loop(digit.layer,"opacity",[0,0,1,1],[0,at,at+0.1,whole])
        }
        finger.alpha = still ? 0 : 1
        guard !still else { return }
        loop(finger.layer,"position",([CGPoint(x:290,y:310)] + path + [CGPoint(x:290,y:310)]).map { NSValue(cgPoint:$0) },[0] + pathTimes + [whole])
        loop(finger.layer,"transform.scale",[1] + press + [1],[0] + pressTimes + [whole])
    }
}

/// The film in a floating window, over Settings.
@MainActor final class SetupGuide: NSObject, @preconcurrency AVPictureInPictureControllerDelegate {
    let inline = GuideFilm()
    private let floating = GuideFilm()
    private var controller: AVPictureInPictureController?
    var canFloat: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    func show(_ code: String?, paired: Bool) {
        for film in [inline,floating] { film.code = code; film.isPaired = paired }
    }

    /// Call while the film is on screen. iOS then moves it into the window when the app is left.
    func ready() {
        guard controller == nil, canFloat else { return }
        // iOS opens the window only for an app that is playing. Other sound keeps going.
        try? AVAudioSession.sharedInstance().setCategory(.playback,options:.mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        let content = AVPictureInPictureVideoCallViewController()
        content.preferredContentSize = CGSize(width:320,height:240)
        floating.frame = content.view.bounds
        floating.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        content.view.addSubview(floating)
        let controller = AVPictureInPictureController(contentSource:.init(activeVideoCallSourceView:inline,contentViewController:content))
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = self
        self.controller = controller
    }

    /// Opens the window now, for when iOS wouldn’t do it on its own.
    func float() {
        SessionTrace.add("guide can float: \(controller?.isPictureInPicturePossible == true)")
        controller?.startPictureInPicture()
    }

    func end() {
        guard let controller else { return }
        controller.stopPictureInPicture()
        controller.contentSource = nil
        self.controller = nil
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        floating.play()
        SessionTrace.add("guide is floating")
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) {
        SessionTrace.add("guide can’t float: \(error)")
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) { done(true) }
}

struct GuideView: UIViewRepresentable {
    let guide: SetupGuide
    func makeUIView(context: Context) -> GuideFilm { guide.inline }
    func updateUIView(_ view: GuideFilm, context: Context) {}
}
