// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation

/// What was found in one place. Every value comes from a page Opalo read.
struct Finding: Equatable, Sendable {
    let title: String
    var price = "", rating = "", about = ""
    var isCheaper = false, isHigherRated = false
}

/// A comparison as one web page, written and kept on this iPhone. It loads nothing from the internet.
enum ComparePage {
    static let folder = URL.applicationSupportDirectory.appending(path:"Comparisons",directoryHint:.isDirectory)
    static func file(_ id: UUID) -> URL { folder.appending(path:"\(id.uuidString).html") }
    static func exists(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath:file(id).path) }

    static func save(_ html: String, _ id: UUID) -> Bool {
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try Data(html.utf8).write(to:file(id),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { return false }
    }

    /// Deletes every page whose request is no longer listed.
    static func keepOnly(_ ids: Set<UUID>) {
        for page in (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? [] {
            if UUID(uuidString:page.deletingPathExtension().lastPathComponent).map(ids.contains) != true { try? FileManager.default.removeItem(at:page) }
        }
    }

    /// Words from other apps are shown as words, never as part of the page.
    static func safe(_ text: String) -> String {
        text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
            .replacingOccurrences(of:"\"",with:"&quot;").replacingOccurrences(of:"'",with:"&#39;")
    }

    static func html(_ request: String, _ answer: String, _ found: [Finding], _ date: Date) -> String {
        func row(_ name: String, _ value: String, _ mark: String = "") -> String {
            "<div><dt>\(name)</dt><dd\(value.isEmpty ? " class=\"none\"" : "")>\(value.isEmpty ? "Not shown" : safe(value))\(mark.isEmpty ? "" : " <b>\(mark)</b>")</dd></div>"
        }
        let hasPrice = found.contains { !$0.price.isEmpty }, hasRating = found.contains { !$0.rating.isEmpty }
        let items = found.map { item in
            "<section><h2>\(safe(item.title))</h2><dl>"
                + (hasPrice ? row("Price",item.price,item.isCheaper ? "Lowest" : "") : "")
                + (hasRating ? row("Rating",item.rating,item.isHigherRated ? "Highest" : "") : "")
                + "</dl>" + (item.about.isEmpty ? "" : "<p>\(safe(item.about))</p>") + "</section>"
        }.joined(separator:"\n")
        return """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Comparison</title>
        <style>
        :root{color-scheme:dark}
        body{margin:0;padding:20px 20px 48px;background:#000;color:#e9e9e1;font:-apple-system-body;-webkit-text-size-adjust:none;overflow-wrap:anywhere}
        h1{font-size:1.65em;line-height:1.15;letter-spacing:-.02em;margin:0 0 14px}
        .answer{line-height:1.45;margin:0 0 30px}
        main{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(9.2em,100%),1fr));gap:30px 20px}
        section{border-top:2px solid #e9e9e1;padding-top:12px}
        h2{font-size:1.2em;line-height:1.2;margin:0 0 12px}
        dl{margin:0}dl div{margin:0 0 12px}
        dt,footer{color:#adada8;font-size:.85em}
        dd{margin:0;font-size:1.2em;font-weight:600}
        dd b{display:table;margin-top:4px;padding:2px 8px;border-radius:6px;background:#dff58c;color:#000;font-size:.7em;font-weight:600}
        .none{color:#adada8;font-weight:400}
        section p{line-height:1.45;margin:0}
        footer{margin-top:36px;line-height:1.45}
        </style></head><body>
        <h1>\(safe(request))</h1>
        <p class="answer">\(safe(answer))</p>
        <main>
        \(items)
        </main>
        <footer>Read from your apps on \(safe(date.formatted(date:.abbreviated,time:.shortened))). Prices can change, so check before you decide.</footer>
        </body></html>
        """
    }
}

#if DEBUG
extension ComparePage {
    /// Made-up findings for looking at the page: launch with -page compare.
    static func sample() -> UUID {
        let id = UUID()
        _ = save(html("Compare the two headphones I saved and tell me which is better","The first is cheaper by 30. The second has the higher rating and a longer warranty.",
            [Finding(title:"The first",price:"AED 949",rating:"4.4",about:"Delivery tomorrow. One year warranty. Sold by the shop itself.",isCheaper:true),
             Finding(title:"The second",price:"AED 979",rating:"4.7",about:"Delivery in three days. Two year warranty. Returns within 30 days.",isHigherRated:true)],.now),id)
        return id
    }
}
#endif
