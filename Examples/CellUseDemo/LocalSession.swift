// Copyright © 2026 Hemal Modi. All rights reserved.

import AVFoundation
import CellUse
import Foundation
import UIKit

/// Sessions planned by any engine other than ChatGPT voice. Every action still
/// goes through GlideLive's existing command checks and delivery.
extension GlideLive {
    static let maximumSteps = 6

    func connectLocal(_ model: ProbeModel, _ planner: any Planner) async throws {
        if let problem = engine.problem { throw GlideError(problem) }
        let voice = LocalVoice()
        begin(voice,model,planner)
        try await voice.prepare()
        try Task.checkCancellation()
        opened(model)
        #if DEBUG
        // Leave the phone’s app service alone while testing launches.
        if !UserDefaults.standard.bool(forKey:"skipAppList") { InstalledApps.refresh() }
        #else
        InstalledApps.refresh()
        #endif
        #if DEBUG
        if let script = UserDefaults.standard.string(forKey:"testPhrases") { return await rehearse(script,model) }
        #endif
        for await phrase in voice.phrases {
            try Task.checkCancellation()
            hear(phrase)
        }
        try Task.checkCancellation()
        throw GlideError("Speech recognition stopped. Start a new session to retry.")
    }

    #if DEBUG
    /// Runs typed requests instead of speech: launch with -testPhrases "open Notes|go home".
    private func rehearse(_ script: String, _ model: ProbeModel) async {
        let known = ["chats","settings","general","your story","for you","search","display & brightness","appearance","bluetooth",
            "notes","folders","calendar","weather","clock","alarms","maps","safari","today","photos","storage","about","dark","light"].map(\.plain)
        for _ in 0..<16 where InstalledApps.current().isEmpty { try? await Task.sleep(for:.milliseconds(250)) }
        SessionTrace.add("test begins | apps \(InstalledApps.current().count) \(InstalledApps.problem())")
        var shots = 0
        for phrase in script.split(separator:"|").map(String.init) {
            guard !Task.isCancelled else { return }
            let start = Date()
            hear(phrase)
            try? await Task.sleep(for:.milliseconds(300))
            while working, !Task.isCancelled, Date().timeIntervalSince(start) < 420 { try? await Task.sleep(for:.milliseconds(100)) }
            // The limit has to end the work too, or it goes on alone on the phone.
            if working, !Task.isCancelled {
                SessionTrace.add("goal stopped: the test reached its time limit")
                return stop("The test reached its time limit.")
            }
            // Screens and answers are only saved when a test asks for them.
            let isPrivate = !UserDefaults.standard.bool(forKey:"testShots")
            let said = note.map { "\($0.kind.rawValue): \(isPrivate && $0.kind != .help ? "(private)" : ScreenPrivacy.hide($0.text))" } ?? "none"
            let took = Date().timeIntervalSince(start)
            try? await Task.sleep(for:.milliseconds(1200))
            // Only fixed words are recorded, never what the screen says.
            var seen = [String]()
            shots += 1
            if !isPrivate, let image = try? await freshScreen(model), let jpeg = UIImage(cgImage:image).jpegData(compressionQuality:0.4),
               (try? jpeg.write(to:URL.cachesDirectory.appending(path:"shot-\(shots).jpg"))) != nil, let screen = try? await ScreenView.read(image) {
                let all = screen.items.map(\.text.plain)
                seen = known.filter { word in all.contains { $0.hasWords(of:word) } }
            }
            SessionTrace.add(String(format:"result %.1fs",took) + " “\(phrase)” note \(said) | sees \(seen.joined(separator:","))")
        }
        SessionTrace.add("test ends")
    }
    #endif

    enum Outcome { case finished, answered(String), stopped(SessionNote.Kind,String) }

    /// Works through every step in order and stops at the first one that fails,
    /// so later steps never run on the wrong screen.
    func advance(_ start: Turn, _ model: ProbeModel, _ planner: any Planner, first: Step?) async {
        SessionTrace.add("heard: \(start.request) | apps \(InstalledApps.current().count)")
        working = true
        defer { if !Task.isCancelled { working = false; added = [] } }
        // Every request lists its steps, whichever model or rule handles it.
        RunLog.shared.begin(start.request,again:!start.taken.isEmpty || first != nil)
        defer { RunLog.shared.end(Task.isCancelled ? .stopped : .done,Task.isCancelled ? "Stopped before it finished." : "") }
        let installed = InstalledApps.current()
        if let brain = brain(planner), !start.taken.isEmpty || first != nil || !Self.isInstant(start.request,installed) {
            do {
                switch try await pursue(start,brain,model,approved:first) {
                case .finished: RunLog.shared.end(.done); tell(nil,"")
                case .answered(let text): RunLog.shared.end(.done,text); tell(.reply,text); await showComparison(model)
                case .stopped(let kind,let text): SessionTrace.add("goal stopped: \(text)"); RunLog.shared.end(.needsYou,text); tell(kind,text)
                }
            } catch is CancellationError { SessionTrace.add("interrupted"); RunLog.shared.end(.stopped,"Stopped before it finished.")
            } catch { 
                SessionTrace.add("goal error: \(error)")
                let text = (error as? LocalizedError)?.errorDescription ?? "Something went wrong. Try again."
                RunLog.shared.end(.stopped,text); tell(.help,text)
            }
            return
        }
        if first == nil, start.taken.isEmpty {
            do {
                if siriOpen { try await dismissSiri(model) }
                switch try await travel(start.request,model) {
                case .answered(let text): tell(.reply,text); return await showComparison(model)
                case .stopped(let kind,let text): SessionTrace.add("journey stopped: \(text)"); return tell(kind,text)
                case .finished, nil: break
                }
            } catch is CancellationError { return
            } catch { SessionTrace.add("journey error: \(error)"); return tell(.help,"I couldn’t finish that. Try again in a minute.") }
        }
        var queue = first == nil && start.taken.isEmpty ? Links.join(Flow.resolve(Steps.split(start.request)).flatMap { Steps.apps($0,in:installed) },in:installed).map { Turn(request:$0) } : [start]
        queue += start.later.map { Turn(request:$0) }
        var approved = first, index = 0
        do {
            while index < queue.count {
                let turn = queue[index]
                if queue.count > 1 { tell(.progress,queue[index].request,next:index+1 < queue.count ? queue[index+1].request : "finish") }
                let later = queue[(index+1)...].map(\.request)
                let result = try await carryOut(turn,later:later,model,planner,first:approved)
                approved = nil
                index += 1
                queue += added.flatMap { Steps.apps($0,in:installed) }.map { Turn(request:$0) }
                added = []
                switch result {
                case .finished: if index == queue.count { tell(nil,"") }
                case .answered(let text): tell(.reply,text)
                case .stopped(let kind,let text):
                    SessionTrace.add("stopped at \(index)/\(queue.count): \(text)")
                    return tell(kind,queue.count > 1 ? "\(text) Stopped at step \(index) of \(queue.count)." : text)
                }
            }
        } catch is CancellationError { SessionTrace.add("interrupted")
        } catch { SessionTrace.add("error: \(error)"); tell(.help,(error as? LocalizedError)?.errorDescription ?? "Something went wrong. Try again.") }
    }

    /// A strong model gets the whole request. Apple’s small one needs it cut into steps.
    private func brain(_ planner: any Planner) -> (any GoalBrain)? {
        #if DEBUG
        if UserDefaults.standard.bool(forKey:"goalTest") { return AppleBrain() }
        #endif
        return planner as? any GoalBrain
    }

    /// Opening an app or a link needs no model.
    private static func isInstant(_ request: String, _ apps: [InstalledApp]) -> Bool {
        guard Steps.split(request).count == 1 else { return false }
        if PhoneControl.named(request) != nil { return true }
        if let link = Links.find(request,in:apps) { return !link.more }
        if let (_,rest) = InstalledApps.request(request,in:apps) { return rest == nil }
        return PlainCommands.isHome(request)
    }

    private func carryOut(_ start: Turn, later: [String], _ model: ProbeModel, _ planner: any Planner, first: Step?) async throws -> Outcome {
        var turn = start, approved = first, avoid = Set<String>(), lastTap: String?, retried: String?, repeatPlain = false
        turn.later = later
        var fresh: ScreenView?, still = 0
        if siriOpen { try await dismissSiri(model) }
        if approved == nil, turn.taken.isEmpty, let control = PhoneControl.named(turn.request) { return try await use(control,turn,model) }
        // Without a model that can find its way through a chat, a screenshot can’t be sent safely.
        if approved == nil, turn.taken.isEmpty, engine == .onDevice, ScreenPicture.shared.latest != nil, ["share ","send "].contains(where:{ turn.request.plain.hasPrefix($0) }) {
            return .stopped(.help,"\(ScreenPicture.shared.message) Sending it to someone needs ChatGPT or another model. Choose one in Opalo’s settings.")
        }
        // A link goes straight to a search, route or page. If it’s refused, use the screen.
        if approved == nil, turn.taken.isEmpty, let shortcut = Links.find(turn.request,in:InstalledApps.current()) {
            let shown = await launch(shortcut.app,model,link:shortcut.link)
            SessionTrace.add("link \(shortcut.app.name): \(shown)")
            if shown, try await arrived(model,showing:shortcut.expects) {
                if !shortcut.more { return .finished }
                turn.taken.append(shortcut.summary)
            } else {
                guard await launch(shortcut.app,model), try await arrived(model) else { return .stopped(.help,"I couldn’t open \(shortcut.app.name).") }
                turn = Turn(request:shortcut.fallback,later:later)
            }
        }
        else if approved == nil, turn.taken.isEmpty, SiriRequest.handles(turn.request) {
            if let result = try await askSiri(SiriRequest.words(turn.request),model) { return result }
        }
        // Opening an app needs no screen, no search and no model.
        else if approved == nil, turn.taken.isEmpty, let (app,rest) = InstalledApps.request(turn.request,in:InstalledApps.current()), rest == nil {
            let launched = await launch(app,model)
            SessionTrace.add("launch \(app.name): \(launched)")
            if launched, try await arrived(model) { return .finished }
        }
        for count in 0..<Self.maximumSteps {
            try Task.checkCancellation()
            // Nothing inside Opalo can be tapped. Go to the Home Screen first.
            if !model.backgrounded {
                if let lastTap { avoid.insert(lastTap.plain); SessionTrace.add("tap on \(lastTap) opened Opalo") }
                guard await send(["type":"computer.press","key":"home"],model) else { return .stopped(.help,"I couldn’t leave Opalo.") }
                if PlainCommands.isHome(turn.request) { return .finished }
            }
            let seen = fresh
            fresh = nil
            var current = seen
            if current == nil { current = try await look(model,avoid) }
            guard var screen = current else { SessionTrace.add("no fresh screen"); return .stopped(.help,"I couldn’t see an updated screen.") }
            let step: Step
            // An empty screen is still loading. Nothing on it is worth a guess.
            for _ in 0..<5 where screen.items.count < 4 {
                try await Task.sleep(for:.milliseconds(700))
                if let again = try await look(model,avoid) { screen = again }
            }
            var plain = repeatPlain
            repeatPlain = false
            let isAgreed = approved != nil
            if let known = approved { step = known; approved = nil }
            else if let target = Flow.target(turn.request), turn.taken.isEmpty {
                guard let (found,view) = try await locate(target,from:screen,model,avoid) else {
                    if case .label(let name) = target { return .stopped(.help,"I looked through this page and couldn’t find “\(name)”.") }
                    return .stopped(.help,"I couldn’t find a result to open.")
                }
                screen = view
                plain = true
                step = StepGuard.review(.tap(found.text,found.center),request:turn.request,screen:screen)
                if case .ask = step { propose(.tap(found.text,found.center),turn) }
            } else if let rule = PlainCommands.step(turn,on:screen) {
                plain = !rule.more
                step = StepGuard.review(rule.step,request:turn.request,screen:screen)
                if case .ask = step { propose(rule.step,turn) }
            } else if turn.taken.isEmpty, let name = InstalledApps.unknown(turn.request,in:InstalledApps.current()) {
                // Guessing here opens the wrong app. It may be newly installed.
                InstalledApps.refresh(missing:true)
                switch InstalledApps.guess(name,in:InstalledApps.current()) {
                case .clear(let app):
                    SessionTrace.add("closest name to \(name): \(app.name)")
                    RunLog.shared.step("Opened \(app.name)",why:"Closest name to “\(name)” on this iPhone")
                    if await launch(app,model), try await arrived(model) { return .finished }
                    return .stopped(.help,"I couldn’t open \(app.name).")
                case .several(let apps):
                    if apps.count == 1 { propose(.openApp(apps[0].name),turn) }
                    let names = apps.map(\.name).formatted(.list(type:.or))
                    return .stopped(.help,"I can’t find “\(name)”. Did you mean \(names)?")
                case .none: return .stopped(.help,"I can’t find an app called “\(name)”, or one that sounds like it.")
                }
            } else {
                if later.isEmpty { display(progress:"Thinking…") }
                var planned = try await planner.next(turn,on:screen)
                if case .ask = planned {
                    // The screen may still have been loading. Look once more before asking.
                    try await Task.sleep(for:.milliseconds(900))
                    if let again = try await look(model,avoid), again.items.map(\.text) != screen.items.map(\.text) {
                        screen = again
                        planned = try await planner.next(turn,on:screen)
                    }
                }
                if let question = ModelFence.objection(planned,request:turn.request,app:front,isPrivate:ModelFence.showsPrivateDetails(screen)) {
                    SessionTrace.add("fenced: \(planned.summary)")
                    return .stopped(.help,question)
                }
                step = StepGuard.review(planned,request:turn.request,screen:screen)
                if case .ask = step, case .tap = planned { propose(planned,turn) }
            }
            if !isAgreed, !AutonomousDrive.isOn, case .tap(let label,_) = step, ModelFence.showsMoney(screen), ModelFence.movesMoney(label) {
                propose(step,turn)
                return .stopped(.help,"I’m ready to press “\(label)”. Should I?")
            }
            try Task.checkCancellation()
            let name = step.summary
            RunLog.shared.step(name.prefix(1).uppercased() + name.dropFirst(),why:"You asked: \(turn.request)")
            SessionTrace.add("step \(count) \(plain ? "rule" : "model"): \(name) | \(screen.targets.count) labels")
            if turn.taken.last == name, turn.taken.dropLast().last == name { return .stopped(.help,"I’m going in circles. Try a smaller step.") }
            switch step {
            case .done: return .finished
            case .answer(let text): return .answered(text)
            case .ask(let text): return .stopped(.help,text)
            default:
                lastTap = nil
                if case .tap(let label,_) = step { lastTap = label }
                if case .tap(_,let point) = step { await uncover(point,model) }
                guard await perform(step,on:screen,model) else { SessionTrace.add("failed: \(name)"); RunLog.shared.mark(.failed,"The phone didn’t accept it"); return .stopped(.help,"I couldn’t do that here.") }
            }
            // Never assume a step worked. Compare the screen before and after it.
            if model.backgrounded, Self.checkable(step) {
                guard var after = try await look(model,avoid) else { return .stopped(.help,"I couldn’t see whether that worked.") }
                if !Self.changed(screen,after) {
                    // It may only be slow. Look again before deciding.
                    try await Task.sleep(for:.milliseconds(800))
                    if let again = try await look(model,avoid) { after = again }
                }
                if Self.changed(screen,after) {
                    still = 0
                    if case .type(let text) = step, !after.shows(text) { SessionTrace.add("typed text not visible") }
                } else {
                    still += 1
                    SessionTrace.add("no change after \(name)")
                    switch step {
                    case .scroll, .swipe:
                        if plain { return .stopped(.help,"That’s as far as it goes.") }
                        turn.taken.append(name + ", but this is the end of the list")
                    case .type: return .stopped(.help,"Nothing was typed. Tap a text field first.")
                    case .tap(let label,_):
                        guard still < 3 else { return .stopped(.help,"I tapped “\(label)” but nothing changed.") }
                        // A slow screen gets one more tap. After that, choose something else.
                        if retried != label, !StepGuard.isSensitive(label) {
                            retried = label
                            approved = step
                        } else if plain { return .stopped(.help,"I tapped “\(label)” but nothing changed.") }
                        else { avoid.insert(label.plain) }
                    default: return .stopped(.help,"Nothing changed on screen.")
                    }
                    repeatPlain = plain && approved != nil
                    continue
                }
                fresh = after
            }
            turn.taken.append(name)
            if plain, model.backgrounded { return .finished }
        }
        leaveUnfinished(turn)
        return .stopped(.help,"I need more steps for this. Say “keep going” to continue.")
    }

    /// A control of the iPhone itself, asked for on its own.
    private func use(_ control: PhoneControl, _ turn: Turn, _ model: ProbeModel) async throws -> Outcome {
        if !model.backgrounded {
            // Opalo’s own page is never what someone wants a picture of.
            if control == .screenshot { leaveUnfinished(turn); return .stopped(.help,"Which page should I take a screenshot of?") }
            guard await send(["type":"computer.press","key":"home"],model) else { return .stopped(.help,"I couldn’t leave Opalo.") }
        }
        RunLog.shared.step(control.doing,why:"You asked: \(turn.request)")
        // Just after leaving Opalo, the first picture can take longer than one look waits.
        var seen = try await look(model,[])
        for _ in 0..<2 where seen == nil { seen = try await look(model,[]) }
        guard let screen = seen, await perform(.control(control),on:screen,model) else {
            RunLog.shared.mark(.failed,"The phone didn’t accept it")
            return .stopped(.help,"I couldn’t do that. Ask me again.")
        }
        guard control == .screenshot else { return .finished }
        return ScreenPicture.shared.latest == nil ? .stopped(.help,ScreenPicture.shared.message) : .answered(ScreenPicture.shared.message)
    }

    /// Looks for something named, scrolling down to the end and then back up.
    private func locate(_ target: Flow.Target, from start: ScreenView, _ model: ProbeModel, _ avoid: Set<String>) async throws -> (ScreenItem,ScreenView)? {
        var screen = start
        if let item = Flow.find(target,on:screen) { return (item,screen) }
        // It may be under Opalo’s own window.
        if floating.isShowing, !start.covered.isNull, let whole = try await wholeLook(model) {
            let seen = whole.filtered { !avoid.contains($0.text.plain) }
            if let item = Flow.find(target,on:seen) { return (item,seen) }
        }
        // Results can take a moment to load.
        for _ in 0..<3 {
            try await Task.sleep(for:.milliseconds(800))
            if let again = try await look(model,avoid) { screen = again }
            if let item = Flow.find(target,on:screen) { return (item,screen) }
        }
        for down in [true,false] {
            for _ in 0..<(down ? 6 : 12) {
                guard await perform(.scroll(down:down),on:screen,model), let next = try await look(model,avoid) else { break }
                if let item = Flow.find(target,on:next) { return (item,next) }
                let moved = Self.changed(screen,next)
                screen = next
                if !moved { break }
            }
        }
        return nil
    }

    static func changed(_ before: ScreenView, _ after: ScreenView) -> Bool {
        ScreenChange.happened(from:before.image,to:after.image,ignoring:before.covered.union(after.covered))
    }

    private static func checkable(_ step: Step) -> Bool {
        switch step {
        case .tap, .hold, .scroll, .swipe, .type: true
        // Going Home or back can land on a screen that already looked the same.
        default: false
        }
    }

    /// The phone can report a launch before the app is on screen, or without it ever appearing.
    func arrived(_ model: ProbeModel, showing words: String? = nil) async throws -> Bool {
        let apps = InstalledApps.current()
        for wait in [600,900,1500] {
            try await Task.sleep(for:.milliseconds(wait))
            guard model.backgrounded, var view = try await look(model,[]) else { continue }
            // A page still sliding in would put taps in the wrong place.
            for _ in 0..<5 {
                try await Task.sleep(for:.milliseconds(250))
                guard let next = try await look(model,[]) else { break }
                let still = !Self.changed(view,next)
                view = next
                if still { break }
            }
            if !view.isHome(apps),
               words.map({ word in view.items.contains { $0.text.plain.hasWords(of:word) } }) ?? true { return true }
        }
        SessionTrace.add("the app or page didn’t appear")
        return false
    }

    /// Reads the screen without Opalo’s own icon, window or messages, which
    /// would bring Opalo to the front if tapped.
    /// `live` takes the next picture as it is. Banners and videos that keep moving would otherwise hold it up.
    func look(_ model: ProbeModel, _ avoid: Set<String>, live: Bool = false) async throws -> ScreenView? {
        let began = Date()
        var next: CGImage?
        for _ in 0..<20 where live && next == nil {
            next = recentScreen(model,after:max(lastAction,shareAfter))
            if next == nil { try await Task.sleep(for:.milliseconds(60)) }
        }
        if next == nil { next = try await freshScreen(model) }
        guard let image = next else { SessionTrace.add("   no fresh picture after \(String(format:"%.1f",Date().timeIntervalSince(began))) s"); return nil }
        let seen = Date()
        defer {
            let wait = seen.timeIntervalSince(began), read = Date().timeIntervalSince(seen)
            if wait+read > 1 { SessionTrace.add(String(format:"   picture %.1f s, reading %.1f s",wait,read)) }
        }
        let titles = Set(["Opalo","Opalo: Skydive","Connecting","Listening","Working","Needs help","Reply","Done","Sharing paused"].map(\.plain))
        let own = titles.subtracting(["done","reply"]).union(avoid)
        let message = note?.text.plain
        var view = try await ScreenView.read(image)
        // The floating window is a card with its status near the bottom. Whatever
        // it covers can’t be tapped.
        var covered = CGRect.null
        if floating.isShowing { covered = floating.place(among:view.items) }
        view.covered = covered
        return view.filtered { item in
            let text = item.text.plain
            return !covered.contains(item.center) && !floating.says(item.text) && !own.contains(text) && !(item.frame.midY < 0.25 && text.count > 5 && message?.contains(text) == true)
        }
    }

    func perform(_ step: Step, on screen: ScreenView, _ model: ProbeModel) async -> Bool {
        switch step {
        case .tap(_,let point): return await tap(point,model)
        case .scroll(let down):
            // The floating window catches a swipe that starts on it and moves instead.
            guard floating.isShowing else { return await send(["type":"computer.scroll","dy":down ? 20.0 : -20.0],model) }
            return await swipeDown(!down,beside:screen.covered,model)
        case .swipe(let forward): return await send(["type":"computer.scroll","dx":forward ? -20.0 : 20.0],model)
        case .back: return await send(["type":"computer.drag","button":"left","from":cursor.pixel(0.005,0.5),
            "to":cursor.pixel(0.8,0.5)],model)
        case .home: return await send(["type":"computer.press","key":"home"],model)
        case .type(let text): return await type(text,model)
        case .openApp(let name): return await open(name,model)
        case .hold(_,let point):
            let place = cursor.pixel(point.x,point.y)
            guard await send(["type":"computer.hold","button":"left","from":place],model) else { return false }
            try? await Task.sleep(for:.milliseconds(700))
            return await send(["type":"computer.release"],model)
        case .control(let control): return await send(["type":"computer.text","text":control.token],model)
        case .answer, .ask, .done: return true
        }
    }

    private func swipeDown(_ down: Bool, beside covered: CGRect, _ model: ProbeModel) async -> Bool {
        let x = !covered.isNull && covered.midX < 0.5 ? 0.88 : 0.12
        func point(_ y: Double) -> [String:Any] { cursor.pixel(x,y) }
        // A swipe that starts on Opalo’s own window moves the window, or opens Opalo.
        let isLow = !covered.isNull && covered.midY > 0.5
        let top = covered.isNull || isLow ? 0.2 : max(0.2,covered.maxY+0.05), bottom = isLow ? min(0.78,covered.minY-0.05) : 0.78
        // While working through a request, each look checks for itself whether the page moved.
        if ownSteps, await quickDrag(CGPoint(x:x,y:down ? top+0.08 : bottom),CGPoint(x:x,y:down ? bottom : top),rest:0.12,model) { return true }
        return await send(["type":"computer.drag","button":"left","from":point(down ? top+0.08 : bottom),"to":point(down ? bottom : top)],model)
    }

    func type(_ text: String, _ model: ProbeModel) async -> Bool {
        let plain = TypedText.plain(text)
        guard !plain.isEmpty, TypedText.keepsLetters(text) else { return false }
        if plain.count > 32, canPaste, await paste(plain,model) { return true }
        var rest = Substring(plain)
        while !rest.isEmpty {
            // Sent key by key, so a pause in the picture can’t cut the words short.
            guard await typeInSearch(String(rest.prefix(32)),model) else { return false }
            rest = rest.dropFirst(32)
        }
        return true
    }

    func launch(_ app: InstalledApp, _ model: ProbeModel, link: String? = nil) async -> Bool {
        front = app
        for attempt in 0..<2 {
            if attempt > 0 { _ = try? await freshScreen(model) }
            guard !Task.isCancelled else { return false }
            launcher.chosen = app
            launcher.link = link
            if await send(["type":"computer.text","text":"[[skydive:installed]]"],model) { return true }
            launcher.chosen = nil
            launcher.link = nil
        }
        return false
    }

    func dismissSiri(_ model: ProbeModel) async throws {
        siriOpen = false
        for attempt in 0..<3 {
            let time = Date()
            guard let image = recentScreen(model,after:.distantPast) else { return }
            let view = try await ScreenView.read(image,edges:true)
            // The clock is only visible when nothing covers the top of the screen.
            let clear = view.items.contains { $0.frame.midY < 0.08 && $0.text.range(of:"^[0-9]{1,2}[:.][0-9]{2}",options:.regularExpression) != nil }
            SessionTrace.add("siri: closed \(clear) after \(attempt)")
            if clear { return }
            if attempt == 0, let phone = InstalledApps.current().first(where:{ $0.bundle == "com.apple.Preferences" }) {
                // Opening any app puts the card away.
                _ = await launch(phone,model)
            } else {
                await closeSiri(at:Self.emptySpot(view),model)
            }
            for _ in 0..<12 where recentScreen(model,after:time.addingTimeInterval(0.6)) == nil { try await Task.sleep(for:.milliseconds(150)) }
        }
    }

    /// Somewhere with no text near it, in case the card has already gone.
    private static func emptySpot(_ view: ScreenView) -> CGPoint {
        for y in stride(from:0.72,through:0.36,by:-0.04) {
            for x in [0.5,0.25,0.75] where !view.items.contains(where:{ abs($0.frame.midY-y) < 0.07 && $0.frame.minX-0.08 < x && $0.frame.maxX+0.08 > x }) {
                return CGPoint(x:x,y:y)
            }
        }
        return CGPoint(x:0.5,y:0.7)
    }

    /// Hands the request to Siri through the Search field. Returns nil if that
    /// isn’t possible here, so the usual steps can try instead.
    func askSiri(_ words: String, _ model: ProbeModel) async throws -> Outcome? {
        let text = words.replacingOccurrences(of:"’",with:"'").folding(options:.diacriticInsensitive,locale:nil)
        tell(.progress,"Asking Siri…")
        let covered = model.backgrounded ? (try await look(model,[]))?.covered ?? .null : .null
        guard await leaveForSearch(model) else { SessionTrace.add("siri: no home"); return nil }
        try await Task.sleep(for:.milliseconds(700))
        var ready = false, before = Set<String>()
        for attempt in 0..<2 where !ready {
            guard await openSearch(from:!covered.isNull && covered.midX < 0.4 ? 0.88 : 0.12,model) else { SessionTrace.add("siri: search didn’t open"); return nil }
            try await Task.sleep(for:.milliseconds(attempt == 0 ? 700 : 1200))
            guard await typeInSearch(text,model) else { SessionTrace.add("siri: typing failed"); return nil }
            // Submit only when Search shows these exact words.
            let typed = Date(), wanted = LocalText.letters(text)
            var top = "", nudged = false
            while !ready, Date().timeIntervalSince(typed) < 6 {
                // Search can stop sending pictures. A trailing space brings a new one.
                if top.isEmpty, !nudged, Date().timeIntervalSince(typed) > 1.5 { nudged = true; _ = await typeInSearch(" ",model) }
                try await Task.sleep(for:.milliseconds(200))
                guard let image = recentScreen(model,after:typed) else { continue }
                let items = try await ScreenView.read(image).items
                top = LocalText.letters(items.filter { $0.frame.midY < 0.25 }.map(\.text).joined())
                ready = LocalText.holds(top,wanted)
                before = Set(items.map(\.text.plain))
            }
            if !ready {
                SessionTrace.add("siri: words not confirmed (\(top.isEmpty ? "no new screen" : "\(top.count) letters read"))")
                guard await leaveForSearch(model) else { break }
                try await Task.sleep(for:.milliseconds(700))
            }
        }
        guard ready else { return .stopped(.help,"I couldn’t type that into Search.") }
        guard await submitToSiri(model) else { return .stopped(.help,"I couldn’t ask Siri.") }
        SessionTrace.add("siri: asked")
        siriOpen = true
        // Siri’s answer is whatever appears at the top that isn’t an app’s name.
        let apps = Set(InstalledApps.current().map(\.name.plain))
        let asked = Date()
        var last = "", said = ""
        while Date().timeIntervalSince(asked) < 14 {
            try await Task.sleep(for:.milliseconds(500))
            guard let image = recentScreen(model,after:asked) else { continue }
            let view = try await ScreenView.read(image)
            // Search results from before Return can still be on screen.
            if view.items.contains(where:{ ["search in app","show results","ask siri"].contains($0.text.plain) }) { continue }
            said = view.items.filter { item in
                item.frame.midY < 0.3 && !before.contains(item.text.plain) && !apps.contains(item.text.plain) &&
                    item.text.contains(where:\.isLetter) && item.text.plain.count > 1 &&
                    !["ask siri","show results","suggestions","search"].contains(item.text.plain) && !LocalText.letters(item.text).contains(LocalText.letters(text))
            }.map(\.text).joined(separator:" ")
            if said.filter(\.isLetter).count > 5, !["searching","thinking","working on it"].contains(where:{ said.plain.hasPrefix($0) }), said == last { break }
            last = said
        }
        SessionTrace.add("siri: answered with \(said.count) letters after \(Int(Date().timeIntervalSince(asked)))s")
        guard !said.isEmpty else { return .finished }
        return .answered("Siri: " + said.prefix(220))
    }

    private func spotlight(_ model: ProbeModel) async -> Bool {
        for _ in 0..<2 {
            // A swipe sometimes fails right after Home. Try again on a new screen.
            let covered = (try? await look(model,[]))?.covered ?? .null
            if await swipeDown(true,beside:covered,model) { return true }
        }
        return false
    }

    /// Installed apps open directly. Spotlight is the fallback.
    private func open(_ name: String, _ model: ProbeModel) async -> Bool {
        if let app = InstalledApps.match(name,in:InstalledApps.current()),
           await launch(app,model) { return true }
        let links = ["clock":"clock","spotify":"spotify","maps":"maps"]
        if let link = links[name.plain], await send(["type":"computer.text","text":"[[skydive:\(link)]]"],model) { return true }
        guard await send(["type":"computer.press","key":"home"],model) else { SessionTrace.add("search: home refused"); return false }
        guard await spotlight(model) else { SessionTrace.add("search: did not open"); return false }
        try? await Task.sleep(for:.milliseconds(500))
        guard await type(name,model) else { SessionTrace.add("search: typing refused"); return false }
        for _ in 0..<4 {
            try? await Task.sleep(for:.milliseconds(400))
            guard !Task.isCancelled, let image = try? await freshScreen(model),
                  let screen = try? await ScreenView.read(image) else { SessionTrace.add("search: no picture"); return false }
            // “Gmail — Open” in the search field means Return opens it. It can be read as one or two pieces.
            let field = screen.items.filter { $0.frame.midY < 0.14 }.map(\.text.plain).joined(separator:" ")
            if field.hasWords(of:"\(name.plain) open") { return await submitSearch(model) }
            // The field repeats what was typed, so look below it, for the name under an app’s icon.
            if let app = screen.items.first(where:{ $0.text.plain == name.plain && (0.14...0.5).contains($0.frame.midY) }) {
                return await tap(app.center,model)
            }
        }
        SessionTrace.add("search: app not listed")
        return false
    }
}

/// Debug builds only. Stays on the iPhone and keeps the last 200 lines.
enum SessionTrace {
    static func add(_ line: String) {
        #if DEBUG
        let file = URL.cachesDirectory.appending(path:"session-trace.txt")
        let old = (try? String(contentsOf:file,encoding:.utf8))?.split(separator:"\n").suffix(199).map(String.init) ?? []
        let stamp = Date().formatted(.iso8601.time(includingFractionalSeconds:true))
        let text = (old + ["\(stamp) \(line.replacingOccurrences(of:"\n",with:" "))"]).joined(separator:"\n")
        try? Data(text.utf8).write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #endif
    }
}

extension PlainCommands {
    static func isHome(_ request: String) -> Bool { ["go home","home","home screen","go to the home screen"].contains(request.plain) }
}
