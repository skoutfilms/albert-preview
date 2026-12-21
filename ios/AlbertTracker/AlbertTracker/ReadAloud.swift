import AVFoundation
import AlbertCore
import Speech
import SwiftUI

// Voice, on this iPhone only. ALBERT speaks exactly what an answer shows, in
// the best voice installed, at a calm pace with a pause between facts. It
// listens only when the person holds the mic, with on-device recognition.

enum VoicePrefs {
    /// A voice identifier, or "" for the best one installed.
    static let identifier = "voice.identifier"
    /// "calm" (default) or "natural".
    static let pace = "voice.pace"
}

enum VoiceCatalog {
    /// English voices a person would choose: no novelty voices.
    static func english() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { v in
            v.language.hasPrefix("en") && !v.voiceTraits.contains(.isNoveltyVoice)
        }
    }

    static func rank(_ q: AVSpeechSynthesisVoiceQuality) -> Int {
        switch q {
        case .premium: 3
        case .enhanced: 2
        default: 1
        }
    }

    /// Premium, then Enhanced, then the default; the person's own region first.
    static func best() -> AVSpeechSynthesisVoice? {
        let region = Locale.current.identifier.replacingOccurrences(of: "_", with: "-")
        return english().filter { !$0.voiceTraits.contains(.isPersonalVoice) }.max { a, b in
            let ra = (rank(a.quality), a.language == region ? 1 : 0), rb = (rank(b.quality), b.language == region ? 1 : 0)
            return ra < rb
        } ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    /// The person's choice if it is still installed, otherwise the best.
    static func chosen() -> AVSpeechSynthesisVoice? {
        let id = UserDefaults.standard.string(forKey: VoicePrefs.identifier) ?? ""
        if !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        return best()
    }

    static func qualityName(_ v: AVSpeechSynthesisVoice) -> String {
        if v.voiceTraits.contains(.isPersonalVoice) { return "Personal Voice" }
        switch v.quality {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        default: return "Default"
        }
    }
}

@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()
    @Published private(set) var speaking: String?
    private var remaining = 0
    /// When the last answer was asked to be spoken, to measure how soon speech began.
    private var requestedAt: Date?
    /// Seconds from asking to the first word, for the latency notes.
    @Published private(set) var lastStartDelay: TimeInterval?

    override init() { super.init(); synth.delegate = self }

    /// Speaks sentences one by one with a short pause after each, so a value,
    /// its date and its source land as separate facts.
    func toggle(_ sentences: [String], key: String? = nil, voice chosen: AVSpeechSynthesisVoice? = nil) {
        let id = key ?? sentences.joined(separator: " ")
        if speaking == id { stop(); return }
        speak(sentences, key: id, voice: chosen)
    }

    /// Starts speaking (never stops): for an answer read out on arrival.
    func speak(_ sentences: [String], key: String? = nil, voice chosen: AVSpeechSynthesisVoice? = nil) {
        let id = key ?? sentences.joined(separator: " ")
        if speaking == id { return }
        synth.stopSpeaking(at: .immediate)
        requestedAt = Date()
        // Switching the audio session is slow; only when listening changed it.
        let session = AVAudioSession.sharedInstance()
        if session.category != .playback || session.mode != .spokenAudio {
            try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        }
        let voice = chosen ?? VoiceCatalog.chosen()
        let calm = (UserDefaults.standard.string(forKey: VoicePrefs.pace) ?? "calm") == "calm"
        remaining = sentences.count
        speaking = id
        for (i, s) in sentences.enumerated() {
            let u = AVSpeechUtterance(string: s)
            u.voice = voice
            // Unhurried: a little slower and lower than default, never theatrical.
            u.rate = AVSpeechUtteranceDefaultSpeechRate * (calm ? 0.9 : 1.0)
            u.pitchMultiplier = calm ? 0.95 : 1.0
            u.preUtteranceDelay = 0
            u.postUtteranceDelay = i.isMultiple(of: 2) ? 0.18 : 0.42
            synth.speak(u)
        }
    }

    func stop() { synth.stopSpeaking(at: .immediate); speaking = nil; remaining = 0 }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart u: AVSpeechUtterance) {
        Task { @MainActor in
            guard let t = self.requestedAt else { return }
            self.requestedAt = nil
            self.lastStartDelay = Date().timeIntervalSince(t)
            #if DEBUG
            print("ALBERT timing: speech began \(Int(self.lastStartDelay! * 1000)) ms after the answer")
            #endif
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            self.remaining -= 1
            if self.remaining <= 0 { self.speaking = nil }
        }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in self.speaking = nil; self.remaining = 0 }
    }
}

struct ReadAloudButton: View {
    let sentences: [String]
    @ObservedObject private var speaker = Speaker.shared

    var body: some View {
        let on = speaker.speaking == sentences.joined(separator: " ")
        Button { speaker.toggle(sentences) } label: {
            Label(on ? "Stop" : "Read aloud", systemImage: on ? "stop.fill" : "speaker.wave.2")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Theme.accent)
        .accessibilityHint(on ? "Stops reading" : "Reads this answer aloud")
        .onDisappear { if on { speaker.stop() } }
    }
}

// MARK: - Choosing a voice

struct VoicePickerView: View {
    @AppStorage(VoicePrefs.identifier) private var chosenID = ""
    @AppStorage(VoicePrefs.pace) private var pace = "calm"
    @ObservedObject private var speaker = Speaker.shared
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var personalStatus = AVSpeechSynthesizer.personalVoiceAuthorizationStatus

    private static let sample = ["Your most recent weight is 199.2 pounds.", "Recorded on November 22, 2026, entered by hand."]

    var body: some View {
        List {
            Section {
                row(title: "Best on this iPhone", detail: VoiceCatalog.best().map { "\($0.name) · \(VoiceCatalog.qualityName($0))" } ?? "",
                    id: "")
                Picker("Pace", selection: $pace) {
                    Text("Calm").tag("calm")
                    Text("Natural").tag("natural")
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("“Best” picks a Premium voice if one is installed, then Enhanced. Tap ▶︎ to hear a sample.")
            }
            ForEach(["Premium", "Enhanced", "Default"], id: \.self) { q in
                let list = voices.filter { VoiceCatalog.qualityName($0) == q }
                if !list.isEmpty {
                    Section(q) { ForEach(list, id: \.identifier) { v in row(title: v.name, detail: regionName(v), id: v.identifier) } }
                }
            }
            Section {
                let personal = voices.filter { $0.voiceTraits.contains(.isPersonalVoice) }
                ForEach(personal, id: \.identifier) { v in row(title: v.name, detail: "Your Personal Voice", id: v.identifier) }
                if personalStatus != .authorized {
                    Button("Use my Personal Voice") {
                        AVSpeechSynthesizer.requestPersonalVoiceAuthorization { status in
                            Task { @MainActor in personalStatus = status; load() }
                        }
                    }
                } else if personal.isEmpty {
                    Text("No Personal Voice on this iPhone yet. You can create one in Settings › Accessibility › Personal Voice.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Personal Voice")
            } footer: {
                Text("Your own voice, made and kept on your iPhone by iOS. ALBERT asks permission first and never sends it anywhere.")
            }
            Section {
                Text("For a richer voice, download a free Premium or Enhanced voice: iPhone Settings › Accessibility › Spoken Content (or Read & Speak) › Voices › English. It appears here once downloaded.")
                    .font(.subheadline)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } header: {
                Text("More voices")
            }
        }
        .albertList()
        .navigationTitle("Voice")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onDisappear { speaker.stop() }
    }

    private func load() {
        voices = VoiceCatalog.english().sorted { ($0.name, $0.language) < ($1.name, $1.language) }
        personalStatus = AVSpeechSynthesizer.personalVoiceAuthorizationStatus
    }

    private func regionName(_ v: AVSpeechSynthesisVoice) -> String {
        Locale.current.localizedString(forIdentifier: v.language) ?? v.language
    }

    private func row(title: String, detail: String, id: String) -> some View {
        HStack(spacing: 12) {
            Button {
                chosenID = id
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).foregroundStyle(.primary)
                        if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if chosenID == id { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(chosenID == id ? .isSelected : [])
            Button {
                // A sample never changes the choice.
                speaker.toggle(Self.sample, key: "sample|\(id)",
                               voice: id.isEmpty ? VoiceCatalog.best() : AVSpeechSynthesisVoice(identifier: id))
            } label: {
                Image(systemName: speaker.speaking == "sample|\(id)" ? "stop.circle" : "play.circle").font(.title3)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.accent)
            .accessibilityLabel("Play a sample of \(title)")
        }
    }
}

// MARK: - Listening (push to talk)

/// Turns speech into the same question text the keyboard would type. Uses
/// on-device recognition only; if this iPhone can't do that for the
/// language, it says so instead of sending audio anywhere.
@MainActor
final class Listener: ObservableObject {
    enum State: Equatable { case idle, listening, denied, unavailable, failed(String) }
    @Published var state: State = .idle
    @Published var transcript = ""

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silence: Task<Void, Never>?

    func toggle() { state == .listening ? finish() : start() }

    func start() {
        transcript = ""
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else { self.state = .denied; return }
                AVAudioApplication.requestRecordPermission { ok in
                    Task { @MainActor in ok ? self.begin() : (self.state = .denied) }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else { state = .unavailable; return }
        Speaker.shared.stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.requiresOnDeviceRecognition = true
            req.shouldReportPartialResults = true
            request = req
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in req.append(buffer) }
            engine.prepare()
            try engine.start()
            state = .listening
            task = recognizer.recognitionTask(with: req) { result, error in
                Task { @MainActor in
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                        self.armSilenceTimer()
                        if result.isFinal { self.finish() }
                    } else if error != nil, self.state == .listening {
                        self.finish()
                    }
                }
            }
            armSilenceTimer(seconds: 6)
        } catch {
            cleanUp()
            state = .failed("The microphone couldn't start. Try again, or use the keyboard's mic.")
        }
    }

    /// Stops after a short silence, so a question doesn't need a second tap.
    private func armSilenceTimer(seconds: Double = 1.2) {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.finish() }
        }
    }

    func finish() {
        guard state == .listening else { return }
        request?.endAudio()
        cleanUp()
        state = .idle
    }

    private func cleanUp() {
        silence?.cancel()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        task?.cancel(); task = nil; request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// A calm bar while ALBERT listens: what it has heard so far, and Stop.
struct ListeningBar: View {
    @ObservedObject var listener: Listener
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.title3).foregroundStyle(Theme.accent)
                .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Listening…").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(listener.transcript.isEmpty ? "Ask about your record" : listener.transcript)
                    .font(.subheadline).lineLimit(2)
            }
            Spacer()
            Button("Done") { listener.finish() }.sheetPrimaryAction()
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.bar)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Listening. \(listener.transcript)")
    }
}
