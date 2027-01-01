// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics
import Foundation

/// Controls that belong to iOS and not to any app. Every engine uses this one list.
enum PhoneControl: String, CaseIterable, Sendable {
    case screenshot, pasteScreenshot = "paste-screenshot", controlCenter = "control-center", notifications
    case volumeUp = "volume-up", volumeDown = "volume-down", lock

    /// ChatGPT sends these as text that is never typed.
    var token: String { "[[skydive:\(rawValue)]]" }

    static func parse(_ command: [String:Any]) -> Self? {
        guard command["type"] as? String == "computer.text", (command["modifiers"] as? [Any] ?? []).isEmpty,
              let text = command["text"] as? String else { return nil }
        return allCases.first { $0.token == text }
    }

    /// What the other models call it.
    var action: String {
        switch self {
        case .screenshot: "take_screenshot"
        case .pasteScreenshot: "paste_screenshot"
        case .controlCenter: "control_center"
        case .notifications: "notification_center"
        case .volumeUp: "volume_up"
        case .volumeDown: "volume_down"
        case .lock: "lock"
        }
    }

    var doing: String {
        switch self {
        case .screenshot: "Taking a screenshot"
        case .pasteScreenshot: "Adding the screenshot"
        case .controlCenter: "Opening Control Center"
        case .notifications: "Opening notifications"
        case .volumeUp: "Turning the volume up"
        case .volumeDown: "Turning the volume down"
        case .lock: "Locking the iPhone"
        }
    }

    var summary: String {
        switch self {
        case .screenshot: "took a screenshot"
        case .pasteScreenshot: "pasted the screenshot"
        case .controlCenter: "opened Control Center"
        case .notifications: "opened notifications"
        case .volumeUp: "turned the volume up"
        case .volumeDown: "turned the volume down"
        case .lock: "locked the iPhone"
        }
    }

    /// The edge swipe that opens it, as fractions of the screen. Pulling Control Center further turns its pages. Ordinary swipes never start this close to the top.
    var swipe: (from: CGPoint, to: CGPoint)? {
        switch self {
        case .controlCenter: (CGPoint(x:0.93,y:0.004),CGPoint(x:0.93,y:0.26))
        case .notifications: (CGPoint(x:0.3,y:0.004),CGPoint(x:0.3,y:0.62))
        default: nil
        }
    }
}
