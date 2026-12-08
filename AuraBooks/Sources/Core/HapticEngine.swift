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

// MARK: - CoreHaptics + UIKit Fallback Engine

@MainActor
final class HapticEngine: ObservableObject {
    static let shared = HapticEngine()

    @AppStorage("aura_haptics_enabled") var isEnabled: Bool = true
    @AppStorage("aura_haptics_intensity") var intensity: Double = 0.85

    private var chEngine: CHHapticEngine?
    private let supportsCoreHaptics: Bool

    private let lightGen = UIImpactFeedbackGenerator(style: .light)
    private let softGen = UIImpactFeedbackGenerator(style: .soft)
    private let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private let rigidGen = UIImpactFeedbackGenerator(style: .rigid)
    private let selectionGen = UISelectionFeedbackGenerator()
    private let notificationGen = UINotificationFeedbackGenerator()

    private init() {
        self.supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        prepareEngine()
    }

    func prepareEngine() {
        lightGen.prepare()
        softGen.prepare()
        mediumGen.prepare()
        rigidGen.prepare()
        selectionGen.prepare()
        notificationGen.prepare()

        guard supportsCoreHaptics else { return }

        if chEngine == nil {
            do {
                let engine = try CHHapticEngine()
                engine.playsHapticsOnly = true
                engine.isAutoShutdownEnabled = true
                engine.stoppedHandler = { [weak self] _ in
                    Task { @MainActor in
                        self?.chEngine = nil
                    }
                }
                engine.resetHandler = { [weak self] in
                    Task { @MainActor in
                        try? self?.chEngine?.start()
                    }
                }
                try engine.start()
                chEngine = engine
            } catch {
                chEngine = nil
            }
        } else {
            try? chEngine?.start()
        }
    }

    func play(_ waveform: HapticWaveform) {
        guard isEnabled else { return }
        let master = Float(min(max(intensity, 0.25), 1.0))

        if supportsCoreHaptics, playCoreHaptic(waveform, masterIntensity: master) {
            return
        }
        playFallbackUIKit(waveform, masterIntensity: CGFloat(master))
    }

    private func playCoreHaptic(_ waveform: HapticWaveform, masterIntensity: Float) -> Bool {
        if chEngine == nil {
            prepareEngine()
        }
        guard let engine = chEngine else { return false }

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

// MARK: - Interactive Liquid Glass Button Style

struct LiquidGlassButtonStyle: ButtonStyle {
    var haptic: HapticWaveform = .glassTap
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .brightness(configuration.isPressed ? 0.05 : 0.0)
            .animation(.spring(response: 0.26, dampingFraction: 0.74), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { isPressed in
                if isPressed {
                    HapticEngine.shared.play(haptic)
                }
            }
    }
}
