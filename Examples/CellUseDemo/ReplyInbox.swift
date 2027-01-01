// Copyright © 2026 Hemal Modi. All rights reserved.

import SwiftUI
import UIKit

// Only explicit text replies belong here. Never save progress, input or diagnostics.
@MainActor @Observable final class ReplyInbox {
    static let shared = ReplyInbox()
    var path: [UUID] = []
    var presented = false
    private(set) var items: [SavedReply] = []
    private(set) var storageError = false
    private let file = URL.applicationSupportDirectory.appending(path:"Replies/history.json")
    private let storage = ReplyStorage()
    private var loaded = false
    private var saveTicket: UInt64 = 0

    init() { load() }

    func load() {
        guard !loaded else { return }
        do {
            items = try storage.load(from:file)
            loaded = true
            storageError = false
        } catch CocoaError.fileReadNoSuchFile { loaded = true }
        catch { storageError = true }
    }

    private func save(_ snapshot: [SavedReply]) {
        guard loaded else { return }
        saveTicket &+= 1
        let ticket = saveTicket
        storage.saveAsync(snapshot,to:file) { [weak self] ok in
            Task { @MainActor [weak self] in
                guard let self, self.saveTicket == ticket else { return }
                self.storageError = !ok
            }
        }
    }

    func open(_ id: UUID? = nil) {
        load()
        path = id.map { [$0] } ?? []
        presented = true
    }

    func receive(_ entry: SavedReply) {
        load()
        ReplyPipeline.receive(entry,into:&items,persist:{ save($0) })
    }

    func remove(_ offsets: IndexSet) {
        items.remove(atOffsets:offsets)
        save(items)
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save(items)
    }

    /// Deletes the replies and the steps that led to them.
    func clear() {
        RunLog.shared.clear()
        items = []
        path = []
        saveTicket &+= 1
        do {
            try storage.clearSync(file:file)
        } catch { storageError = true; return }
        loaded = true
        storageError = false
    }

}

/// The chat with Opalo: each request, the steps it tried and why, and the answer.
struct ReplyHistory: View {
    let live: GlideLive
    @Bindable var inbox: ReplyInbox
    @State private var log = RunLog.shared
    @State private var confirmClear = false
    /// Requests the owner has opened or closed by hand.
    @State private var flipped = Set<UUID>()
    @State private var following = true
    @State private var nearEnd = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Entry: Identifiable {
        case run(Run), reply(SavedReply)
        var id: UUID { switch self { case .run(let run): run.id; case .reply(let reply): reply.id } }
        var date: Date { switch self { case .run(let run): run.date; case .reply(let reply): reply.date } }
    }

    private var runs: [Run] {
        #if DEBUG
        if ChatSample.name != nil { return ChatSample.runs }
        #endif
        return log.runs
    }

    /// A saved reply that ended a request is shown there, not twice.
    private var entries: [Entry] {
        let runs = runs, told = Set(runs.map(\.message))
        return (runs.map(Entry.run) + inbox.items.filter { !told.contains($0.note.text) }.map(Entry.reply)).sorted { $0.date < $1.date }
    }

    private func isOpen(_ run: Run) -> Bool {
        run.outcome == .working || (run.id == runs.last?.id) != flipped.contains(run.id)
    }

    var body: some View {
        let entries = entries
        NavigationStack(path:$inbox.path) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment:.leading,spacing:34) {
                        if inbox.storageError { Text("Couldn’t access saved replies. Unlock this iPhone and try again.").foregroundStyle(ChatInk.orange) }
                        if !entries.isEmpty {
                            Text("Your latest 20 requests and 30 replies stay on this iPhone until you delete them or sign out.")
                                .font(.footnote).foregroundStyle(ChatInk.quiet)
                        }
                        ForEach(entries) { entry in
                            switch entry {
                            case .run(let run):
                                RunView(run:run,isOpen:isOpen(run)) {
                                    withAnimation(reduceMotion ? nil : .smooth(duration:0.3)) { _ = flipped.remove(run.id) ?? { flipped.insert(run.id); return nil }() }
                                } delete: {
                                    // Its answer is also a saved reply, which would otherwise show up on its own.
                                    for reply in inbox.items where !run.message.isEmpty && reply.note.text == run.message { inbox.remove(reply.id) }
                                    log.remove(run.id)
                                }
                            case .reply(let reply): SavedReplyView(reply:reply) { inbox.remove(reply.id) }
                            }
                        }
                        Color.clear.frame(height:1).id("end").accessibilityHidden(true)
                    }.padding(.horizontal,20).padding(.vertical,16).frame(maxWidth:640).frame(maxWidth:.infinity)
                }
                .safeAreaInset(edge:.bottom,spacing:0) { if live.active { controls } }
                .defaultScrollAnchor(.bottom,for:.initialOffset)
                .task { try? await Task.sleep(for:.milliseconds(50)); scroll.scrollTo("end",anchor:.bottom) }
                .onScrollGeometryChange(for:Bool.self) { $0.contentOffset.y + $0.containerSize.height - $0.contentInsets.bottom > $0.contentSize.height - 90 } action: { _, now in nearEnd = now }
                // Only the owner’s own scrolling decides whether to keep up with new steps.
                .onScrollPhaseChange { old, new in if new == .idle, old != .animating { following = nearEnd } else if new == .interacting { following = false } }
                .onChange(of:runs) { if following { keepUp(scroll) } }
                .overlay(alignment:.bottom) {
                    if !following && !nearEnd && runs.last?.outcome == .working {
                        Button { following = true; keepUp(scroll) } label: {
                            Label("Latest step",systemImage:"arrow.down").font(.subheadline.weight(.semibold)).foregroundStyle(.black)
                                .padding(.horizontal,18).frame(minHeight:44).background(ChatInk.lime,in:.capsule)
                        }.buttonStyle(.plain).padding(.bottom,12)
                    }
                }
            }
            .skydivePage()
            .overlay {
                if entries.isEmpty && !inbox.storageError {
                    ContentUnavailableView {
                        VStack(spacing:14) { Image(OpalMood.ready.image).resizable().scaledToFit().frame(width:110,height:110).accessibilityHidden(true); Text("Nothing yet") }
                    } description: {
                        Text("Start a session and ask for something. You’ll see each step Opalo tries and why.")
                    }
                }
            }
            .navigationTitle("Chat").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.confirmationAction) { Button("Close") { inbox.presented = false } }
                if !entries.isEmpty {
                    ToolbarItem(placement:.topBarLeading) {
                        Button("Delete all",systemImage:"trash",role:.destructive) { confirmClear = true }.disabled(runs.last?.outcome == .working)
                    }
                }
            }
            .confirmationDialog("Delete every request and reply?",isPresented:$confirmClear,titleVisibility:.visible) {
                Button("Delete all",role:.destructive) { flipped = []; inbox.clear() }
            }
            .navigationDestination(for:UUID.self) { id in
                if let item = inbox.items.first(where:{ $0.id == id }) {
                    ScrollView {
                        VStack(alignment:.leading,spacing:18) {
                            Text(item.date,format:.dateTime.month().day().hour().minute()).font(.subheadline).foregroundStyle(ChatInk.quiet)
                            ReplyText(text:item.note.text)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(22)
                    }.skydivePage().navigationTitle("Reply").navigationBarTitleDisplayMode(.inline)
                } else if ComparePage.exists(id) {
                    CompareView(id:id)
                } else {
                    ContentUnavailableView("Reply unavailable",systemImage:"bubble.left")
                }
            }
        }
        .tint(ChatInk.text).preferredColorScheme(.dark).presentationBackground(.black)
    }

    private func keepUp(_ scroll: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .smooth(duration:0.35)) { scroll.scrollTo("end",anchor:.bottom) }
    }

    private var controls: some View {
        ViewThatFits(in:.horizontal) {
            HStack(spacing:20) { session; Spacer(minLength:0) }
            VStack(alignment:.leading,spacing:4) { session }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20).padding(.vertical,6)
            .background(ChatInk.raised.ignoresSafeArea())
    }

    @ViewBuilder private var session: some View {
        if live.streaming { Button { live.pause() } label: { Text("Pause").frame(minHeight:44).contentShape(.rect) } }
        Button(role:.destructive) { live.stop() } label: { Text("Stop session").frame(minHeight:44).contentShape(.rect) }.tint(ChatInk.orange)
    }
}

/// A reply that isn’t the end of a listed request.
private struct SavedReplyView: View {
    let reply: SavedReply
    let delete: () -> Void
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(reply.date,format:.dateTime.month().day().hour().minute()).font(.footnote).foregroundStyle(ChatInk.quiet)
                Spacer()
                Button("Delete reply",systemImage:"trash",role:.destructive,action:delete).labelStyle(.iconOnly).font(.subheadline)
                    .foregroundStyle(ChatInk.quiet).buttonStyle(.plain).frame(width:44,height:44).contentShape(.rect)
            }
            ReplyText(text:reply.note.text)
        }
    }
}

struct ReplyPreferences: View {
    @AppStorage("replies.private") private var hide = false
    var body: some View {
        Section {
            Toggle("Hide reply previews",isOn:$hide)
        } footer: {
            Text("Opalo requests an expanded Dynamic Island for replies. Hide previews to keep the text in Opalo. You can always read answers in your inbox.")
        }
    }
}
