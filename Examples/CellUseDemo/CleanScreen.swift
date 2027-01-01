// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics

/// Takes Opalo’s own floating window out of a screenshot, using a second picture
/// taken after the window moved.
enum CleanScreen {
    /// `hidden` is what the window covers, as fractions from the top left. Nil if the pictures don’t match.
    static func merge(_ first: CGImage, hidden: CGRect, with second: CGImage) -> CGImage? {
        guard first.width == second.width, first.height == second.height, !hidden.isNull else { return nil }
        let width = first.width, height = first.height
        // The window has a soft shadow around it.
        let area = hidden.insetBy(dx:-0.03,dy:-0.02).intersection(CGRect(x:0,y:0,width:1,height:1))
        let pixels = CGRect(x:area.minX*Double(width),y:area.minY*Double(height),width:area.width*Double(width),height:area.height*Double(height)).integral
            .intersection(CGRect(x:0,y:0,width:width,height:height))
        guard !pixels.isEmpty, let patch = second.cropping(to:pixels),
              let context = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                space:first.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(first,in:CGRect(x:0,y:0,width:width,height:height))
        context.draw(patch,in:CGRect(x:pixels.minX,y:Double(height)-pixels.maxY,width:pixels.width,height:pixels.height))
        return context.makeImage()
    }
}
