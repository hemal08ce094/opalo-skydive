// Copyright © 2026 Hemal Modi. All rights reserved.

import MetalKit

/// The turning stone as ready-made pictures, for the floating window. iOS doesn't let
/// an app draw with Metal in the background, so these are drawn while Opalo is open.
@MainActor final class OpalFrames {
    static let shared = OpalFrames()
    nonisolated static let count = 48
    private(set) var pictures: [String:[CGImage]] = [:]
    private var work: Task<Void,Never>?

    func prepare(_ ready: @escaping () -> Void) {
        guard pictures.isEmpty else { return ready() }
        guard work == nil, UIApplication.shared.applicationState != .background else { return }
        work = Task {
            pictures = await Self.draw()
            if pictures.isEmpty { work = nil } else { ready() }
        }
    }

    /// The same looks as the stills in the asset catalogue, dim and lit.
    nonisolated private static var looks: [(String,OpalLook)] {
        func look(_ lit: SIMD2<Float>, _ color: SIMD3<Float> = [1,1,1], _ amount: Float = 0, _ gap: Float = 0) -> OpalLook {
            var look = OpalLook(lit:lit,color:color,amount:amount,gap:gap)
            look.zoom = 1.35; look.small = true; look.samples = 2
            return look
        }
        let green: SIMD3<Float> = [0.58,1,0.10], violet: SIMD3<Float> = [0.52,0.26,1]
        let red: SIMD3<Float> = [1,0.27,0.05], gold: SIMD3<Float> = [1,0.72,0.16]
        return [("OpalReady",look([0.4,0.4])),("OpalReadyLit",look([0.8,0.8])),
                ("OpalListening",look([0.5,0.5],green,0.84)),("OpalListeningLit",look([1.6,1.6],green,0.84)),
                ("OpalWorking",look([1.05,0.22],violet,0.84,0.07)),("OpalWorkingNext",look([0.25,1.2],violet,0.84,0.07)),
                ("OpalAsking",look([0.6,0.6],red,0.84,0.09)),("OpalAskingLit",look([1.2,1.2],red,0.84,0.09)),
                ("OpalDone",look([0.6,0.6],gold,0.8,-0.012)),("OpalDoneLit",look([1.3,1.3],gold,0.84,-0.012))]
    }

    @concurrent nonisolated private static func draw() async -> [String:[CGImage]] {
        let side = 144
        guard let device = MTLCreateSystemDefaultDevice(), let glass = try? SkydiveGlass(device:device) else { return [:] }
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:side,height:side,mipmapped:false)
        shape.usage = .renderTarget
        shape.storageMode = .shared
        guard let texture = device.makeTexture(descriptor:shape) else { return [:] }
        var all: [String:[CGImage]] = [:]
        for (name,look) in looks {
            var frames: [CGImage] = []
            for step in 0..<count {
                var look = look
                look.tilt = OpalLook.turned(Float(step)/Float(count))
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].clearColor = MTLClearColorMake(0,0,0,0)
                pass.colorAttachments[0].storeAction = .store
                guard let buffer = glass.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor:pass) else { return [:] }
                glass.draw(encoder,look:look,size:SIMD2(repeating:Float(side)))
                buffer.commit()
                await buffer.completed()
                // Going to the background stops the drawing. The stills are used instead.
                guard buffer.status == .completed else { return [:] }
                var bytes = [UInt8](repeating:0,count:side*side*4)
                texture.getBytes(&bytes,bytesPerRow:side*4,from:MTLRegionMake2D(0,0,side,side),mipmapLevel:0)
                guard let data = CGDataProvider(data:Data(bytes) as CFData),
                      let picture = CGImage(width:side,height:side,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:side*4,space:CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                            provider:data,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else { return [:] }
                frames.append(picture)
            }
            all[name] = frames
        }
        return all
    }
}
