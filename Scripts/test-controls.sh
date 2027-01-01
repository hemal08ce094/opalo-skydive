#!/bin/bash
# Screenshots and iPhone controls, checked with made-up pictures. Runs on the Mac.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
D=Examples/CellUseDemo
{ echo 'import Foundation'; awk '/extension (String|StringProtocol)/{p=1} p{print} /^}/{p=0}' $D/Planner.swift; } > "$tmp/words.swift"
cat > "$tmp/main.swift" <<'SWIFT'
import CoreGraphics
import Foundation

// Each token picks one control. Anything else is not a control.
for control in PhoneControl.allCases {
    precondition(PhoneControl.parse(["type":"computer.text","text":control.token]) == control)
    precondition(PhoneControl.parse(["type":"computer.text","text":control.token + " "]) == nil)
    precondition(PhoneControl.parse(["type":"computer.press","text":control.token]) == nil)
    precondition(PhoneControl.parse(["type":"computer.text","text":control.token,"modifiers":["cmd"]]) == nil)
}
precondition(Set(PhoneControl.allCases.map(\.action)).count == PhoneControl.allCases.count)

// Only a request for the control and nothing more skips the model.
precondition(PhoneControl.named("Take a screenshot.") == .screenshot && PhoneControl.named("Please take a screenshot") == .screenshot)
precondition(PhoneControl.named("Can you lock my phone?") == .lock && PhoneControl.named("open control centre") == .controlCenter)
for more in ["take a screenshot and share it with Priya","take a screenshot of my calendar","screenshot my bank balance","lock my card","open notification settings"] {
    precondition(PhoneControl.named(more) == nil,more)
}

// Siri gets switches and tools, never messages or calls.
for ok in ["Turn on the flashlight","set brightness to 40 percent","turn off Bluetooth","set a timer for 5 minutes"] { precondition(SiriRequest.isControl(ok),ok) }
for no in ["call Priya","send a message to Priya","text Priya hello","message Sam","pay Sam 20 dollars","facetime mum","delete my alarm"] { precondition(!SiriRequest.isControl(no),no) }

// Opalo's window is replaced by what was behind it, the right way up, and nothing else changes.
func picture(_ window: CGRect?) -> CGImage {
    let c = CGContext(data:nil,width:400,height:800,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    for row in 0..<80 { c.setFillColor(red:CGFloat(row)/80,green:0.5,blue:0.2,alpha:1); c.fill(CGRect(x:0,y:800-(row+1)*10,width:400,height:10)) }
    if let window { c.setFillColor(red:0,green:0,blue:0,alpha:1); c.fill(CGRect(x:window.minX*400,y:800-window.maxY*800,width:window.width*400,height:window.height*800)) }
    return c.makeImage()!
}
func bytes(_ image: CGImage) -> [UInt8] {
    var data = [UInt8](repeating:0,count:400*800*4)
    data.withUnsafeMutableBytes { CGContext(data:$0.baseAddress,width:400,height:800,bitsPerComponent:8,bytesPerRow:1600,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!.draw(image,in:CGRect(x:0,y:0,width:400,height:800)) }
    return data
}
let high = CGRect(x:0.1,y:0.1,width:0.7,height:0.12), low = CGRect(x:0.1,y:0.76,width:0.7,height:0.12), page = bytes(picture(nil))
precondition(bytes(picture(high)) != page)
for (from,to) in [(high,low),(low,high)] {
    let clean = CleanScreen.merge(picture(from),hidden:from,with:picture(to))!
    precondition(clean.width == 400 && clean.height == 800)
    precondition(zip(bytes(clean),page).allSatisfy { abs(Int($0)-Int($1)) <= 1 })
}
precondition(CleanScreen.merge(picture(high),hidden:.null,with:picture(low)) == nil)
precondition(TypedText.plain("Dear team,\n\n• iOS — “five” years… café 🎉") == "Dear team, - iOS - \"five\" years... cafe")
precondition(TypedText.keepsLetters("café\n🎉") && !TypedText.keepsLetters("Hi محمد"))
print("Screenshot and iPhone control checks passed")
SWIFT
swiftc -swift-version 6 $D/{PhoneControl,SiriRequest,CleanScreen}.swift "$tmp/words.swift" "$tmp/main.swift" -o "$tmp/test"
"$tmp/test"
