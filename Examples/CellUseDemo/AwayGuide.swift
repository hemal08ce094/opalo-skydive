// Copyright © 2026 Hemal Modi. All rights reserved.

import SwiftUI

/// How to start without Wi-Fi. Each step ticks off from what the phone is really doing.
struct AwayGuide: View {
    let step: AwayStep
    /// Apple’s model needs no internet, so that session starts while Airplane Mode is still on.
    let needsInternet: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let lime = Color(red:0.875,green:0.961,blue:0.549)

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Starting without Wi-Fi").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            row(.start,"Tap Start session.")
            row(.airplaneOn,"When Opalo asks, turn on Airplane Mode in Control Center.")
            row(.airplaneOff,needsInternet ? "When it says it’s connected, turn Airplane Mode off. The session then starts by itself."
                                          : "The session starts once Opalo connects. You can then turn Airplane Mode off.")
        }
        .multilineTextAlignment(.leading)
        .padding(18).frame(maxWidth:380,alignment:.leading)
        .background(Color(red:0.114,green:0.114,blue:0.122),in:.rect(cornerRadius:22))
        .animation(reduceMotion ? nil : .easeInOut(duration:0.2),value:step)
        .sensoryFeedback(.success,trigger:step) { was, now in now > was && now == .airplaneOff }
    }

    private func row(_ item: AwayStep, _ text: LocalizedStringKey) -> some View {
        let done = item < step, current = item == step
        return HStack(alignment:.firstTextBaseline,spacing:12) {
            Image(systemName:done ? "checkmark.circle.fill" : "\(item.rawValue).circle\(current ? ".fill" : "")")
                .font(.body.weight(.semibold)).foregroundStyle(done || current ? lime : .white.opacity(0.6))
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                .accessibilityHidden(true)
            Text(text).font(.subheadline.weight(current ? .semibold : .regular))
                .foregroundStyle(.white.opacity(current ? 1 : 0.7))
                .fixedSize(horizontal:false,vertical:true)
        }
        .accessibilityElement(children:.combine)
        .accessibilityValue(done ? Text("Done") : current ? Text("Current step") : Text(verbatim:""))
    }
}
