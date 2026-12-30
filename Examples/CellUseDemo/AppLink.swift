// Copyright © 2026 Hemal Modi. All rights reserved.

import UIKit

extension InstalledApps {
    private static let saved = "apps.installed", savedAt = "apps.installed.date"

    /// Asks the phone for its list at most once a day. Asking on every connection
    /// can leave the phone unable to open apps at all.
    static func refresh(missing: Bool = false) {
        let asked = UserDefaults.standard.double(forKey:savedAt)
        let age = Date().timeIntervalSince1970 - asked
        guard current().isEmpty ? age > 60 : age > (missing ? 600 : 21600) else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970,forKey:savedAt)
        skydive_apps_refresh()
    }

    /// This connection’s list, or the one saved from an earlier session.
    static func current() -> [InstalledApp] {
        let live = fetched()
        guard live.isEmpty else {
            let text = live.map { "\($0.name)\t\($0.bundle)" }.joined(separator:"\n")
            if UserDefaults.standard.string(forKey:saved) != text { UserDefaults.standard.set(text,forKey:saved) }
            return live
        }
        if let text = UserDefaults.standard.string(forKey:saved) { return parse(text) }
        #if DEBUG
        // A list copied from the Mac, used until the phone has sent its own.
        if let text = try? String(contentsOf:URL.cachesDirectory.appending(path:"apps.txt"),encoding:.utf8) { return parse(text) }
        #endif
        return []
    }

    private static func fetched() -> [InstalledApp] {
        let size = skydive_installed_apps(nil,0)
        guard size > 0 else { return [] }
        var bytes = [UInt8](repeating:0,count:size)
        guard skydive_installed_apps(&bytes,size) == size else { return [] }
        return parse(String(decoding:bytes,as:UTF8.self))
    }

    static func problem() -> String {
        var bytes = [UInt8](repeating:0,count:4000)
        let size = skydive_apps_problem(&bytes,bytes.count)
        return String(decoding:bytes.prefix(size),as:UTF8.self)
    }
}

@MainActor final class PairedLauncher {
    private var pendingLaunch: UInt64?
    /// The installed app the next `.installed` launch opens. Used once.
    var chosen: InstalledApp?
    /// A page, search or route for that app to show. Used once.
    var link: String?
    private(set) var pickupMs: Int?
    private(set) var serviceMs: Int?
    func cancelLaunch() {
        if let id = pendingLaunch { _ = skydive_launch_poll(id,true) }
        pendingLaunch = nil
    }

    // The app service can bring an existing app forward without needing
    // that app to register a URL scheme. Only a fresh screen verifies it.
    func openApp(_ app:QuickLaunch, valid: () -> Bool) async throws -> (Bool,GlideReport.LinkPath) {
        pickupMs = nil
        serviceMs = nil
        try Task.checkCancellation()
        guard valid() else { throw GlideError("Launch cancelled.") }
        let picked = chosen
        let shown = link
        chosen = nil
        link = nil
        if app == .installed, picked == nil { return (false,.launchExpired) }
        guard app.pairedTarget != nil || app == .installed else {
            guard UIApplication.shared.applicationState == .active else { return (false,.launchExpired) }
            return (await UIApplication.shared.open(QuickLaunch.routineURL,options:[:]),.alarmShortcut)
        }
        guard skydive_launch_available() else { return (false,.serviceUnavailable) }
        let id = picked.map { skydive_launch_installed($0.bundle,shown) } ?? skydive_launch_begin(app.pairedTarget ?? 0)
        guard id != 0 else { return (false,.launchExpired) }
        pendingLaunch = id
        defer {
            if pendingLaunch == id {
                let pickup = skydive_launch_ms(id,false)
                let service = skydive_launch_ms(id,true)
                if pickup >= 0 { pickupMs = Int(pickup) }
                if service >= 0 { serviceMs = Int(service) }
                cancelLaunch()
            }
        }
        let deadline = ContinuousClock.now.advanced(by:.milliseconds(4000))
        while pendingLaunch == id && valid() {
            try Task.checkCancellation()
            switch skydive_launch_poll(id,false) {
            case 1: return (true,.paired)
            case -2: return (false,.serviceUnavailable)
            case -3: return (false,.launchRejected)
            case 0:
                guard ContinuousClock.now < deadline else { return (false,.launchTimeout) }
                try await Task.sleep(for:.milliseconds(10))
            case -4: return (false,.launchTimeout)
            default: return (false,.launchExpired)
            }
        }
        throw GlideError("Launch cancelled.")
    }
}
