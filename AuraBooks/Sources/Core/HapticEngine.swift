import SwiftUI
import UIKit
import CoreHaptics

// MARK: - Curated Haptic Waveforms

enum HapticWaveform: String, CaseIterable, Identifiable {
    case glassTap
    case softTick
    case pillSwitch
    case searchLaunch
    case downloadStart
    case downloadComplete
    case errorPulse

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .glassTap: return "清脆玻璃"
        case .softTick: return "微距轻触"
        case .pillSwitch: return "胶囊切换"
        case .searchLaunch: return "检索脉冲"
        case .downloadStart: return "入库启程"
        case .downloadComplete: return "完成和弦"
        case .errorPulse: return "异常警示"
        }
    }

    var subtitle: String {
        switch self {
        case .glassTap: return "高频瞬态敲击"
        case .softTick: return "轻柔阻尼触感"
        case .pillSwitch: return "双脉冲精密拨动"
        case .searchLaunch: return "渐强锁定反馈"
        case .downloadStart: return "启程双击律动"
        case .downloadComplete: return "三音阶上升和弦"
        case .errorPulse: return "低频双顿提醒"
        }
    }
}

// MARK: - Off-Main-Thread CoreHaptics Worker

private final class CoreHapticsWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.aurabooks.haptics", qos: .userInteractive)
    private var engine: CHHapticEngine?
    private let supportsHaptics: Bool

    init() {
        self.supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    }

    func prepareAsync() {
        guard supportsHaptics else { return }
        queue.async { [weak self] in
            self?.ensureEngineStarted()
        }
    }

    func playAsync(_ waveform: HapticWaveform, masterIntensity: Float, fallback: @escaping @Sendable () -> Void) {
        guard supportsHaptics else {
            DispatchQueue.main.async { fallback() }
            return
        }
        queue.async { [weak self] in
            guard let self, self.playNow(waveform, masterIntensity: masterIntensity) else {
                DispatchQueue.main.async { fallback() }
                return
            }
        }
    }

    private func ensureEngineStarted() {
        if engine == nil {
            do {
                let ch = try CHHapticEngine()
                ch.playsHapticsOnly = true
                ch.isAutoShutdownEnabled = true
                ch.stoppedHandler = { [weak self] _ in
                    self?.queue.async {
                        self?.engine = nil
                    }
                }
                ch.resetHandler = { [weak self] in
                    self?.queue.async {
                        try? self?.engine?.start()
                    }
                }
                try ch.start()
                engine = ch
            } catch {
                engine = nil
            }
        } else {
            try? engine?.start()
        }
    }

    private func playNow(_ waveform: HapticWaveform, masterIntensity: Float) -> Bool {
        ensureEngineStarted()
        guard let engine else { return false }

        let events: [CHHapticEvent]
        switch waveform {
        case .glassTap:
            events = [
                transient(at: 0, intensity: 0.68 * masterIntensity, sharpness: 0.92)
            ]
        case .softTick:
            events = [
                transient(at: 0, intensity: 0.40 * masterIntensity, sharpness: 0.70)
            ]
        case .pillSwitch:
            events = [
                transient(at: 0, intensity: 0.50 * masterIntensity, sharpness: 0.88),
                transient(at: 0.038, intensity: 0.28 * masterIntensity, sharpness: 0.96)
            ]
        case .searchLaunch:
            events = [
                continuous(at: 0, duration: 0.07, intensity: 0.34 * masterIntensity, sharpness: 0.45),
                transient(at: 0.075, intensity: 0.82 * masterIntensity, sharpness: 0.90)
            ]
        case .downloadStart:
            events = [
                transient(at: 0, intensity: 0.55 * masterIntensity, sharpness: 0.82),
                transient(at: 0.06, intensity: 0.62 * masterIntensity, sharpness: 0.48)
            ]
        case .downloadComplete:
            events = [
                transient(at: 0, intensity: 0.48 * masterIntensity, sharpness: 0.55),
                transient(at: 0.075, intensity: 0.68 * masterIntensity, sharpness: 0.78),
                transient(at: 0.16, intensity: 0.92 * masterIntensity, sharpness: 0.95)
            ]
        case .errorPulse:
            events = [
                transient(at: 0, intensity: 0.75 * masterIntensity, sharpness: 0.22),
                transient(at: 0.11, intensity: 0.60 * masterIntensity, sharpness: 0.20)
            ]
        }

        do {
            try engine.start()
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
    }

    private func transient(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: min(max(intensity, 0.05), 1.0)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: min(max(sharpness, 0.05), 1.0))
            ],
            relativeTime: time
        )
    }

    private func continuous(at time: TimeInterval, duration: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: min(max(intensity, 0.05), 1.0)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: min(max(sharpness, 0.05), 1.0))
            ],
            relativeTime: time,
            duration: duration
        )
    }
}

// MARK: - MainActor Haptic Facade

@MainActor
final class HapticEngine: ObservableObject {
    static let shared = HapticEngine()

    @AppStorage("aura_haptics_enabled") var isEnabled: Bool = true
    @AppStorage("aura_haptics_intensity") var intensity: Double = 0.85

    private let worker = CoreHapticsWorker()
    private let lightGen = UIImpactFeedbackGenerator(style: .light)
    private let softGen = UIImpactFeedbackGenerator(style: .soft)
    private let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
    private let selectionGen = UISelectionFeedbackGenerator()
    private let notificationGen = UINotificationFeedbackGenerator()

    private init() {
        prepareEngine()
    }

    func prepareEngine() {
        worker.prepareAsync()
        lightGen.prepare()
        softGen.prepare()
        selectionGen.prepare()
    }

    func play(_ waveform: HapticWaveform) {
        guard isEnabled else { return }
        let master = Float(min(max(intensity, 0.25), 1.0))
        worker.playAsync(waveform, masterIntensity: master) {
            Task { @MainActor in
                HapticEngine.shared.playFallbackUIKit(waveform, masterIntensity: CGFloat(master))
            }
        }
    }

    private func playFallbackUIKit(_ waveform: HapticWaveform, masterIntensity: CGFloat) {
        switch waveform {
        case .glassTap:
            rigidGen.impactOccurred(intensity: 0.7 * masterIntensity)
            rigidGen.prepare()
        case .softTick:
            softGen.impactOccurred(intensity: 0.55 * masterIntensity)
            softGen.prepare()
        case .pillSwitch:
            selectionGen.selectionChanged()
            selectionGen.prepare()
        case .searchLaunch:
            mediumGen.impactOccurred(intensity: 0.85 * masterIntensity)
            mediumGen.prepare()
        case .downloadStart:
            lightGen.impactOccurred(intensity: 0.75 * masterIntensity)
            lightGen.prepare()
        case .downloadComplete:
            notificationGen.notificationOccurred(.success)
            notificationGen.prepare()
        case .errorPulse:
            notificationGen.notificationOccurred(.error)
            notificationGen.prepare()
        }
    }
}

// MARK: - Scroll-Safe Lightweight Button Style

struct LiquidGlassButtonStyle: ButtonStyle {
    var haptic: HapticWaveform = .glassTap
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
