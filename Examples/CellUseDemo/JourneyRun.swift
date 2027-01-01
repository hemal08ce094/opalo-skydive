// Copyright © 2026 Hemal Modi. All rights reserved.

import CoreGraphics
import Foundation

/// Carries out a journey: visit each place, read what’s there, then answer.
extension GlideLive {
    /// Returns nil when this isn’t a journey or can’t be planned as one.
    func travel(_ request: String, _ model: ProbeModel) async throws -> Outcome? {
        let apps = InstalledApps.current()
        guard ApplePlanner.problem == nil, Journey.applies(request,apps) else { return nil }
        tell(.progress,"Working out which apps to check",next:"open the first one")
        guard let journey = try? await Journey.plan(request,apps), !journey.stops.isEmpty else { return nil }
        SessionTrace.add("journey: \(journey.stops.map { "\($0.app.name)/\($0.search)#\($0.place)" }.joined(separator:", "))")
        var notes = [Journey.Note]()
        for (index,stop) in journey.stops.enumerated() {
            try Task.checkCancellation()
            tell(.progress,"Looking for \(stop.search) in \(stop.app.name)",
                 next:index+1 < journey.stops.count ? "check \(journey.stops[index+1].app.name)" : "work out the answer")
            if let problem = try await visit(stop,model) { return .stopped(.help,problem) }
            let text = try await readThrough(model)
            SessionTrace.add("journey: read \(text.count) letters in \(stop.app.name)")
            guard text.count > 40 else { return .stopped(.help,"I opened \(stop.app.name) but couldn’t read the \(stop.search) there.") }
            // Never compare something that isn’t what was asked for.
            guard Self.isAbout(stop.search,text) else {
                let found = notes.isEmpty ? "" : " I did read the one in \(notes.map(\.title).joined(separator:" and "))."
                return .stopped(.help,"I couldn’t find “\(stop.search)” in \(stop.app.name).\(found)")
            }
            notes.append(.init(title:Self.title(stop,in:journey),text:text))
        }
        tell(.progress,"Working out the answer",next:"show you the result")
        return .answered(try await explain(journey.question,notes))
    }

    /// Answers from the pages kept. Two or more places also get a page that sets them side by side.
    func explain(_ request: String, _ notes: [Journey.Note]) async throws -> String {
        let (text,found) = try await Journey.compared(request,notes)
        if found.count > 1, let run = RunLog.shared.runs.last, ComparePage.save(ComparePage.html(request,text,found,.now),run.id) { comparison = run.id }
        return text
    }

    /// Brings Opalo back to the front with the comparison open.
    func showComparison(_ model: ProbeModel) async {
        guard let id = comparison else { return }
        comparison = nil
        ReplyInbox.shared.open(id)
        guard let bundle = Bundle.main.bundleIdentifier else { return }
        let shown = await launch(InstalledApp(name:"Opalo",bundle:bundle),model)
        SessionTrace.add("comparison shown: \(shown)")
    }

    private static func title(_ stop: Journey.Stop, in journey: Journey) -> String {
        if Set(journey.stops.map(\.app.bundle)).count == journey.stops.count { return stop.app.name }
        if Set(journey.stops.map(\.search)).count == journey.stops.count { return stop.search }
        return stop.place == 0 ? "The first" : "The second"
    }

    /// Opens the app, searches and opens the matching result. Returns a problem in words, or nil.
    private func visit(_ stop: Journey.Stop, _ model: ProbeModel) async throws -> String? {
        var searched = false
        if let link = Links.search(stop.app,stop.search), await launch(stop.app,model,link:link.link) { searched = try await arrived(model) }
        if !searched {
            guard await launch(stop.app,model), try await arrived(model) else { return "I couldn’t open \(stop.app.name)." }
            if let problem = try await searchInside(stop.app,stop.search,model) { return problem }
        }
        // Results load over the network.
        var before: ScreenView?
        for _ in 0..<6 {
            guard let screen = try await look(model,[]) else { continue }
            before = screen
            if let item = Self.match(stop,on:screen) {
                SessionTrace.add("journey: opening result \(stop.place+1)")
                guard await tap(item.center,model) else { return "I couldn’t open the result in \(stop.app.name)." }
                try await Task.sleep(for:.milliseconds(900))
                if let after = try await look(model,[]), Self.changed(screen,after) { return nil }
            }
            try await Task.sleep(for:.milliseconds(900))
        }
        return before == nil ? "I couldn’t see \(stop.app.name)." : "I couldn’t find “\(stop.search)” in \(stop.app.name)."
    }

    private static func stems(_ search: String) -> [String] {
        search.plain.split(separator:" ").filter { $0.count > 2 }.map { String($0.prefix(4)) }
    }

    /// Every main word of the search has to appear in what was read.
    static func isAbout(_ search: String, _ text: String) -> Bool {
        let words = text.plain.split(separator:" ")
        return stems(search).allSatisfy { stem in words.contains { $0.hasPrefix(stem) } }
    }

    private static func match(_ stop: Journey.Stop, on screen: ScreenView) -> ScreenItem? {
        // “quotation” should also match “Quote” and “Quotations”.
        let stems = stems(stop.search)
        var rows = [ScreenItem]()
        for item in screen.items where (0.17...0.9).contains(item.frame.midY) {
            let words = item.text.plain.split(separator:" ").map(String.init)
            guard item.text.plain != stop.search.plain || item.frame.midY > 0.25, words.first != "search", !item.text.plain.hasWords(of:"contains"), LocalText.letters(item.text) != LocalText.letters(stop.search) || stop.app.bundle != "com.apple.mobilemail",
                  stems.contains(where:{ stem in words.contains { $0.hasPrefix(stem) } }) else { continue }
            if screen.items.contains(where:{ ["ad","sponsored"].contains($0.text.plain) && abs($0.frame.midY-item.frame.midY) < 0.05 }) { continue }
            if let last = rows.last, item.frame.midY-last.frame.midY < 0.07 { continue }
            rows.append(item)
        }
        return rows.indices.contains(stop.place) ? rows[stop.place] : nil
    }

    /// Mail reopens on the last search, even one that found nothing.
    static func isOldMailSearch(_ app: InstalledApp?, _ screen: ScreenView) -> Bool {
        app?.bundle == "com.apple.mobilemail" && ["all mailboxes","current mailbox"].allSatisfy { name in screen.items.contains { $0.text.plain == name } }
    }

    /// Uses the app’s own search box. Return is pressed only when that box holds the words typed.
    func searchInside(_ app: InstalledApp, _ words: String, _ model: ProbeModel) async throws -> String? {
        var waits = 0, attempt = -1, moved = 0
        while attempt < 5 {
            attempt += 1
            try Task.checkCancellation()
            // A tap or swipe can bring Opalo back to the front, where there is nothing to read.
            if !model.backgrounded {
                SessionTrace.add("journey: returning to the app")
                guard await launch(app,model), try await arrived(model) else { return "I couldn’t return to \(app.name)." }
            }
            guard let screen = try await look(model,[]) else { continue }
            // Mail’s list of mailboxes has no search. The inbox does.
            if app.bundle == "com.apple.mobilemail", screen.items.contains(where:{ $0.text.plain == "mailboxes" && $0.frame.midY < 0.25 }),
               let inbox = screen.items.first(where:{ ["all inboxes","inbox"].contains($0.text.plain) }) {
                _ = await tap(inbox.center,model)
                try await Task.sleep(for:.milliseconds(1200))
                continue
            }
            // Apple’s apps keep search in a glass bar at the bottom, where text behind it can hide the word.
            // Only lists have “Select” at the top. An open email has Delete and Reply down there instead.
            let isList = screen.items.contains { $0.text.plain == "select" && $0.frame.midY < 0.16 }
            let glass = app.bundle.hasPrefix("com.apple.") && isList || Self.isOldMailSearch(app,screen) ? CGPoint(x:0.42,y:0.942) : nil
            if let field = PlainCommands.searchField(screen)?.center ?? glass {
                guard await tap(field,model) else { return "I couldn’t open search in \(app.name)." }
                try await Task.sleep(for:.milliseconds(600))
                return try await fillSearch(words,app.name,model)
            }
            // Search is often at the top, where Opalo’s floating window sits. Move it and look underneath.
            if floating.isShowing, !screen.covered.isNull, moved < 2, waits > 0 {
                moved += 1
                attempt -= 1
                SessionTrace.add("journey: moving the floating window")
                _ = await moveWindow(from:screen.covered,model)
                continue
            }
            // Large apps show a splash screen first. Let them load before leaving the page.
            if waits < 5 {
                waits += 1
                attempt -= 1
                try await Task.sleep(for:.milliseconds(800))
                continue
            }
            // The app may have opened on an old page. Go back to where search is.
            let near = screen.items.filter { $0.text.plain.contains("sear") }.map { "\($0.text.prefix(24))@\(Int($0.frame.midY*100))" }
            SessionTrace.add("journey: no search box, going back \(attempt), saw \(near), covered \(screen.covered.isNull ? "nothing" : "\(Int(screen.covered.minY*100))-\(Int(screen.covered.maxY*100))%")")
            if attempt < 5 {
                // Back and close buttons share the top corner. Swipe only if nothing is there.
                let corner = CGPoint(x:0.09,y:0.12)
                // Opalo’s floating window can sit in that corner. Tapping it opens Opalo.
                let isFree = screen.covered.isNull || !screen.covered.insetBy(dx:-0.03,dy:-0.03).contains(corner)
                if isFree { _ = await tap(corner,model) }
                try await Task.sleep(for:.milliseconds(700))
                if model.backgrounded, let after = try await look(model,[]), !isFree || !Self.changed(screen,after) {
                    _ = await perform(.back,on:screen,model)
                    try await Task.sleep(for:.milliseconds(600))
                }
            }
        }
        return "I couldn’t find a search box in \(app.name)."
    }

    /// Types into the search box that was just tapped, replacing what it held, and runs the search.
    func fillSearch(_ words: String, _ name: String, _ model: ProbeModel) async throws -> String? {
        guard await type(words,model) else { return "I couldn’t type in \(name)." }
        let wanted = LocalText.letters(words)
        var cleared = false
        for _ in 0..<7 {
            try await Task.sleep(for:.milliseconds(300))
            guard let now = try await look(model,[]) else { continue }
            let typed = now.items.filter { $0.frame.midY < 0.2 || $0.frame.midY > 0.5 }
                .map { LocalText.letters($0.text) }.filter { LocalText.holds($0,wanted) }
            guard !typed.isEmpty else { continue }
            // An old search may still be in the box: “quotationquotation”. A search icon can read as one or two letters.
            if !typed.contains(where:{ $0.count <= wanted.count+2 }) {
                if cleared { continue }
                SessionTrace.add("journey: replacing an old search")
                cleared = true
                guard await eraseSearchText((typed.map(\.count).max() ?? 0)+12,model), await type(words,model) else { return "I couldn’t type in \(name)." }
                continue
            }
            guard await submitSearch(model) else { return "I couldn’t search in \(name)." }
            try await Task.sleep(for:.milliseconds(1200))
            return nil
        }
        return "I typed in \(name) but the search box didn’t show “\(words)”."
    }

    /// Reads this page down to its end, and an attached PDF if there is one.
    func readThrough(_ model: ProbeModel) async throws -> String {
        var lines = [String](), seen = Set<String>(), attachment: ScreenItem?
        func pages(_ limit: Int) async throws {
            var last: ScreenView?
            for page in 0..<limit {
                guard let screen = try await look(model,[]) else { return }
                if let last, !Self.changed(last,screen) { return }
                for item in screen.items where seen.insert(item.text.plain).inserted { lines.append(item.text) }
                if let found = screen.items.first(where:{ $0.text.range(of:"\\.pdf\\b",options:[.regularExpression,.caseInsensitive]) != nil }) {
                    attachment = found
                    return
                }
                last = screen
                if page < limit-1 { guard await perform(.scroll(down:true),on:screen,model) else { return } }
            }
        }
        // A page that is still loading shows little more than its title. Give it time to fill.
        for _ in 0..<6 {
            guard let first = try await look(model,[]), first.items.reduce(0,{ $0+$1.text.count }) < 260 else { break }
            try await Task.sleep(for:.milliseconds(900))
        }
        try await pages(4)
        if let file = attachment {
            SessionTrace.add("journey: opening an attached PDF")
            if await tap(file.center,model) {
                try await Task.sleep(for:.milliseconds(2500))
                try await pages(4)
            }
        }
        return lines.joined(separator:"\n")
    }
}
