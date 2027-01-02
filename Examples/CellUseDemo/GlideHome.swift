// Copyright © 2026 Hemal Modi. All rights reserved.
// Includes small parts by Anand Agarawala, Apache License 2.0.
// Includes parts of cell-use by Raynan Wuyep and contributors, Apache License 2.0.

import SwiftUI
import SafariServices
import UniformTypeIdentifiers

private struct ApprovalPage: Identifiable {
    let url: URL
    let id = UUID()
}

private struct ApprovalBrowser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let page = SFSafariViewController(url:url)
        page.preferredBarTintColor = .black
        page.preferredControlTintColor = UIColor(ChatInk.lime)
        page.overrideUserInterfaceStyle = .dark
        return page
    }
    func updateUIViewController(_ controller:SFSafariViewController,context:Context) {}
}

struct GlideHome: View {
    @State private var model = ProbeModel()
    @State private var account = GlideAccount()
    @State private var live = GlideLive()
    @AppStorage("glide.connectedOnce") private var returning = false
    @State private var reconnect: Task<Void,Never>?
    @State private var asking = false
    /// This start began, or got stuck, without Wi-Fi.
    @State private var away = false
    @State private var reached = false
    private let network = PhoneNetwork.shared
    private var wait: StartWait { .now(reached:reached,asking:asking,wifi:network.wifi,mobile:network.mobile) }
    /// The steps to show, if this phone needs them now.
    private var awayStep: AwayStep? {
        guard ready, canStart, !live.active, !account.busy else { return nil }
        if reconnect != nil { return away && (!network.wifi || reached) ? wait.step : nil }
        return network.onlyMobile ? .start : nil
    }
    @AppStorage(Engine.preference) private var engine = Engine.standard
    /// Providers the owner has already agreed to share with.
    @AppStorage("engine.consent") private var agreed = ""
    private var ready: Bool { account.signedIn || !engine.usesAccount }
    private var consented: Bool {
        engine == .onDevice || (engine == .chatGPT ? shareConsent : agreed.split(separator:",").contains(Substring(consentID)))
    }
    private var consentID: String { engine.rawValue + (engine.usesKey && Engine.sharesScreenshots ? "+screenshots" : "") }
    private func consent() {
        if engine == .chatGPT { shareConsent = true } else { agreed += (agreed.isEmpty ? "" : ",") + consentID }
    }
    private var canStart: Bool { returning || model.phoneReady }
    @State private var login: Task<Void,Never>?
    @State private var settings = false
    @State private var setup = false
    @State private var authorize = false
    @State private var page: ApprovalPage?
    @State private var usingCode = false
    @State private var copied = false
    @AppStorage("skydive.shareConsent.v2") private var shareConsent = false
    @State private var share = false
    @State private var problem = ""
    @State private var showReply = false
    @State private var inbox = ReplyInbox.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var orbSize = 164.0
    private let ink = Color(red:0.914,green:0.914,blue:0.882)
    private let lime = Color(red:0.875,green:0.961,blue:0.549)
    private let raised = Color(red:0.114,green:0.114,blue:0.122)
    private var mood: OpalMood {
        if reconnect != nil { return .ready }
        guard live.active else { return problem.isEmpty ? .ready : .offline }
        guard live.connected else { return .ready }
        if live.paused { return .offline }
        if live.issue != nil { return .asking }
        if live.quietInput { return .listening }
        switch live.note?.kind {
        case .progress: return .working
        case .help: return .asking
        case .done, .reply: return .done
        case nil: return live.audioReady ? .listening : .ready
        }
    }
    private var title: String {
        if reconnect != nil { return wait.title }
        if live.connected {
            if let issue = live.issue { return issue.title }
            if live.paused { return "Paused" }
            if live.quietInput { return "No sound detected" }
            if let note = live.note {
                switch note.kind {
                case .reply: return "Reply"
                case .done: return "Done"
                case .help: return "Needs help"
                case .progress: return "Working"
                }
            }
            return live.audioReady ? "Listening" : "Connecting…"
        }
        if live.active { return "Connecting…" }
        if account.busy { return account.code.isEmpty ? "Connecting…" : "Approve on OpenAI" }
        if !ready { return "Talk to your iPhone" }
        return canStart ? "Ready to dive?" : "Connect this iPhone"
    }
    private var subtitle: String {
        if reconnect != nil { return wait.detail }
        if let issue = live.issue { return issue.hint }
        if live.active, live.quietInput || live.paused { return live.message }
        if let step { return step.why.isEmpty ? step.title : "\(step.title)\n\(step.why)" }
        if live.active { return live.note?.text ?? live.message }
        if account.busy {
            if account.code.isEmpty { return "Finish signing in with OpenAI." }
            return copied ? "Paste the code on OpenAI’s page and approve. Tap Done to return." : "Copy the code and open OpenAI in one tap."
        }
        if !ready { return "Use your voice to navigate apps." }
        return canStart ? startHint : "Set up screen sharing and touch control."
    }
    /// What a session is trying right now, and why.
    private var step: RunStep? {
        guard live.connected, live.issue == nil, live.note?.kind == .progress, let run = RunLog.shared.runs.last, run.outcome == .working else { return nil }
        return run.steps.last
    }
    private var startHint: String {
        switch engine {
        case _ where !network.online && engine != .onDevice: "You’re offline. Turn off Airplane Mode or join Wi-Fi, then tap Start."
        case .onDevice: "Apple’s model runs here. Your screen and voice stay on this iPhone."
        case .chatGPT: "Starting a session shares your screen and microphone with OpenAI."
        default: "\(engine.privacy)."
        }
    }
    private var actionTitle: String {
        if reconnect != nil { return "Cancel" }
        if live.active { return "Stop session" }
        if account.busy { return "Cancel sign-in" }
        if !ready { return "Connect ChatGPT" }
        return canStart ? "Start session" : "Set up phone control"
    }

    private func handleShortcut() {
        guard phase == .active, SkydiveLaunch.shared.consume() else { return }
        guard !live.active, reconnect == nil, !account.busy, !setup, !authorize,
              !share, !inbox.presented, page == nil else { return }
        if settings {
            settings = false
            problem = "Settings closed. Tap Start session when you’re ready."
            return
        }
        account.restoreIfNeeded()
        beginSharing()
    }

    private func beginSharing() {
        if !ready { usingCode = false; authorize = true }
        else if !canStart { setup = true }
        else if let blocked = engine.problem { problem = blocked; failed("model_not_ready") }
        else if consented { startSession() }
        else { share = true }
    }

    /// The phone’s own service sometimes refuses the first connection, so a plain failure is tried again.
    private func reachPhone() async throws {
        for attempt in 1...4 {
            let began = ContinuousClock.now
            do { return try await model.restorePhone() }
            catch {
                SessionTrace.add("connect \(attempt): \(error) | \(String(describing:model.lastFailure))")
                switch error as? GlideReconnectError {
                case .tunnel where !network.wifi && (network.online || attempt < 2): break // The VPN can stumble while the network changes.
                case .pairing, .choose, .tunnel, .portrait: throw error
                default: break
                }
                switch model.lastFailure {
                case .needsPairing, .corruptPairingRecord, .peerAuthenticationFailed, .developerModeDisabled, .deviceLocked: throw error
                default: break
                }
                // A full search already took its time. Search again only for someone switching networks.
                guard attempt < 4, !Task.isCancelled, phase == .active,
                      !network.wifi || began.duration(to:.now) < .seconds(30) else { throw error }
                if !model.closing { await model.stop() }
                try await Task.sleep(for:.seconds(Double(attempt)*1.5))
            }
        }
    }

    /// With a phone connected in Airplane Mode, hold on until the internet is back.
    private func waitForInternet() async throws {
        guard engine != .onDevice, !network.online else { return }
        reached = true
        defer { reached = false }
        let deadline = ContinuousClock.now.advanced(by:.seconds(90))
        while !network.online || UIApplication.shared.applicationState != .active {
            guard ContinuousClock.now < deadline else { throw GlideReconnectError.network }
            try await Task.sleep(for:.milliseconds(200))
        }
        SessionTrace.add("internet back, wifi \(network.wifi), streaming \(model.readyToStream)")
        // The switch can end the phone’s connection. Look once more before starting.
        try await Task.sleep(for:.seconds(1))
        if !model.readyToStream { try await reachPhone() }
    }

    /// Every Start that doesn’t become a session is counted, including one the person gave up on.
    private func failed(_ reason: String, since tap: TimeInterval? = nil) {
        var details: [String:UsageStats.Value] = ["engine":.text(engine.rawValue),"reason":.text(reason),"network":.text(network.word)]
        if let tap { details["seconds"] = .number(Int(ProcessInfo.processInfo.systemUptime-tap)) }
        UsageStats.shared.count("session_failed",details)
    }
    private var abandoned: String { UIApplication.shared.applicationState == .background ? "left_app" : "cancelled" }

    private func startSession() {
        guard reconnect == nil, !live.active, ready else { return }
        problem = ""
        let tap = ProcessInfo.processInfo.systemUptime
        reconnect = Task { @MainActor in
            away = network.onlyMobile
            let patience = Task {
                try await Task.sleep(for:.seconds(away ? 2 : 4))
                while model.localConnection.status != .connected { try await Task.sleep(for:.milliseconds(200)) }
                asking = true
                if network.onlyMobile { away = true }
            }
            defer { patience.cancel(); asking = false; away = false; reconnect = nil }
            do {
                guard !Task.isCancelled else { failed(abandoned,since:tap); return }
                let meter = Task { engine.usesAccount ? await account.usage() : nil }
                do { try await reachPhone(); try await waitForInternet() }
                catch { meter.cancel(); throw error }
                guard !Task.isCancelled, phase == .active, !model.backgrounded, ready else {
                    meter.cancel()
                    failed(abandoned,since:tap)
                    if !model.closing { await model.stop() }
                    return
                }
                live.start(model,account,meter:meter,tappedAt:tap)
            } catch {
                guard !Task.isCancelled else { failed(abandoned,since:tap); return }
                let reachedOffline = model.initialized && !network.online
                failed(error is GlideReconnectError ? "connect_\(error)" : model.failureWord ?? "unreachable",since:tap)
                switch error as? GlideReconnectError {
                case .pairing, .choose: setup = true
                case .tunnel: problem = network.online ? "Opalo couldn’t start its local VPN. Check for another active VPN and try again." : "Opalo can’t start without a network. Turn off Airplane Mode and tap Start."
                case .network: problem = reachedOffline ? "Opalo connected, but the internet didn’t come back. Turn off Airplane Mode and try again." : "Check Wi-Fi and Opalo’s Local Network permission, then try again."
                case .portrait: problem = "Hold your iPhone upright and tap Start again."
                case .busy: problem = "Phone control is busy. Try again in a moment."
                default:
                    switch model.lastFailure {
                    case .needsPairing, .corruptPairingRecord, .peerAuthenticationFailed:
                        problem = "Opalo couldn’t verify your pairing. Open Settings, then Phone control to pair again."
                    case .developerModeDisabled: problem = "Turn on Developer Mode in Settings under Privacy & Security."
                    case .deviceLocked: problem = "Unlock this iPhone and try again."
                    default: problem = network.onlyMobile ? "Opalo couldn’t connect. Tap Start and turn on Airplane Mode when it asks, or join Wi-Fi." : "Opalo couldn’t reach this iPhone. Check Wi-Fi and tap Start to retry."
                    }
                }
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < (awayStep == nil ? 690 : 780) || textSize >= .xxLarge
            let content = VStack(spacing:0) {
                HStack(spacing:7) { Image("SkydiveMark").resizable().frame(width:28,height:28).accessibilityHidden(true); Text("Opalo: Skydive").lineLimit(1).minimumScaleFactor(0.7) }.font(.title2.bold()).padding(.top,compact ? 16 : 26)
                    .frame(maxWidth:.infinity)
                    .overlay(alignment:.topLeading) {
                        if ready {
                            Button { inbox.open() } label: {
                                Image(systemName:"bubble.left.and.text.bubble.right").font(.body.weight(.medium)).frame(width:32,height:32)
                            }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Chat").padding(.top,compact ? 6 : 16).disabled(reconnect != nil)
                        }
                    }
                    .overlay(alignment:.topTrailing) {
                        Button { settings = true } label: {
                            Image(systemName:"gearshape").font(.body.weight(.medium)).frame(width:32,height:32)
                        }.buttonStyle(.glass).buttonBorderShape(.circle).accessibilityLabel("Settings")
                        .padding(.top,compact ? 6 : 16).disabled(live.active || account.busy || reconnect != nil)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                Spacer(minLength:compact ? 12 : 30)
                let d = min(orbSize,geo.size.width*0.46,geo.size.height*(compact ? 0.15 : 0.25))
                SkydiveBloom(size:d,mood:mood,
                             visible:!setup && !settings && page == nil && !share && !authorize && !showReply && !inbox.presented,
                             level:{ [floating = live.floating] in floating.voice })
                    .background { FloatingAnchor(window:live.floating) }
                    .scaleEffect(reduceMotion ? 1 : (live.streaming ? 1.055 : (live.active || reconnect != nil ? 0.96 : 1)))
                    .animation(reduceMotion ? nil : .spring(duration:0.45,bounce:0.19),value:live.streaming)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.22),value:live.active || reconnect != nil)
                Text(title).font(.system(size:30,weight:.bold)).tracking(-0.9).padding(.top,compact ? 16 : 40)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.2),value:title)
                Text(verbatim:subtitle)
                    .lineLimit(live.note == nil ? nil : 3)
                    .privacySensitive(live.note != nil)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.2),value:subtitle)
                    .font(.body).lineSpacing(3).foregroundStyle(ink.opacity(0.73))
                    .frame(maxWidth:320).fixedSize(horizontal:false,vertical:true).padding(.top,12)
                if let awayStep { AwayGuide(step:awayStep,needsInternet:engine != .onDevice).padding(.top,20) }
                if live.note != nil && !live.quietInput {
                    let isStep = step != nil
                    Button {
                        if isStep { inbox.open() }
                        else if let saved = inbox.items.first, saved.note == live.note { inbox.open(saved.id) }
                        else { showReply = true }
                    } label: {
                        Text(isStep ? "See every step" : "Read full message").frame(minHeight:44).contentShape(.rect)
                    }
                        .font(.subheadline.weight(.medium)).padding(.top,2)
                }
                if !account.code.isEmpty {
                    Text(account.code).font(.title2.monospaced().bold()).privacySensitive().padding(.vertical,14)
                    Button {
                        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:account.code]],
                            options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(120)])
                        copied = true
                        page = ApprovalPage(url:URL(string:"https://auth.openai.com/codex/device")!)
                    } label: {
                        Label("Copy code & open OpenAI",systemImage:"doc.on.doc").foregroundStyle(.black)
                    }.buttonStyle(.borderedProminent).tint(lime)
                } else if account.busy {
                    ProgressView().padding(.top,16)
                }
                if live.connected {
                    Button {
                        if live.paused { live.resumeFromButton(model) } else { live.pause() }
                    } label: {
                        Label(live.needsUnmute ? "Unmute and resume" : live.paused ? "Resume" : "Pause",systemImage:live.paused ? "play.fill" : "pause.fill")
                            .font(.subheadline.weight(.semibold)).padding(.horizontal,20).frame(minHeight:46)
                            .background(raised,in:Capsule())
                    }.buttonStyle(.plain).padding(.top,22)
                }
                if !live.active && !account.busy && reconnect == nil && awayStep == nil, let last = RunLog.shared.runs.last, !last.steps.isEmpty {
                    Button { inbox.open() } label: {
                        Label("See what I did and why",systemImage:"list.bullet.indent").font(.subheadline.weight(.semibold))
                            .padding(.horizontal,20).frame(minHeight:46).background(raised,in:Capsule())
                    }.buttonStyle(.plain).padding(.top,20)
                }
                if !live.active && !account.busy && reconnect == nil {
                    if !problem.isEmpty { Text(problem).foregroundStyle(.red).padding(.top,16) }
                    else if !live.message.isEmpty && ready {
                        Text(live.message).font(.subheadline).foregroundStyle(.secondary).padding(.top,14)
                    }
                }
                Spacer(minLength:compact ? 16 : 40)
                Button {
                    if let reconnect { SessionTrace.add("cancel tapped"); reconnect.cancel() }
                    else if live.active { live.stop() }
                    else if account.busy { login?.cancel() }
                    else { beginSharing() }
                } label: {
                    HStack(spacing:10) {
                        if live.active { Image(systemName:"stop.fill") }
                        else if reconnect == nil && !account.busy && ready && canStart {
                            Image(systemName:"waveform").font(.title3.weight(.semibold))
                        }
                        Text(actionTitle).font(.headline)
                    }
                    .foregroundStyle(.black)
                    .padding(.horizontal,20).padding(.vertical,15)
                    .frame(maxWidth:.infinity,minHeight:60)
                    .background(live.active || reconnect != nil || account.busy ? ink : lime,in:Capsule())
                    .contentShape(Capsule())
                }.buttonStyle(.plain).frame(maxWidth:380)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.24),value:live.active)
                if !account.busy && !ready {
                    Button("Sign in with a code instead") { usingCode = true; authorize = true }
                        .font(.subheadline).padding(.top,16)
                }
                if live.streaming {
                    Label(live.engine.privacy,systemImage:live.engine == .onDevice ? "lock.iphone" : "dot.radiowaves.left.and.right")
                        .font(.footnote).foregroundStyle(ink.opacity(0.75)).padding(.top,18)
                } else if !live.active && ready && canStart && reconnect == nil {
                    Text("Pause or stop anytime").font(.footnote).foregroundStyle(ink.opacity(0.67))
                        .padding(.top,18)
                }
                Color.clear.frame(height:compact ? 12 : 30).accessibilityHidden(true)
            }.padding(.horizontal,24)
            if textSize.isAccessibilitySize || (compact && awayStep != nil) {
                ScrollView { content.frame(minHeight:geo.size.height) }
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                content.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .multilineTextAlignment(.center).foregroundStyle(ink).tint(ink)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight:.light,intensity:0.75),trigger:live.connected) { was, now in !was && now }
        .sensoryFeedback(.impact(weight:.medium,intensity:0.85),trigger:live.connected) { was, now in was && !now }
        .onChange(of:live.note) { _, note in if note == nil { showReply = false } }
        .onChange(of:account.signedIn) { _, signedIn in
            if !signedIn { inbox.presented = false; inbox.clear() }
        }
        .sheet(isPresented:$inbox.presented) { ReplyHistory(live:live,inbox:inbox) }
        .sheet(isPresented:$showReply) {
            NavigationStack {
                ScrollView {
                    Text(verbatim:live.note?.text ?? "").privacySensitive()
                        .frame(maxWidth:.infinity,alignment:.leading).padding()
                }.skydivePage().navigationTitle("Opalo").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { showReply = false } }
                    .safeAreaInset(edge:.bottom) {
                        Button("Stop session",role:.destructive) { live.stop() }.padding()
                    }
            }.presentationDetents([.medium,.large]).skydiveSheet()
        }
        .sheet(isPresented:$settings) {
            SkydiveSettings(model:model,account:account,diagnostics:live.diagnostics).skydiveSheet()
                .onDisappear { if !ready { problem = "" } }
        }
        .sheet(isPresented:$setup) {
            NavigationStack {
                PhoneSetup(model:model)
            }.skydiveSheet()
        }
        .onChange(of:account.browserURL) { _, url in
            page = url.map { ApprovalPage(url:$0) }
        }
        .onChange(of:account.busy) { _, busy in
            if !busy { page = nil }
        }
        .sheet(item:$page,onDismiss:{
            if account.browserURL != nil { login?.cancel() }
        }) { browser in
            ApprovalBrowser(url:browser.url).ignoresSafeArea()
        }
        .alert("Connect ChatGPT?",isPresented:$authorize) {
            Button("Continue") {
                problem = ""
                login = Task {
                    copied = false
                    do {
                        if usingCode { try await account.login() }
                        else { try await account.browserLogin() }
                    }
                    catch { if !Task.isCancelled { problem = error.localizedDescription } }
                }
            }
            Button("Cancel",role:.cancel) {}
        } message: {
            Text("Sign in on OpenAI’s page. You may see Codex access. This client is unofficial and saves your sign-in in this iPhone’s Keychain until you sign out. Your screen and microphone stay off during sign-in.")
        }
        .alert(engine == .chatGPT ? "Share screen and microphone?" : "Share with \(engine.name)?",isPresented:$share) {
            Button("Start listening") { consent(); startSession() }
            Button("Cancel",role:.cancel) {}
        } message: {
            if engine == .chatGPT {
                Text("When you tap Start or run the Start Opalo shortcut, your screen and microphone, including visible notifications, will stream to OpenAI. Sharing continues when you return here until you tap Pause or Stop.")
            } else {
                Text("During a session, your spoken requests and the text on your screen, including notifications, go to \(engine.name)\(engine.usesKey && Engine.sharesScreenshots ? " with screenshots" : ""). Audio stays on this iPhone. Pause or stop anytime.")
            }
        }
        .onChange(of:SkydiveLaunch.shared.pending,initial:true) { _,_ in handleShortcut() }
        .onChange(of:live.active,initial:true) { _, active in
            #if DEBUG
            UIApplication.shared.isIdleTimerDisabled = active || StayAwake.isOn
            #else
            UIApplication.shared.isIdleTimerDisabled = active
            #endif
        }
        .onChange(of:phase) { _, phase in
            SessionTrace.add("opalo is now \(phase)")
            if phase == .background { reconnect?.cancel(); live.background(true) }
            if phase == .active { account.restoreIfNeeded(); live.background(false) }
            #if DEBUG
            if phase == .active { live.floatingDemo() }
            if phase == .active, ChatSample.name != nil { inbox.open() }
            if phase == .active, UserDefaults.standard.string(forKey:"setupGuide") != nil { setup = true }
            #endif
            model.sceneChanged(isBackground:phase == .background, streamingAudio:live.streaming)
            if phase == .active { UsageStats.shared.count("app_opened",["engine":.text(engine.rawValue),"paired":.flag(returning)]); handleShortcut(); Task { await ScreenPicture.shared.saveWaiting() } }
        }
    }
}

private struct SkydiveSettings: View {
    let model: ProbeModel
    let account: GlideAccount
    let diagnostics: GlideDiagnostics
    @Environment(\.dismiss) private var dismiss
    @AppStorage("skydive.shareConsent.v2") private var consent = false
    @AppStorage("launch.disabled") private var launchDisabled = false
    @AppStorage("launch.alarmRoutine") private var alarmRoutine = false
    @AppStorage(Engine.preference) private var engine = Engine.standard
    @State private var checkingPhone = false
    @State private var screenCheck = ""
    @State private var confirmSignOut = false

    private func runPhoneCheck() async {
        defer { checkingPhone = false }
        screenCheck = "Checking screen capture…"
        do {
            try await model.restorePhone()
            try Task.checkCancellation()
            screenCheck = "Screen capture is working."
        } catch {
            screenCheck = "Couldn’t connect. Check Phone control and try again."
        }
        if !model.closing && (model.hasSession || model.connecting) { await model.stop() }
    }
    @State private var logoutError = false
    @AppStorage(AutonomousDrive.key) private var driveUntil = 0.0
    @State private var askDrive = false
    @State private var destination: Destination?
    private enum Destination: String, Identifiable {
        case phone, usage
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { EngineSettings() } label: {
                        LabeledContent { Text(engine.name) } label: { Label("Model",systemImage:"brain") }
                    }
                }
                Section {
                    Toggle(isOn:Binding(get:{ driveUntil > Date().timeIntervalSince1970 },set:{ if $0 { askDrive = true } else { driveUntil = 0 } })) {
                        Label("Autonomous Drive",systemImage:"steeringwheel")
                    }
                    .confirmationDialog("Turn on Autonomous Drive?",isPresented:$askDrive,titleVisibility:.visible) {
                        Button("Turn on for one hour") { driveUntil = Date().timeIntervalSince1970 + AutonomousDrive.length }
                        Button("Cancel",role:.cancel) {}
                    } message: {
                        Text("Opalo will send, delete, allow and pay without asking you first. If it picks the wrong person or amount, you may not be able to undo it.")
                    }
                } footer: {
                    Text(driveUntil > Date().timeIntervalSince1970 ? "On until \(Date(timeIntervalSince1970:driveUntil).formatted(date:.omitted,time:.shortened)). Opalo doesn’t ask before it acts. Start a new session to apply it."
                         : "Opalo finishes each task without stopping to ask you. Turns off after one hour.")
                }
                Section {
                    Button { destination = .phone } label: {
                        Label("Phone control",systemImage:"iphone")
                    }
                    NavigationLink {
                        Form {
                            Section("Set up the Action Button") {
                                Text("1. Open iPhone Settings and choose Action Button.")
                                Text("2. Swipe to Shortcut, then tap Choose a Shortcut.")
                                Text("3. Search for Start Opalo and select it.")
                            }
                            Section {
                                Text("Press and hold the Action Button to open Opalo. Unlock your iPhone if asked.")
                                Text("Once set up, this starts a session with the model chosen in Settings.")
                            }
                        }.navigationTitle("Action Button")
                    } label: {
                        Label("Action Button",systemImage:"button.vertical.left.press")
                    }
                    NavigationLink { MicrophoneCheck() } label: {
                        Label("Test microphone",systemImage:"mic")
                    }
                    Button { destination = .usage } label: {
                        Label("Usage & history",systemImage:"chart.bar")
                    }
                }
                Section {
                    Toggle("Open apps directly",isOn:Binding(get:{ !launchDisabled },set:{ launchDisabled = !$0 }))
                    if !launchDisabled { Toggle("Use my alarm shortcut",isOn:$alarmRoutine) }
                } footer: {
                    if alarmRoutine && !launchDisabled {
                        Text("Say “Run my alarm shortcut” to run your saved Skydive Alarms shortcut once per session. Only enable this if you trust its actions.")
                    } else if !launchDisabled {
                        Text("Clock, Spotify and Maps can open without Search. The optional alarm routine requires a trusted shortcut named Skydive Alarms.")
                    }
                }
                ReplyPreferences()
                FloatingPreferences()
                StatsPreference()
                Section {
                    Button { checkingPhone = true } label: {
                        HStack {
                            Label("Test phone control",systemImage:"checkmark.circle")
                            Spacer()
                            if checkingPhone { ProgressView() }
                        }
                    }
                    if !screenCheck.isEmpty {
                        Label(screenCheck,systemImage:"iphone").font(.subheadline)
                    }
                } footer: {
                    Text("Tests screen capture on this iPhone using the local VPN. No ChatGPT session starts.")
                }
                if account.signedIn {
                    if consent {
                        Section {
                            Button("Ask before sharing next time") { consent = false }
                        } footer: {
                            Text("Start session shares your screen and microphone with OpenAI until you pause or stop.")
                        }
                    }
                    Section {
                        Button("Sign out",role:.destructive) { confirmSignOut = true }
                    }
                }
                Section {
                    let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
                    let build = Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"
                    LabeledContent("Opalo: Skydive",value:"\(version) (build \(build))")
                } footer: {
                    Text("An unofficial client for personal use.")
                }
            }
            .disabled(checkingPhone)
            .interactiveDismissDisabled(checkingPhone)
            .task(id:checkingPhone) { if checkingPhone { await runPhoneCheck() } }
            .skydivePage()
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() }.disabled(checkingPhone) }
            .sheet(item:$destination) { item in
                switch item {
                case .phone: NavigationStack { PhoneSetup(model:model) }.skydiveSheet()
                case .usage: RunDetails(diagnostics:diagnostics,account:account).skydiveSheet()
                }
            }
            .confirmationDialog("Sign out of Opalo?",isPresented:$confirmSignOut,titleVisibility:.visible) {
                Button("Sign out",role:.destructive) {
                    do { try account.logout(); consent = false; dismiss() }
                    catch { logoutError = true }
                }
            }
            .alert("Couldn’t sign out",isPresented:$logoutError) {
                Button("OK",role:.cancel) {}
            } message: { Text("Unlock your iPhone and try again.") }
        }
        .multilineTextAlignment(.leading)
    }
}

private struct RunDetails: View {
    let diagnostics: GlideDiagnostics
    let account: GlideAccount
    @State private var usage: AccountUsage?
    @State private var loading = true
    @State private var measuring = true
    @State private var history: [GlideReport] = []
    @State private var selected = 0
    @State private var confirmDelete = false

    private func label(_ index: Int) -> String {
        let stamp = history[index].startedAt?.formatted(date:.abbreviated,time:.standard) ?? "Earlier run"
        return index == 0 ? "Latest · " + stamp : stamp
    }
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                if account.signedIn {
                    Section("Account usage") {
                        if let usage {
                            ForEach(usage.windows.indices,id:\.self) { i in
                                let window = usage.windows[i]
                                VStack(alignment:.leading,spacing:5) {
                                    LabeledContent(window.label,value:window.remaining + " left")
                                    ProgressView(value:100-window.used_percent,total:100)
                                    Text("Resets " + Date(timeIntervalSince1970:Double(window.reset_at)).formatted(date:.abbreviated,time:.shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        } else if loading { ProgressView() }
                        else { Text("Account limits unavailable. Pull down to retry.") }
                    }
                }
                if history.indices.contains(selected) {
                    let run = history[selected]
                    Section("Session history") {
                        Picker("Run",selection:$selected) {
                            ForEach(history.indices,id:\.self) { i in Text(label(i)).tag(i) }
                        }.pickerStyle(.navigationLink)
                        if let build = run.build { LabeledContent("Build",value:build) }
                        LabeledContent("Actions delivered",value:String(run.accepted))
                        LabeledContent("Commands declined",value:String(run.declined))
                        let helps = run.actions.filter { $0.notice == .help }
                        if let last = helps.last {
                            let resumed = run.actions.contains { $0.atMs > last.atMs && $0.result == .accepted }
                            LabeledContent("Help shown",value:String(helps.count))
                            LabeledContent("Input after last Help",value:resumed ? "Yes" : "None")
                        }
                        if let last = run.performance?.lastInputMs {
                            LabeledContent("Time after last input",value:String(format:"%.1f s",Double(max(0,run.durationMs-last))/1000))
                        }
                        if let timeouts = run.performance?.navigationTimeouts {
                            LabeledContent("Screen update timeouts",value:String(timeouts))
                        }
                    }

                    Section {
                        LabeledContent("Time sharing",value:"\(run.sharingMs/1000) s")
                        if let changes = run.usageChange, !changes.isEmpty {
                            ForEach(changes.indices,id:\.self) { i in
                                let change = changes[i]
                                let label = change.seconds == 604800 ? "Weekly" : "\(change.seconds/3600) hour"
                                LabeledContent(label,value:change.points == 0 ? "No visible change" : String(format:"%.2f%% used",change.points))
                            }
                        } else if measuring && selected == 0 { Text("Checking account change…").foregroundStyle(.secondary) }
                        else { Text("No comparable usage readings yet.").foregroundStyle(.secondary) }
                    } header: { Text("Estimated usage") }
                    footer: { Text("Based on account changes during the run. Other sessions, rounding and delayed updates can affect this estimate.") }

                    if let perf = run.performance {
                        Section {
                            if let span = perf.inputSpanMs {
                                LabeledContent("First to last input",value:String(format:"%.2f s",Double(span)/1000))
                            }
                            if let frames = perf.navigationFrames, frames > 0 {
                                LabeledContent("Screen update after navigation",value:"\((perf.navigationDelayMs ?? 0)/frames) ms avg")
                            }
                            if let packets = perf.audioPackets {
                                LabeledContent("Audio packets sent",value:String(packets))
                                LabeledContent("Video packets sent",value:String(perf.videoPackets ?? 0))
                                if let signal = perf.signalDetected {
                                    LabeledContent("WebRTC signal",value:signal ? "Detected" : "Silent")
                                }
                                if let signal = perf.microphoneSignal {
                                    LabeledContent("Microphone signal",value:signal ? "Detected" : "Silent")
                                }
                                if let count = perf.audioRestarts {
                                    LabeledContent("Microphone retries",value:String(count))
                                }
                            }
                            if let taps = perf.tapFrames, taps > 0 {
                                LabeledContent("Screen update after tap",value:"\((perf.tapDelayMs ?? 0)/taps) ms avg")
                            }
                            if let moving = perf.movingFrames {
                                LabeledContent("Moving frames held back",value:String(moving))
                            }
                            if let hits = perf.settleLimitHits {
                                LabeledContent("Scroll waits reaching 2 seconds",value:String(hits))
                            }
                            LabeledContent("Stale commands blocked",value:String(run.actions.filter { $0.result == .oldView }.count))
                            LabeledContent("Command batches",value:String(perf.batches))
                            LabeledContent("Waiting for frames",value:"\(perf.frameWaitMs) ms")
                            LabeledContent("Wait commands",value:String(format:"%.2f s",Double(perf.sleepMs)/1000))
                            LabeledContent("Average frame processing",value:"\(perf.renderMs/max(1,perf.rendered)) ms")
                            LabeledContent("Duplicate frames skipped",value:String(perf.skipped))
                        } header: { Text("Performance") }
                        footer: { Text("Frame processing includes resizing and duplicate checks. Input timing excludes startup and the final voice reply.") }
                    }
                    Section("Session") {
                        LabeledContent("End reason",value:run.end?.rawValue ?? "Incomplete report")
                        if let code = run.serviceCode {
                            LabeledContent("Service error",value:code)
                            if let matched = run.errorReferencesLastReply {
                                LabeledContent("Error references last reply",value:matched ? "Yes" : "No")
                            }
                            if let ms = run.errorAfterReplyMs {
                                LabeledContent(ms < 0 ? "Error before reply" : "Error after reply",value:"\(abs(ms)) ms")
                            }
                            if let ms = run.errorQueueMs { LabeledContent("Error queued",value:"\(ms) ms") }
                        }
                        LabeledContent("Duration",value:"\(run.durationMs/1000) s")
                        if let ms = run.phoneSetupMs { LabeledContent("Phone setup",value:"\(ms) ms") }
                        if let ms = run.firstSoundMs { LabeledContent("Start to first sound",value:"\(ms) ms") }
                        if let ms = run.connectionMs { LabeledContent("Live connection",value:"\(ms) ms") }
                        LabeledContent("Audio interruptions",value:String(run.interruptions))
                        LabeledContent("Screen frames per second",value:String(format:"%.1f",run.fps))
                        LabeledContent("Average frame age",value:"\(run.meanFrameAgeMs) ms")
                        LabeledContent("Control stalls",value:String(run.stalls))
                    }
                    Section("Timeline · newest first") {
                        if run.omitted > 0 { Text("\(run.omitted) earlier events omitted") }
                        ForEach(run.actions.indices.reversed(),id:\.self) { i in
                            let action = run.actions[i]
                            RunEventRow(action:action)
                        }
                    }
                    Section {
                        Button("Delete history",role:.destructive) { confirmDelete = true }
                            .confirmationDialog("Delete all local session reports?",isPresented:$confirmDelete,titleVisibility:.visible) {
                                Button("Delete all reports",role:.destructive) {
                                    do { try diagnostics.delete(); dismiss() } catch { failed = true }
                                }
                            }
                        if failed { Text("Couldn’t delete the report.") }
                    } footer: {
                        Text("The last 20 runs stay on this iPhone. Reports contain timing and action categories, never screenshots, audio, typed text or replies.")
                    }
                } else {
                    Text("No report yet. Your next live session will save a report here.")
                }
            }
            .skydivePage()
            .navigationTitle("Usage & history")
            .task {
                history = diagnostics.history()
                usage = await account.usage()
                loading = false
                await diagnostics.waitForUsage()
                history = diagnostics.history()
                measuring = false
            }
            .refreshable { usage = await account.usage() }
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct RunEventRow: View {
    let action: GlideReport.Action
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(action.notice?.rawValue.capitalized ?? action.kind.rawValue.capitalized)
                    .font(.subheadline.weight(.medium))
                if let scroll = action.scroll { Text(scroll.rawValue).font(.caption) }
                Spacer()
                Text(String(format:"%.2f s",Double(action.atMs)/1000)).monospacedDigit()
            }
            if action.notice == nil {
                Text("\(action.result.rawValue) · \(action.durationMs) ms")
                if let link = action.link { Text(link.label) }
                if let pickup = action.pickupMs, let service = action.serviceMs {
                    Text("Pickup \(pickup) ms · App service \(service) ms")
                }
                if let ms = action.screenMs { Text("Screen updated in \(ms) ms") }
                if action.timedOut == true { Text("Screen update timed out").foregroundStyle(.orange) }
                if let delay = action.queueMs, delay > 0 { Text("Queued for \(delay) ms") }
            }
        }.font(.caption).foregroundStyle(.secondary)
    }
}

#if DEBUG
/// One page on its own, for looking at the design: launch with -page settings|model|mic|usage|setup|controls.
struct PagePreview: View {
    static var name: String? { UserDefaults.standard.string(forKey:"page") }
    @State private var model = ProbeModel()
    @State private var account = GlideAccount()
    @State private var live = GlideLive()
    var body: some View {
        Color.black.sheet(isPresented:.constant(true)) {
            Group {
                switch Self.name {
                case "settings": SkydiveSettings(model:model,account:account,diagnostics:live.diagnostics)
                case "usage": RunDetails(diagnostics:live.diagnostics,account:account)
                case "model": NavigationStack { EngineSettings() }
                case "mic": NavigationStack { MicrophoneCheck() }
                case "compare": NavigationStack { CompareView(id:ComparePage.sample()) }
                case "controls": NavigationStack { ScrollView { GlidePanel(model:model).padding() }.skydivePage().navigationTitle("Other controls").navigationBarTitleDisplayMode(.inline) }
                default: NavigationStack { PhoneSetup(model:model) }
                }
            }.skydiveSheet()
        }
    }
}
#endif

private struct StatsPreference: View {
    @AppStorage(UsageStats.preference) private var isOn = true
    var body: some View {
        Section {
            Toggle("Share anonymous usage statistics",isOn:$isOn).onChange(of:isOn) { UsageStats.shared.changed() }
        } footer: {
            Text("Shows where setup, sessions or requests fail, how long they took, crashes, and your iPhone model, iOS version and language. It never includes what you say, app names, messages or anything on your screen. Sent to PostHog in the US without your name or IP address.")
        }
    }
}
