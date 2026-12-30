// Copyright © 2026 Hemal Modi. All rights reserved.

import SwiftUI

struct EngineSettings: View {
    @AppStorage(Engine.preference) private var engine = Engine.onDevice

    var body: some View {
        Form {
            Section {
                ForEach(Engine.allCases) { item in
                    Button { engine = item } label: {
                        HStack(spacing:12) {
                            VStack(alignment:.leading,spacing:3) {
                                Text(item.name).foregroundStyle(.primary)
                                Text(item.summary).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if engine == item { Image(systemName:"checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
                        }.contentShape(Rectangle())
                    }
                    .tint(.primary)
                    .disabled(item == .appleCloud && !Engine.cloudAllowed)
                    .accessibilityAddTraits(engine == item ? .isSelected : [])
                }
            } footer: {
                Text("Applies to your next session. Except with ChatGPT voice, your speech is turned into text on this iPhone.")
            }
            if engine.usesKey { ProviderSettings(engine:engine).id(engine) }
            else if let problem = engine.problem {
                Section { Label(problem,systemImage:"exclamationmark.triangle").font(.subheadline) }
            }
        }
        .skydivePage()
        .navigationTitle("Model")
    }
}

private struct ProviderSettings: View {
    let engine: Engine
    @AppStorage private var model: String
    @AppStorage("engine.custom.url") private var address = ""
    @AppStorage(Engine.screenshotPreference) private var screenshots = false
    @State private var key = ""
    @State private var saved = false
    @State private var models: [String] = []
    @State private var loading = false
    @State private var problem = ""

    init(engine: Engine) {
        self.engine = engine
        _model = AppStorage(wrappedValue:"",engine.modelPreference)
    }

    var body: some View {
        Section {
            if engine == .custom {
                TextField("https://example.com/v1",text:$address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if saved {
                HStack {
                    Label("API key saved",systemImage:"key")
                    Spacer()
                    Button("Remove",role:.destructive) { engine.save(key:""); saved = false; models = [] }
                }
            } else {
                SecureField(engine == .custom ? "API key (optional)" : "API key",text:$key).onSubmit(save)
                Button("Save key",action:save).disabled(key.trimmingCharacters(in:.whitespaces).isEmpty)
            }
            if !models.isEmpty {
                Picker("Model",selection:$model) {
                    if !models.contains(model) { Text(model.isEmpty ? "Choose" : model).tag(model) }
                    ForEach(models,id:\.self) { Text($0).tag($0) }
                }.pickerStyle(.navigationLink)
            } else {
                TextField("Model name",text:$model).textInputAutocapitalization(.never).autocorrectionDisabled()
                if saved || engine == .custom {
                    Button { Task { await load() } } label: {
                        HStack { Text("Show available models"); Spacer(); if loading { ProgressView() } }
                    }.disabled(loading)
                }
            }
            if !problem.isEmpty { Text(problem).font(.subheadline).foregroundStyle(.red) }
        } header: { Text(engine.name) } footer: {
            Text("Your key is stored in this iPhone’s Keychain and sent only to \(engine == .custom ? "this server" : engine.name).")
        }
        .task { saved = engine.key != nil; if saved { await load() } }
        Section {
            Toggle("Also send screenshots",isOn:$screenshots)
        } footer: {
            Text("When off, only your request and the text on screen are sent. Long numbers, amounts and email addresses are hidden, but names and message text aren’t. Turn this on if the model needs to find icons that have no text.")
        }
    }

    private func save() {
        guard !key.trimmingCharacters(in:.whitespaces).isEmpty else { return }
        guard engine.save(key:key) else { problem = "Couldn’t save the key. Unlock your iPhone and try again."; return }
        key = ""; saved = true
        Task { await load() }
    }

    private func load() async {
        loading = true; problem = ""
        defer { loading = false }
        do { models = try await Engine.models(for:engine) }
        catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
}

extension Engine {
    static func models(for engine: Engine) async throws -> [String] { try await RemotePlanner.models(engine) }
}
