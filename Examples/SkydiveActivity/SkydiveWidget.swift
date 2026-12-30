// Copyright © 2026 Hemal Modi. All rights reserved.

import ActivityKit
import SwiftUI
import WidgetKit

private struct Badge: View {
    let size: CGFloat
    let state: SkydiveAttributes.ContentState
    private var turns: Int { state.turns }
    private var drift: Int { state.drift }
    private var mood: OpalMood {
        if let issue = state.issue {
            switch issue {
            case .screen, .touch: return .ready
            case .silent: return .listening
            case .muted, .interrupted, .disconnected, .service: return .offline
            case .orientation, .safety, .confirmation: return .asking
            }
        }
        switch state.phase {
        case .ready: return .ready
        case .sharing: return .listening
        case .paused: return .offline
        case .feedback(let note):
            switch note.kind {
            case .progress: return .working
            case .help: return .asking
            case .done, .reply: return .done
            }
        }
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let pose = reduceMotion ? .still : FloatPose.at(drift)
        // Each step moves the light: a brighter stone, or the other piece while working.
        ZStack {
            SkydiveEmblem(size:size,mood:mood)
            SkydiveEmblem(size:size,mood:mood,lit:true)
                .opacity(reduceMotion ? 0 : (turns+drift).isMultiple(of:2) ? 0 : 1)
                .accessibilityHidden(true)
        }
        .scaleEffect(pose.scale)
        .rotationEffect(.degrees(pose.tilt))
        .offset(x:pose.x*size,y:pose.y*size)
        .animation(reduceMotion ? nil : .easeInOut(duration:FloatPose.leg),value:drift)
        .animation(reduceMotion ? nil : .smooth(duration:0.46),value:turns)
    }
}

@main struct SkydiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:SkydiveAttributes.self) { context in
            HStack(spacing:14) {
                Badge(size:48,state:context.state)
                VStack(alignment:.leading,spacing:3) {
                    HStack(spacing:6) {
                        Text("Opalo").font(.headline)
                        if let note = context.state.feedbackNote, note.needsAlert {
                            Text(context.state.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                    if let issue = context.state.issue {
                        Text(issue.title).font(.subheadline).foregroundStyle(.secondary)
                    } else if let note = context.state.feedbackNote, note.needsAlert {
                        Text(verbatim:note.text).font(.subheadline).lineLimit(3).privacySensitive()
                    } else if let note = context.state.feedbackNote, note.kind == .progress {
                        Text(verbatim:note.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).privacySensitive()
                    } else {
                        Text(context.state.sharingActive && context.attributes.streams ? "Sharing screen and microphone" : context.state.title)
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(.secondary)
            }.padding(18)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Badge(size:40,state:context.state) }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing:3) {
                        Text("Opalo").font(.headline)
                        Text(context.state.title).font(.caption).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment:.leading,spacing:4) {
                        if let issue = context.state.issue {
                            Text(issue.hint).font(.caption).foregroundStyle(.secondary)
                        }
                        if case .feedback(let note) = context.state.phase {
                            Text(verbatim:note.text)
                                .font(.subheadline).lineLimit(5).privacySensitive()
                                .fixedSize(horizontal:false,vertical:true)
                                .frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                    .padding(.horizontal,8).padding(.bottom,6)
                }
            } compactLeading: {
                Badge(size:22,state:context.state)
            } compactTrailing: {
                if context.state.issue != nil {
                    Image(systemName:"exclamationmark.circle").foregroundStyle(.orange)
                        .accessibilityLabel(context.state.title)
                } else if let note = context.state.feedbackNote, note.needsAlert {
                    HStack(spacing:3) {
                        if note.kind == .done {
                            Image(systemName:"checkmark.circle.fill")
                                .font(.caption2).foregroundStyle(Color.green)
                        } else if note.kind == .help {
                            Image(systemName:"exclamationmark.circle.fill")
                                .font(.caption2).foregroundStyle(Color.orange)
                        }
                        Text(verbatim:note.islandText)
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .privacySensitive()
                    }
                    .accessibilityLabel(note.text)
                } else if context.state.sharingActive {
                    VoiceBars(levels:context.state.levels)
                } else if context.state.phase == .ready {
                    Image(systemName:"ellipsis")
                } else {
                    Image(systemName:"pause.fill").font(.caption2).foregroundStyle(.secondary)
                }
            } minimal: {
                if let note = context.state.feedbackNote, note.needsAlert {
                    let symbol = note.kind == .done ? "checkmark.circle.fill"
                        : (note.kind == .help ? "exclamationmark.circle.fill" : "bubble.left.fill")
                    let tint: Color = note.kind == .done ? .green
                        : (note.kind == .help ? .orange : .cyan)
                    Image(systemName:symbol)
                        .font(.caption2)
                        .foregroundStyle(tint)
                        .accessibilityLabel(note.text)
                } else {
                    Badge(size:22,state:context.state)
                }
            }
        }
    }
}

private struct VoiceBars: View {
    let levels: [Int]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing:2) {
            ForEach(levels.indices,id:\.self) { i in
                let taper = 1 - CGFloat(abs(i-2))*0.16
                Capsule()
                    .fill(LinearGradient(colors:[Color(red:0.72,green:0.98,blue:1),.cyan,.blue],
                                         startPoint:.top,endPoint:.bottom))
                    .frame(width:3,height:3+CGFloat(levels[i])*2*taper)
            }
        }
        .frame(width:27,height:20)
        .animation(reduceMotion ? nil : .easeOut(duration:0.12),value:levels)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Microphone level")
        .accessibilityValue("\(levels.max() ?? 0) of 8")
    }
}
