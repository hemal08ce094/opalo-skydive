// Copyright © 2026 Hemal Modi. All rights reserved.
// Includes parts of cell-use by Raynan Wuyep and contributors, Apache License 2.0.

import AVFoundation
import UIKit
import UserNotifications
import CellUse
import CellUseRuntime
import DeviceHubClient
import DeviceHubCore
import DeviceHubMedia
import Foundation
@preconcurrency import WebRTC

private struct IncomingEvent: Sendable {
    let data: Data
    let arrival: Double
}

private struct IncomingFeedback: Sendable {
    let feedback: FastFeedback
    let arrival: Double
}

private final class Events: NSObject, RTCDataChannelDelegate {
    let stream: AsyncStream<IncomingEvent>
    let feedbackStream: AsyncStream<IncomingFeedback>
    private let sink: AsyncStream<IncomingEvent>.Continuation
    private let feedbackSink: AsyncStream<IncomingFeedback>.Continuation
    override init() {
        (stream,sink) = AsyncStream.makeStream(of:IncomingEvent.self,bufferingPolicy:.bufferingOldest(128))
        (feedbackStream,feedbackSink) = AsyncStream.makeStream(of:IncomingFeedback.self,bufferingPolicy:.bufferingOldest(256))
        super.init()
    }
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        if dataChannel.readyState == .closed {
            sink.finish()
            feedbackSink.finish()
        }
    }
    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        let arrival = ProcessInfo.processInfo.systemUptime
        if let fast = ReplyPipeline.extractFastFeedback(from:buffer.data) {
            if case .ignore = fast { return }
            if case .dropped = feedbackSink.yield(IncomingFeedback(feedback:fast,arrival:arrival)) {
                if case .inkBatch = fast {
                    if case .dropped = sink.yield(IncomingEvent(data:buffer.data,arrival:arrival)) { sink.finish() }
                }
            }
            return
        }
        if case .dropped = sink.yield(IncomingEvent(data:buffer.data,arrival:arrival)) { sink.finish() }
    }
    func finish() {
        sink.finish()
        feedbackSink.finish()
    }
}

@MainActor @Observable final class GlideLive {
    private static let ssl: Void = { RTCInitializeSSL() }()
    @ObservationIgnored private var capture: SkydiveAudio?
    @ObservationIgnored private var voice: LocalVoice?
    @ObservationIgnored private var errand: Task<Void,Never>?
    @ObservationIgnored private var proposal: (step: Step, turn: Turn)?
    @ObservationIgnored private var unfinished: Turn?
    /// A finished comparison that hasn’t been shown yet.
    @ObservationIgnored var comparison: UUID?
    /// The owner’s words that the last question was about, such as “my bank”.
    /// What ChatGPT voice last said it was doing.
    @ObservationIgnored private var spokenWhy = ""
    /// True while the goal loop writes its own, more detailed steps.
    @ObservationIgnored var ownSteps = false
    /// What was last seen under Opalo’s own window, and the page it belongs to.
    @ObservationIgnored var under: (area: CGRect, page: ScreenView, view: ScreenView)?
    @ObservationIgnored var remembering = ""
    /// A local request is being carried out, and steps added to it since.
    @ObservationIgnored var working = false
    @ObservationIgnored var added = [String]()
    @ObservationIgnored private var act: ((Turn, Step?) async -> Void)?
    private(set) var engine = Engine.chatGPT
    @ObservationIgnored private var callFactory: RTCPeerConnectionFactory?
    private(set) var active = false
    private(set) var connected = false
    private(set) var message = ""
    private(set) var note: SessionNote?
    private var lastHelp: (text:String, time:Double)?
    private var lastServerReplyAt = -Double.infinity
    private var noteExpiry: Task<Void,Never>?
    private var acceptingNotesSince = Double.infinity

    private func display(_ next: SessionNote?, arrival: Double? = nil) {
        guard streaming else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if ReplyPipeline.shouldIgnoreDisplay(
            incoming:next,
            current:note,
            isLocal:arrival == nil,
            sinceLastServerReply:now - lastServerReplyAt
        ) { return }
        if let next, next.kind == .help, arrival == nil {
            if let lastHelp, lastHelp.text == next.text, now - lastHelp.time < 15 { return }
            lastHelp = (next.text,now)
        }
        guard note != next || arrival != nil else { return }
        let start = ProcessInfo.processInfo.systemUptime
        noteExpiry?.cancel()
        note = next
        if let next, next.needsAlert, arrival != nil {
            lastServerReplyAt = start
        }
        var islandRequested: Bool?
        if let next {
            let hidePreview = UserDefaults.standard.bool(forKey:"replies.private")
            let preview = next.islandPreview(hidden:hidePreview)
            if next.needsAlert {
                let requested = activity.requestReply(preview,hidden:hidePreview)
                islandRequested = requested
                if !requested && leftApp {
                    deliverFallbackNotification(preview,hidden:hidePreview)
                }
            } else {
                activity.update(.feedback(preview))
            }
        } else {
            activity.update(audioReady ? .sharing : .ready)
        }
        diagnostics.record(.feedback,.processed,since:start,arrival:arrival,
            notice:next.flatMap { GlideReport.Notice(rawValue:$0.kind.rawValue) } ?? .cleared,
            islandRequested:islandRequested)
        guard let next else { return }
        let lifetime: Int = switch next.kind {
        case .reply: 24
        case .done, .help: 18
        case .progress: 5
        }
        noteExpiry = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(lifetime)) } catch { return }
            self?.display(nil)
        }
    }

    private func deliverFallbackNotification(_ preview: SessionNote, hidden: Bool) {
        let title = SessionActivity.alertTitle(for:preview.kind,hidden:hidden)
        let body = hidden ? "Open Opalo to read the reply." : preview.text
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            let status = settings.authorizationStatus
            guard status == .authorized || status == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.interruptionLevel = .active
            let request = UNNotificationRequest(
                identifier:"skydive-reply-\(UUID().uuidString)",
                content:content,
                trigger:nil
            )
            try? await center.add(request)
        }
    }

    private func clearNotes() {
        lastHelp = nil
        lastServerReplyAt = -Double.infinity
        acceptingNotesSince = .infinity
        noteExpiry?.cancel()
        noteExpiry = nil
        note = nil
    }
    private(set) var issue: ControlIssue? {
        didSet { activity.setIssue(issue) }
    }
    private(set) var inputs = 0
    @ObservationIgnored private let activity = SessionActivity()
    @ObservationIgnored let floating = FloatingWindow()
    private var run: Task<Void,Never>?
    private var pump: Task<Void,Never>?
    private var feedbackPump: Task<Void,Never>?
    /// The app Opalo last opened.
    var front: InstalledApp?
    /// Siri’s answer may still be on screen.
    var siriOpen = false
    private var heartbeat: Task<Void,Never>?
    private var awake: Task<Void,Never>?
    private var audioMonitor: Task<Void,Never>?
    private(set) var audioReady = false
    private(set) var quietInput = false
    private weak var frameModel: ProbeModel?
    private var peer: RTCPeerConnection?
    private var channel: RTCDataChannel?
    private var events: Events?
    private(set) var cursor = GlideCursor(width:720,height:1560)
    private var receipts: [String:[String:Any]] = [:]
    @ObservationIgnored let diagnostics = GlideDiagnostics()
    @ObservationIgnored private let frameGate = SignalGate()
    @ObservationIgnored private var audioObserver: NSObjectProtocol?
    private var failure: GlideReport.End = .connectionFailed
    private var origin = 0.0
    private var frameTime = Date.distantPast
    private(set) var lastAction = Date.distantPast
    private var checking = false
    private var generation = UUID()
    private var device: DeviceSession?
    private var originalSize = CGSize.zero
    @ObservationIgnored let launcher = PairedLauncher()
    private var failedLaunches = Set<QuickLaunch>()
    private var leftApp = false
    private(set) var shareAfter = Date.distantFuture

    private(set) var paused = false
    private(set) var failedInputs = 0
    private var transition = UUID()
    private var microphone: RTCAudioTrack?
    private var contactTimeout: Task<Void,Never>?
    private var scrollInFlight = false
    private var feedback = NavigationFeedback()
    private var contactStart = 0.0
    private var lastMovement = 0.0
    private var touching = false
    /// Off for the rest of a request once an app didn’t take pasted words.
    var canPaste = true
    var missed = 0
    /// A tap, swipe or key is on its way. Releasing everything now would break it and end the connection.
    private var delivering = false

    private func cancelContact() {
        contactTimeout?.cancel()
        contactTimeout = nil
        guard touching || cursor.dragStart != nil else { return }
        cursor = cursor.fresh
        transition = UUID()
        frameGate.signal()
        if touching, let device { Task { try? await device.command(.releaseAllInput) } }
        touching = false
    }

    /// Folding or turning a Duo lights another screen. Drop anything aimed at the
    /// old one and wait for a new picture before the next command.
    private func followShape(_ frame: RemoteDisplayFrame) {
        let size = CGSize(width:frame.image.width,height:frame.image.height)
        guard size != originalSize, frame.isUpright else { return }
        cancelContact()
        originalSize = size
        cursor = cursor.fresh
        cursor.screen = ScreenShape.place(size,on:CGSize(width:cursor.width,height:cursor.height))
        transition = UUID()
        shareAfter = max(shareAfter,Date().addingTimeInterval(0.35))
        frameTime = .distantPast
        frameGate.signal()
        SessionTrace.add("screen is now \(Int(size.width))x\(Int(size.height))")
    }

    private func resetTouchTimeout() {
        contactTimeout?.cancel()
        contactTimeout = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(6)) } catch { return }
            self?.cancelContact()
        }
    }


    private weak var usageAccount: GlideAccount?
    private var armed = false
    var streaming: Bool { connected && armed }

    private(set) var needsUnmute = false

    func resumeFromButton(_ model: ProbeModel) {
        guard paused else { return }
        if needsUnmute {
            do { try AVAudioApplication.shared.setInputMuted(false) }
            catch { message = "Couldn’t unmute Opalo."; return }
        }
        resume(model)
    }

    func resume(_ model: ProbeModel) {
        guard connected, !leftApp, !armed, !model.backgrounded,
              let device, model.session?.id == device.id else { return }
        transition = UUID()
        needsUnmute = false
        paused = false
        armed = true
        shareAfter = Date()
        frameTime = .distantPast
        do {
            if AVAudioSession.sharedInstance().category == .record { try PhoneMic.activate() }
            else { try Self.activateAudio() }
        } catch { audioFailed(); return }
        microphone?.isEnabled = true
        if voice == nil {
            guard capture?.startCapture() == true else {
                recordInput()
                audioFailed()
                return
            }
        }
        diagnostics.sharing(true)
        acceptingNotesSince = ProcessInfo.processInfo.systemUptime
        issue = nil
        activity.ensureActive()
        activity.update(.ready)
        if let voice { listen(voice); return }
        if let capture { activity.follow(capture) }
        monitorAudio()
    }

    private func recordInput() {
        guard let capture else { return }
        let session = AVAudioSession.sharedInstance()
        diagnostics.route(muted:AVAudioApplication.shared.isInputMuted,
                          builtIn:session.currentRoute.inputs.contains { $0.portType == .builtInMic },
                          recordingOnly:session.category == .record, signal:capture.hasSignal)
        diagnostics.input(frames:Int(capture.inputFrames), forwarded:Int(capture.deliveredFrames),
                          signal:capture.hasSignal, status:capture.lastStatus)
    }

    private func monitorAudio() {
        audioMonitor?.cancel()
        audioReady = false
        quietInput = false
        message = "Starting the microphone…"
        guard let pc = peer else { return }
        audioMonitor = Task {
            var health = AudioHealth(now:ProcessInfo.processInfo.systemUptime)
            while !Task.isCancelled && streaming {
                do { try await Task.sleep(for:.milliseconds(audioReady ? 500 : (quietInput ? 400 : 125))) } catch { return }
                guard !Task.isCancelled, streaming, peer === pc else { return }
                let counters: MediaCounters = await withCheckedContinuation { reply in
                    pc.statistics { report in
                        var sample = MediaCounters()
                        for stat in report.statistics.values {
                            sample.include(type:stat.type,values:stat.values)
                        }
                        reply.resume(returning:sample)
                    }
                }
                guard !Task.isCancelled, streaming, peer === pc else { return }
                recordInput()
                if AVAudioApplication.shared.isInputMuted {
                    pause()
                    issue = .muted
                    needsUnmute = true
                    message = "Opalo’s microphone is muted."
                    return
                }
                diagnostics.media(audio:counters.audioPackets,video:counters.videoPackets,
                                  seconds:counters.sampledSeconds,energy:counters.energy)
                var measured = counters
                measured.rawSignal = capture?.hasSignal
                measured.deliveredFrames = capture?.deliveredFrames
                switch health.update(measured,now:ProcessInfo.processInfo.systemUptime) {
                case .pending: break
                case .flowing:
                    if !audioReady {
                        diagnostics.firstSound()
                        audioReady = true
                        if note == nil { activity.update(.sharing) }
                        quietInput = false
                        message = "What would you like to do?"
                    }
                case .quiet:
                    if !quietInput {
                        audioReady = false
                        quietInput = true
                        message = "Try Voice Memos with Opalo closed. If that’s silent too, restart your iPhone."
                    }
                case .noVideo:
                    stop("Your screen wasn’t sending. Start a new session to retry.", .connectionFailed)
                    return
                case .restart:
                    audioReady = false
                    quietInput = false
                    diagnostics.restartedAudio()
                    message = "Reconnecting the microphone…"
                    microphone?.isEnabled = false
                    capture?.stopCapture()
                    do {
                        try await Task.sleep(for:.milliseconds(250))
                        guard !Task.isCancelled, streaming, peer === pc else { return }
                        try AVAudioSession.sharedInstance().setActive(false)
                        try PhoneMic.activate(alternate:true)
                        microphone?.isEnabled = true
                        guard capture?.startCapture() == true else {
                            recordInput()
                            audioFailed()
                            return
                        }
                    } catch {
                        guard !Task.isCancelled, streaming, peer === pc else { return }
                        audioFailed()
                        return
                    }
                case .stalled:
                    audioFailed()
                    return
                }
            }
        }
    }

    private func audioFailed() {
        stop("The microphone stopped sending audio. Start a new session to retry.", .connectionFailed)
    }

    func pause() {
        guard streaming else { return }
        launcher.cancelLaunch()
        transition = UUID()
        cancelContact()
        armed = false
        paused = true
        frameGate.signal()
        shareAfter = .distantFuture
        frameTime = .distantPast
        audioMonitor?.cancel(); audioMonitor = nil; audioReady = false
        microphone?.isEnabled = false
        capture?.stopCapture()
        errand?.cancel(); errand = nil; proposal = nil; unfinished = nil
        voice?.stop()
        recordInput()
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        diagnostics.sharing(false)
        clearNotes()
        issue = nil
        activity.update(.paused)
        message = "Your screen and microphone are off."
    }

    private func startFloating() {
        floating.begin()
        activity.onChange = { [weak self, weak floating] state in
            // Between two steps there’s briefly no message. Keep the last one instead of saying “Listening”.
            if self?.working == true, state.feedbackNote == nil, state.issue == nil { return }
            floating?.show(FloatingWindow.lines(for:state),levels:state.levels) }
    }

    #if DEBUG
    /// Shows the Island and window without a session: launch with -floatingDemo YES.
    @ObservationIgnored private var demo = false
    func floatingDemo() {
        guard !active, !demo, UserDefaults.standard.bool(forKey:"floatingDemo") else { return }
        demo = true
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        activity.start()
        startFloating()
        activity.update(.sharing)
    }
    #endif

    func background(_ value: Bool) {
        #if DEBUG
        if demo {
            if value { _ = UIApplication.shared.beginBackgroundTask(expirationHandler:nil) }
            activity.setBackgrounded(value)
        }
        #endif
        guard active, leftApp != value else { return }
        cancelContact()
        leftApp = value
        activity.setBackgrounded(value)
        guard connected else {
            if value { stop("Stay in Opalo while the session connects.", .setupInterrupted) }
            return
        }
        transition = UUID()
        frameGate.signal()
        frameTime = .distantPast
        cursor = cursor.fresh
        if armed { shareAfter = Date().addingTimeInterval(0.25) }
    }

    func stop(_ reason: String = "Session ended.", _ end: GlideReport.End = .stopped) {
        guard active else { return }
        SessionTrace.add("session stops: \(end) \(reason)")
        if voice == nil { let isNormal = end == .stopped || end == .hangup; RunLog.shared.end(isNormal ? .done : .stopped,isNormal ? "" : reason) }
        spokenWhy = ""
        launcher.cancelLaunch()
        if let audioObserver { NotificationCenter.default.removeObserver(audioObserver) }
        audioObserver = nil
        cancelContact()
        recordInput()
        capture?.stopCapture()
        errand?.cancel(); errand = nil; proposal = nil; unfinished = nil
        voice?.finish(); voice = nil; act = nil
        ScreenPicture.shared.forget()
        clearNotes()
        let failureIssue: ControlIssue? = switch end {
        case .phoneDisconnected: .disconnected
        case .channelClosed, .serviceEnded, .serviceError: .service
        case .confirmation: .confirmation
        default: nil
        }
        activity.end(issue:failureIssue)
        activity.onChange = nil
        floating.end()
        issue = nil
        diagnostics.finish(end)
        if let usageAccount { diagnostics.measureEnd(usageAccount) }
        needsUnmute = false
        active = false; connected = false; generation = UUID()
        armed = false; paused = false
        audioMonitor?.cancel(); audioMonitor = nil; audioReady = false
        microphone?.isEnabled = false; microphone = nil
        transition = UUID()
        frameGate.signal()
        frameModel?.liveFrameSignal?.finish()
        frameModel?.liveFrameSignal = nil
        if let model = frameModel, let id = device?.id {
            // Stop local capture too. Leave the paired VPN available.
            Task { @MainActor in
                guard !self.active, model.session?.id == id, !model.closing else { return }
                await model.stop()
            }
        }
        frameModel = nil
        heartbeat?.cancel(); heartbeat = nil
        awake?.cancel(); awake = nil
        feedbackPump?.cancel(); feedbackPump = nil
        run?.cancel(); pump?.cancel(); run = nil; pump = nil
        events?.finish(); events = nil
        channel?.delegate = nil; channel?.close(); channel = nil
        peer?.close(); peer = nil; device = nil
        callFactory = nil
        capture = nil
        try? AVAudioSession.sharedInstance().setPreferredInput(nil)
        try? AVAudioSession.sharedInstance().setActive(false,options:.notifyOthersOnDeactivation)
        message = end == .stopped || end == .hangup ? "" : reason
    }

    func start(_ model: ProbeModel, _ account: GlideAccount, meter: Task<AccountUsage?,Never>, tappedAt: Double) {
        engine = .current
        guard !active, model.canArmControlDemo, let session = model.session,
              let frame = model.latestFrame, frame.isUpright else {
            message = "Connect your iPhone in portrait first."; return
        }
        active = true; message = "Connecting…"; device = session
        frameModel = model
        origin = ProcessInfo.processInfo.systemUptime
        failedInputs = 0; frameTime = .distantPast; lastAction = .distantPast
        failedLaunches.removeAll()
        leftApp = false; checking = false; inputs = 0; receipts.removeAll()
        originalSize = CGSize(width:frame.image.width,height:frame.image.height)
        let canvas = ScreenShape.canvas(originalSize)
        cursor = GlideCursor(width:Int(canvas.width),height:Int(canvas.height))
        cursor.screen = ScreenShape.place(originalSize,on:canvas)
        let id = generation
        feedback = NavigationFeedback()
        diagnostics.onFinish = { [engine] in UsageStats.shared.ended($0,engine) }
        diagnostics.start(at:origin,tappedAt:tappedAt)
        UsageStats.shared.count("session_started",["engine":.text(engine.rawValue),"network":.text(PhoneNetwork.shared.word)])
        usageAccount = account
        diagnostics.measureStart(meter)
        failure = .connectionFailed
        audioObserver = NotificationCenter.default.addObserver(forName:AVAudioSession.interruptionNotification,
            object:AVAudioSession.sharedInstance(),queue:.main) { [weak self] note in
            guard let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  type == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in
                guard let self, self.generation == id else { return }
                self.diagnostics.interruption()
                if self.streaming {
                    self.pause()
                    self.issue = .interrupted
                    self.message = ControlIssue.interrupted.hint
                }
            }
        }
        run = Task {
            do {
                guard await AVAudioApplication.requestRecordPermission() else { throw GlideError("Allow microphone access in Settings.") }
                try Task.checkCancellation()
                if let planner = engine.planner { try await connectLocal(model,planner) }
                else { try await connect(model,account) }
            } catch { if generation == id { stop(error.localizedDescription, failure) } }
        }
    }

    private static func activateAudio() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord,mode:.default,options:[.defaultToSpeaker,.allowBluetoothHFP,.mixWithOthers])
        try? audio.setPreferredSampleRate(48000)
        try? audio.setPreferredIOBufferDuration(0.01)
        try? audio.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try audio.setActive(true)
    }

    private func connect(_ model: ProbeModel, _ account: GlideAccount) async throws {
        try Self.activateAudio()
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        _ = Self.ssl
        let io = SkydiveAudio()
        capture = io
        let factory = RTCPeerConnectionFactory(encoderFactory:RTCDefaultVideoEncoderFactory(),
            decoderFactory:RTCDefaultVideoDecoderFactory(),audioDevice:io)
        callFactory = factory
        let constraints = RTCMediaConstraints(mandatoryConstraints:nil,optionalConstraints:nil)
        guard let pc = factory.peerConnection(with:config,constraints:constraints,delegate:nil) else {
            throw GlideError("WebRTC could not start.")
        }
        peer = pc
        let mic = factory.audioTrack(withTrackId:"mic")
        let source = factory.videoSource(forScreenCast:true)
        let capturer = RTCVideoCapturer(delegate:source)
        let video = factory.videoTrack(with:source,trackId:"screen")
        let send = RTCRtpTransceiverInit()
        send.direction = .sendOnly
        mic.isEnabled = false
        microphone = mic
        guard pc.add(mic,streamIds:["glide"]) != nil else { throw GlideError("Microphone track unavailable.") }
        guard let screen = pc.addTransceiver(with:video,init:send) else { throw GlideError("Screen track unavailable.") }
        let dc = RTCDataChannelConfiguration()
        dc.isNegotiated = true; dc.channelId = 0; dc.isOrdered = true
        guard let data = pc.dataChannel(forLabel:"",configuration:dc) else { throw GlideError("No command channel.") }
        let listener = Events()
        events = listener; channel = data; data.delegate = listener
        let offer = try await pc.offer(for:constraints)
        try Task.checkCancellation()
        try await pc.setLocalDescription(offer)
        for _ in 0..<150 where pc.iceGatheringState != .complete { try await Task.sleep(for:.milliseconds(20)) }
        try Task.checkCancellation()
        let answer = try await account.answer(pc.localDescription?.sdp ?? offer.sdp,width:cursor.width,height:cursor.height,pairedLaunchAvailable:skydive_launch_available())
        try Task.checkCancellation()
        try await pc.setRemoteDescription(RTCSessionDescription(type:.answer,sdp:answer))
        for _ in 0..<750 where data.readyState != .open { try await Task.sleep(for:.milliseconds(20)) }
        try Task.checkCancellation()
        guard data.readyState == .open else { throw GlideError("Could not open ChatGPT voice’s command channel.") }
        let parameters = screen.sender.parameters
        parameters.degradationPreference = NSNumber(value:RTCDegradationPreference.maintainResolution.rawValue)
        screen.sender.parameters = parameters
        activity.streams = true
        activity.setBackgrounded(leftApp)
        activity.start()
        startFloating()
        diagnostics.connected()
        connected = true
        resume(model)
        try Task.checkCancellation()
        watchScreen(model,isOpen:{ data.readyState == .open }) { pixel in
            source.capturer(capturer,didCapture:RTCVideoFrame(buffer:RTCCVPixelBuffer(pixelBuffer:pixel),rotation:._0,
                timeStampNs:Int64(ProcessInfo.processInfo.systemUptime*1e9)))
        }
        feedbackPump = Task(priority:.userInitiated) { [weak self] in
            for await item in listener.feedbackStream {
                guard !Task.isCancelled, let self else { return }
                self.receiveFastFeedback(item.feedback,arrival:item.arrival)
            }
        }
        for await bytes in listener.stream {
            try Task.checkCancellation()
            try await receive(bytes.data,model,arrival:bytes.arrival)
        }
        try Task.checkCancellation()
        stop("Channel closed.", .channelClosed)
    }

    // MARK: Sessions that don't use ChatGPT voice

    func begin(_ voice: LocalVoice, _ model: ProbeModel, _ planner: any Planner) {
        self.voice = voice
        message = "Preparing speech recognition…"
        act = { [weak self, weak model] turn, first in
            guard let self, let model else { return }
            await advance(turn,model,planner,first:first)
        }
    }

    func opened(_ model: ProbeModel) {
        activity.streams = false
        activity.setBackgrounded(leftApp)
        activity.start()
        startFloating()
        diagnostics.connected()
        connected = true
        resume(model)
        watchScreen(model,isOpen:{ true },publish:{ _ in })
    }

    private func listen(_ voice: LocalVoice) {
        activity.follow(voice)
        message = "Starting the microphone…"
        audioReady = false
        let id = generation
        audioMonitor = Task {
            do {
                voice.vocabulary = InstalledApps.current().map(\.name)
                try await voice.start()
                guard !Task.isCancelled, generation == id, streaming else { return voice.stop() }
                audioReady = true
                diagnostics.firstSound()
                activity.update(.sharing)
                message = "What would you like to do?"
            } catch { if generation == id, !Task.isCancelled { stop(error.localizedDescription, .connectionFailed) } }
        }
    }

    /// A new phrase replaces whatever was running, so people can always interrupt.
    func hear(_ phrase: String) {
        guard streaming, let act else { return }
        let said = phrase.plain
        if working, proposal == nil, Steps.adds(phrase) {
            added += Steps.split(phrase)
            SessionTrace.add("added: \(phrase)")
            return
        }
        working = false; added = []
        let previous = errand
        previous?.cancel()
        cancelContact()
        var turn = Turn(request:phrase), first: Step?
        defer { proposal = nil; unfinished = nil; remembering = "" }
        if ["stop","cancel","never mind","nevermind","wait"].contains(said) { errand = nil; tell(nil,""); return }
        if let proposal {
            if ["no","no thanks","don't"].contains(said) { errand = nil; tell(nil,""); return }
            if ["yes","yeah","yep","ok","okay","sure","do it","go ahead","yes please"].contains(said) { (first,turn) = (proposal.step,proposal.turn) }
        } else if let unfinished, ["keep going","continue","carry on","go on"].contains(said) { turn = unfinished }
        // A short reply answers the question just asked. A new request starts with an action.
        else if let unfinished, !remembering.isEmpty, said.split(separator:" ").count <= 5 {
            Owner.save(remembering,phrase)
            turn = unfinished
        }
        else if let unfinished, !(engine == .onDevice), said.split(separator:" ").count <= 5, Steps.split("x and " + phrase).count == 1 { turn = unfinished.adding("the owner answered: \(phrase)") }
        errand = Task { [turn, first] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await act(turn,first)
        }
    }

    func propose(_ step: Step, _ turn: Turn) { proposal = (step,turn) }
    func leaveUnfinished(_ turn: Turn) { unfinished = turn }

    /// Progress has two lines: what’s happening now, and what comes after it.
    func tell(_ kind: SessionNote.Kind?, _ text: String, next plan: String = "") {
        guard !Task.isCancelled || kind == nil else { return }
        switch kind {
        case .progress: if !ownSteps { RunLog.shared.step(text,why:plan.isEmpty ? "" : "Then \(plan)") }
        case .reply: RunLog.shared.end(.done,text)
        case .help: RunLog.shared.end(.needsYou,text)
        default: break
        }
        let text = kind == .progress && !plan.isEmpty ? "\(text)\nNext: \(plan)" : text
        guard let kind, let next = SessionNote(kind,text) else { display(nil); return }
        display(next,arrival:kind == .progress ? nil : ProcessInfo.processInfo.systemUptime)
        if kind == .reply || kind == .help { ReplyInbox.shared.receive(SavedReply(id:UUID(),date:Date(),note:next)) }
    }

    /// A passing state that isn’t a step.
    func display(progress text: String) { display(SessionNote(.progress,text)) }

    /// The newest settled screenshot taken after the last action.
    func freshScreen(_ model: ProbeModel) async throws -> CGImage? {
        try await frameGate.wait(until:.now.advanced(by:.seconds(3))) {
            !(frameTime > max(lastAction,shareAfter) && leftApp && feedback.pending == nil)
        }
        guard streaming, leftApp, frameTime > max(lastAction,shareAfter), let frame = model.latestFrame, valid(frame) else { return nil }
        return frame.image
    }

    func tap(_ point: CGPoint, _ model: ProbeModel) async -> Bool {
        await send(["type":"computer.click"].merging(cursor.pixel(point.x,point.y)) { $1 },model)
    }

    /// Runs one command through the same checks as commands from ChatGPT.
    func send(_ command: [String:Any], _ model: ProbeModel) async -> Bool {
        // Commands are refused until the screen from the last action arrives.
        if leftApp, feedback.pending != nil || frameTime <= max(lastAction,shareAfter) {
            // A busy page can hold up pictures for several seconds. Wait rather than drop the action.
            let began = Date()
            for _ in 0..<4 where !Task.isCancelled && streaming && leftApp {
                if (try? await freshScreen(model)) != nil { break }
            }
            let waited = Date().timeIntervalSince(began)
            if waited > 3 { SessionTrace.add(String(format:"   waited %.1f s for a picture before acting",waited)) }
        }
        let id = UUID().uuidString
        let event: [String:Any] = ["type":"computer.commands","updates":[["op":"ready","command_id":id,"command":command]]]
        guard !Task.isCancelled, let data = try? JSONSerialization.data(withJSONObject:event) else { return false }
        do { try await receive(data,model,arrival:ProcessInfo.processInfo.systemUptime) } catch { return false }
        return receipts[id]?["status"] as? String == "succeeded"
    }

    /// A screen for reading only. Search refreshes too slowly for the freshness that taps need.
    func recentScreen(_ model: ProbeModel, after time: Date) -> CGImage? {
        guard streaming, leftApp, model.backgrounded, let frame = model.latestFrame,
              frame.isUpright, frame.metadata.receivedAt > time else { return nil }
        return frame.image
    }

    /// Goes Home without waiting for a settled picture. Used only before Search opens.
    func leaveForSearch(_ model: ProbeModel) async -> Bool {
        guard streaming, !checking, !touching, model.inputReady, let device, model.session?.id == device.id else { return false }
        do { try await device.command(.buttonTap(.home)) } catch { return false }
        lastAction = Date()
        for _ in 0..<20 where !(leftApp && model.backgrounded) { try? await Task.sleep(for:.milliseconds(100)) }
        return leftApp && model.backgrounded
    }

    /// Swipes down on the Home Screen without waiting for the picture to settle,
    /// which Search never quite does.
    func openSearch(from x: Double, _ model: ProbeModel) async -> Bool {
        guard searchable(model), let device else { return false }
        do {
            try await PhoneInputDelivery.deliver(.swipe(fromX:x,fromY:0.3,toX:x,toY:0.72,duration:0.28),
                contextIsValid:{ self.searchable(model) },
                send:{ try await device.command(CellUseRuntime.nativeCommand($0,width:Int(self.originalSize.width),height:Int(self.originalSize.height))) })
            lastAction = Date()
            return true
        } catch { return false }
    }

    private func use(_ control: PhoneControl, _ device: DeviceSession, _ model: ProbeModel) async throws {
        switch control {
        case .screenshot: try await takePicture(device,model)
        case .pasteScreenshot:
            guard ScreenPicture.shared.copy() else { throw GlideError("No screenshot to paste.") }
            try await device.command(.keyTap(.character("v"),modifiers:.command))
        case .volumeUp: try await device.command(.buttonTap(.volumeUp))
        case .volumeDown: try await device.command(.buttonTap(.volumeDown))
        case .lock: try await device.command(.buttonTap(.lock))
        case .controlCenter, .notifications:
            guard let path = control.swipe else { return }
            try await drag(path.from,path.to,device,model)
        }
    }

    private func drag(_ from: CGPoint, _ to: CGPoint, _ device: DeviceSession, _ model: ProbeModel) async throws {
        try await PhoneInputDelivery.deliver(.swipe(fromX:from.x,fromY:from.y,toX:to.x,toY:to.y,duration:0.3),settleVertical:true,
            contextIsValid:{ self.searchable(model) },
            send:{ try await device.command(CellUseRuntime.nativeCommand($0,width:Int(self.originalSize.width),height:Int(self.originalSize.height))) })
    }

    /// Slides Opalo’s own window aside. Nothing in the app changes, so this doesn’t wait for its page to hold still.
    func slideWindow(_ from: CGPoint, _ to: CGPoint, _ model: ProbeModel) async -> Bool {
        // The window glides on after the finger lifts.
        await quickDrag(from,to,rest:0.4,model)
    }

    /// A swipe that leaves looking to the caller. The finger stops before it lifts, so a page stays where it’s put.
    func quickDrag(_ from: CGPoint, _ to: CGPoint, rest: Double, _ model: ProbeModel) async -> Bool {
        guard searchable(model), !touching, !delivering, let device else { return false }
        delivering = true
        defer { delivering = false }
        do { try await drag(from,to,device,model) } catch { return false }
        lastAction = Date().addingTimeInterval(rest)
        return true
    }

    /// The full-size screen, without Opalo’s own window if that can be moved out of the way.
    private func takePicture(_ device: DeviceSession, _ model: ProbeModel) async throws {
        ScreenPicture.shared.forget()
        guard let first = model.latestFrame?.image else { throw GlideError("No picture.") }
        var picture = first
        if floating.isShowing, case let hidden = floating.place(among:try await ScreenView.read(first).items), !hidden.isNull {
            let size = (first.width,first.height)
            try await drag(CGPoint(x:hidden.midX,y:hidden.midY),CGPoint(x:hidden.midX,y:hidden.midY > 0.5 ? 0.18 : 0.8),device,model)
            let moved = Date().addingTimeInterval(0.7)
            for _ in 0..<12 {
                try await Task.sleep(for:.milliseconds(250))
                guard let second = recentScreen(model,after:moved), (second.width,second.height) == size else { continue }
                let now = floating.place(among:try await ScreenView.read(second).items)
                guard !now.isNull, !now.intersects(hidden), let clean = CleanScreen.merge(first,hidden:hidden,with:second) else { continue }
                picture = clean
                break
            }
            SessionTrace.add("screenshot: own window \(picture === first ? "still showing" : "removed")")
        }
        await ScreenPicture.shared.keep(picture)
        SessionTrace.add("screenshot: \(ScreenPicture.shared.result)")
    }

    /// Types into Search, which must already be open.
    func typeInSearch(_ text: String, _ model: ProbeModel) async -> Bool {
        guard PhoneAction.typeText(text).inputValidationError == nil else { return false }
        delivering = true
        defer { delivering = false }
        do {
            for character in text {
                try Task.checkCancellation()
                guard searchable(model), let device else { return false }
                try await device.command(CellUseRuntime.nativeCommand(.character(character),width:Int(originalSize.width),height:Int(originalSize.height)))
                try await Task.sleep(for:.milliseconds(60))
            }
            lastAction = Date()
            return true
        } catch {
            try? await device?.command(.releaseAllInput)
            return false
        }
    }

    /// Long words go in at once from the clipboard. Key by key, a note of 600 letters takes over half a minute.
    func paste(_ text: String, _ model: ProbeModel) async -> Bool {
        guard searchable(model), let device else { return false }
        let before = UIPasteboard.general.changeCount
        UIPasteboard.general.setItems([["public.utf8-plain-text":text]],options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(60)])
        guard UIPasteboard.general.changeCount != before else { return false }
        return await pasteCopied(model)
    }

    /// Goes up each time anything is copied. Reading it doesn’t read what was copied.
    var copies: Int { UIPasteboard.general.changeCount }

    /// Puts whatever was copied last into the field with the cursor. Opalo never reads it.
    func pasteCopied(_ model: ProbeModel) async -> Bool {
        guard searchable(model), let device else { return false }
        delivering = true
        defer { delivering = false }
        do { try await device.command(.keyTap(.character("v"),modifiers:.command)) } catch { return false }
        try? await Task.sleep(for:.milliseconds(250))
        lastAction = Date()
        return true
    }

    /// Closes Siri’s answer, which stays over other apps and catches swipes.
    /// A tap anywhere outside the card only closes it.
    func closeSiri(at point: CGPoint, _ model: ProbeModel) async {
        guard searchable(model), let device else { return }
        try? await device.command(CellUseRuntime.nativeCommand(.tap(x:point.x,y:point.y),width:Int(originalSize.width),height:Int(originalSize.height)))
        lastAction = Date()
    }

    /// Runs an app’s own search. The caller has checked that its search box holds the words.
    func submitSearch(_ model: ProbeModel) async -> Bool { await pressReturn(model) }

    /// The caller has checked that Search is on screen and holds exactly the owner’s words.
    func submitToSiri(_ model: ProbeModel) async -> Bool { await pressReturn(model) }

    /// Empties a search box from the end. The caller has just seen its own words appear there.
    func eraseSearchText(_ count: Int, _ model: ProbeModel) async -> Bool {
        for _ in 0..<min(count,80) {
            guard !Task.isCancelled, searchable(model), let device else { return false }
            do { try await device.command(.keyTap(.delete,modifiers:[])) } catch { return false }
        }
        lastAction = Date()
        return true
    }

    /// Return is pressed only from the two searches above, never in a message or a form.
    /// Empties the field that has the cursor, from its end.
    func emptyField(down: Int, letters: Int, _ model: ProbeModel) async -> Bool {
        for key in Array(repeating:DeviceKey.downArrow,count:down) + Array(repeating:.delete,count:min(letters,120)) {
            guard !Task.isCancelled, searchable(model), let device else { return false }
            do { try await device.command(.keyTap(key,modifiers:[])) } catch { return false }
            // Each key is held for a moment. Sending faster than that overloads the connection.
            try? await Task.sleep(for:.milliseconds(60))
        }
        lastAction = Date()
        return true
    }

    /// Selects everything in the field and deletes it in one go.
    func eraseAll(_ model: ProbeModel) async -> Bool {
        guard !Task.isCancelled, searchable(model), let device else { return false }
        delivering = true
        defer { delivering = false }
        do {
            try await device.command(.keyTap(.character("a"),modifiers:.command))
            try await Task.sleep(for:.milliseconds(120))
            try await device.command(.keyTap(.delete,modifiers:[]))
            try await Task.sleep(for:.milliseconds(120))
        } catch { return false }
        lastAction = Date()
        return true
    }

    private func pressReturn(_ model: ProbeModel) async -> Bool {
        guard !Task.isCancelled, searchable(model), let device else { return false }
        do { try await device.command(.keyTap(.return,modifiers:[])) } catch { return false }
        lastAction = Date()
        return true
    }

    private func searchable(_ model: ProbeModel) -> Bool {
        streaming && leftApp && model.backgrounded && !checking && !touching && model.inputReady && model.session?.id == device?.id
    }

    private func watchScreen(_ model: ProbeModel, isOpen: @escaping @MainActor () -> Bool,
                             publish: @escaping @MainActor (CVPixelBuffer) -> Void) {
        let renderer = SkydiveRenderer(width:cursor.width,height:cursor.height)
        let (signals,signal) = AsyncStream<Void>.makeStream(bufferingPolicy:.bufferingNewest(1))
        model.liveFrameSignal = signal
        // Also check for disconnection or a stalled stream without new frames.
        // Wake faster while waiting for a post-action screenshot so responses arrive sooner.
        awake = Task { [weak self] in
            // Inside another app, only input keeps the iPhone from locking. Releasing
            // keys that aren’t held counts as input and touches nothing.
            while !Task.isCancelled {
                do { try await Task.sleep(for:.seconds(8),clock:.continuous) } catch { return }
                guard let self, self.connected, !self.paused, self.searchable(model), !self.touching, !self.delivering, Date().timeIntervalSince(self.lastAction) > 5 else { continue }
                try? await self.device?.command(.releaseAllInput)
            }
        }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                signal.yield(())
                let fast = self.map { $0.feedback.pending != nil || Date() <= $0.shareAfter } ?? false
                do { try await Task.sleep(for:fast ? .milliseconds(50) : .milliseconds(150),clock:.continuous) } catch { return }
            }
        }
        pump = Task {
            var processed = Date.distantPast
            var pacing = ScreenPacing()
            var wait = ControlWait()
            for await _ in signals {
                guard !Task.isCancelled else { return }
                let frame = model.latestFrame
                if let frame { followShape(frame) }
                let state = GlideControlState.evaluate(
                    sameDevice: device != nil && model.session?.id == device?.id,
                    channelOpen: isOpen(),
                    background: streaming && leftApp == model.backgrounded && Date() > shareAfter,
                    inputReady: model.inputReady,
                    freshFrame: frame.map { valid($0) && $0.metadata.receivedAt > shareAfter } ?? false)
                if streaming && leftApp == model.backgrounded && Date() > shareAfter {
                    let reason: ControlIssue?
                    if quietInput { reason = .silent }
                    else if checking { reason = .safety }
                    else if let frame, !frame.isUpright { reason = .orientation }
                    else if !model.inputReady { reason = .touch }
                    else if state == .paused { reason = .screen }
                    else { reason = nil }
                    let currentIssue = wait.update(reason,now:ProcessInfo.processInfo.systemUptime)
                    if currentIssue != issue { issue = currentIssue }
                } else { wait = ControlWait() }
                // App transitions and the deliberate post-input hold aren't capture stalls.
                diagnostics.tick(unavailable:state == .paused && streaming && Date() > shareAfter &&
                                 leftApp == model.backgrounded && (frame == nil || frame.map(valid) == false))
                switch state {
                case .disconnected:
                    stop(isOpen() ? "Phone control disconnected." : "Live channel closed.",
                         isOpen() ? .phoneDisconnected : .channelClosed)
                    return
                case .paused:
                    // A late frame must not erase the cursor between down and up.
                    if !model.inputReady || frame?.isUpright == false {
                        cancelContact()
                        if frameTime != .distantPast {
                            transition = UUID()
                            frameGate.signal()
                            cursor = cursor.fresh
                        }
                    }
                    frameTime = .distantPast
                case .ready:
                    guard let f = frame, f.metadata.receivedAt > processed else { continue }
                    let stamp = f.metadata.receivedAt
                    let prior = model.previousFrameTime
                    guard !scrollInFlight, feedback.canSample(previous:prior,frame:stamp) else { continue }
                    let urgent = feedback.pending != nil || touching || frameTime <= max(lastAction,shareAfter)
                    guard pacing.shouldRender(stamp,urgent:urgent) else { continue }
                    let started = ProcessInfo.processInfo.systemUptime
                    let before = transition
                    // Always submit the first new frame after input, during a drag,
                    // or after one second of an unchanged screen.
                    let compare = feedback.pending == nil && !touching && frameTime > max(lastAction,shareAfter)
                        && stamp.timeIntervalSince(frameTime) < 1
                    let pending = feedback.pending
                    let scroll = feedback.vertical ? pending : nil
                    let area = cursor.screen
                    let result = await renderer.prepare(f.image,in:area,time:stamp,compareWith:compare ? frameTime : nil,
                                                        scrollEnded:scroll,tapTarget:feedback.target.map { CGPoint(x:area.minX+$0.x*area.width,y:area.minY+$0.y*area.height) },reference:frameTime)
                    guard !Task.isCancelled, before == transition, streaming,
                          leftApp == model.backgrounded, stamp > shareAfter,
                          model.inputReady, model.session?.id == device?.id,
                          isOpen(), valid(f), model.latestFrame.map(valid) == true else { continue }
                    guard !scrollInFlight, pending == feedback.pending, let result, feedback.ready(previous:prior,frame:stamp,switchChanged:result.switchChanged) else { continue }
                    pacing.rendered(duplicate:result.duplicate)
                    if result.moving {
                        processed = stamp
                        diagnostics.render(since:started,skipped:true,moving:true)
                        continue
                    }
                    if result.duplicate && frameTime > lastAction && !touching {
                        processed = stamp
                        diagnostics.render(since:started,skipped:true)
                        continue
                    }
                    let pixel = result.buffer
                    processed = stamp
                    diagnostics.render(since:started,skipped:false,settleLimit:result.settleLimitReached)
                    publish(pixel)
                    if let lift = feedback.pending {
                        if feedback.tap { diagnostics.tapFrame(delay:Date().timeIntervalSince(lift)) }
                        else { diagnostics.navigationFrame(delay:Date().timeIntervalSince(lift)) }
                        feedback.published(at:ProcessInfo.processInfo.systemUptime)
                    }
                    frameTime = stamp
                    frameGate.signal()
                    diagnostics.frame(age:-frameTime.timeIntervalSinceNow)
                }
            }
        }
    }

    private func receiveFastFeedback(_ feedback: FastFeedback, arrival: Double) {
        guard active else { return }
        switch feedback {
        case .ignore: return
        case .label(let progress):
            if !checking, arrival >= acceptingNotesSince { display(progress,arrival:arrival) }
        case .inkBatch(let commands):
            diagnostics.batch()
            var results = [[String:Any]]()
            var batchReply: SessionNote?
            func flushReply() {
                guard let reply = batchReply else { return }
                batchReply = nil
                display(reply,arrival:arrival)
                ReplyInbox.shared.receive(SavedReply(id:UUID(),date:Date(),note:reply))
            }
            defer { flushReply() }
            let allowed = streaming && arrival >= acceptingNotesSince
            for (index,cmd) in commands.enumerated() {
                if let result = receipts[cmd.id] { results.append(result); continue }
                let began = ProcessInfo.processInfo.systemUptime
                let handled = allowed && (cmd.note != nil || cmd.isClear)
                if handled {
                    if let reply = cmd.note {
                        if reply.kind == .done {
                            // Suppress routine action confirmations; acknowledge silently.
                        } else {
                            if let prior = batchReply, reply.kind == .reply {
                                batchReply = prior.appending(reply)
                            } else {
                                flushReply()
                                batchReply = reply
                            }
                            if !ReplyPipeline.nextInkCommandCoalesces(in:commands,after:index,receipts:receipts,allowed:allowed) {
                                flushReply()
                            }
                        }
                    } else if ReplyPipeline.shouldClearNote(note) {
                        display(nil)
                    }
                }
                if !handled { diagnostics.record(.feedback,allowed ? .unsupported : .paused,since:began,arrival:arrival) }
                var result: [String:Any] = ["command_id":cmd.id,"status":handled ? "succeeded" : "failed",
                    "timestamp":Int((ProcessInfo.processInfo.systemUptime-origin)*1e6)]
                if !handled { result["code"] = "execution_failed" }
                receipts[cmd.id] = result
                results.append(result)
            }
            flushReply()
            if !results.isEmpty {
                do {
                    let replyID = UUID().uuidString
                    let reply: [String:Any] = ["type":"computer.command.results","event_id":replyID,"results":results,"held_modifiers":[String]()]
                    let buffer = RTCDataBuffer(data:try JSONSerialization.data(withJSONObject:reply),isBinary:false)
                    let sent = ProcessInfo.processInfo.systemUptime
                    guard channel?.sendData(buffer) == true else {
                        stop("Could not acknowledge command.", .replyFailed)
                        return
                    }
                    diagnostics.sentReply(id:replyID,at:sent)
                } catch {
                    stop("Could not acknowledge command.", .replyFailed)
                }
            }
        }
    }

    private func valid(_ f: RemoteDisplayFrame) -> Bool { valid(f,within:1.5) }
    private func valid(_ f: RemoteDisplayFrame, within age: Double) -> Bool {
        f.isUpright && f.image.width == Int(originalSize.width) &&
        f.image.height == Int(originalSize.height) && (0...age).contains(-f.metadata.receivedAt.timeIntervalSinceNow)
    }

    private func receive(_ bytes: Data, _ model: ProbeModel, arrival: Double) async throws {
        failure = .invalidEvent
        guard let event = try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { return }
        if let progress = SessionNote.label(event) {
            if !checking, arrival >= acceptingNotesSince { display(progress,arrival:arrival) }
            if voice == nil { spokenWhy = progress.text }
            return
        }
        switch event["type"] as? String {
        case "computer.safety.started": cancelContact(); checking = true; return
        case "computer.safety.finished":
            guard event["outcome"] as? String != "blocked" else { failure = .safetyBlocked; throw GlideError("OpenAI blocked the action.") }
            checking = false; return
        case "error":
            diagnostics.serviceError(event,arrival:arrival)
            failure = .serviceError
            throw GlideError("The service returned an error. Check the last action before starting again.")
        case "session.closed":
            failure = .serviceEnded
            throw GlideError("ChatGPT voice ended the session.")
        case "computer.commands": diagnostics.batch()
        default: return
        }
        var results = [[String:Any]]()
        let updates = (event["updates"] as? [[String:Any]] ?? []).filter { $0["op"] as? String == "ready" }
        var batchReply: SessionNote?
        func flushReply() {
            guard let reply = batchReply else { return }
            batchReply = nil
            display(reply,arrival:arrival)
            ReplyInbox.shared.receive(SavedReply(id:UUID(),date:Date(),note:reply))
            if voice == nil { RunLog.shared.end(reply.kind == .help ? .needsYou : .done,reply.text) }
        }
        defer { flushReply() }
        for (index,item) in updates.enumerated() {
            try Task.checkCancellation()
            guard let id = item["command_id"] as? String, !id.isEmpty,
                  let body = item["command"] as? [String:Any] else { throw GlideError("Invalid command.") }
            if let result = receipts[id] { results.append(result); continue }
            let kind = body["type"] as? String
            if kind != "computer.ink" { flushReply() }
            let began = ProcessInfo.processInfo.systemUptime
            let control = PhoneControl.parse(body)
            let launch = QuickLaunch.parse(body)
            let actionKind: GlideReport.Kind
            if control != nil { actionKind = .control }
            else if let launch { actionKind = launch == .routine ? .shortcut : .launch }
            else { actionKind = GlideCursor.requestsHome(body) ? .home : .init(command:kind) }
            if voice == nil { RunLog.shared.spoken(actionKind.rawValue,why:spokenWhy) }
            // Text replies never enter the touch or keyboard decoder.
            if kind == "computer.ink" || kind == "computer.annotations.clear" {
                let reply = SessionNote.ink(body)
                let allowed = streaming && arrival >= acceptingNotesSince
                let handled = allowed && (reply != nil || kind == "computer.annotations.clear")
                if handled {
                    if let reply {
                        if reply.kind == .done {
                            // Suppress routine action confirmations; acknowledge silently.
                        } else {
                            if let prior = batchReply, reply.kind == .reply {
                                batchReply = prior.appending(reply)
                            } else {
                                flushReply()
                                batchReply = reply
                            }
                            if !ReplyPipeline.nextInkCoalesces(in:updates,after:index,receipts:receipts,allowed:allowed) {
                                flushReply()
                            }
                        }
                    } else if ReplyPipeline.shouldClearNote(note) { display(nil) }
                }
                if !handled { diagnostics.record(.feedback,allowed ? .unsupported : .paused,since:began,arrival:arrival) }
                var result: [String:Any] = ["command_id":id,"status":handled ? "succeeded" : "failed",
                    "timestamp":Int((ProcessInfo.processInfo.systemUptime-origin)*1e6)]
                if !handled { result["code"] = "execution_failed" }
                receipts[id] = result
                results.append(result)
                continue
            }
            if kind == "computer.confirm" {
                diagnostics.record(actionKind,.ended,since:began)
                failure = .confirmation
                throw GlideError("Stopped for a request requiring confirmation.") }
            if kind == "computer.hangup" {
                diagnostics.record(actionKind,.ended,since:began)
                stop("Voice assistant ended the call.", .hangup); return
            }
            var linkPath: GlideReport.LinkPath?
            var pickupMs: Int?
            var serviceMs: Int?
            var unconfirmed = false
            var scrollStep: GlideReport.Scroll?
            var tapPoint: CGPoint?
            var tapped = false
            var navigated = false
            var verticalScroll = false
            var issue: GlideReport.Result = .paused
            let before = inputs
            var receipt: [String:Any] = ["command_id":id,"status":"succeeded"]
            do {
                let current = transition
                guard streaming, leftApp == model.backgrounded,
                      launch != nil || GlideCursor.permitsCommand(body, outsideApp:leftApp) else { throw GlideError("Screen control paused.") }
                guard feedback.accepts(arrival:arrival,kind:kind) else {
                    issue = .oldView
                    throw GlideError("Waiting for a command based on the new screen.")
                }
                // The server can batch a tap and subsequent typing. Give the next
                // frame time to arrive instead of rejecting all but the first input.
                let until = ContinuousClock.now.advanced(by:.milliseconds(1200))
                try await frameGate.wait(until:until) {
                    frameTime <= max(lastAction,shareAfter) && transition == current
                }
                diagnostics.frameWait(since:began)
                issue = transition != current ? .screenChanged : (!model.inputReady ? .inputUnavailable : .frameTimeout)
                guard transition == current, streaming, leftApp == model.backgrounded,
                      frameTime > max(lastAction,shareAfter) else { throw GlideError("Screen changed.") }
                issue = actionKind == .unknown ? .unsupported : .invalidAction
                let verticalDrag = cursor.isVerticalDrag
                if kind == "computer.wait" || kind == "computer.sleep" {
                    let seconds = (body["duration"] ?? body["seconds"]) as? Double ?? ((body["ms"] as? Double ?? 250) / 1000)
                    try await Task.sleep(for:.seconds(min(2,max(0,seconds))))
                } else if kind == "computer.inspect" {
                    // Frames are sent continuously by the capture task.
                } else if let events = try cursor.contact(body) {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, leftApp, model.backgrounded, let device, model.inputReady,
                          model.session?.id == device.id, model.latestFrame.map(valid) == true else {
                        throw GlideError("Touch unavailable.")
                    }
                    issue = .deliveryFailed
                    if !touching {
                        contactStart = began
                        lastMovement = 0
                    }
                    // Let vertical lists stop under the finger. Keep paging
                    // gestures quick and retain the longer icon drop hold.
                    let longPress = began-contactStart >= 0.5
                    if kind == "computer.release", lastMovement > 0, longPress || verticalDrag {
                        let remaining = (longPress ? 0.16 : 0.12) - (began-lastMovement)
                        if remaining > 0 { try await Task.sleep(for:.seconds(remaining)) }
                        guard transition == current, touching else { throw GlideError("Drag cancelled.") }
                    }
                    touching = true
                    resetTouchTimeout()
                    let motionStart = ContinuousClock.now
                    for (i,event) in events.enumerated() {
                        // Schedule against the start of this segment so transport
                        // delays do not compound with an extra delay at every point.
                        if i > 0 {
                            try await Task.sleep(until:motionStart.advanced(by:.milliseconds(i*22)),clock:.continuous)
                        }
                        try Task.checkCancellation()
                        guard transition == current, streaming, leftApp, model.backgrounded, model.inputReady,
                              model.session?.id == device.id else { throw GlideError("Touch interrupted.") }
                        try await device.command(CellUseRuntime.nativeCommand(event,width:Int(originalSize.width),height:Int(originalSize.height)))
                    }
                    try Task.checkCancellation()
                    guard transition == current else { throw GlideError("Touch interrupted.") }
                    inputs += 1
                    if kind == "computer.move" { lastMovement = ProcessInfo.processInfo.systemUptime }
                    if kind == "computer.release" {
                        navigated = true
                        verticalScroll = verticalDrag
                        touching = false
                        contactTimeout?.cancel()
                        lastAction = Date()
                    }
                } else if let control {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, !touching, cursor.dragStart == nil, leftApp, let device, model.inputReady,
                          model.session?.id == device.id, model.latestFrame.map(valid) == true else { throw GlideError("Control unavailable.") }
                    issue = .deliveryFailed
                    try await use(control,device,model)
                    try Task.checkCancellation()
                    guard transition == current, streaming else { throw GlideError("Screen changed.") }
                    inputs += 1
                    lastAction = Date()
                    if control.swipe != nil || control == .pasteScreenshot {
                        navigated = true
                        shareAfter = lastAction.addingTimeInterval(0.35)
                        frameTime = .distantPast
                    }
                } else if let launch {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, !touching, cursor.dragStart == nil, model.inputReady,
                          let device, model.session?.id == device.id, model.latestFrame.map(valid) == true,
                          Date().timeIntervalSince(frameTime) < 1.5,
                          launch.permitted(disabled:UserDefaults.standard.bool(forKey:"launch.disabled"),
                              routineEnabled:UserDefaults.standard.bool(forKey:"launch.alarmRoutine"),
                              outside:leftApp,attempted:failedLaunches) else { throw GlideError("Launch unavailable.") }
                    // An open callback acknowledges the handoff only. Require a fresh
                    // view before accepting another command, even across scene changes.
                    let sessionID = generation
                    let (opened,path) = try await launcher.openApp(launch) {
                        streaming && !checking && generation == sessionID && model.session?.id == device.id
                    }
                    linkPath = path
                    pickupMs = launcher.pickupMs
                    serviceMs = launcher.serviceMs
                    try Task.checkCancellation()
                    guard sessionID == generation, streaming else { throw GlideError("Session changed.") }
                    if path.blocksRepeat && launch != .installed || launch == .routine { failedLaunches.insert(launch) }
                    issue = .deliveryFailed
                    guard opened || path.needsVerification else { throw GlideError("Use visual navigation.") }
                    // A timed-out request may still have foregrounded the app.
                    // Keep the navigation fence until a post-launch image is sent.
                    if opened { inputs += 1 }
                    else {
                        unconfirmed = true
                        failedInputs += 1
                        receipt["status"] = "failed"
                        receipt["code"] = "execution_failed"
                    }
                    navigated = true
                    lastAction = Date()
                    shareAfter = lastAction.addingTimeInterval(0.35)
                    frameTime = .distantPast
                } else if GlideCursor.requestsHome(body) {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, let device, model.session?.id == device.id, model.inputReady,
                          frameTime > lastAction,
                          Date().timeIntervalSince(frameTime) < 1.5, model.latestFrame.map(valid) == true
                    else { throw GlideError("Home unavailable.") }
                    issue = .deliveryFailed
                    try await device.command(.buttonTap(.home))
                    try Task.checkCancellation()
                    inputs += 1
                    lastAction = Date()
                    navigated = true
                    shareAfter = lastAction.addingTimeInterval(0.35)
                    frameTime = .distantPast
                    cursor = cursor.fresh
                } else if let action = try cursor.decode(body) {
                    issue = checking ? .safetyCheck : .inputUnavailable
                    guard !checking, let device, frameTime > lastAction else { throw GlideError("Input unavailable.") }
                    if case let .tap(x,y) = action { tapped = true; tapPoint = CGPoint(x:x,y:y) }
                    let size = originalSize
                    issue = .deliveryFailed
                    if case let .swipe(x,y,endX,endY,_) = action {
                        navigated = true
                        if kind == "computer.scroll" {
                            let distance = abs(endY-y)
                            if abs(endX-x) > distance { scrollStep = .horizontal }
                            else if distance < 0.15 { scrollStep = endY < y ? .fineDown : .fineUp }
                            else if distance < 0.4 { scrollStep = endY < y ? .normalDown : .normalUp }
                            else { scrollStep = endY < y ? .largeDown : .largeUp }
                        }
                        verticalScroll = kind != "computer.hotkey" && abs(endY-y) > abs(endX-x)
                    }
                    // Never send the model a partial scroll as the next actionable view.
                    scrollInFlight = kind == "computer.scroll"
                    defer { scrollInFlight = false }
                    let pace = navigated ? 1.0 : 0.65
                    // A tap needs a current picture. Typing and swipes take longer, and stopping a swipe halfway turns it into a tap.
                    let oldest = switch action { case .typeText, .swipe: 5.0; default: 1.5 }
                    delivering = true
                    defer { delivering = false }
                    try await PhoneInputDelivery.deliver(action,settleVertical:kind != "computer.hotkey",contextIsValid:{
                        self.transition == current && self.streaming && self.leftApp && model.backgrounded && model.inputReady &&
                        model.session?.id == device.id && Date().timeIntervalSince(self.frameTime) < oldest &&
                        model.latestFrame.map { self.valid($0,within:oldest) } == true
                    },send:{ event in
                        try await device.command(CellUseRuntime.nativeCommand(event,width:Int(size.width),height:Int(size.height)))
                    },sleep:{ delay in try await Task.sleep(for:.seconds(delay * pace)) })
                    try Task.checkCancellation()
                    inputs += 1; lastAction = Date()
                }
                try Task.checkCancellation()
                let outcome: GlideReport.Result = unconfirmed ? .deliveryFailed : (inputs > before ? .accepted : .processed)
                diagnostics.record(actionKind,outcome,since:began,arrival:arrival,scroll:scrollStep,
                                   link:linkPath,pickupMs:pickupMs,serviceMs:serviceMs)
                if voice == nil { RunLog.shared.mark(.worked) }
                if inputs > before && streaming {
                    activity.performedAction()
                    lastHelp = nil
                    if note?.kind == .help || note?.kind == .done { display(nil) }
                }
                if (navigated || tapped) && streaming {
                    if note == nil {
                        display(SessionNote(.progress,verticalScroll ? "Scrolling…" : "Checking the screen…"))
                    }
                    feedback.began(at:lastAction,vertical:verticalScroll,tap:tapped,target:tapPoint)
                    if navigated { cursor = cursor.fresh }
                    // Wait for a post-input image before acknowledging a tap or lift. If
                    // capture stalls, retain the guard against stale input.
                    let timeout = ContinuousClock.now.advanced(by:.milliseconds(2600))
                    try await frameGate.wait(until:timeout) {
                        feedback.pending != nil && streaming
                    }
                    if feedback.pending != nil && streaming {
                        diagnostics.navigationTimeout()
                        display(SessionNote(voice == nil ? .help : .progress,"Waiting for the screen to settle."))
                    }
                }
            } catch {
                try Task.checkCancellation()
                cancelContact()
                if voice != nil {
                    let age = String(format:"%.2f",Date().timeIntervalSince(frameTime)), since = String(format:"%.2f",frameTime.timeIntervalSince(lastAction))
                    SessionTrace.add("refused \(kind ?? "-") \(body["key"] ?? body["name"] ?? ""): \(issue) \(error) | frame age \(age) after action \(since) input \(model.inputReady) out \(leftApp)/\(model.backgrounded) valid \(model.latestFrame.map(valid) == true)")
                }
                if let delivery = error as? PhoneInputDelivery.Failure {
                    switch delivery {
                    case .contextChanged: issue = .contextChanged
                    case .invalidAction: issue = .invalidAction
                    }
                }
                diagnostics.record(actionKind,issue,since:began,arrival:arrival,scroll:scrollStep,link:linkPath,pickupMs:pickupMs,serviceMs:serviceMs)
                if launch == nil && streaming && arrival >= acceptingNotesSince && !checking {
                    switch issue {
                    case .unsupported, .invalidAction: display(SessionNote(.help,"I can’t perform that action on this iPhone."))
                    case .deliveryFailed, .inputUnavailable: display(SessionNote(.help,"I couldn’t control this screen. Try again."))
                    case .frameTimeout: display(SessionNote(.help,"I couldn’t see an updated screen."))
                    default: break
                    }
                }
                if voice == nil { RunLog.shared.mark(.failed,"The phone didn’t accept it") }
                // Keep stale commands blocked. Use the previously accepted
                // failure receipt without replaying input on a changed screen.
                if issue != .oldView { failedInputs += 1 }
                receipt["status"] = "failed"
                receipt["code"] = "execution_failed"
            }
            receipt["timestamp"] = Int((ProcessInfo.processInfo.systemUptime-origin)*1e6)
            receipts[id] = receipt; results.append(receipt)
        }
        if !results.isEmpty {
            failure = .replyFailed
            let replyID = UUID().uuidString
            let reply: [String:Any] = ["type":"computer.command.results","event_id":replyID,"results":results,"held_modifiers":[String]()]
            let buffer = RTCDataBuffer(data:try JSONSerialization.data(withJSONObject:reply),isBinary:false)
            let sent = ProcessInfo.processInfo.systemUptime
            if voice != nil { return }
            guard channel?.sendData(buffer) == true else { throw GlideError("Could not acknowledge command.") }
            diagnostics.sentReply(id:replyID,at:sent)

        }
    }
}
