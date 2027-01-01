#!/bin/bash
# App names that were misheard must find the right app, or ask, and never open an unrelated one.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
let names = ["Safari","WhatsApp","WhatsApp Business","Notes","Calendar","Maps","Google Maps","Gmail","Instagram","Spotify","Mashreq","ENBD X","Emirates",
    "Careem","Talabat","Noon","Deliveroo","1Password","YouTube","YouTube Music","Telegram","Threads","LinkedIn","Slack","Snapchat","Phone","Photos",
    "Files","Mail","Messages","Music","ChatGPT","Claude","Gemini","Revolut","Monzo","Zomato","Uber","Uber Eats","Settings","Clock","Wallet","Wio"]
let apps = names.map { InstalledApp(name:$0,bundle:"app.\($0)") }
func guess(_ said: String) -> InstalledApps.Guess { InstalledApps.guess(said,in:apps) }
var wrong = [String]()
for (said,name) in [("mashrek","Mashreq"),("mash wreck","Mashreq"),("karim","Careem"),("kareem","Careem"),("tala bat","Talabat"),("spotty fy","Spotify"),
    ("one password","1Password"),("cloud","Claude"),("jimini","Gemini"),("insta gram","Instagram"),("whats up","WhatsApp"),("delivery roo","Deliveroo"),
    ("revolute","Revolut"),("tellegram","Telegram"),("zomatto","Zomato"),("linked in","LinkedIn"),("snap chat","Snapchat"),("safary","Safari"),("ENBD ex","ENBD X"),("Safari","Safari")] {
    switch guess(said) {
    case .clear(let app) where app.name == name: break
    case .several(let near) where near.contains { $0.name == name }: print("asks: \(said) → \(near.map(\.name))")
    case let other: wrong.append("\(said) → \(other), expected \(name)")
    }
}
for said in ["netflix","tiktok","facebook","booking","duolingo","pinterest","xy","zara","hbo max","calculator","binance"] {
    if guess(said) != .none { wrong.append("\(said) → \(guess(said)), expected none") }
}
// The first word of a longer name is enough when only one app starts with it.
let banks = ["Wio Personal","Google Maps","Google Drive","Notes"].map { InstalledApp(name:$0,bundle:$0) }
if InstalledApps.match("Wio",in:banks)?.name != "Wio Personal" || InstalledApps.match("Wio bank app",in:banks) != nil && InstalledApps.match("Wio bank app",in:banks)?.name != "Wio Personal" { wrong.append("Wio") }
if InstalledApps.match("Google",in:banks) != nil { wrong.append("Google is two apps") }
// Safari missing must never become WhatsApp.
if InstalledApps.guess("safari",in:apps.filter { $0.name != "Safari" }) != .none { wrong.append("safari matched another app") }
if InstalledApps.guess("",in:apps) != .none || InstalledApps.guess("notes",in:[]) != .none { wrong.append("empty") }
wrong.forEach { print("WRONG",$0) }
guard wrong.isEmpty else { exit(1) }
print("Misheard app names passed")
SWIFT
swiftc -swift-version 6 Examples/CellUseDemo/InstalledApps.swift "$tmp/main.swift" -o "$tmp/test"
"$tmp/test"
