// Copyright © 2026 Hemal Modi. All rights reserved.
// Includes parts of cell-use by Raynan Wuyep and contributors, Apache License 2.0.

import DeviceHubMedia
import SwiftUI
import DeviceHubClient
import DeviceHubCore
import NetworkExtension
import UIKit
import UniformTypeIdentifiers

struct PhoneSetup: View {
    @Bindable var model: ProbeModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("glide.connectedOnce") private var returning = false
    @State private var stage: Stage = .welcome
    @State private var work: Task<Void,Never>?
    @State private var issue = ""
    @State private var openSettings = false
    @State private var retryPair = false
    /// The phone turned down the pairing saved by an earlier install.
    @State private var expired = false
    @State private var tools = false
    @State private var guide = SetupGuide()
    @State private var copied = false
    #if DEBUG
    /// Launch with -setupGuide 123456 to look at the pairing page without pairing.
    private let sample = UserDefaults.standard.string(forKey:"setupGuide")
    #else
    private let sample: String? = nil
    #endif
    private var code: String? { sample ?? model.pairingCode }

    enum Stage {
        case welcome, starting, pair, pairing, choose, finding, ready, failed
        var progress: Int {
            switch self {
            case .welcome, .starting: 1
            case .pair, .pairing: 2
            default: 3
            }
        }
    }

    private var busy: Bool { [.starting,.pairing,.finding].contains(stage) }
    private var title: String {
        switch stage {
        case .welcome: returning ? "Reconnect your iPhone" : "Give Opalo control"
        case .starting: "Setting up Opalo"
        case .pair: expired ? "Pair this iPhone again" : "Pair this iPhone"
        case .pairing: code != nil ? "Finish in Settings" : "Preparing your code"
        case .choose: "Which iPhone is this?"
        case .finding: "Checking your iPhone"
        case .ready: "You’re all set"
        case .failed: "Let’s try again"
        }
    }
    private var detail: String {
        switch stage {
        case .welcome: return returning ? "Opalo will use your saved pairing. Keep your iPhone unlocked and Wi-Fi on." : "Opalo needs a local connection to see your screen and tap for you. You choose when to share with OpenAI."
        case .starting: return "Allow the requests from iOS. You may need to enter your iPhone passcode."
        case .pair: return expired ? "Your iPhone no longer accepts the old pairing, so it needs a new code. The guide stays on screen while you’re in Settings." : "Watch the taps. This guide and your code stay on screen while you’re in Settings."
        case .pairing:
            return code == nil ? "Stay here for a moment." : "Your code is copied and floats over Settings, so there’s nothing to remember."
        case .choose: return "Choose only the iPhone you’re holding."
        case .finding: return "Keep Wi-Fi on and hold your phone upright. Opalo is checking the screen and touch controls."
        case .ready: return "Your iPhone is connected. Nothing is shared until you start a session."
        case .failed: return issue
        }
    }
    private var mood: OpalMood {
        switch stage {
        case .starting, .finding: .working
        case .ready: .done
        case .choose, .failed: .asking
        default: .ready
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing:20) {
                if stage != .ready && stage != .failed && !returning {
                    HStack(spacing:6) {
                        ForEach(1...3,id:\.self) { i in
                            Capsule().fill(i <= stage.progress ? ChatInk.lime : ChatInk.line).frame(height:5)
                        }
                    }.frame(width:116).accessibilityLabel("Step \(stage.progress) of 3")
                }
                // The guide needs the room while pairing.
                if stage != .pair && stage != .pairing {
                    SkydiveBloom(size:104,mood:mood,visible:!tools,level:{ 0 }).padding(.vertical,14)
                }
                VStack(spacing:10) {
                    Text(title).font(.title.bold()).tracking(-0.6).accessibilityAddTraits(.isHeader)
                    Text(detail).foregroundStyle(ChatInk.quiet).fixedSize(horizontal:false,vertical:true)
                }.multilineTextAlignment(.center)
                if busy && !(stage == .pairing && code != nil) { ProgressView().accessibilityLabel(title) }
                instructions
            }.padding(.horizontal,24).padding(.vertical,20).frame(maxWidth:.infinity)
        }
        .defaultScrollAnchor(.top)
        .skydivePage()
        .safeAreaInset(edge:.bottom) {
            if !busy && stage != .choose {
                VStack(spacing:12) { buttons }.frame(maxWidth:.infinity)
                    .padding(.horizontal,24).padding(.vertical,12)
            }
        }
        .navigationTitle("Phone setup").navigationBarTitleDisplayMode(.inline)
        #if DEBUG
        // Launch with -page setup -setupBegins YES to run setup without a tap.
        .task { if UserDefaults.standard.bool(forKey:"setupBegins"), stage == .welcome { begin() } }
        .onChange(of:stage) { SessionTrace.add("setup \(stage) \(issue)") }
        #endif
        .toolbar {
            ToolbarItem(placement:.cancellationAction) {
                Button(busy || stage == .choose ? "Cancel" : "Close") {
                    if busy || stage == .choose { disconnect() }
                    dismiss()
                }
            }
            if !busy && (model.hasSession || !model.devices.isEmpty || model.localConnection.status == .connected) {
                ToolbarItem(placement:.primaryAction) {
                    Menu {
                        if model.hasSession || model.agentRun != nil {
                            Button("Other controls",systemImage:"slider.horizontal.3") { tools = true }
                        }
                        if model.hasSession || model.localConnection.status == .connected {
                            Button("Disconnect",systemImage:"power",role:.destructive) { disconnect() }
                        }
                        if !model.devices.isEmpty {
                            Button("Pair again",systemImage:"arrow.clockwise") { begin(forcePair:true) }
                        }
                    } label: { Image(systemName:"ellipsis.circle") }.accessibilityLabel("More options")
                }
            }
        }
        .interactiveDismissDisabled(busy)
        .onChange(of:code,initial:true) { _, code in if let code { guide.show(code,paired:false) } }
        .onChange(of:model.pairedNow) { _, paired in if paired { guide.show(nil,paired:true) } }
        .onChange(of:stage) { _, now in if ![.pair,.pairing,.finding].contains(now) { guide.end(); guide.show(nil,paired:false) } }
        .onChange(of:stage,initial:true) { _, now in
            var details: [String:UsageStats.Value] = ["step":.text("\(now)"),"returning":.flag(returning)]
            if now == .failed { details["reason"] = .text(model.failureWord ?? "other") }
            UsageStats.shared.count("setup_step",details)
        }
        .onDisappear { guide.end() }
        .onAppear {
            if let sample {
                stage = .pairing
                if UserDefaults.standard.bool(forKey:"setupGuideLeaves") { Task { try? await Task.sleep(for:.seconds(4)); leave(sample) } }
                return
            }
            if model.phoneReady { stage = .ready }
            else if model.localConnection.status == .connected && model.initialized && !model.hasSession {
                if model.devices.isEmpty { stage = .pair }
                else if model.devices.count > 1 || (UserDefaults.standard.string(forKey:"glide.lastPhone").map { saved in
                    !model.devices.contains { $0.id.rawValue == saved }
                } ?? false) { stage = .choose }
            }
            else if model.agentRun != nil { tools = true }
        }
        .onChange(of:model.phoneReady) { _, ready in
            if stage == .ready && !ready && !tools { stage = .welcome }
        }
        .sheet(isPresented:$tools,onDismiss:{ stage = model.phoneReady ? .ready : .welcome }) {
            NavigationStack {
                ScrollView { GlidePanel(model:model).padding() }.skydivePage()
                    .navigationTitle("Other controls").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { tools = false } }
            }.skydiveSheet()
        }
    }

    @ViewBuilder private var instructions: some View {
        switch stage {
        case .welcome, .starting:
            VStack(spacing:18) {
                item("network","Local network","Tap Allow so Opalo can find this iPhone.")
                item("shield","VPN configuration","Tap Allow to connect Opalo to this phone. This can replace another active VPN. Your regular internet traffic stays outside Opalo.")
            }.card()
            if !returning {
                Text("Opalo shares anonymous statistics to find bugs, never what you say or what’s on screen. Turn this off in Settings.")
                    .font(.footnote).foregroundStyle(ChatInk.quiet).multilineTextAlignment(.center)
            }
        case .pair, .pairing:
            GuideView(guide:guide).aspectRatio(4/3,contentMode:.fit)
                .clipShape(RoundedRectangle(cornerRadius:24)).privacySensitive()
                .task { guide.ready() }
            if stage == .pairing, let code {
                primary("Open Settings") { leave(code) }
                Button(copied ? "Code copied" : "Copy code",systemImage:copied ? "checkmark" : "doc.on.doc") { copy(code) }
                    .font(.subheadline.weight(.semibold)).frame(minHeight:44)
            }
            Text("If iOS asks for your iPhone passcode, enter that first. You only pair once.")
                .font(.footnote).foregroundStyle(ChatInk.quiet).multilineTextAlignment(.center)
            if stage == .pairing && code != nil {
                Button("Restart pairing") {
                    work?.cancel()
                    stage = .starting
                    work = Task {
                        await model.stop()
                        guard !Task.isCancelled else { return }
                        pair()
                    }
                }.buttonStyle(.glass)
            }
        case .choose:
            ForEach(model.devices) { device in
                Button(device.name) { work = Task { await find(device) } }.buttonStyle(.glass).controlSize(.large)
            }
        case .ready:
            VStack(spacing:16) {
                item("checkmark.circle.fill","Screen connected","Opalo can see this iPhone locally.")
                item("hand.tap.fill","Touch controls ready","Return to Opalo during a live session to stop it.")
            }.card()
        default: EmptyView()
        }
    }

    private func item(_ icon:String,_ name:String,_ body:String) -> some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:icon).font(.title3).foregroundStyle(ChatInk.lime).frame(width:26)
            VStack(alignment:.leading,spacing:4) {
                Text(name).font(.headline)
                Text(body).font(.subheadline).foregroundStyle(ChatInk.quiet).fixedSize(horizontal:false,vertical:true)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    @ViewBuilder private var buttons: some View {
        switch stage {
        case .welcome: primary(returning ? "Reconnect" : "Continue") { begin() }
        case .pair: primary("Copy code and open Settings") { pair() }
        case .ready: primary("Done") { dismiss() }
        case .failed:
            if openSettings { Button("Open Opalo settings") { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) } }
            primary(retryPair ? "Pair again" : "Try again") { begin(forcePair:retryPair) }
            if !retryPair && !model.devices.isEmpty {
                Button("Pair again") { begin(forcePair:true) }.font(.headline).frame(maxWidth:.infinity,minHeight:44)
            }
        default: EmptyView()
        }
    }

    private func primary(_ text:String, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(text)
        }.buttonStyle(.skydive).disabled(model.closing)
    }

    private func disconnect() {
        work?.cancel()
        model.localConnection.disconnect()
        stage = .welcome
        work = Task { await model.stop() }
    }

    private func begin(forcePair:Bool = false) {
        stage = .starting
        openSettings = false
        retryPair = false
        expired = false
        work = Task {
            if model.hasSession || model.agentRun != nil || model.initialized { await model.stop() }
            guard !Task.isCancelled else { return }
            do { try await model.localConnection.connect(displayName:"Opalo") }
            catch {
                if !Task.isCancelled { fail("Allow Opalo to add a VPN configuration. If another VPN is active, pause it first.") }
                return
            }
            guard !Task.isCancelled else { return }
            await model.prepare()
            guard !Task.isCancelled else { return }
            guard model.initialized else { fail("Turn on Wi-Fi and allow Local Network in Opalo’s settings.",settings:true); return }
            model.startDiscovery()
            if forcePair || model.devices.isEmpty { stage = .pair }
            else if model.devices.count == 1 { await find(model.devices[0]) }
            else { stage = .choose }
        }
    }

    /// The code stays on this iPhone’s clipboard for two minutes, as long as it’s valid.
    private func copy(_ code: String) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier:code]],
            options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(120)])
        copied = true
    }

    private func leave(_ code: String) {
        copy(code)
        guide.float()
        // Developer Mode has no public link. This opens Opalo’s page, and the guide leads back from there.
        UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) { SessionTrace.add("settings link \($0)") }
    }

    private func pair() {
        stage = .pairing
        copied = false
        guard model.canStart else { fail("Please wait a moment and try again.",pair:true); return }
        model.startPairing()
        work = Task {
            let start = Date()
            var hasLeft = false
            while model.pairing {
                if !hasLeft, let code = model.pairingCode {
                    hasLeft = true
                    // A moment to see the code and the film before Settings covers them.
                    try? await Task.sleep(for:.seconds(1.2))
                    guard !Task.isCancelled else { return }
                    leave(code)
                }
                let limit: TimeInterval = model.pairingCode == nil ? 20 : 120
                if Date().timeIntervalSince(start) > limit && !model.pairedNow {
                    await model.stop()
                    guard !Task.isCancelled else { return }
                    fail("Pairing timed out. Turn on Wi-Fi and start again for a fresh code.",pair:true)
                    return
                }
                do { try await Task.sleep(for:.milliseconds(250)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            guard model.pairedNow, let selected = model.justPairedDevice else {
                explain("Pairing didn’t finish. Start again, select Opalo in Developer Mode and enter the new code promptly.",pair:true)
                return
            }
            await find(selected,fresh:true)
        }
    }

    private func find(_ selected: DeviceSummary, fresh: Bool = false) async {
        stage = .finding
        while model.backgrounded {
            do { try await Task.sleep(for:.milliseconds(200)) } catch { return }
        }
        do {
            try await model.waitForPhone(selected)
            returning = true
            stage = .ready
            return
        } catch GlideReconnectError.pairing where !fresh {
            guard !Task.isCancelled else { return }
            model.startDiscovery()
            expired = true
            stage = .pair
            return
        } catch GlideReconnectError.portrait {
            guard !Task.isCancelled else { return }
            await model.stop()
            fail("Hold this iPhone upright and try again.")
            return
        } catch {
            guard !Task.isCancelled else { return }
        }
        if model.hasSession || model.connecting { await model.stop() }
        guard !Task.isCancelled else { return }
        explain("Opalo couldn’t reach this iPhone. Keep Wi-Fi on, unlock your phone and check Local Network in Opalo’s settings.",settings:true)
    }

    private func fail(_ text:String,settings:Bool = false,pair:Bool = false) {
        issue = text; openSettings = settings; retryPair = pair; stage = .failed
    }

    private func explain(_ fallback:String,settings:Bool = false,pair:Bool = false) {
        switch model.lastFailure {
        case .localNetworkDenied: fail("Turn on Local Network for Opalo, then come back and try again.",settings:true)
        case .developerModeDisabled: fail("Open Settings → Privacy & Security → Developer Mode. Turn it on and follow the restart instructions.")
        case .deviceLocked: fail("Unlock this iPhone and try again.")
        case .deviceBusy: fail("End any other phone control session, then try again.")
        case .developerImageUnavailable,.developerImageIncompatible:
            fail("Reconnect your iPhone to Xcode on your Mac once to prepare it for control, then try again.")
        case .needsPairing,.pairingTimedOut,.pairingRejected,.incorrectPairingCode,.corruptPairingRecord,.peerAuthenticationFailed:
            fail("Start pairing again. Select Opalo in Developer Mode and enter the latest code.",pair:true)
        case .decoderFailed,.mediaStalled: fail("Hold this iPhone upright, unlock it and try again.")
        default: fail(fallback,settings:settings,pair:pair)
        }
    }
}

private extension View {
    func card() -> some View {
        padding(20).frame(maxWidth:.infinity).background(ChatInk.raised,in:RoundedRectangle(cornerRadius:24))
    }
}
