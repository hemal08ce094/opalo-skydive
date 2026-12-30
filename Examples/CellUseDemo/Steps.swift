// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation

/// Splits one request into any number of steps, done in order.
enum Steps {
    /// “and” joins steps only when an action follows it, so “salt and pepper” stays whole.
    private static let actions: Set = ["open","launch","start","go","scroll","swipe","tap","press","click","select","choose",
        "type","write","enter","search","find","look","turn","switch","set","play","pause","show","tell","read","check",
        "take","create","add","send","reply","call","close","change","enable","disable","like","follow","save","delete",
        "what","what's","which","who","when","where","how","is","are","copy","paste","share","download","book","order","wait"]
    private static let joiners: Set = ["and","then","next","after","that","also","finally","now","please","afterwards","lastly"]

    static func split(_ request: String) -> [String] {
        var steps = [[String]](), current = [String](), pending = [String]()
        func plain(_ word: String) -> String { word.plain }
        /// What’s being typed can contain anything, so only “then” ends it.
        func dictating() -> Bool { ["type","write","enter","remind","text","message","send"].contains(current.first.map(plain) ?? "") }
        func finish() { if !current.isEmpty { steps.append(current) }; current = []; pending = [] }
        for word in request.split(whereSeparator:\.isWhitespace).map(String.init) {
            let key = plain(word)
            if joiners.contains(key) {
                pending.append(word)
                continue
            }
            if !pending.isEmpty || current.isEmpty {
                let said = pending.map(plain)
                let firm = said.contains("then") || said.contains("finally") || said.contains("afterwards") || said.contains("lastly")
                    || (said.contains("after") && said.contains("that"))
                if current.isEmpty { pending = [] }
                else if firm || (actions.contains(key) && !dictating() && said.contains("and")) { finish() }
                else { current += pending; pending = [] }
            } else if let last = current.last, let mark = last.last, ",.;".contains(mark), actions.contains(key), !dictating() { finish() }
            current.append(word)
        }
        // Words left over at the end belong to the text only when dictating.
        if dictating() { current += pending }
        finish()
        return steps.flatMap(spread).map { $0.joined(separator:" ").trimmingCharacters(in:CharacterSet(charactersIn:" ,.;")) }.filter { !$0.isEmpty }
    }

    /// “Turn on Wi-Fi and Bluetooth” is one step for each.
    private static func spread(_ words: [String]) -> [[String]] {
        guard words.count > 3, words[0].plain == "turn", ["on","off"].contains(words[1].plain) else { return [words] }
        return list(words.dropFirst(2)).map { Array(words.prefix(2)) + $0 }
    }

    private static func list(_ words: ArraySlice<String>) -> [[String]] {
        var parts = [[String]](), current = [String]()
        for word in words {
            if word.plain == "and" { if !current.isEmpty { parts.append(current) }; current = []; continue }
            current.append(word)
            if word.hasSuffix(",") { parts.append(current); current = [] }
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    /// “Open Weather, Calendar and Notes” opens each, if every name is an installed app.
    static func apps(_ step: String, in installed: [InstalledApp]) -> [String] {
        let words = step.split(separator:" ").map(String.init)
        guard words.count > 2, ["open","launch","start"].contains(words[0].plain),
              InstalledApps.match(words.dropFirst().joined(separator:" "),in:installed) == nil else { return [step] }
        let names = list(words.dropFirst()).map { $0.joined(separator:" ") }
        guard names.count > 1, names.allSatisfy({ InstalledApps.match($0,in:installed) != nil }) else { return [step] }
        return names.map { "open " + $0.trimmingCharacters(in:CharacterSet(charactersIn:" ,")) }
    }

    /// “Then …” or “and …” adds to the work in progress. Anything else replaces it.
    static func adds(_ phrase: String) -> Bool {
        let words = phrase.plain.split(separator:" ").map(String.init)
        guard words.count > 1 else { return false }
        return ["and","then","also","next","finally","afterwards"].contains(words[0]) || (words[0] == "after" && words[1] == "that")
    }
}
