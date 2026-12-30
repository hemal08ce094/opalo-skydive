// Copyright © 2026 Hemal Modi. All rights reserved.

import Accelerate
import AVFoundation
import Speech
import Synchronization

protocol LevelSource: AnyObject { var waveformSnapshot: UInt64 { get } }
extension SkydiveAudio: LevelSource {}

/// Turns speech into finished phrases on the iPhone. Audio is never saved or sent.
@MainActor final class LocalVoice: LevelSource {
    let phrases: AsyncStream<String>
    private let sink: AsyncStream<String>.Continuation
    private let engine = AVAudioEngine()
    private let levels = Mutex<UInt64>(0)
    private var analyzer: SpeechAnalyzer?
    private var pipe: Pipe?
    private var watch: Task<Void,Never>?
    private var tapped = false
    /// App names, so “Instagram” isn’t heard as ordinary words.
    var vocabulary = [String]()
    private var locale: Locale?

    nonisolated var waveformSnapshot: UInt64 { levels.withLock { $0 } }

    init() { (phrases,sink) = AsyncStream.makeStream(of:String.self,bufferingPolicy:.bufferingNewest(4)) }

    /// Downloads the speech model the first time a language is used.
    func prepare() async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo:.current) else {
            throw GlideError("On-device speech doesn’t support your iPhone’s language yet.")
        }
        self.locale = locale
        if let download = try await AssetInventory.assetInstallationRequest(supporting:[transcriber(locale)]) {
            try await download.downloadAndInstall()
        }
    }

    private func transcriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(locale:locale,transcriptionOptions:[],reportingOptions:[.volatileResults],attributeOptions:[])
    }

    func start() async throws {
        guard analyzer == nil, locale != nil else { return }
        let source = engine.inputNode.outputFormat(forBus:0)
        guard source.sampleRate > 0 else { throw GlideError("No microphone available.") }
        guard let pipe = try await open(source) else { return }
        engine.inputNode.installTap(onBus:0,bufferSize:1024,format:source,block:Self.tap(pipe) { [weak self] level in
            self?.levels.withLock { $0 = (($0 >> 32) &+ 1) << 32 | (($0 << 4) | level) & 0xfffff }
        })
        tapped = true
        engine.prepare()
        try engine.start()
    }

    func open(_ source: AVAudioFormat) async throws -> Pipe? {
        guard analyzer == nil, let locale,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:[transcriber(locale)]),
              let converter = AVAudioConverter(from:source,to:format) else {
            throw GlideError("On-device speech isn’t ready. Try again.")
        }
        let pipe = Pipe(converter:converter,format:format)
        self.pipe = pipe
        listen(locale,pipe)
        watch = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for:.milliseconds(60)) } catch { return }
                guard let self else { return }
                if pipe.phraseEnded { listen(locale,pipe) }
            }
        }
        return pipe
    }

    /// Each phrase gets its own analyzer, ended by silence. Finalizing one long
    /// session after every pause damages text that was already right.
    private func listen(_ locale: Locale, _ pipe: Pipe) {
        let module = transcriber(locale)
        let next = SpeechAnalyzer(modules:[module],options:.init(priority:.userInitiated,modelRetention:.processLifetime))
        analyzer = next
        let stream = pipe.redirect()
        let names = Array(vocabulary.prefix(80))
        let feeding = Task {
            let hints = AnalysisContext()
            hints.contextualStrings[.general] = names + ["type","type hello","tap","scroll down","scroll up","go home","open","Opalo","keep going"]
            try await next.setContext(hints)
            // The stream closes when the phrase ends, which lets this finish.
            if let last = try await next.analyzeSequence(stream) { try await next.finalizeAndFinish(through:last) }
            else { await next.cancelAndFinishNow() }
        }
        Task { [weak self] in
            var text = ""
            do {
                for try await result in module.results where result.isFinal { text += String(result.text.characters) }
                try await feeding.value
            } catch {
                if self?.analyzer === next { self?.sink.finish() }
                return
            }
            let phrase = text.trimmingCharacters(in:.alphanumerics.inverted)
            if !phrase.isEmpty, self?.analyzer != nil { self?.sink.yield(phrase) }
        }
    }

    func stop() {
        watch?.cancel(); watch = nil
        // Asking an engine that never started for its input can block on the audio system.
        if tapped { engine.stop(); engine.inputNode.removeTap(onBus:0); tapped = false }
        pipe?.close(); pipe = nil
        levels.withLock { $0 = 0 }
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }

    func finish() { stop(); sink.finish() }

    /// Converts on the audio thread. Only the destination changes between phrases.
    final class Pipe: @unchecked Sendable {
        private let converter: AVAudioConverter, format: AVAudioFormat
        private let input = Mutex<AsyncStream<AnalyzerInput>.Continuation?>(nil)
        private let speech = Mutex(Speech())
        private struct Speech { var floor: Float = 0.004, voiced = 0.0, quiet = 0.0, total = 0.0 }

        /// True after someone has spoken and then been quiet, or talked for 20 seconds.
        var phraseEnded: Bool { speech.withLock { $0.voiced >= 0.12 && ($0.quiet >= 0.75 || $0.total >= 20) } }

        private func measure(_ buffer: AVAudioPCMBuffer) {
            guard let samples = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            var level: Float = 0
            vDSP_rmsqv(samples[0],1,&level,vDSP_Length(buffer.frameLength))
            let seconds = Double(buffer.frameLength)/buffer.format.sampleRate
            speech.withLock {
                // Follow the room's background noise down quickly and up slowly.
                $0.floor = level < $0.floor ? max(0.0005,level) : min(0.03,$0.floor*Float(1+0.15*seconds))
                if level > max(0.003,$0.floor*3) { $0.voiced += seconds; $0.quiet = 0 } else { $0.quiet += seconds }
                if $0.voiced > 0 { $0.total += seconds }
            }
        }
        init(converter: AVAudioConverter, format: AVAudioFormat) { self.converter = converter; self.format = format }

        func redirect() -> AsyncStream<AnalyzerInput> {
            let (stream,next) = AsyncStream.makeStream(of:AnalyzerInput.self)
            speech.withLock { $0.voiced = 0; $0.quiet = 0; $0.total = 0 }
            input.withLock { $0?.finish(); $0 = next }
            return stream
        }
        func close() { input.withLock { $0?.finish(); $0 = nil } }
        func send(_ buffer: AVAudioPCMBuffer) {
            measure(buffer)
            let size = AVAudioFrameCount(Double(buffer.frameLength)*format.sampleRate/buffer.format.sampleRate) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:size) else { return }
            nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
            converter.convert(to:out,error:nil) { _,status in
                defer { pending = nil }
                status.pointee = pending == nil ? .noDataNow : .haveData
                return pending
            }
            if out.frameLength > 0 { _ = input.withLock { $0?.yield(AnalyzerInput(buffer:out)) } }
        }
    }

    nonisolated private static func tap(_ pipe: Pipe, _ level: @escaping @Sendable (UInt64) -> Void) -> AVAudioNodeTapBlock {
        { buffer,_ in
            if let samples = buffer.floatChannelData, buffer.frameLength > 0 {
                var power: Float = 0
                vDSP_rmsqv(samples[0],1,&power,vDSP_Length(buffer.frameLength))
                level(UInt64(min(8,max(0,(20*log10(max(power,1e-6))+60)/5))))
            }
            pipe.send(buffer)
        }
    }
}
