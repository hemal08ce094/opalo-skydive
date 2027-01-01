// Copyright © 2027 Hemal Modi. All rights reserved.

import Foundation
import MetricKit
import UIKit

/// Anonymous counts that show where testers get stuck. Only the fixed words and numbers below are sent:
/// never a request, a reply, an app’s name, a contact, screen text or a picture.
/// Builds without a key in Config/Local.xcconfig send nothing.
@MainActor final class UsageStats: NSObject {
    static let shared = UsageStats()
    static let preference = "stats.share"
    nonisolated static let words: Set<String> = ["app_opened","setup_step","session_failed","session_started","session_ended","request_ended","crash","hang"]

    private let key = Bundle.main.object(forInfoDictionaryKey:"OpaloStatsKey") as? String ?? ""
    private let file = URL.cachesDirectory.appending(path:"stats.json")
    private var waiting: [Event] = []
    private var sending: Task<Void,Never>?

    struct Event: Codable, Sendable {
        let event: String, timestamp: String
        var properties: [String:Value]
        let uuid: String
    }
    enum Value: Codable, Sendable, Equatable {
        case text(String), number(Int), flag(Bool)
        func encode(to encoder: Encoder) throws {
            var box = encoder.singleValueContainer()
            switch self { case .text(let v): try box.encode(v); case .number(let v): try box.encode(v); case .flag(let v): try box.encode(v) }
        }
        init(from decoder: Decoder) throws {
            let box = try decoder.singleValueContainer()
            if let v = try? box.decode(Bool.self) { self = .flag(v) } else if let v = try? box.decode(Int.self) { self = .number(v) } else { self = .text(try box.decode(String.self)) }
        }
    }

    static var isOn: Bool { UserDefaults.standard.object(forKey:preference) as? Bool ?? true }
    private var canSend: Bool {
        #if DEBUG
        guard UserDefaults.standard.bool(forKey:"statsTest") else { return false }
        #endif
        return Self.isOn && key.hasPrefix("phc_")
    }

    func begin() {
        if let data = try? Data(contentsOf:file), let kept = try? JSONDecoder().decode([Event].self,from:data) { waiting = kept }
        RunLog.shared.onEnd = { [weak self] in self?.ended($0) }
        MXMetricManager.shared.add(self)
    }

    /// Switching this off also deletes what hasn’t been sent, and the random number that groups one install’s events.
    func changed() {
        guard !Self.isOn else { return }
        sending?.cancel(); sending = nil
        waiting = []
        try? FileManager.default.removeItem(at:file)
        UserDefaults.standard.removeObject(forKey:"stats.install")
    }

    func count(_ event: String, _ details: [String:Value] = [:]) {
        guard canSend, Self.words.contains(event) else { return }
        var properties = details
        for (name,value) in Self.common { properties[name] = value }
        properties["distinct_id"] = .text(install)
        waiting.append(Event(event:event,timestamp:Date().formatted(.iso8601),properties:properties,uuid:UUID().uuidString))
        if waiting.count > 200 { waiting.removeFirst(waiting.count-200) }
        keep()
        send()
    }

    private var install: String {
        if let id = UserDefaults.standard.string(forKey:"stats.install") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id,forKey:"stats.install")
        return id
    }

    private static let common: [String:Value] = {
        var system = utsname(); uname(&system)
        let model = withUnsafeBytes(of:&system.machine) { String(decoding:$0.prefix { $0 != 0 },as:UTF8.self) }
        let info = Bundle.main.infoDictionary ?? [:]
        #if DEBUG
        let environment = "debug"
        #else
        let environment = Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? "testflight" : "release"
        #endif
        return ["app":.text("opalo"),"environment":.text(environment),"device":.text(model),"os":.text(UIDevice.current.systemVersion),
                "version":.text(info["CFBundleShortVersionString"] as? String ?? ""),"build":.text(info["CFBundleVersion"] as? String ?? ""),
                "language":.text(Locale.current.language.languageCode?.identifier ?? ""),
                // No profile, no place, no address.
                "$process_person_profile":.flag(false),"$geoip_disable":.flag(true),"$ip":.text("0.0.0.0")]
    }()

    private func keep() { if let data = try? JSONEncoder().encode(waiting) { try? data.write(to:file,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication]) } }

    private func send() {
        guard sending == nil else { return }
        sending = Task {
            defer { sending = nil }
            try? await Task.sleep(for:.seconds(3))
            while canSend, !waiting.isEmpty, !Task.isCancelled {
                let batch = Array(waiting.prefix(50))
                struct Body: Encodable { let api_key: String, batch: [Event] }
                var request = URLRequest(url:URL(string:"https://us.i.posthog.com/batch/")!,timeoutInterval:20)
                request.httpMethod = "POST"
                request.setValue("application/json",forHTTPHeaderField:"Content-Type")
                request.httpBody = try? JSONEncoder().encode(Body(api_key:key,batch:batch))
                guard let (_,answer) = try? await URLSession.shared.data(for:request), let code = (answer as? HTTPURLResponse)?.statusCode, code < 500, code != 429, !Task.isCancelled else { return }
                let done = Set(batch.map(\.uuid))
                waiting.removeAll { done.contains($0.uuid) }
                keep()
            }
        }
    }

    // MARK: What is counted

    private func ended(_ run: Run) {
        let steps = run.steps
        count("request_ended",["engine":.text(Engine.current.rawValue),"outcome":.text(run.outcome.rawValue),"why":.text(Self.reason(run)),
            "steps":.number(steps.count),"failed":.number(steps.filter { $0.state == .failed }.count),"unchanged":.number(steps.filter { $0.state == .unchanged }.count),
            "seconds":.number(Int(Date().timeIntervalSince(run.date)))])
    }

    /// One of these fixed words, found by how Opalo’s own sentence starts. The sentence itself is never sent.
    static func reason(_ run: Run) -> String {
        let known = [("I tried several ways","gave_up"),("This is taking a while","too_long"),("I couldn’t see","no_screen"),("I couldn’t open","app_didnt_open"),
            ("I can’t find","not_found"),("I couldn’t find","not_found"),("I looked through","not_found"),("I couldn’t do that","phone_refused"),("I’m going in circles","going_in_circles"),
            ("I’m still waiting for your Face ID","sign_in"),("iOS is asking","ios_permission"),("There’s a permission","ios_permission"),("Which one","which_one"),("Stopped before","interrupted")]
        if let word = known.first(where:{ run.message.hasPrefix($0.0) })?.1 { return word }
        switch run.outcome { case .needsYou: return "question"; case .stopped: return "error"; default: return "none" }
    }

    func ended(_ report: GlideReport, _ engine: Engine) {
        var details: [String:Value] = ["engine":.text(engine.rawValue),"end":.text(report.end?.rawValue ?? "unknown"),"seconds":.number(report.durationMs/1000),
            "connected":.flag(report.connectionMs != nil),"stalls":.number(report.stalls),"accepted":.number(report.accepted),"declined":.number(report.declined)]
        if let code = report.serviceCode { details["service_error"] = .text(code) }
        if let ms = report.connectionMs { details["connection_ms"] = .number(ms) }
        if let ms = report.phoneSetupMs { details["setup_ms"] = .number(ms) }
        if let heard = report.performance?.microphoneSignal { details["microphone"] = .flag(heard) }
        count("session_ended",details)
    }
}

extension UsageStats: MXMetricManagerSubscriber {
    /// Apple’s crash reports, cut down to what kind of crash it was.
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let crashes = payloads.flatMap { $0.crashDiagnostics ?? [] }.map { crash -> [String:Value] in
            ["signal":.number(crash.signal?.intValue ?? 0),"type":.number(crash.exceptionType?.intValue ?? 0),"code":.number(crash.exceptionCode?.intValue ?? 0),"crashed_build":.text(crash.metaData.applicationBuildVersion)]
        }
        let hangs = payloads.reduce(0) { $0+($1.hangDiagnostics?.count ?? 0) }
        Task { @MainActor in
            crashes.forEach { self.count("crash",$0) }
            if hangs > 0 { self.count("hang",["times":.number(hangs)]) }
        }
    }
}
