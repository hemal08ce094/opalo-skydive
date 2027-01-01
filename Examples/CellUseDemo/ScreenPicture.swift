// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics
import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// The screenshot the owner asked for. It goes to Photos, and to the clipboard only when it is being shared.
@MainActor final class ScreenPicture {
    static let shared = ScreenPicture()
    enum Result: Equatable { case saved, needsPermission, notAllowed, failed }

    /// Kept until the session ends, so it can be pasted into a chat.
    private(set) var latest: Data?
    private(set) var result = Result.failed
    /// The app the latest picture was pasted into, so it isn’t added twice.
    private(set) var pastedIn: String?
    private let waiting = URL.applicationSupportDirectory.appending(path:"Screenshots/waiting.png")

    func keep(_ image: CGImage) async {
        guard let png = Self.png(image) else { latest = nil; result = .failed; return }
        latest = png
        pastedIn = nil
        switch PHPhotoLibrary.authorizationStatus(for:.addOnly) {
        case .authorized, .limited: result = await Self.save(png) ? .saved : .failed
        case .notDetermined:
            // iOS can only ask while Opalo is open. Keep the picture until then.
            try? FileManager.default.createDirectory(at:waiting.deletingLastPathComponent(),withIntermediateDirectories:true)
            result = (try? png.write(to:waiting,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])) != nil ? .needsPermission : .failed
        default: result = .notAllowed
        }
    }

    /// Called when Opalo is open. Asks for Photos only if a screenshot is waiting to be saved.
    func saveWaiting() async {
        guard let png = try? Data(contentsOf:waiting) else { return }
        let status = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
        guard status != .notDetermined else { return }
        let isAllowed = status == .authorized || status == .limited
        if isAllowed { guard await Self.save(png) else { return } }
        try? FileManager.default.removeItem(at:waiting)
        result = isAllowed ? .saved : .notAllowed
    }

    /// Puts it on this iPhone’s clipboard for ten minutes. False if iOS refused.
    func copy() -> Bool {
        guard let latest else { return false }
        let before = UIPasteboard.general.changeCount
        UIPasteboard.general.setItems([[UTType.png.identifier:latest]],options:[.localOnly:true,.expirationDate:Date().addingTimeInterval(600)])
        return UIPasteboard.general.changeCount != before
    }

    func pasted(in app: String) { pastedIn = app }

    func forget() { latest = nil; pastedIn = nil }

    /// What the model is told, so it knows what it can do next.
    var outcome: String {
        switch result {
        case .saved: "it’s in Photos, and ready for paste_screenshot"
        case .needsPermission: "it’s taken and ready for paste_screenshot. iOS will ask the owner about Photos the next time they open Opalo"
        case .notAllowed: "it’s taken and ready for paste_screenshot, but the owner has not allowed saving to Photos"
        case .failed: latest == nil ? "the picture couldn’t be made" : "it’s ready for paste_screenshot, but saving it to Photos failed"
        }
    }

    /// What the owner is told when a screenshot is all they asked for.
    var message: String {
        switch result {
        case .saved: "Screenshot saved to Photos."
        case .needsPermission: "Screenshot taken. It saves to Photos once you open Opalo and allow it."
        case .notAllowed: "Screenshot taken, but Opalo isn’t allowed to save to Photos. You can change that in iPhone Settings."
        case .failed: "I couldn’t save that screenshot. Ask me again."
        }
    }

    private nonisolated static func save(_ png: Data) async -> Bool {
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCreationRequest.forAsset().addResource(with:.photo,data:png,options:nil)
            }
            return true
        } catch { return false }
    }

    private static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil) else { return nil }
        CGImageDestinationAddImage(out,image,nil)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }
}
