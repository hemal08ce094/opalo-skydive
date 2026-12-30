// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics

/// Resting points the opal drifts between. Offsets are fractions of its size.
struct FloatPose: Equatable {
    let x, y, tilt, scale: CGFloat

    static let still = FloatPose(x:0,y:0,tilt:0,scale:1)
    static let path = [
        still,
        FloatPose(x:0.035,y:-0.075,tilt:7,scale:1.05),
        FloatPose(x:0.01,y:0.05,tilt:2,scale:0.96),
        FloatPose(x:-0.04,y:-0.06,tilt:-7,scale:1.04),
        FloatPose(x:-0.01,y:0.06,tilt:-3,scale:0.95)
    ]
    static let leg = 1.2

    static func at(_ step: Int) -> FloatPose {
        let i = step % path.count
        return path[i < 0 ? i + path.count : i]
    }
}
