// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation

struct InstalledApp: Equatable, Sendable { let name: String, bundle: String }

/// Matches what someone said to the apps on this iPhone.
enum InstalledApps {
    static func parse(_ list: String) -> [InstalledApp] {
        list.split(separator:"\n").compactMap { line in
            let parts = line.split(separator:"\t")
            guard parts.count == 2 else { return nil }
            return InstalledApp(name:String(parts[0]).filter { !$0.unicodeScalars.allSatisfy(\.properties.isDefaultIgnorableCodePoint) },
                                bundle:String(parts[1]))
        }
    }

    /// The app to open, plus anything asked for after it: “open Instagram and search for cats”.
    static func request(_ said: String, in apps: [InstalledApp]) -> (InstalledApp,String?)? {
        let words = said.split(separator:" ").map(String.init)
        guard words.count > 1 else { return nil }
        var start = 0
        while start < words.count, ["please","can","could","you","hey","opalo","skydive","just"].contains(key(words[start])) { start += 1 }
        guard start < words.count, ["open","launch","start"].contains(key(words[start])) else { return nil }
        start += 1
        while start < words.count, ["up","the","my"].contains(key(words[start])) { start += 1 }
        let rest = Array(words[start...])
        if let app = match(rest.joined(separator:" "),in:apps) { return (app,nil) }
        for (index,word) in rest.enumerated() where index > 0 && ["and","then"].contains(key(word)) {
            guard let app = match(rest[..<index].joined(separator:" "),in:apps) else { continue }
            let next = rest[(index+1)...].drop { ["and","then"].contains(key($0)) }.joined(separator:" ")
            return (app,next.isEmpty ? nil : next)
        }
        return nil
    }

    /// The name in a plain “open …” that no installed app matches.
    static func unknown(_ said: String, in apps: [InstalledApp]) -> String? {
        let words = said.split(separator:" ").map(String.init)
        guard !apps.isEmpty, (2...4).contains(words.count), ["open","launch"].contains(key(words[0])),
              !words.contains(where:{ ["settings","setting","contact","tab","page","menu","link","this","that","it"].contains(key($0)) }) else { return nil }
        return words.dropFirst().filter { !["the","my","app"].contains(key($0)) }.joined(separator:" ")
    }

    static func match(_ spoken: String, in apps: [InstalledApp]) -> InstalledApp? {
        var said = key(spoken)
        for ending in ["please","app"] where said.hasSuffix(ending) && said.count > ending.count + 1 {
            if apps.contains(where:{ key($0.name) == said }) { break }
            said = String(said.dropLast(ending.count))
        }
        guard !said.isEmpty else { return nil }
        let names = apps.map { (key($0.name),$0) }
        // Two apps can share a name. Prefer Apple’s, which people mean by “Settings” or “Notes”.
        let same = names.filter { $0.0 == said }.map(\.1)
        if let app = same.first(where:{ $0.bundle.hasPrefix("com.apple.") }) ?? same.first { return app }
        // “Insta” is enough when only one app starts that way.
        if said.count >= 4 {
            let starts = names.filter { $0.0.hasPrefix(said) }
            if starts.count == 1 { return starts[0].1 }
        }
        // “Wio” is “Wio Personal” when no other app’s name starts with that word.
        func parts(_ text: String) -> [String] { text.split(separator:" ").map { key(String($0)) } }
        let words = parts(spoken), led = apps.filter { app in
            let name = parts(app.name)
            return !words.isEmpty && name.count > words.count && Array(name.prefix(words.count)) == words
        }
        if led.count == 1 { return led[0] }
        // Allow one misheard letter in five, but only with a clear winner.
        guard said.count >= 5 else { return nil }
        let near = names.map { (distance(said,$0.0),$0.1) }.filter { $0.0 <= said.count/5 }.sorted { $0.0 < $1.0 }
        guard let best = near.first, near.count == 1 || near[1].0 > best.0 else { return nil }
        return best.1
    }

    /// Speech recognition mishears names. When nothing matches, find installed apps that are spelled or sound alike.
    enum Guess: Equatable { case clear(InstalledApp), several([InstalledApp]), none }
    static func guess(_ spoken: String, in apps: [InstalledApp]) -> Guess {
        if let app = match(spoken,in:apps) { return .clear(app) }
        guard key(spoken).count >= 3 else { return .none }
        let scored: [(score: Double, app: InstalledApp)] = apps.map { (likeness(spoken,$0.name),$0) }
        let sorted = scored.filter { $0.score >= 0.6 }.sorted { one, two in
            one.score == two.score ? one.app.name < two.app.name : one.score > two.score
        }
        var seen = Set<String>()
        let ranked = sorted.filter { seen.insert(key($0.app.name)).inserted }
        guard let best = ranked.first else { return .none }
        if best.score >= 0.75, ranked.count == 1 || best.score-ranked[1].score >= 0.1 { return .clear(best.app) }
        return .several(ranked.prefix(3).map(\.app))
    }

    /// 1 is the same name. Spelling and sound count equally, so neither alone can pick an app.
    private static func likeness(_ said: String, _ name: String) -> Double {
        func share(_ a: String, _ b: String) -> Double {
            guard !a.isEmpty, !b.isEmpty else { return 0 }
            return 1-Double(edits(Array(a),Array(b)))/Double(max(a.count,b.count))
        }
        return (share(key(said),key(name))+share(sound(said),sound(name)))/2
    }

    /// Roughly how a name sounds: numbers as words, letters that sound the same made the same, vowels dropped after the first.
    static func sound(_ text: String) -> String {
        let spelled = text.replacing(/[0-9]+/) { digits in
            Int(digits.output).flatMap { NumberFormatter.localizedString(from:$0 as NSNumber,number:.spellOut) } ?? String(digits.output)
        }
        var word = key(spelled.applyingTransform(.toLatin,reverse:false) ?? spelled)
        for (from,to) in [("ough","o"),("igh","i"),("tch","x"),("sch","sk"),("ph","f"),("gh","g"),("ck","k"),("qu","kw"),("wh","w"),
                          ("sh","x"),("ch","x"),("th","t"),("ce","se"),("ci","si"),("cy","sy"),("ge","je"),("gi","ji"),
                          ("c","k"),("q","k"),("z","s"),("v","f")] { word = word.replacing(from,with:to) }
        var code = ""
        for letter in word {
            if "aeiouyh".contains(letter) { if code.isEmpty { code = "a" }; continue }
            if code.last != letter { code.append(letter) }
        }
        return code
    }

    private static func key(_ text: String) -> String {
        text.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:nil).filter { $0.isLetter || $0.isNumber }
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        guard abs(a.count-b.count) <= a.count/5, !a.isEmpty, !b.isEmpty else { return .max }
        return edits(Array(a),Array(b))
    }

    private static func edits(_ a: [Character], _ b: [Character]) -> Int {
        var row = Array(0...b.count)
        for i in 1...a.count {
            var corner = row[0]
            row[0] = i
            for j in 1...b.count {
                (corner,row[j]) = (row[j],min(row[j]+1,row[j-1]+1,corner+(a[i-1] == b[j-1] ? 0 : 1)))
            }
        }
        return row[b.count]
    }
}
