// Copyright © 2026 Hemal Modi. All rights reserved.

import SwiftUI
import UIKit

/// The approved colours. Black ground, one colour per meaning.
enum ChatInk {
    static let text = Color(red:0.914,green:0.914,blue:0.882)
    static let quiet = Color(red:0.68,green:0.68,blue:0.66)
    static let raised = Color(red:0.114,green:0.114,blue:0.122)
    static let line = Color(red:0.27,green:0.27,blue:0.28)
    static let lime = Color(red:0.875,green:0.961,blue:0.549)
    static let lilac = Color(red:0.824,green:0.651,blue:0.973)
    static let orange = Color(red:0.969,green:0.576,blue:0.353)
}

extension RunStep {
    var symbol: String {
        switch state {
        case .working: "circle.fill"
        case .worked: "checkmark"
        case .unchanged: "equal"
        case .failed: "xmark"
        case .waiting: "hand.raised.fill"
        }
    }
    var tint: Color {
        switch state {
        case .working: ChatInk.lilac
        case .worked: ChatInk.lime
        case .unchanged: ChatInk.quiet
        case .failed, .waiting: ChatInk.orange
        }
    }
    /// Shown only when there’s something to say. A tick is enough for a step that worked.
    var note: String {
        switch state {
        case .working, .worked: result
        case .unchanged: result.isEmpty ? "Nothing changed" : result
        case .failed: result.isEmpty ? "Didn’t work" : result
        case .waiting: result.isEmpty ? "Waiting for you" : result
        }
    }
    var spoken: String {
        let state = switch state {
        case .working: "Happening now"
        case .worked: "Worked"
        case .unchanged: "Nothing changed"
        case .failed: "Didn’t work"
        case .waiting: "Waiting for you"
        }
        return ([title,why,state] + (result.isEmpty || result == state ? [] : [result])).filter { !$0.isEmpty }.joined(separator:". ")
    }
}

extension Run {
    var summary: String {
        let count = steps.count, missed = steps.filter { $0.state == .failed || $0.state == .unchanged }.count
        let first = count == 1 ? "1 step" : "\(count) steps"
        return missed == 0 ? first : "\(first), \(missed) didn’t work"
    }
}

/// One request: what the owner said, what was tried and why, and how it ended.
struct RunView: View {
    let run: Run
    let isOpen: Bool
    let toggle: () -> Void
    let delete: () -> Void

    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            OwnerMessage(text:run.request)
                .contextMenu { if run.outcome != .working { Button("Delete request",systemImage:"trash",role:.destructive,action:delete) } }
                .accessibilityAction(named:"Delete request") { if run.outcome != .working { delete() } }
            if !run.steps.isEmpty {
                VStack(alignment:.leading,spacing:0) {
                    if run.outcome != .working {
                        Button(action:toggle) {
                            HStack(spacing:8) {
                                Text(run.summary)
                                Image(systemName:"chevron.down").font(.footnote.weight(.semibold)).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                            }.font(.subheadline.weight(.medium)).foregroundStyle(ChatInk.quiet).frame(minHeight:44).contentShape(.rect)
                        }.buttonStyle(.plain).accessibilityValue(isOpen ? "Showing steps" : "Steps hidden")
                    }
                    if isOpen {
                        ForEach(run.steps) { step in StepRow(step:step,isLast:step.id == run.steps.last?.id) }
                    }
                }
            } else if run.outcome == .working {
                Text("Getting started").font(.body).foregroundStyle(ChatInk.quiet)
            }
            if run.outcome != .working { OutcomeMessage(run:run) }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct OwnerMessage: View {
    let text: String
    var body: some View {
        Text(verbatim:text).font(.body).foregroundStyle(.black).textSelection(.enabled).privacySensitive()
            .padding(.horizontal,16).padding(.vertical,11)
            .background(ChatInk.text,in:.rect(cornerRadii:.init(topLeading:20,bottomLeading:20,bottomTrailing:6,topTrailing:20)))
            .frame(maxWidth:.infinity,alignment:.trailing).padding(.leading,40)
            .accessibilityLabel("You said: \(text)")
    }
}

struct StepRow: View {
    let step: RunStep
    let isLast: Bool
    @ScaledMetric(relativeTo:.body) private var node = 26.0

    var body: some View {
        HStack(alignment:.top,spacing:14) {
            StepMark(step:step).frame(width:node,height:node)
            VStack(alignment:.leading,spacing:3) {
                Text(verbatim:step.title).font(.body.weight(.semibold)).foregroundStyle(ChatInk.text)
                if !step.why.isEmpty { Text(verbatim:step.why).font(.subheadline).foregroundStyle(ChatInk.quiet) }
                if !step.note.isEmpty { Text(verbatim:step.note).font(.subheadline.weight(.medium)).foregroundStyle(step.tint).padding(.top,1) }
            }.fixedSize(horizontal:false,vertical:true).padding(.top,2).padding(.bottom,isLast ? 2 : 20)
            Spacer(minLength:0)
        }
        .background(alignment:.topLeading) {
            // The line joins this mark to the next one.
            if !isLast { ChatInk.line.frame(width:2).padding(.top,node+4).padding(.bottom,4).padding(.leading,node/2-1) }
        }
        .privacySensitive()
        .accessibilityElement(children:.ignore).accessibilityLabel(step.spoken)
    }
}

private struct StepMark: View {
    let step: RunStep
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { space in
            let size = space.size.width
            ZStack {
                if step.state == .working {
                    Circle().strokeBorder(step.tint,lineWidth:2)
                    if reduceMotion { Circle().fill(step.tint).padding(size*0.27) }
                    else {
                        Circle().fill(step.tint).padding(size*0.27)
                            .phaseAnimator([0.72,1.12]) { dot, scale in dot.scaleEffect(scale) } animation: { _ in .easeInOut(duration:0.8) }
                    }
                } else {
                    // Filled means it’s over to you or it worked. An outline means it led nowhere.
                    let isFilled = step.state == .worked || step.state == .waiting
                    if isFilled { Circle().fill(step.tint) } else { Circle().strokeBorder(step.tint,lineWidth:2) }
                    Image(systemName:step.symbol).font(.system(size:size*0.44,weight:.bold)).foregroundStyle(isFilled ? .black : step.tint)
                }
            }
        }
    }
}

private struct OutcomeMessage: View {
    let run: Run
    private var heading: (String,String,Color)? {
        switch run.outcome {
        case .needsYou: ("Needs you","hand.raised.fill",ChatInk.orange)
        case .stopped: ("Stopped","stop.fill",ChatInk.orange)
        case .done: run.message.isEmpty ? ("Done","checkmark",ChatInk.lime) : nil
        case .working: nil
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            if let (title,symbol,tint) = heading {
                Label(title,systemImage:symbol).font(.headline).foregroundStyle(tint)
            }
            if !run.message.isEmpty { ReplyText(text:run.message) }
            if ComparePage.exists(run.id) {
                NavigationLink(value:run.id) {
                    Label("See them side by side",systemImage:"rectangle.split.2x1").font(.body.weight(.semibold)).foregroundStyle(.black)
                        .padding(.horizontal,18).padding(.vertical,10).frame(minHeight:44).background(ChatInk.lime,in:.rect(cornerRadius:14))
                }.buttonStyle(.plain)
            }
        }
    }
}

/// Opalo’s words, with the ways to take them elsewhere.
struct ReplyText: View {
    let text: String
    @State private var copied = false
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            Text(verbatim:text).font(.body).lineSpacing(4).foregroundStyle(ChatInk.text).textSelection(.enabled).privacySensitive()
                .fixedSize(horizontal:false,vertical:true)
            HStack(spacing:20) {
                Button {
                    UIPasteboard.general.setItems([["public.utf8-plain-text":text]],options:[.localOnly:true])
                    copied = true
                } label: { Label(copied ? "Copied" : "Copy",systemImage:copied ? "checkmark" : "doc.on.doc").frame(minHeight:44).contentShape(.rect) }
                ShareLink(item:text) { Label("Share",systemImage:"square.and.arrow.up").frame(minHeight:44).contentShape(.rect) }
            }.font(.subheadline.weight(.medium)).foregroundStyle(ChatInk.quiet).buttonStyle(.plain)
        }
        .sensoryFeedback(.success,trigger:copied) { _,now in now }
        .task(id:copied) { if copied { try? await Task.sleep(for:.seconds(2)); copied = false } }
    }
}

#if DEBUG
/// Made-up requests for looking at the screen: launch with -chatSample running|finished|needsYou|failed|empty.
enum ChatSample {
    static var name: String? { UserDefaults.standard.string(forKey:"chatSample") }
    /// Made once, so the rows keep their identity.
    static let runs = name.map(make) ?? []
    private static func make(_ name: String) -> [Run] {
        func step(_ title: String, _ why: String, _ state: RunStep.State = .worked, _ result: String = "") -> RunStep { RunStep(title:title,why:why,state:state,result:result) }
        var old = Run(request:"Save the PDF from my chat with Rahul and put it in Files")
        old.steps = [step("Opening WhatsApp","The PDF is in a chat"),step("Tapping Rahul","This is the chat you named"),step("Saving the PDF","You want it in Files")]
        old.outcome = .done; old.message = "The PDF is in Files, in Downloads."
        old.date = .now.addingTimeInterval(-7200)
        var run = Run(request:"Find a top rated biryani place on Google Maps, have ChatGPT write the invitation for Friday, and save it as a draft in Gmail")
        run.steps = [step("Opening Google Maps","Look for biryani with a high rating"),
                     step("Reading the restaurant’s page","The invitation needs its rating and address"),
                     step("Tapping the text box","The question for ChatGPT goes here",.unchanged,"Opalo’s window was covering it"),
                     step("Moving Opalo’s window","It was in the way of the text box")]
        switch name {
        case "empty": return []
        case "running": run.steps.append(step("Waiting for ChatGPT’s answer","The invitation is still being written",.working))
        case "needsYou":
            run = Run(request:"Send the school fees receipt to my wife")
            run.steps = [step("Opening your bank","The payment is listed there"),step("Your turn to sign in","Only you can do this",.worked,"You signed in"),
                         step("Opening the receipt","It matches school fees"),step("Tapping Send","This sends the receipt to Priya",.waiting)]
            run.outcome = .needsYou; run.message = "Send the school fees receipt to Priya on WhatsApp?"
        case "failed":
            run.steps.append(step("Opening Gmail","The invitation goes in a new draft",.failed,"The app didn’t open"))
            run.outcome = .stopped; run.message = "The invitation is written, but Gmail didn’t open. Say “keep going” to try again."
        default:
            run.steps.append(step("Pasting the invitation into Gmail","Save it as a draft, don’t send it"))
            run.outcome = .done
            run.message = "The invitation is in your Gmail drafts. It’s for Friday, with the restaurant’s address and its 4.4 rating. I haven’t sent it."
        }
        return [old,run]
    }
}
#endif
