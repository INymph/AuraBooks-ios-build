import SwiftUI

// MARK: - Ambient Theme Palette

enum GlassAuraTheme: String, CaseIterable, Identifiable {
    case cyanFrost
    case auroraViolet
    case obsidianSilver
    case champagneGold

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cyanFrost: return "冰川青"
        case .auroraViolet: return "极光紫"
        case .obsidianSilver: return "曜石银"
        case .champagneGold: return "香槟金"
        }
    }

    var primaryColor: Color {
        switch self {
        case .cyanFrost: return Color(red: 0.43, green: 0.91, blue: 0.98)
        case .auroraViolet: return Color(red: 0.67, green: 0.55, blue: 0.99)
        case .obsidianSilver: return Color(red: 0.85, green: 0.89, blue: 0.95)
        case .champagneGold: return Color(red: 0.96, green: 0.80, blue: 0.52)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .cyanFrost: return Color(red: 0.36, green: 0.48, blue: 0.98)
        case .auroraViolet: return Color(red: 0.25, green: 0.78, blue: 0.96)
        case .obsidianSilver: return Color(red: 0.44, green: 0.54, blue: 0.68)
        case .champagneGold: return Color(red: 0.86, green: 0.56, blue: 0.42)
        }
    }

    var tertiaryColor: Color {
        switch self {
        case .cyanFrost: return Color(red: 0.14, green: 0.82, blue: 0.78)
        case .auroraViolet: return Color(red: 0.90, green: 0.42, blue: 0.76)
        case .obsidianSilver: return Color(red: 0.58, green: 0.65, blue: 0.75)
        case .champagneGold: return Color(red: 0.92, green: 0.72, blue: 0.45)
        }
    }
}

// MARK: - GPU-Cached Ambient Liquid Background

struct LiquidAmbientBackground: View {
    @AppStorage("aura_glass_theme") private var themeRaw: String = GlassAuraTheme.cyanFrost.rawValue

    private var theme: GlassAuraTheme {
        GlassAuraTheme(rawValue: themeRaw) ?? .cyanFrost
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.025, green: 0.032, blue: 0.065),
                    Color(red: 0.045, green: 0.058, blue: 0.115),
                    Color(red: 0.020, green: 0.025, blue: 0.052)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            GeometryReader { geo in
                ZStack {
                    RadialGradient(
                        colors: [
                            theme.primaryColor.opacity(0.24),
                            theme.primaryColor.opacity(0.05),
                            .clear
                        ],
                        center: UnitPoint(x: 0.18, y: 0.14),
                        startRadius: 8,
                        endRadius: geo.size.width * 0.78
                    )

                    RadialGradient(
                        colors: [
                            theme.secondaryColor.opacity(0.20),
                            theme.secondaryColor.opacity(0.04),
                            .clear
                        ],
                        center: UnitPoint(x: 0.86, y: 0.40),
                        startRadius: 8,
                        endRadius: geo.size.width * 0.72
                    )

                    RadialGradient(
                        colors: [
                            theme.tertiaryColor.opacity(0.14),
                            .clear
                        ],
                        center: UnitPoint(x: 0.28, y: 0.84),
                        startRadius: 8,
                        endRadius: geo.size.width * 0.66
                    )
                }
            }
        }
        .drawingGroup(opaque: true)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.45), value: themeRaw)
    }
}

// MARK: - Liquid Glass Surface Modifiers

struct LiquidGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 22
    var tint: Color = .white
    var tintOpacity: Double = 0.055
    var borderOpacity: Double = 0.34
    var shadowRadius: CGFloat = 14
    var interactive: Bool = false

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let glass: Glass = interactive
                ? .regular.tint(tint.opacity(tintOpacity * 2.1)).interactive()
                : .regular.tint(tint.opacity(tintOpacity * 1.8))
            content
                .glassEffect(
                    glass,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
        } else {
            fallbackGlass(content)
        }
        #else
        fallbackGlass(content)
        #endif
    }

    @ViewBuilder
    private func fallbackGlass(_ content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)

                    shape.fill(
                        LinearGradient(
                            colors: [
                                tint.opacity(tintOpacity + 0.055),
                                tint.opacity(tintOpacity * 0.35),
                                Color.white.opacity(0.015)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                    // Subtle top specular sheen
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.11),
                                Color.white.opacity(0.01),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )

                    // Directional 4-stop refractive rim
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(borderOpacity),
                                Color.white.opacity(borderOpacity * 0.28),
                                Color.white.opacity(0.06),
                                Color.white.opacity(borderOpacity * 0.44)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                }
            }
            .clipShape(shape)
            .shadow(color: shadowRadius > 0 ? .black.opacity(0.24) : .clear, radius: shadowRadius, x: 0, y: 7)
    }
}

struct LiquidGlassCapsuleModifier: ViewModifier {
    var tint: Color = .white
    var tintOpacity: Double = 0.08
    var borderOpacity: Double = 0.40
    var interactive: Bool = true

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let glass: Glass = interactive
                ? .regular.tint(tint.opacity(tintOpacity * 2.0)).interactive()
                : .regular.tint(tint.opacity(tintOpacity * 1.8))
            content
                .glassEffect(glass, in: Capsule())
        } else {
            fallbackCapsule(content)
        }
        #else
        fallbackCapsule(content)
        #endif
    }

    @ViewBuilder
    private func fallbackCapsule(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    tint.opacity(tintOpacity + 0.06),
                                    tint.opacity(0.02)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(borderOpacity),
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.06),
                                    Color.white.opacity(borderOpacity * 0.6)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                }
            }
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.22), radius: 10, x: 0, y: 5)
    }
}

// MARK: - Lightweight Scroll-Safe Glass Card (Zero Per-Cell Blur/Shadow)

struct LiquidGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var tint: Color = .white
    var tintOpacity: Double = 0.055
    var borderOpacity: Double = 0.30

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(Color(red: 0.08, green: 0.10, blue: 0.17).opacity(0.68))

                    shape.fill(
                        LinearGradient(
                            colors: [
                                tint.opacity(tintOpacity + 0.05),
                                tint.opacity(tintOpacity * 0.25),
                                Color.white.opacity(0.015)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.09),
                                Color.white.opacity(0.01),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )

                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(borderOpacity),
                                Color.white.opacity(borderOpacity * 0.25),
                                Color.white.opacity(0.05),
                                Color.white.opacity(borderOpacity * 0.40)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                }
            }
            .clipShape(shape)
    }
}

// MARK: - Minimalist Section Header

struct GlassSectionHeader: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.65))
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.42))
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - View Extensions

extension View {
    func liquidGlass(
        cornerRadius: CGFloat = 22,
        tint: Color = .white,
        tintOpacity: Double = 0.055,
        borderOpacity: Double = 0.34,
        shadowRadius: CGFloat = 14,
        interactive: Bool = false
    ) -> some View {
        modifier(
            LiquidGlassModifier(
                cornerRadius: cornerRadius,
                tint: tint,
                tintOpacity: tintOpacity,
                borderOpacity: borderOpacity,
                shadowRadius: shadowRadius,
                interactive: interactive
            )
        )
    }

    func liquidGlassCapsule(
        tint: Color = .white,
        tintOpacity: Double = 0.08,
        borderOpacity: Double = 0.40,
        interactive: Bool = true
    ) -> some View {
        modifier(
            LiquidGlassCapsuleModifier(
                tint: tint,
                tintOpacity: tintOpacity,
                borderOpacity: borderOpacity,
                interactive: interactive
            )
        )
    }

    func liquidGlassCard(
        cornerRadius: CGFloat = 20,
        tint: Color = .white,
        tintOpacity: Double = 0.055,
        borderOpacity: Double = 0.30
    ) -> some View {
        modifier(
            LiquidGlassCardModifier(
                cornerRadius: cornerRadius,
                tint: tint,
                tintOpacity: tintOpacity,
                borderOpacity: borderOpacity
            )
        )
    }
}
