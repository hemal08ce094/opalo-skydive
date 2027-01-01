// Copyright © 2026 Hemal Modi. All rights reserved.

import Accelerate
import CoreGraphics
import Foundation
import Synchronization

/// Finds buttons that have no words, such as a send arrow or a menu, by their shape.
/// It runs on the iPhone and knows nothing about particular apps.
enum Icons {
    static let blank = CGContext(data:nil,width:8,height:8,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!

    /// Frames as fractions of the screen, from the top left. `text` is where words were read.
    static func find(in image: CGImage, text: [CGRect], covered: CGRect = .null) -> [CGRect] {
        let width = 402, height = Int((402*Double(image.height)/Double(image.width)).rounded())
        guard let gray = pixels(image,width,height) else { return [] }
        var ink = edges(gray,width,height)
        for box in text + (covered.isNull ? [] : [covered]) {
            let area = box.insetBy(dx:-0.006,dy:-0.003)
            let rows = max(0,Int(area.minY*Double(height)))..<max(1,min(height,Int(area.maxY*Double(height))+1))
            let columns = max(0,Int(area.minX*Double(width)))..<max(1,min(width,Int(area.maxX*Double(width))+1))
            guard !rows.isEmpty, !columns.isEmpty else { continue }
            for y in rows { for x in columns { ink[y*width+x] = false } }
        }
        let shapes = joinArcs(groups(ink,width,height))
        // A round button and the glyph inside it are one control.
        var kept = [CGRect]()
        for box in shapes.sorted(by:{ $0.width*$0.height > $1.width*$1.height }) where !kept.contains(where:{ $0.insetBy(dx:-3,dy:-3).contains(CGPoint(x:box.midX,y:box.midY)) }) { kept.append(box) }
        // Photos and drawings break into many shapes close together. Buttons stand apart.
        let alone = kept.filter { box in
            let near = box.insetBy(dx:-14,dy:-14)
            return shapes.filter { !box.insetBy(dx:-3,dy:-3).contains(CGPoint(x:$0.midX,y:$0.midY)) && near.intersects($0) }.count < 3
        }
        return alone.filter { min($0.width,$0.height) >= 7 || max($0.width,$0.height) < 26 }.map { CGRect(x:$0.minX/Double(width),y:$0.minY/Double(height),width:$0.width/Double(width),height:$0.height/Double(height)) }
            .filter { (0.06...0.965).contains($0.midY) && isDrawing(image,$0) }.sorted { ($0.midY,$0.midX) < ($1.midY,$1.midX) }
    }

    /// The faint outline of a glass button is often seen as its top and bottom only.
    private static func joinArcs(_ shapes: [CGRect]) -> [CGRect] {
        var rest = shapes, joined = [CGRect]()
        while let box = rest.popLast() {
            if box.width > 26, box.height < 26, let other = rest.firstIndex(where:{ abs($0.midX-box.midX) < 4 && abs($0.width-box.width) < 8 && $0.union(box).height <= 56 && $0.height < 26 }) {
                joined.append(rest.remove(at:other).union(box))
            } else { joined.append(box) }
        }
        return joined
    }

    /// A button’s picture is one or two flat tones. Photos have many, and are never sent anywhere.
    private static func isDrawing(_ image: CGImage, _ box: CGRect) -> Bool {
        guard let part = crop(image,box), let tones = pixels(part,28,28) else { return false }
        var bins = [Int](repeating:0,count:16)
        for tone in tones { bins[Int(tone)/16] += 1 }
        let first = bins.indices.max { bins[$0] < bins[$1] }!
        func share(_ i: Int) -> Int { (max(0,i-1)...min(15,i+1)).reduce(0) { $0+bins[$1] } }
        let main = share(first)
        for i in max(0,first-1)...min(15,first+1) { bins[i] = 0 }
        let second = bins.indices.max { bins[$0] < bins[$1] }!
        return Double(main+share(second)) > 0.72*Double(tones.count)
    }

    private static func pixels(_ image: CGImage, _ width: Int, _ height: Int) -> [UInt8]? {
        var data = [UInt8](repeating:0,count:width*height)
        let drawn = data.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data:bytes.baseAddress,width:width,height:height,bitsPerComponent:8,bytesPerRow:width,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
            return true
        }
        return drawn ? data : nil
    }

    private static func edges(_ gray: [UInt8], _ width: Int, _ height: Int) -> [Bool] {
        var ink = [Bool](repeating:false,count:width*height)
        for y in 1..<height-1 { for x in 1..<width-1 {
            let i = y*width+x
            let across = abs(Int(gray[i+1])-Int(gray[i-1])), down = abs(Int(gray[i+width])-Int(gray[i-width]))
            ink[i] = max(across,down) > 34
        } }
        return ink
    }

    /// Joins ink within two points and keeps groups the size of a button’s picture.
    private static func groups(_ ink: [Bool], _ width: Int, _ height: Int) -> [CGRect] {
        var seen = [Bool](repeating:false,count:ink.count), found = [CGRect]()
        for start in ink.indices where ink[start] && !seen[start] {
            var stack = [start], left = width, right = 0, top = height, bottom = 0, count = 0
            seen[start] = true
            while let i = stack.popLast() {
                let x = i%width, y = i/width
                left = min(left,x); right = max(right,x); top = min(top,y); bottom = max(bottom,y); count += 1
                for dy in -2...2 { for dx in -2...2 {
                    let nx = x+dx, ny = y+dy
                    guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                    let n = ny*width+nx
                    if ink[n], !seen[n] { seen[n] = true; stack.append(n) }
                } }
            }
            let w = right-left+1, h = bottom-top+1
            guard (9...50).contains(max(w,h)), min(w,h) >= 2, count >= 12 else { continue }
            found.append(CGRect(x:left,y:top,width:w,height:h))
        }
        return found
    }

    /// A small fingerprint, so each picture is only named once. It looks at the drawing in the
    /// middle, because round buttons all share the same outline.
    static func print(of image: CGImage, _ box: CGRect) -> String? {
        let w = Double(image.width), h = Double(image.height), side = max(box.width*w,box.height*h)*0.74
        guard let part = image.cropping(to:CGRect(x:box.midX*w-side/2,y:box.midY*h-side/2,width:side,height:side).integral), let small = pixels(part,16,16) else { return nil }
        return small.map { String($0/16,radix:16) }.joined()
    }

    /// Icons that move or fade a little still match.
    static func name(for print: String, in names: [String:String]) -> String? {
        if let name = names[print] { return name }
        guard let wanted = shape(print) else { return nil }
        var best: (near: Float, name: String)?
        for (other,name) in names {
            guard let known = shape(other) else { continue }
            let near = alike(wanted,known)
            if near > best?.near ?? 0.86 { best = (near,name) }
        }
        return best?.name
    }

    /// 0 for the same drawing, whatever its brightness. Unrelated drawings are near 1.
    static func distance(_ one: String, _ two: String) -> Double {
        guard let a = shape(one), let b = shape(two) else { return 1 }
        return Double(1-alike(a,b))
    }

    private static func alike(_ a: [Float], _ b: [Float]) -> Float {
        a.count == b.count ? vDSP.dot(a,b) : 0
    }

    /// Fingerprints without their brightness, kept because every icon is compared with all known ones.
    private static let shapes = Mutex([String:[Float]]())
    private static func shape(_ print: String) -> [Float]? {
        if let known = shapes.withLock({ $0[print] }) { return known.isEmpty ? nil : known }
        var tones = print.utf8.compactMap { Character(UnicodeScalar($0)).hexDigitValue }.map(Float.init)
        if !tones.isEmpty {
            tones = vDSP.add(-vDSP.mean(tones),tones)
            let length = vDSP.sumOfSquares(tones).squareRoot()
            tones = length > 0 ? vDSP.divide(tones,length) : []
        }
        let made = tones
        shapes.withLock { if $0.count > 2000 { $0 = [:] }; $0[print] = made }
        return tones.isEmpty ? nil : tones
    }

    static func crop(_ image: CGImage, _ box: CGRect) -> CGImage? {
        let w = Double(image.width), h = Double(image.height), side = max(box.width*w,box.height*h)*1.25
        return image.cropping(to:CGRect(x:box.midX*w-side/2,y:box.midY*h-side/2,width:side,height:side).integral)
    }

    /// Only the little pictures, in a numbered grid. Nothing else on the screen is included.
    static func sheet(_ image: CGImage, _ boxes: [CGRect]) -> CGImage? {
        let cell = 96, columns = 6, rows = (boxes.count+columns-1)/columns
        guard rows > 0, let context = CGContext(data:nil,width:cell*columns,height:cell*rows,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray:0.5,alpha:1)); context.fill(CGRect(x:0,y:0,width:cell*columns,height:cell*rows))
        for (index,box) in boxes.enumerated() {
            guard let part = crop(image,box) else { continue }
            context.draw(part,in:CGRect(x:index%columns*cell+6,y:(rows-1-index/columns)*cell+6,width:cell-12,height:cell-12))
        }
        return context.makeImage()
    }
}
