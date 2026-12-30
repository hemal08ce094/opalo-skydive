// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics

/// Tells whether a step did anything, by comparing the screen before and after.
enum ScreenChange {
    private static let columns = 60, rows = 130

    /// Ignores the status bar and Dynamic Island. A single switch turning on counts as a change,
    /// so a step that worked is never repeated. `covered` is Opalo’s own moving window.
    static func happened(from before: CGImage, to after: CGImage, ignoring covered: CGRect = .null) -> Bool {
        guard let old = small(before), let new = small(after) else { return true }
        let top = rows*7/100
        return (top*columns..<rows*columns).contains { index in
            guard abs(Int(old[index])-Int(new[index])) > 12 else { return false }
            let spot = CGPoint(x:(Double(index%columns)+0.5)/Double(columns),y:(Double(index/columns)+0.5)/Double(rows))
            return !covered.contains(spot)
        }
    }

    private static func small(_ image: CGImage) -> [UInt8]? {
        var pixels = [UInt8](repeating:0,count:columns*rows)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data:bytes.baseAddress,width:columns,height:rows,bitsPerComponent:8,bytesPerRow:columns,
                                          space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image,in:CGRect(x:0,y:0,width:columns,height:rows))
            return true
        }
        return drawn ? pixels : nil
    }
}

extension ScreenView {
    /// Several app names in icon-sized columns: the Home Screen or App Library.
    func isHome(_ apps: [InstalledApp]) -> Bool {
        let names = Set(apps.map(\.name.plain))
        let icons = items.filter { $0.frame.height < 0.02 && $0.frame.width < 0.24 && Self.isName($0.text.plain,names) }
        // A list of apps, as in Settings, is one column.
        return icons.count >= 4 && Set(icons.map { Int($0.center.x*4) }).count >= 3
    }

    /// Long names are cut short under an icon, and a download cloud can be read as a letter.
    private static func isName(_ text: String, _ names: Set<String>) -> Bool {
        if names.contains(text) || text.split(separator:" ",maxSplits:1).last.map({ names.contains(String($0)) }) == true { return true }
        return text.count >= 5 && names.contains { $0.hasPrefix(text) }
    }

    /// Typed words can wrap or be cut short on screen, so the first few are enough.
    func shows(_ typed: String) -> Bool {
        let start = typed.plain.split(separator:" ").prefix(2).joined(separator:" ")
        return start.isEmpty || items.contains { $0.text.plain.contains(start) }
    }
}
