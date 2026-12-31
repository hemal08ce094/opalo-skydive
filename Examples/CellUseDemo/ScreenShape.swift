// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics

/// What counts as a screen Opalo can work on, and the size it is shared at.
enum ScreenShape {
    /// A phone on its side is more than twice as wide as tall. Both screens of a
    /// Duo stay under 1.5 either way up, so they are never “sideways”.
    static func isUpright(width: Int, height: Int) -> Bool {
        width > 0 && height > 0 && Double(width) < Double(height)*1.6
    }

    /// The canvas a session keeps from start to end. A tall phone fills its own.
    /// A Duo gets a square one, where both screens fit either way up, so folding
    /// or turning it changes the picture and not the session.
    static func canvas(_ size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width:720,height:1560) }
        guard size.height > size.width*1.6 else { return CGSize(width:1440,height:1440) }
        return CGSize(width:720,height:2*(360*size.height/size.width).rounded())
    }

    /// Where a screen sits on the canvas, as fractions of it.
    static func place(_ size: CGSize, on canvas: CGSize) -> CGRect {
        let whole = CGRect(x:0,y:0,width:1,height:1)
        guard size.width > 0, size.height > 0, canvas.width > 0, canvas.height > 0 else { return whole }
        let scale = min(canvas.width/size.width,canvas.height/size.height)
        let width = size.width*scale/canvas.width, height = size.height*scale/canvas.height
        // Rounding the canvas to even pixels is not a margin.
        if width > 0.995, height > 0.995 { return whole }
        return CGRect(x:(1-width)/2,y:(1-height)/2,width:width,height:height)
    }
}
