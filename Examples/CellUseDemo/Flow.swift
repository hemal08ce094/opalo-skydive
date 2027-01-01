// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics
import Foundation

/// Steps that name what to tap never go to a model. They are found on screen,
/// by scrolling if needed, or they stop.
enum Flow {
    enum Target: Equatable { case label(String), result(Int) }

    private static let ordinals = ["first":0,"1st":0,"top":0,"second":1,"2nd":1,"third":2,"3rd":2,"fourth":3,"4th":3,"fifth":4,"5th":4]
    private static let things: Set = ["video","result","one","item","post","article","link","photo","song","product","app","option","story","place","restaurant","email","message"]

    static func target(_ request: String) -> Target? {
        let said = request.plain
        for verb in ["tap on ","tap ","press ","click on ","click ","select ","choose ","open ","play ","go to ","go into ","find "] where said.hasPrefix(verb) {
            var words = said.dropFirst(verb.count).split(separator:" ").map(String.init)
            while let first = words.first, ["the","my","a","an"].contains(first) { words.removeFirst() }
            if let first = words.first, let place = ordinals[first], words.count == 1 || things.contains(words[1]) { return .result(place) }
            // “open”, “play” and “go to” can mean an app or a place, so only taps are certain.
            guard ["tap on ","tap ","press ","click on ","click ","select ","choose "].contains(verb) else { return nil }
            for ending in ["button","tab","option","icon","row"] where words.count > 1 && words.last == ending { words.removeLast() }
            return words.isEmpty ? nil : .label(words.joined(separator:" "))
        }
        return nil
    }

    /// “Open it” after a search means the thing that was searched for.
    static func resolve(_ steps: [String]) -> [String] {
        var subject: String?
        return steps.map { step in
            let said = step.plain
            defer {
                if let words = PlainCommands.query(step) { subject = words }
                else if said.hasPrefix("search "), let range = step.range(of:" for ",options:.caseInsensitive) { subject = String(step[range.upperBound...]) }
            }
            if let subject, ["open it","tap it","select it","choose it","tap on it","click it","click on it","go to it","open that","tap that"].contains(said) { return "tap \(subject)" }
            return step
        }
    }

    static func find(_ target: Target, on screen: ScreenView) -> ScreenItem? {
        switch target {
        case .label(let name):
            if let item = screen.item(named:name) { return item }
            let close = screen.items.filter { $0.text.plain.count <= name.count+3 && LocalText.near($0.text,name) }
            return close.count == 1 ? close[0] : nil
        case .result(let place):
            let list = results(screen)
            return list.indices.contains(place) ? list[place] : nil
        }
    }

    /// Titles in the main part of the screen, top to bottom, without filters, tabs or adverts.
    static func results(_ screen: ScreenView) -> [ScreenItem] {
        var found = [ScreenItem]()
        let adverts = screen.items.filter { ["ad","sponsored","promoted"].contains($0.text.plain) || $0.text.plain.hasPrefix("sponsored") }
        for item in screen.items where (0.2...0.88).contains(item.frame.midY) && item.text.split(separator:" ").count >= 3 && item.text.filter(\.isLetter).count >= 10 {
            if adverts.contains(where:{ abs($0.frame.midY-item.frame.midY) < 0.06 }) { continue }
            // Lines close together belong to one result.
            if let last = found.last, item.frame.midY-last.frame.midY < 0.09 { continue }
            found.append(item)
        }
        return found
    }
}

enum LocalText {
    static func near(_ a: String, _ b: String) -> Bool {
        let a = letters(a), b = letters(b)
        return a.count >= 5 && abs(a.count-b.count) <= 2 && distance(b,a) <= max(1,b.count/8)
    }
    /// Reading a screen can get a letter or two wrong. Allow one in ten.
    static func holds(_ text: String, _ wanted: String) -> Bool {
        text.contains(wanted) || (wanted.count >= 8 && !text.isEmpty && distance(wanted,text,anywhere:true) <= wanted.count/10)
    }
    /// Letters and digits only, so a blinking cursor or a line break doesn’t matter.
    static func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }

    private static func distance(_ wanted: String, _ text: String, anywhere: Bool = false) -> Int {
        let a = Array(wanted), b = Array(text)
        guard !a.isEmpty, !b.isEmpty else { return .max }
        var row = (0...b.count).map { anywhere ? 0 : $0 }
        for i in 1...a.count {
            var corner = row[0]
            row[0] = i
            for j in 1...b.count { (corner,row[j]) = (row[j],min(row[j]+1,row[j-1]+1,corner+(a[i-1] == b[j-1] ? 0 : 1))) }
        }
        return anywhere ? row.min() ?? .max : row[b.count]
    }
}

/// Limits on what a model may choose by itself. Steps the owner names aren’t limited.
enum ModelFence {
    /// An email address or phone number in the words that is in none of the sources, so the model made it up.
    static func invented(_ words: String, sources: [String]) -> String? {
        let known = sources.joined(separator:"\n").lowercased()
        let digits = known.filter { ("0"..."9").contains($0) || $0 == "\n" }
        for match in words.matches(of:/[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/) where !known.contains(match.output.lowercased()) { return String(match.output) }
        for match in words.replacing(/[0-9]{4}-[0-9]{2}-[0-9]{2}/,with:"/").matches(of:/\+?[0-9](?:[ ().\-]{0,2}[0-9]){6,}/) {
            let number = match.output.filter { ("0"..."9").contains($0) }
            // Shorter runs are dates, times and years.
            guard number.count > 8 || match.output.hasPrefix("+") || match.output.hasPrefix("0") else { continue }
            if !digits.contains(number) { return String(match.output) }
        }
        return nil
    }

    /// A rating, price or other number with a decimal point that is in none of the sources: typed from memory, not from the page.
    static func misremembered(_ words: String, sources: [String]) -> String? {
        let known = Set(sources.flatMap { $0.matches(of:/[0-9]+[.,][0-9]+/).map { String($0.output) } })
        return words.matches(of:/[0-9]+\.[0-9]+/).map { String($0.output) }.first { !known.contains($0) }
    }

    /// Pages in Settings that only lead further in.
    private static let pages: Set = ["general","about","appearance","display brightness","display & brightness","accessibility","battery","camera","control center",
        "siri","notifications","sounds haptics","sounds & haptics","focus","screen time","software update","iphone storage","keyboard","language region","language & region",
        "wi fi","bluetooth","cellular","apps","wallpaper","home screen app library","home screen & app library","action button","battery health","storage","fonts","dictionary","date time","date & time"]


    /// Shows an amount, account, card, phone number or email. True in any app, in any country.
    static func showsPrivateDetails(_ screen: ScreenView) -> Bool { screen.items.contains { ScreenPrivacy.hide($0.text) != $0.text } }
    static func showsMoney(_ screen: ScreenView) -> Bool { screen.items.contains { ScreenPrivacy.hide($0.text).contains("(amount)") } }

    /// The last step of a payment is always the owner’s, even if they ask for it.
    static func movesMoney(_ label: String) -> Bool {
        let name = label.plain
        return ["confirm","pay","submit","authorise","authorize","approve","send now","transfer now","make payment","make transfer","slide to","swipe to"].contains { name == $0 || name.hasPrefix($0 + " ") } || name == "send"
    }

    /// Nil when the step is allowed, or a question for the owner.
    static func objection(_ step: Step, request: String, app: InstalledApp?, isPrivate: Bool) -> String? {
        let said = request.plain
        switch step {
        case .openApp(let name) where !said.hasWords(of:name.plain): return "I can’t find that here. Which app should I use?"
        case .type(let text) where !said.contains(text.plain): return "What should I type?"
        case .tap(let label,_):
            let words = Set(label.plain.split(separator:" ").filter { $0.count > 2 })
            let shared = !words.isDisjoint(with:Set(said.split(separator:" ")))
            if isPrivate, !shared, !AutonomousDrive.isOn { return "Should I tap “\(label)”?" }
            if app?.bundle == "com.apple.Preferences", !shared, !pages.contains(label.plain) { return "I couldn’t find that in Settings. Which page is it on?" }
            return nil
        default: return nil
        }
    }
}

/// Things only the owner knows, such as which bank they use or who “my wife” is.
/// The model asks once, in the owner’s own words, and the answer stays on this iPhone.
enum Owner {
    private static let key = "owner.facts"
    static var facts: [String:String] { UserDefaults.standard.dictionary(forKey:key) as? [String:String] ?? [:] }

    static func save(_ words: String, _ answer: String) {
        let answer = answer.trimmingCharacters(in:CharacterSet(charactersIn:" .,!?"))
        guard !words.plain.isEmpty, !answer.isEmpty else { return }
        UserDefaults.standard.set(facts.merging([words.plain:answer]) { $1 },forKey:key)
    }

    /// “my wife” becomes “my wife (Priya)” wherever they say it again.
    static func fill(_ request: String) -> String {
        facts.sorted { $0.key.count > $1.key.count }.reduce(request) { text,fact in
            let words = fact.key.split(separator:" ").map { NSRegularExpression.escapedPattern(for:String($0)) }.joined(separator:"[\\s,’'-]+")
            return text.replacingOccurrences(of:"(?<![\\p{L}\\p{N}])\(words)(?![\\p{L}\\p{N}])",with:"$0 (\(NSRegularExpression.escapedTemplate(for:fact.value)))",options:[.regularExpression,.caseInsensitive,.diacriticInsensitive])
        }
    }
}

/// Pages asking for a PIN, password or code. These never go to a model, and Opalo never types on them.
/// The model spots the ones this misses, in any language, and answers with sign_in.
enum SignIn {
    private static let exact: Set = ["forgot password","forgot pin","forgot passcode","use face id","enter pin","enter passcode","enter password","enter otp","verify otp","resend otp","resend code"]
    private static let starts = ["enter your pin","enter your passcode","enter your password","enter the otp","enter the code","enter your code","enter one time","enter verification","log in with face id","login with face id","sign in with face id"]

    static func isShown(_ screen: ScreenView) -> Bool {
        screen.items.contains { item in
            let text = item.text.plain
            return exact.contains(text) || starts.contains { text.hasPrefix($0) }
        }
    }
}
