// From cell-use by Raynan Wuyep and contributors. Apache License 2.0.
// Changes copyright © 2026 Hemal Modi.

import PhoneProbeCore
import SwiftUI
import UIKit

@main
struct PhoneProbeApp: App {
    init() {
        SessionActivity.clearPreviousSessions()
        ContinuedWork.shared.prepareConfiguration()
        UsageStats.shared.begin()
        #if DEBUG
        Engine.takeSetup()
        StayAwake.begin()
        if UserDefaults.standard.string(forKey:"testPhrases") != nil { SkydiveLaunch.shared.request() }
        #endif
    }
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if UserDefaults.standard.bool(forKey:"previewModel") { NavigationStack { EngineSettings() } }
            else if PagePreview.name == "touch" { TouchCheck() }
            else if PagePreview.name == "awake" { AwakePage() }
            else if PagePreview.name != nil { PagePreview() }
            else { GlideHome() }
            #else
            GlideHome()
            #endif
        }
    }
}
