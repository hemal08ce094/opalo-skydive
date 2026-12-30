// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation

/// Lets the owner record a video without being asked before each step. Only the owner can turn it on, and it ends by itself.
enum RecordingMode {
    static let key = "recording.until"
    static let length: TimeInterval = 3600
    static var isOn: Bool { UserDefaults.standard.double(forKey:key) > Date().timeIntervalSince1970 }
}
