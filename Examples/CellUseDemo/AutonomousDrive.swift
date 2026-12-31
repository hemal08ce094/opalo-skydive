// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation

/// Lets Opalo finish a task without asking before each step. Only the owner can turn it on, and it ends by itself.
enum AutonomousDrive {
    static let key = "recording.until"
    static let length: TimeInterval = 3600
    static var isOn: Bool { UserDefaults.standard.double(forKey:key) > Date().timeIntervalSince1970 }
}
