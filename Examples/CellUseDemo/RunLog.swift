// Copyright © 2026 Hemal Modi. All rights reserved.

import Foundation
import Observation

/// One thing Opalo tried, why, and how it went. Never what a page said.
struct RunStep: Identifiable, Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable { case working, worked, unchanged, failed, waiting }
    var id = UUID()
    let title: String
    let why: String
    var state = State.working
    /// A short plain reason when it didn’t work, such as “Nothing changed on screen”.
    var result = ""
    var started = Date()
    var ended: Date?
}

struct Run: Identifiable, Codable, Equatable, Sendable {
    enum Outcome: String, Codable, Sendable { case working, done, needsYou, stopped }
    var id = UUID()
    let request: String
    var steps: [RunStep] = []
    var outcome = Outcome.working
    var message = ""
    var date = Date()
}

/// The steps of recent requests, kept on this iPhone only.
@MainActor @Observable final class RunLog {
    static let shared = RunLog()
    private(set) var runs: [Run] = []

    /// Told how each request ended, without its words.
    @ObservationIgnored var onEnd: ((Run) -> Void)?
    @ObservationIgnored private let file = URL.applicationSupportDirectory.appending(path:"Runs/runs.json")

    init() {
        if let data = try? Data(contentsOf:file), var kept = try? JSONDecoder().decode([Run].self,from:data) {
            for index in kept.indices where kept[index].outcome == .working { kept[index].outcome = .stopped }
            runs = kept
        }
    }

    /// `again` continues the last request instead of listing it twice.
    func begin(_ request: String, again: Bool = false) {
        if again, let last = runs.indices.last { runs[last].outcome = .working; runs[last].message = ""; return }
        end(.done)
        runs.append(Run(request:request))
        if runs.count > 20 { runs.removeFirst(runs.count-20) }
        save()
    }

    func step(_ title: String, why: String) {
        guard let last = runs.indices.last else { return }
        close(last,.worked,"")
        runs[last].steps.append(RunStep(title:title,why:why))
        save()
    }

    /// ChatGPT voice hears the owner itself and sends only its steps, so a pause starts a new entry.
    func spoken(_ kind: String, why: String) {
        let title: String? = switch kind {
        case "click", "double_click": "Tapping the screen"
        case "text", "type": "Typing"
        case "scroll": "Scrolling"
        case "drag", "hold", "move": "Swiping"
        case "press", "hotkey": "Pressing a button"
        case "home": "Going to the Home Screen"
        case "launch", "shortcut": "Opening an app"
        case "control": "Using an iPhone control"
        default: nil
        }
        guard let title else { return }
        let last = runs.last?.steps.last
        if runs.last?.outcome != .working || Date().timeIntervalSince(last?.ended ?? last?.started ?? runs.last!.date) > 45 { begin("Spoken request") }
        guard runs.last?.steps.last.map({ $0.state == .working && $0.title == title && $0.why == why }) != true else { return }
        step(title,why:why)
    }

    func mark(_ state: RunStep.State, _ result: String = "") {
        guard let last = runs.indices.last else { return }
        close(last,state,result)
        save()
    }

    func end(_ outcome: Run.Outcome, _ message: String = "") {
        guard let last = runs.indices.last, runs[last].outcome == .working else { return }
        close(last,outcome == .needsYou ? .waiting : outcome == .stopped ? .failed : .worked,"")
        runs[last].outcome = outcome
        runs[last].message = message
        save()
        onEnd?(runs[last])
    }

    func remove(_ id: UUID) { runs.removeAll { $0.id == id && $0.outcome != .working }; save() }

    func clear() { runs = []; save() }

    private func close(_ run: Int, _ state: RunStep.State, _ result: String) {
        guard let step = runs[run].steps.indices.last, runs[run].steps[step].state == .working else { return }
        runs[run].steps[step].state = state
        runs[run].steps[step].result = result
        runs[run].steps[step].ended = Date()
    }

    private func save() {
        ComparePage.keepOnly(Set(runs.map(\.id)))
        try? FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        if let data = try? JSONEncoder().encode(runs) { try? data.write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]) }
    }
}
