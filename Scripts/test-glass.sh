#!/bin/bash
# Copyright © 2026 Hemal Modi. All rights reserved.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import AppKit
import MetalKit
let device = MTLCreateSystemDefaultDevice()!
let glass = try SkydiveGlass(device:device)
var sums = [Int]()
let size = 360
let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat:.bgra8Unorm,width:size,height:size,mipmapped:false)
descriptor.usage = .renderTarget
descriptor.storageMode = .shared
let target = device.makeTexture(descriptor:descriptor)!
let looks = [OpalLook(),
             OpalLook(lit:[1.4,1.4],color:[0.58,1,0.10],amount:0.84,time:3),
             OpalLook(lit:.zero,drain:1,time:7)]
for (i,look) in looks.enumerated() {
    let pass = MTLRenderPassDescriptor()
    let color = pass.colorAttachments[0]!
    color.texture = target
    color.clearColor = MTLClearColorMake(0,0,0,0)
    color.loadAction = .clear
    color.storeAction = .store
    let buffer = glass.queue.makeCommandBuffer()!
    glass.draw(buffer.makeRenderCommandEncoder(descriptor:pass)!,look:look,size:SIMD2(repeating:Float(size)))
    buffer.commit()
    buffer.waitUntilCompleted()
    precondition(buffer.status == .completed)
    var data = [UInt8](repeating:0,count:size*size*4)
    target.getBytes(&data,bytesPerRow:size*4,from:MTLRegionMake2D(0,0,size,size),mipmapLevel:0)
    let image = data.withUnsafeMutableBytes { bytes in
        CGContext(data:bytes.baseAddress,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)!.makeImage()!
    }
    if CommandLine.arguments.count>1 {
        try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/pose-\(i).png"))
    }
    func pixel(_ x:Int,_ y:Int) -> [Int] { (0..<4).map { Int(data[(y*size+x)*4+$0]) } }
    // Solid in the middle of the big piece, nothing at the corner, light just outside the stone.
    precondition(pixel(size*2/5,size/2)[3] == 255)
    precondition(pixel(0,0).allSatisfy { $0 == 0 })
    let outside = pixel(size/2,size/5)
    sums.append(outside[0]+outside[1]+outside[2])
    if i == 1 { precondition(outside[1] > outside[2] && outside[2] >= outside[0]) }
}
precondition(sums[1] > sums[0] && sums[2] == 0)
// The slow spin picks up exactly where a finger leaves the stone.
for yaw in stride(from:Float(-9),to:9,by:0.37) {
    let back = OpalLook.nearest(OpalLook.turned(OpalLook.turn(facing:yaw)).x,to:yaw)
    precondition(abs(back-yaw) < 0.01)
}
print("Rendered three opal looks on Metal")
SWIFT
swiftc -swift-version 6 Examples/CellUseDemo/SkydiveGlass.swift "$tmp/main.swift" -o "$tmp/check"
"$tmp/check" "$@"
