#!/bin/bash
# The comparison page must show other apps’ words as plain words and load nothing. Runs on the Mac.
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
if CommandLine.arguments.count > 1 {
    let many = (1...Int(CommandLine.arguments[2])!).map { Finding(title:"Place \($0)",price:"AED \(900+$0*10)",rating:"4.\($0)",about:"Delivery tomorrow. One year warranty.",isCheaper:$0 == 1) }
    try! ComparePage.html("Compare the headphones I saved","Place 1 is cheaper by 10.",many,.now).write(toFile:CommandLine.arguments[1],atomically:true,encoding:.utf8)
}
SWIFT
swiftc -swift-version 6 -o "$tmp/run" Examples/CellUseDemo/ComparePage.swift "$tmp/main.swift"
"$tmp/run" "$@"
echo "compare: passed"
