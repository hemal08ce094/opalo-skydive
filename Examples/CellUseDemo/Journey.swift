// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics
import Foundation
import FoundationModels

/// A request that needs information from one or more places before it can be
/// answered: “compare the quotation in Gmail with the one in Mail”.
struct Journey: Equatable, Sendable {
    struct Stop: Equatable, Sendable { let app: InstalledApp, search: String, place: Int }
    struct Note: Sendable { let title: String, text: String; var seen: Seen? = nil }
    /// What a model that can look at pictures saw on a page. Text recognition can’t read every
    /// currency sign, and runs small raised cents into the price.
    struct Seen: Equatable, Sendable {
        var name = "", price = "", rating = "", about = ""
        /// Several things to choose from, such as search results. Their prices belong to different things.
        var isList = false
        var isComplete: Bool { !isList && !name.isEmpty && !price.isEmpty && !rating.isEmpty }

        init?(_ reply: String) {
            guard let open = reply.firstIndex(of:"{"), let close = reply.lastIndex(of:"}"), open < close,
                  let found = try? JSONSerialization.jsonObject(with:Data(reply[open...close].utf8)) as? [String:Any] else { return nil }
            func words(_ key: String) -> String {
                let value = (found[key] as? String) ?? (found[key] as? NSNumber)?.stringValue ?? ""
                return value.trimmingCharacters(in:.whitespacesAndNewlines)
            }
            name = words("name"); price = words("price"); rating = words("rating"); about = words("about"); isList = words("kind").plain == "list"
        }

        init(name: String, price: String, rating: String) { (self.name,self.price,self.rating) = (name,price,rating) }

        /// Half the words, and every word with a number in it, or another model of the same make passes.
        static func isNamed(_ wanted: String, in text: String) -> Bool {
            let words = Set(wanted.plain.split(separator:" ").map(String.init).filter { $0.count > 2 }), shown = Set(text.plain.split { $0.isWhitespace }.map(String.init))
            return !words.isEmpty && words.intersection(shown).count*2 >= words.count && words.filter { $0.contains(where:\.isNumber) }.isSubset(of:shown)
        }

        /// For a small model, which also reads adverts and misses digits. Kept only if it names the
        /// wanted thing, with a price whose digits text recognition saw too. Nil if it’s about something else.
        func checked(wanted: String, text: String) -> Seen? {
            guard Self.isNamed(wanted,in:name) else { return nil }
            var sure = self
            let sum = price.prefixMatch(of:/[^0-9]{0,4}[0-9][0-9,]*(?:\.[0-9]{1,2})?/).map { String($0.output) } ?? ""
            let whole = sum.split(separator:".").first.map { $0.filter(\.isNumber) } ?? ""
            sure.price = whole.count > 1 && text.filter({ $0 != "," }).contains(whole) ? sum : ""
            if !text.contains(rating) || Double(rating).map({ $0 > 5 }) ?? true { sure.rating = "" }
            return sure
        }

        /// The first screen that shows something wins, since a page starts with what it’s about.
        static func first(_ screens: [Seen]) -> Seen? {
            guard var seen = screens.first else { return nil }
            for next in screens.dropFirst() {
                if seen.name.isEmpty { seen.name = next.name }
                if seen.price.isEmpty { seen.price = next.price }
                if seen.rating.isEmpty { seen.rating = next.rating }
                if seen.about.isEmpty { seen.about = next.about }
            }
            return seen
        }
    }
    let stops: [Stop]
    let question: String

    private static let signs = ["compare","comparison","difference","differences","better","best","cheaper","cheapest","versus","vs","summarise","summarize","summary",
        "which one","which is","find out","work out","how much did","how much is","total","add up","check whether","check if","tell me what","tell me about","tell me which"]

    /// The owner wants things set against each other.
    static func compares(_ request: String) -> Bool {
        let said = request.plain
        return ["compare","comparison","difference","differences","better","best","cheaper","cheapest","versus","vs","which one"].contains { said.hasWords(of:$0) }
    }

    /// The owner wants an answer worked out from what’s read.
    static func asks(_ request: String) -> Bool {
        let said = request.plain
        return signs.contains { said.hasWords(of:$0) }
    }

    static func applies(_ request: String, _ apps: [InstalledApp]) -> Bool {
        asks(request) && !mentioned(request,apps).isEmpty
    }

    /// Installed apps named in the request, in the order they were said. “In Gmail”
    /// names an app; “my last Amazon order” doesn’t.
    static func mentioned(_ request: String, _ apps: [InstalledApp]) -> [InstalledApp] {
        let words = request.plain.split(separator:" ").map(String.init)
        var names = apps.filter { $0.name.plain.count > 2 }.map { ($0.name.plain.split(separator:" ").map(String.init),$0) }
        if let mail = apps.first(where:{ $0.bundle == "com.apple.mobilemail" }) {
            names += ["regular mail box","regular mailbox","regular mail","normal mail","apple mail","mail box","mailbox","mail app","email app"].map { ($0.split(separator:" ").map(String.init),mail) }
        }
        // Longest names first, so “YouTube Music” isn’t also “YouTube”.
        names.sort { $0.0.count > $1.0.count }
        var strong = [InstalledApp](), weak = [InstalledApp](), index = 0, lastEnd = -5, lastStrong = false
        while index < words.count {
            guard let (name,app) = names.first(where:{ words[index...].starts(with:$0.0) }) else { index += 1; continue }
            var before = index-1
            while before >= 0, ["the","my","a"].contains(words[before]) { before -= 1 }
            let lead = before >= 0 ? words[before] : ""
            let joined = ["and","or","with","versus","vs"].contains(lead) && before == lastEnd && lastStrong
            let sure = ["in","on","via","using","open","inside","through"].contains(lead) || joined
            if sure { strong.append(app) } else if ["from","at","and"].contains(lead) { weak.append(app) }
            index += name.count
            (lastEnd,lastStrong) = (index,sure)
        }
        var seen = Set<String>()
        return (strong.isEmpty ? weak : strong).filter { seen.insert($0.bundle).inserted }
    }

    /// Works out what to look for in each app. The apps themselves come from the request, never from the model.
    static func plan(_ request: String, _ apps: [InstalledApp]) async throws -> Journey {
        let named = mentioned(request,apps)
        let session = LanguageModelSession(instructions:"""
        You prepare a search plan for an assistant that looks things up inside iPhone apps.
        List every item the owner wants looked up, one entry for each item in each app.
        search is what to type in that app’s search box: only the thing itself, 1 to 3 words from the request, never the app’s name, never words like compare or best.
        If the owner wants two items from the same app under the same name, list that app twice.
        """)
        let choice = DynamicGenerationSchema(name:"App",anyOf:named.map(\.name))
        let item = DynamicGenerationSchema(name:"Item",properties:[
            .init(name:"app",schema:choice),
            .init(name:"search",description:"The thing to search for, 1 to 3 words",schema:.init(type:String.self))])
        let root = DynamicGenerationSchema(name:"Plan",properties:[
            .init(name:"items",schema:.init(arrayOf:item,minimumElements:named.count,maximumElements:6))])
        let found = try await session.respond(to:"Apps to use: \(named.map(\.name).joined(separator:", "))\nThe owner said: \(request)",
            schema:GenerationSchema(root:root,dependencies:[]),options:GenerationOptions(samplingMode:.greedy,maximumResponseTokens:300)).content
        var count = [String:Int](), stops = [Stop]()
        for entry in try found.value([GeneratedContent].self,forProperty:"items") {
            let name = try entry.value(String.self,forProperty:"app"), search = try entry.value(String.self,forProperty:"search")
            guard let app = named.first(where:{ $0.name == name }) else { continue }
            let key = app.bundle + search.plain
            stops.append(Stop(app:app,search:Self.thing(search),place:count[key,default:0]))
            count[key,default:0] += 1
        }
        let said = request.plain
        let pair = ["two","both"].contains { said.hasWords(of:$0) }
        if named.count == 1, !pair, !["compare","versus","vs","difference"].contains(where:{ said.hasWords(of:$0) }) { stops = Array(stops.prefix(1)) }
        // “The two quotes in Gmail” are the first and second results.
        if stops.count == 1, pair, let only = stops.first { stops.append(Stop(app:only.app,search:only.search,place:1)) }
        return Journey(stops:stops,question:request)
    }

    /// Search boxes match words, so “latest” or “best” only hide the right result.
    private static func thing(_ search: String) -> String {
        let extra: Set = ["last","latest","recent","newest","best","cheapest","the","my","two","both"]
        let kept = search.split(separator:" ").filter { !extra.contains(String($0).plain) }.joined(separator:" ")
        return kept.isEmpty ? search : kept
    }

    /// Answers from what was read, and only from that. Numbers are compared here in
    /// code, because a small model gets “which is lower” wrong.
    static func answer(_ question: String, _ notes: [Note]) async throws -> String { try await compared(question,notes).text }

    /// The answer, with what was found in each place for a page of its own.
    static func compared(_ question: String, _ notes: [Note]) async throws -> (text: String, found: [Finding]) {
        var found = [Finding]()
        var facts = [String](), prices = [(String,Double,String)](), ratings = [(String,Double)]()
        // Everything needed was seen on the pages, so nothing has to be worded by a model, which is slow and can contradict the numbers.
        if notes.count > 1, compares(question), notes.allSatisfy({ $0.seen?.isComplete == true }), let plain = settled(notes) { return plain }
        for note in notes {
            let subject = note.seen.map(\.name) ?? ""
            let session = LanguageModelSession(instructions:"""
            Pull out the facts from this screen text that help answer the owner’s question.
            Copy numbers exactly as written. Leave out menus, buttons and adverts. Leave a field empty if the text doesn’t say.
            """)
            let fact = try await session.respond(to:"Question: \(question)\n\nThis page is about: \(subject.isEmpty ? note.title : subject). Anything else on it is an advert.\nScreen text:\n\(note.text.prefix(note.seen == nil ? 5000 : 2500))",
                generating:Facts.self,options:GenerationOptions(samplingMode:.greedy,maximumResponseTokens:300)).content
            // A page kept without a name of its own gets one from what’s on it.
            let name = note.seen.map(\.name) ?? fact.name
            var title = note.title.plain == "page" && !name.isEmpty ? name : note.title
            if found.contains(where:{ $0.title == title }) { title += " (\(found.count+1))" }
            var item = Finding(title:title,about:isCopied(fact.summary,from:note.text) ? fact.summary : "")
            // A number the model gives must really be in the text.
            let price = note.seen?.price ?? (isPriced(fact.price,in:note.text) ? fact.price : "")
            if let value = number(price) {
                item.price = price
                prices.append((title,value,price.filter { $0.isLetter || "$€£₹".contains($0) }))
            }
            let rating = note.seen?.rating ?? (note.text.contains(plainNumber(fact.rating)) ? fact.rating : "")
            if let value = number(rating), value <= 10 { item.rating = plainNumber(rating); ratings.append((title,value)) }
            facts.append("\(title): \(item.about)" + (item.price.isEmpty ? "" : " Total price \(item.price).") + (item.rating.isEmpty ? "" : " Rating \(item.rating)."))
            found.append(item)
        }
        var checked = [String]()
        if prices.count > 1, prices.count == notes.count, Set(prices.map { $0.2.uppercased() }).count == 1 {
            let order = prices.sorted { $0.1 < $1.1 }
            if order[0].1 != order[1].1, let best = found.firstIndex(where:{ $0.title == order[0].0 }) { found[best].isCheaper = true }
            checked.append(order[0].1 == order[1].1 ? "The prices are the same, so price doesn’t decide it." : "\(order[0].0) is cheaper by \((order[1].1-order[0].1).formatted(.number.precision(.fractionLength(0...2)))).")
        }
        if ratings.count > 1, ratings.count == notes.count {
            let order = ratings.sorted { $0.1 > $1.1 }
            if order[0].1 != order[1].1, let best = found.firstIndex(where:{ $0.title == order[0].0 }) { found[best].isHigherRated = true }
            checked.append(order[0].1 == order[1].1 ? "The ratings are the same, so neither wins on rating." : "\(order[0].0) has the higher rating.")
        }
        // With a price missing, or in another currency, a small model still names a winner. Say what is known instead.
        if notes.count > 1, !prices.isEmpty, checked.isEmpty {
            let missing = found.map(\.title).filter { title in !prices.contains { $0.0 == title } }
            let known = prices.map { "\($0.0): \($0.2.isEmpty ? "" : $0.2+" ")\($0.1.formatted(.number.precision(.fractionLength(0...2))))" }.joined(separator:", ")
            return (missing.isEmpty ? "The prices are in different currencies, so I can’t say which is cheaper. \(known)."
                : "I couldn’t find a price in \(missing.formatted(.list(type:.and))), so I can’t say which is cheaper. \(known).",found)
        }
        // The same when no price was read at all and the question turns on money.
        let asked = question.plain
        if notes.count > 1, prices.isEmpty, ["cheaper","cheapest","value","price","prices","cost","costs","expensive"].contains(where:{ asked.hasWords(of:$0) }) {
            return ((["I couldn’t read the prices, so I can’t say which is better on price."] + checked).joined(separator:" "),found)
        }
        let session = LanguageModelSession(instructions:"""
        Answer the owner’s question using only the facts given. Plain text, no headings, no lists, no markdown.
        For a comparison: one short sentence with the key facts for each, then which is better and the trade-off.
        The checked results are correct. Never contradict them. If they say something is the same, don’t call either one better. Don’t mention a fact that isn’t given. If the question is about value or cost and no price is given, say the prices couldn’t be read and name no winner. At most 70 words.
        """)
        let text = try await session.respond(to:"Facts:\n\(facts.joined(separator:"\n"))\n\nChecked results: \(checked.isEmpty ? "none" : checked.joined(separator:" "))\n\nQuestion: \(question)",
            options:GenerationOptions(samplingMode:.greedy,maximumResponseTokens:220)).content
        // The checked result comes first, so it stands even if the wording after it is poor.
        return ((checked + [text]).joined(separator:" "),found)
    }

    /// Sets prices and ratings against each other without a model. Nil if they can’t be compared.
    static func settled(_ notes: [Note]) -> (text: String, found: [Finding])? {
        var found = [Finding](), prices = [Double](), ratings = [Double](), signs = Set<String>()
        for note in notes {
            guard let seen = note.seen, let price = number(seen.price), let rating = number(seen.rating), rating <= 10 else { return nil }
            signs.insert(seen.price.filter { $0.isLetter || "$€£₹".contains($0) }.uppercased())
            var title = note.title.plain == "page" ? seen.name : note.title
            if found.contains(where:{ $0.title == title }) { title += " (\(found.count+1))" }
            found.append(Finding(title:title,price:seen.price,rating:plainNumber(seen.rating),about:isCopied(seen.about,from:note.text) ? seen.about : ""))
            prices.append(price); ratings.append(rating)
        }
        guard signs.count == 1, let sign = signs.first, let low = prices.min(), let high = ratings.max() else { return nil }
        let cheap = prices.indices.filter { prices[$0] == low }, liked = ratings.indices.filter { ratings[$0] == high }
        var said = [String]()
        if cheap.count == 1 {
            found[cheap[0]].isCheaper = true
            let next = prices.filter { $0 > low }.min()!-low
            said.append("Cheapest: \(found[cheap[0]].title), by \(sign)\(sign.first?.isLetter == true ? " " : "")\(next.formatted(.number.locale(Locale(identifier:"en_US")).precision(.fractionLength(0...2)))).")
        } else { said.append("The lowest price is the same for \(cheap.map { found[$0].title }.formatted(.list(type:.and))).") }
        if liked.count == 1 {
            found[liked[0]].isHigherRated = true
            said.append("Highest rated: \(found[liked[0]].title), with \(found[liked[0]].rating).")
        } else { said.append("The top rating is the same for \(liked.map { found[$0].title }.formatted(.list(type:.and))).") }
        let both = cheap.filter(liked.contains)
        if both.count == 1 { said.append("On price and rating, \(found[both[0]].title) is the better value.") }
        else if both.isEmpty { said.append("It comes down to whether price or rating matters more to you.") }
        return (said.joined(separator:" "),found)
    }

    /// Words to type somewhere else, made only from the pages kept.
    static func compose(_ what: String, _ request: String, _ notes: [Note]) async throws -> String {
        let session = LanguageModelSession(instructions:"""
        Write exactly what will be typed on a phone, using only the pages given. Plain text on one line, no greeting unless asked for, no headings, no markdown.
        If a page already holds the text that is wanted, such as a note, message or answer written for the owner, copy all of it word for word, from its first word to its last, \
        without the question that asked for it, buttons or labels. Otherwise write it yourself in at most 70 words.
        Copy names, numbers, dates and addresses exactly and in full. Reply with the words to type and nothing else.
        """)
        let pages = notes.map { "\($0.title):\n\($0.text.prefix(9000/notes.count))" }.joined(separator:"\n\n")
        let text = try await session.respond(to:"Write: \(what)\nThe owner’s whole request: \(request)\n\nPages:\n\(pages)",
            options:GenerationOptions(samplingMode:.greedy,maximumResponseTokens:700)).content
        // Return could send it early, and the keyboard bridge types plain characters only.
        return TypedText.plain(unlabelled(text,what))
    }

    /// Takes off a repeat of the instruction, such as “The note from ChatGPT:”.
    static func unlabelled(_ text: String, _ what: String) -> String {
        guard let colon = text.firstIndex(of:":"), !what.plain.isEmpty, String(text[..<colon]).plain == what.plain else { return text }
        return text[text.index(after:colon)...].trimmingCharacters(in:.whitespacesAndNewlines)
    }

    /// The price must be in the text together with its currency. A misread currency sign turns
    /// into a stray digit, so a number on its own can be wrong.
    private static func isPriced(_ price: String, in page: String) -> Bool {
        let (sum,page) = (plainNumber(price),page.filter { $0 != "," && !$0.isWhitespace }.uppercased())
        let sign = price.filter { $0.isLetter || "$€£₹".contains($0) }.uppercased()
        return !sum.isEmpty && !sign.isEmpty && (page.contains(sign+sum) || page.contains(sum+sign))
    }

    /// Every number in these words must really be on the page.
    private static func isCopied(_ words: String, from page: String) -> Bool {
        let page = page.filter { $0 != "," }
        return words.filter { $0 != "," }.matches(of:/[0-9]+(?:\.[0-9]+)?/).allSatisfy { page.contains($0.output) }
    }

    private static func plainNumber(_ text: String) -> String {
        let kept = text.filter { $0.isNumber || $0 == "." }
        return kept.trimmingCharacters(in:CharacterSet(charactersIn:"."))
    }
    private static func number(_ text: String) -> Double? { Double(plainNumber(text)) }
}

extension Journey {
    /// Looks at one screen of a page on this iPhone. The picture goes nowhere.
    static func look(at image: CGImage, text: String, wanted: String) async -> Seen? {
        guard SystemLanguageModel.default.isAvailable else { return nil }
        // Not told what’s wanted, because it then claims to see it.
        let session = LanguageModelSession(instructions:"The picture is one screen of a page in a phone app. Say what it shows about the one main thing the page is for. Ignore adverts, sponsored items and other products.")
        guard let shown = try? await session.respond(generating:Shown.self,options:GenerationOptions(samplingMode:.greedy),prompt:{ "What does this screen show?"; Attachment(image) }).content else { return nil }
        return Seen(name:shown.name,price:shown.price,rating:shown.rating).checked(wanted:wanted,text:text)
    }
}

@Generable private struct Shown {
    @Guide(description:"What the main thing is called, at most 5 words. Empty if not shown") var name: String
    @Guide(description:"The price to pay now with its currency sign, a comma between thousands and a point before the cents. Small raised digits are the cents. Not the crossed-out price. Empty if not shown") var price: String
    @Guide(description:"Its star rating as a number. Empty if not shown") var rating: String
}

@Generable private struct Facts {
    @Guide(description:"The name of the thing this page is about, at most 5 words") var name: String
    @Guide(description:"The final total price with its currency, like AED 1,200. Empty if none") var price: String
    @Guide(description:"The star rating, like 4.7. Empty if none") var rating: String
    @Guide(description:"Who it is from and the other useful facts, such as time needed, dates, terms and warranty, in under 40 words. Never the price or the rating") var summary: String
}
