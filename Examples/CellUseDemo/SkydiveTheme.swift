// Copyright © 2026 Hemal Modi. All rights reserved.

import SwiftUI

/// The look every page shares: black ground, a breath of the gem’s neon at the top, lime for the main action.
private struct SkydivePage: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .foregroundStyle(ChatInk.text)
            .background { NeonGround().ignoresSafeArea() }
    }
}

/// Light the gem would throw from just above the page. Glass buttons pick it up as they pass over.
private struct NeonGround: View {
    var body: some View {
        ZStack(alignment:.top) {
            Color.black
            LinearGradient(colors:[Color(red:0.02,green:0.55,blue:0.9),Color(red:0.42,green:0.16,blue:0.95),Color(red:0.85,green:0.1,blue:0.6)],
                           startPoint:.leading,endPoint:.trailing)
                .mask { LinearGradient(stops:[.init(color:.black.opacity(0.34),location:0),.init(color:.black.opacity(0.13),location:0.42),.init(color:.clear,location:1)],
                                       startPoint:.top,endPoint:.bottom) }
                .frame(height:250)
        }.accessibilityHidden(true)
    }
}

/// The main action of a page.
struct SkydiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline).foregroundStyle(isEnabled ? Color.black : ChatInk.quiet)
            .padding(.horizontal,20).frame(maxWidth:.infinity,minHeight:56)
            .background(isEnabled ? ChatInk.lime : ChatInk.raised,in:Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .animation(reduceMotion ? nil : .snappy(duration:0.18),value:configuration.isPressed)
    }
}

extension ButtonStyle where Self == SkydiveButtonStyle {
    static var skydive: SkydiveButtonStyle { SkydiveButtonStyle() }
}

extension View {
    /// For each page: a form, a list or plain content.
    func skydivePage() -> some View { modifier(SkydivePage()) }
    /// For the outside of a sheet.
    func skydiveSheet() -> some View { tint(ChatInk.lime).preferredColorScheme(.dark).presentationBackground(.black) }
}
