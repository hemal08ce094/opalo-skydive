#!/bin/bash
# The comparison page must show other apps’ words as plain words and load nothing, and a price that
# text recognition garbled must never be compared. Runs on the Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
func check(_ ok: Bool, _ what: String) { if !ok { print("WRONG",what); exit(1) } }
let bad = "<script>alert(1)</script><img src=x onerror='a'>\"&"
let page = ComparePage.html(bad,bad,[Finding(title:bad,price:"AED 10",about:bad,isCheaper:true),Finding(title:"B")],Date(timeIntervalSince1970:0))
for part in ["<script","<img","onerror='"] { check(!page.contains(part),"kept \(part)") }
check(page.contains("&lt;script&gt;") && page.contains("&quot;&amp;"),"words lost")
check(page.contains("default-src 'none'") && !page.contains("http://") && !page.contains("https://"),"loads something")
check(page.components(separatedBy:"<section>").count == 3,"sections")
check(page.contains("<b>Lowest</b>") && page.contains("Not shown") && !page.contains("Rating"),"rows")
let seen = Journey.Seen.first([Journey.Seen("{\"name\":\"Lamp\",\"price\":\"\",\"rating\":4.4}")!,Journey.Seen("so: {\"name\":\"Other\",\"price\":\"₹1,299.00\",\"rating\":\"3\"}")!])!
check(seen.name == "Lamp" && seen.price == "₹1,299.00" && seen.rating == "4.4" && Journey.Seen("none") == nil,"seen")
// Rupees as they are really read: no sign, and the raised cents joined on.
let question = "Which of these lamps is better value?", first = "Desk lamp, warm light\n4.4\n·1,29900\nFree delivery", second = "Floor lamp, tall\n4.1\n22,499.00\nFree delivery"
let blind = try await Journey.compared(question,[.init(title:"Desk lamp",text:first),.init(title:"Floor lamp",text:second)])
check(blind.found.allSatisfy { $0.price.isEmpty && !$0.isCheaper } && blind.text.hasPrefix("I couldn’t read the prices"),"garbled price used")
let sure = try await Journey.compared(question,[.init(title:"Desk lamp",text:first,seen:seen),.init(title:"Floor lamp",text:second,seen:Journey.Seen("{\"name\":\"Floor lamp\",\"price\":\"₹2,499.00\",\"rating\":\"4.1\"}"))])
check(sure.found.map(\.price) == ["₹1,299.00","₹2,499.00"] && sure.found.map(\.isCheaper) == [true,false] && sure.text.contains("cheaper by 1,200"),"seen price lost")
if CommandLine.arguments.count > 1 {
    let many = (1...Int(CommandLine.arguments[2])!).map { Finding(title:"Place \($0)",price:"AED \(900+$0*10)",rating:"4.\($0)",about:"Delivery tomorrow. One year warranty.",isCheaper:$0 == 1) }
    try! ComparePage.html("Compare the headphones I saved","Place 1 is cheaper by 10.",many,.now).write(toFile:CommandLine.arguments[1],atomically:true,encoding:.utf8)
}
SWIFT
D=Examples/CellUseDemo
{ echo 'import Foundation'; awk '/extension (String|StringProtocol)/{p=1} p{print} /^}/{p=0}' $D/Planner.swift
  echo 'struct InstalledApp: Equatable, Sendable { let name: String, bundle: String }'; } > "$tmp/words.swift"
swiftc -swift-version 6 -o "$tmp/run" $D/{ComparePage,Journey,SiriRequest,PhoneControl}.swift "$tmp/words.swift" "$tmp/main.swift"
"$tmp/run" "$@"
echo "compare: passed"
