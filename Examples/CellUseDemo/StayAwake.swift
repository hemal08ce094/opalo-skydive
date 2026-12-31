// Copyright © 2026 Hemal Modi. All rights reserved.

#if DEBUG
import SwiftUI
import UIKit

/// Test builds only. Launching with -keepAwake YES keeps the screen on for three hours
/// whenever Opalo is in front, including when it is opened from its icon.
enum StayAwake {
    private static let until = "test.awake.until"
    static var isOn: Bool { UserDefaults.standard.double(forKey:until) > Date().timeIntervalSince1970 }

    @MainActor static func begin() {
        // Read the launch options only, so the choice itself is never saved.
        let asked = UserDefaults.standard.volatileDomain(forName:UserDefaults.argumentDomain)["keepAwake"] as? String
        if asked == "YES" { UserDefaults.standard.set(Date().timeIntervalSince1970+10800,forKey:until) }
        if asked == "NO" { UserDefaults.standard.removeObject(forKey:until) }
        apply()
        Task {
            for await _ in NotificationCenter.default.notifications(named:UIApplication.didBecomeActiveNotification).map({ _ in () }) { apply() }
        }
    }

    @MainActor static func apply() {
        guard isOn else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        SessionTrace.add("kept awake")
    }
}

/// A dark page to leave open between tests: launch with -page awake.
struct AwakePage: View {
    var body: some View {
        ZStack {
            Color.black
            Text("Opalo is keeping this iPhone awake for testing.").font(.body).foregroundStyle(.gray).multilineTextAlignment(.center).padding(32)
        }
        .ignoresSafeArea()
        .statusBarHidden()
    }
}
#endif
