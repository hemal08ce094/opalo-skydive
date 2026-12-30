// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation

/// Requests an app can show straight from a link, without any taps. Links only
/// ever show something. None can send, buy or change anything.
struct DirectLink: Equatable, Sendable {
    let app: InstalledApp
    let link: String
    /// What the link did, in the words a planner sees.
    let summary: String
    /// What to do on screen once the app is open, if the link is refused.
    let fallback: String
    /// Words that must be on screen for the link to have worked, if known.
    var expects: String?
    /// True when the request needs more than the link shows, like playing a result.
    var more = false
}

enum Links {
    private static let settings: [(names: Set<String>, link: String)] = [
        (["wifi","wi fi"],"WIFI"),(["bluetooth"],"Bluetooth"),(["general"],"General"),(["battery"],"BATTERY_USAGE"),
        (["display","display and brightness","appearance"],"DISPLAY"),(["accessibility"],"ACCESSIBILITY"),
        (["notification","notifications"],"NOTIFICATIONS_ID"),(["privacy"],"Privacy"),(["storage","iphone storage"],"General&path=STORAGE_MGMT"),
        (["software update"],"General&path=SOFTWARE_UPDATE_LINK"),(["about"],"General&path=About"),(["keyboard"],"General&path=Keyboard")
    ]

    static func find(_ request: String, in apps: [InstalledApp]) -> DirectLink? {
        let said = request.trimmingCharacters(in:CharacterSet(charactersIn:" ,.?!"))
        func app(_ bundle: String) -> InstalledApp? { apps.first { $0.bundle == bundle } }

        if let place = after(["get directions to ","show directions to ","directions to ","navigate to ","drive to ","how do i get to "],said) {
            let (spot,named) = target(place,apps)
            guard let what = encode(spot) else { return nil }
            if named?.bundle == "com.google.Maps", let named {
                return DirectLink(app:named,link:"comgooglemaps://?daddr=\(what)",summary:"showed directions to \(place)",fallback:"search for \(spot)")
            }
            guard named == nil || named?.bundle == "com.apple.Maps", let maps = app("com.apple.Maps") else { return nil }
            return DirectLink(app:maps,link:"maps://?daddr=\(what)",summary:"showed directions to \(place)",fallback:"search for \(spot)")
        }

        if let words = after(["google ","search google for ","search the web for ","search the internet for ","search online for "],said),
           !["maps","chrome","photos","drive","calendar"].contains(words.plain.split(separator:" ").first.map(String.init) ?? "") {
            return web(words,app("com.apple.mobilesafari"))
        }

        // “Search for cats on YouTube”, “search YouTube for cats”.
        if let words = after(["search for ","look up ","search up ","find ","search "],said) {
            let (what,named) = target(words,apps)
            if let named { return search(named,what) }
            if said.lowercased().hasPrefix("search "), let range = words.range(of:" for ",options:.caseInsensitive),
               let named = InstalledApps.match(String(words[..<range.lowerBound]),in:apps) {
                return search(named,String(words[range.upperBound...]))
            }
        }

        if let words = after(["play "],said) {
            let (what,named) = target(words,apps)
            if let named, var found = search(named,what) { found.more = true; return found }
        }

        if let name = after(["open ","go to ","show me ","show ","visit "],said) {
            let plain = name.plain
            // “bbc.com”, never a file name or “go to settings”.
            if name.range(of:"^(?:www\\.)?[a-z0-9-]+(?:\\.[a-z0-9-]+)*\\.(?:com|org|net|io|co|ae|uk|in|ca|au|dev|app|gov|edu|me|tv|ai)(?:\\.[a-z]{2})?$",
                          options:[.regularExpression,.caseInsensitive]) != nil, let safari = app("com.apple.mobilesafari") {
                return DirectLink(app:safari,link:"https://\(name.lowercased())",summary:"opened \(name)",fallback:"search for \(name)")
            }
            // Settings reopens on its last page. Always start from the main list.
            if plain == "settings", let phone = app("com.apple.Preferences") {
                return DirectLink(app:phone,link:"prefs:root=ROOT",summary:"opened Settings",fallback:"open settings")
            }
            let words = plain.split(separator:" ").filter { !["the","my","iphone"].contains($0) }
            if words.count > 1, words.last == "settings" || words.last == "setting", let phone = app("com.apple.Preferences") {
                let section = words.dropLast().joined(separator:" ")
                if let known = settings.first(where:{ $0.names.contains(section) }) {
                    return DirectLink(app:phone,link:"prefs:root=\(known.link)",summary:"opened \(section) settings",fallback:"open \(section)",expects:section == "wifi" ? "wi fi" : section.split(separator:" ").last.map(String.init))
                }
            }
        }
        return nil
    }

    /// “Open YouTube”, “search for cats” becomes one step when YouTube takes searches by link.
    static func join(_ steps: [String], in apps: [InstalledApp]) -> [String] {
        var joined = [String]()
        for step in steps {
            if let last = joined.last, let (app,rest) = InstalledApps.request(last,in:apps), rest == nil,
               let words = after(["search for ","look up ","search up "],step), target(words,apps).1 == nil, search(app,words) != nil {
                joined[joined.count-1] = "search \(app.name) for \(words)"
            } else { joined.append(step) }
        }
        return joined
    }

    static func search(_ app: InstalledApp, _ words: String) -> DirectLink? {
        guard let what = encode(words) else { return nil }
        let link: String
        switch app.bundle {
        case "com.google.ios.youtube": link = "youtube://results?search_query=\(what)"
        case "com.spotify.client": link = "spotify:search:\(what)"
        case "com.apple.AppStore": link = "itms-apps://search.itunes.apple.com/WebObjects/MZSearch.woa/wa/search?media=software&term=\(what)"
        case "com.apple.Maps": link = "maps://?q=\(what)"
        case "com.google.Maps": link = "comgooglemaps://?q=\(what)"
        case "com.apple.mobilesafari": return web(words,app)
        default: return nil
        }
        return DirectLink(app:app,link:link,summary:"searched \(app.name) for \(words)",fallback:"search for \(words)")
    }

    private static func web(_ words: String, _ safari: InstalledApp?) -> DirectLink? {
        guard let safari, let what = encode(words) else { return nil }
        return DirectLink(app:safari,link:"https://www.google.com/search?q=\(what)",summary:"searched the web for \(words)",fallback:"search for \(words)")
    }

    /// Splits “cats on YouTube” into the words and the app, only if that app is installed.
    private static func target(_ words: String, _ apps: [InstalledApp]) -> (String,InstalledApp?) {
        for joiner in [" on "," in "," using "] {
            guard let range = words.range(of:joiner,options:[.backwards,.caseInsensitive]),
                  let app = InstalledApps.match(String(words[range.upperBound...]),in:apps) else { continue }
            return (String(words[..<range.lowerBound]),app)
        }
        return (words,nil)
    }

    private static func after(_ starts: [String], _ said: String) -> String? {
        for start in starts where said.lowercased().hasPrefix(start) {
            let rest = said.dropFirst(start.count).trimmingCharacters(in:.whitespaces)
            return rest.isEmpty ? nil : rest
        }
        return nil
    }

    private static func encode(_ words: String) -> String? {
        let words = words.trimmingCharacters(in:.whitespaces)
        guard !words.isEmpty, words.count <= 200 else { return nil }
        return words.addingPercentEncoding(withAllowedCharacters:.alphanumerics.intersection(CharacterSet(charactersIn:"\u{0}"..."\u{7f}")))
    }
}
