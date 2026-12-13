import Foundation
import AVFoundation
import SwiftUI

@MainActor
final class TTSManager: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = TTSManager()

    @Published var isSpeaking: Bool = false
    @Published var isPaused: Bool = false
    @Published var currentSentence: String = ""
    @Published var currentSentenceIndex: Int = 0
    @Published var totalSentences: Int = 0
    @Published var sleepMinutesRemaining: Int?

    @AppStorage("aura_tts_speed") var speedMultiplier: Double = 1.0
    @AppStorage("aura_tts_voice_id") var selectedVoiceIdentifier: String = ""

    private let synthesizer = AVSpeechSynthesizer()
    private var sentences: [String] = []
    private var activeUtterance: AVSpeechUtterance?
    private var onSentenceChanged: ((String) -> Void)?
    private var onChapterCompleted: (() -> Void)?
    private var sleepTimer: Timer?
    private var stopAfterCurrentChapter: Bool = false

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    func availableChineseVoices() -> [AVSpeechSynthesisVoice] {
        let all = AVSpeechSynthesisVoice.speechVoices()
        let zh = all.filter { $0.language.lowercased().hasPrefix("zh") }
        return zh.isEmpty ? all.prefix(6).map { $0 } : zh
    }

    func startSpeaking(
        chapterText: String,
        onSentenceChange: @escaping (String) -> Void,
        onChapterFinished: @escaping () -> Void
    ) {
        let parsed = Self.splitSentences(chapterText)
        guard !parsed.isEmpty else {
            stop()
            return
        }

        configureAudioSession()

        self.onSentenceChanged = onSentenceChange
        self.onChapterCompleted = onChapterFinished
        self.sentences = parsed
        self.totalSentences = parsed.count
        self.currentSentenceIndex = 0
        self.isSpeaking = true
        self.isPaused = false

        speakCurrentSentence()
    }

    func pauseOrResume() {
        guard isSpeaking else { return }
        if isPaused {
            synthesizer.continueSpeaking()
            isPaused = false
        } else {
            synthesizer.pauseSpeaking(at: .word)
            isPaused = true
        }
        HapticEngine.shared.play(.pillSwitch)
    }

    func nextSentence() {
        guard isSpeaking, currentSentenceIndex + 1 < sentences.count else { return }
        currentSentenceIndex += 1
        isPaused = false
        speakCurrentSentence()
        HapticEngine.shared.play(.softTick)
    }

    func previousSentence() {
        guard isSpeaking, currentSentenceIndex > 0 else { return }
        currentSentenceIndex -= 1
        isPaused = false
        speakCurrentSentence()
        HapticEngine.shared.play(.softTick)
    }

    func updateSpeed(_ newSpeed: Double) {
        speedMultiplier = min(max(newSpeed, 0.75), 2.0)
        if isSpeaking && !isPaused {
            speakCurrentSentence()
        }
    }

    func setSleepTimer(minutes: Int?) {
        sleepTimer?.invalidate()
        sleepTimer = nil
        stopAfterCurrentChapter = false
        sleepMinutesRemaining = minutes

        guard let minutes, minutes > 0 else { return }
        sleepTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if let rem = self.sleepMinutesRemaining {
                    if rem <= 1 {
                        self.stop()
                    } else {
                        self.sleepMinutesRemaining = rem - 1
                    }
                }
            }
        }
    }

    func setStopAfterChapter() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepMinutesRemaining = nil
        stopAfterCurrentChapter = true
    }

    var isStopAfterChapterEnabled: Bool {
        stopAfterCurrentChapter
    }

    func stop() {
        activeUtterance = nil
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
        isPaused = false
        currentSentence = ""
        currentSentenceIndex = 0
        totalSentences = 0
        sentences = []
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepMinutesRemaining = nil
        stopAfterCurrentChapter = false
        onSentenceChanged?("")
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            // Audio session fallback is handled gracefully by AVSpeechSynthesizer
        }
    }

    private func speakCurrentSentence() {
        guard sentences.indices.contains(currentSentenceIndex) else {
            finishChapter()
            return
        }

        let sentence = sentences[currentSentenceIndex]
        currentSentence = sentence
        onSentenceChanged?(sentence)

        activeUtterance = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        let utterance = AVSpeechUtterance(string: sentence)
        if !selectedVoiceIdentifier.isEmpty,
           let customVoice = AVSpeechSynthesisVoice(identifier: selectedVoiceIdentifier) {
            utterance.voice = customVoice
        } else if let zhVoice = AVSpeechSynthesisVoice(language: "zh-CN") {
            utterance.voice = zhVoice
        }

        // Map 0.75x - 2.0x cleanly into AVSpeechUtterance rate range
        let clamped = Float(min(max(speedMultiplier, 0.75), 2.0))
        utterance.rate = min(max(0.38 + (clamped - 0.75) * 0.24, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        utterance.pitchMultiplier = 1.0
        utterance.postUtteranceDelay = 0.12

        activeUtterance = utterance
        synthesizer.speak(utterance)
    }

    private func finishChapter() {
        if stopAfterCurrentChapter {
            stop()
            return
        }
        onChapterCompleted?()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.isSpeaking, !self.isPaused, self.activeUtterance === utterance else { return }
            if self.currentSentenceIndex + 1 < self.sentences.count {
                self.currentSentenceIndex += 1
                self.speakCurrentSentence()
            } else {
                self.finishChapter()
            }
        }
    }

    private static func splitSentences(_ raw: String) -> [String] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: .newlines)
        var out: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            var buffer = ""
            for ch in trimmed {
                buffer.append(ch)
                if "。！？；!?;".contains(ch) && buffer.count >= 6 {
                    out.append(buffer.trimmingCharacters(in: .whitespaces))
                    buffer = ""
                } else if buffer.count >= 95 && "，,、".contains(ch) {
                    out.append(buffer.trimmingCharacters(in: .whitespaces))
                    buffer = ""
                }
            }
            let tail = buffer.trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty {
                out.append(tail)
            }
        }
        return out
    }
}
