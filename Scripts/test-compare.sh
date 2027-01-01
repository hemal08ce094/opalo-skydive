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
// A small model’s reading needs the right name and digits that text recognition saw too.
let small = Journey.Seen(name:"Desk lamp",price:"₹1,299.00, ₹2,330.00",rating:"4.4")
check(small.checked(wanted:"Desk lamp",text:"4.4\n·1,29900")?.price == "₹1,299.00" && small.checked(wanted:"Desk lamp",text:"4.4\n·1,39900")?.price == "","small price")
check(Journey.Seen(name:"Sonny wireless headphones",price:"₹4,490.00",rating:"4.4").checked(wanted:"Bose QuietComfort Ultra headphones",text:"4,49000") == nil,"advert used")
check(Journey.Seen(name:"Sony wireless headphones",price:"₹4,490.00",rating:"4.4").checked(wanted:"Sony WH-1000XM5 headphones",text:"4,49000") == nil,"other model used")
// Rupees as they are really read: no sign, and the raised cents joined on.
let question = "Which of these lamps is better value?", first = "Desk lamp, warm light\n4.4\n·1,29900\nFree delivery", second = "Floor lamp, tall\n4.1\n22,499.00\nFree delivery"
let blind = try await Journey.compared(question,[.init(title:"Desk lamp",text:first),.init(title:"Floor lamp",text:second)])
check(blind.found.allSatisfy { $0.price.isEmpty && !$0.isCheaper } && blind.text.hasPrefix("I couldn’t read the prices"),"garbled price used")
let sure = try await Journey.compared(question,[.init(title:"Desk lamp",text:first,seen:seen),.init(title:"Floor lamp",text:second,seen:Journey.Seen("{\"name\":\"Floor lamp\",\"price\":\"₹2,499.00\",\"rating\":\"4.1\"}"))])
check(sure.found.map(\.price) == ["₹1,299.00","₹2,499.00"] && sure.found.map(\.isCheaper) == [true,false] && sure.text == "Cheapest: Desk lamp, by ₹1,200. Highest rated: Desk lamp, with 4.4. On price and rating, Desk lamp is the better value.","seen price lost")
func lamp(_ name: String, _ price: String, _ rating: String) -> Journey.Note { .init(title:name,text:"lamp",seen:Journey.Seen(name:name,price:price,rating:rating)) }
let split = Journey.settled([lamp("A","AED 90","4.1"),lamp("B","AED 120.50","4.8")])!
check(split.text == "Cheapest: A, by AED 30.5. Highest rated: B, with 4.8. It comes down to whether price or rating matters more to you." && split.found.map(\.isHigherRated) == [false,true],"split")
check(Journey.settled([lamp("A","$90","4.1"),lamp("B","€90","4.1")]) == nil && Journey.settled([lamp("A","$90","4.1"),lamp("B","$90","4.1")])!.found.allSatisfy { !$0.isCheaper && !$0.isHigherRated },"same")
check(Journey.unlabelled("The note from Page: Dear team, hello","the note from Page") == "Dear team, hello" && Journey.unlabelled("Dear team: hello","the note") == "Dear team: hello","label")
let several = Journey.Seen("{\"kind\":\"list\",\"name\":\"A\",\"price\":\"$5\",\"rating\":\"4\"}")!, single = Journey.Seen("{\"kind\":\"page\",\"name\":\"A\",\"price\":\"$5\",\"rating\":\"4\"}")!
check(several.isList && !several.isComplete && !single.isList && single.isComplete,"list")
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
