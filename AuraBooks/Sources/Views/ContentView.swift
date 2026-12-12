import SwiftUI

enum AuraTab: String, CaseIterable, Identifiable {
    case explore = "探索"
    case shelf = "书架"
    case studio = "书源"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .explore: return "sparkles"
        case .shelf: return "books.vertical.fill"
        case .studio: return "slider.horizontal.3"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var sourceStore: SourceStore
    @EnvironmentObject private var downloadManager: DownloadManager
    @State private var selectedTab: AuraTab = .explore
    /// 只有进过的页才挂载，避免在后台反复构建重页面
    @State private var visited: Set<AuraTab> = [.explore]

    var body: some View {
        ZStack(alignment: .bottom) {
            LiquidAmbientBackground()

            ZStack {
                if visited.contains(.explore) {
                    tabContainer(.explore) { ExploreSearchView(selectedTab: $selectedTab) }
                }
                if visited.contains(.shelf) {
                    tabContainer(.shelf) { BookshelfView() }
                }
                if visited.contains(.studio) {
                    tabContainer(.studio) { StudioSettingsView() }
                }
            }

            floatingTabBar
                .padding(.horizontal, 36)
                .padding(.bottom, 10)

            if let toast = downloadManager.latestToastMessage {
                VStack {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            select(.shelf)
                            downloadManager.latestToastMessage = nil
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(sourceStore.currentTheme.primaryColor)
                            Text(toast)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("查看")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(sourceStore.currentTheme.primaryColor)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .liquidGlassCapsule(tint: sourceStore.currentTheme.primaryColor, tintOpacity: 0.14)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(haptic: .glassTap, scale: 0.97))
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(20)
            }
        }
    }

    private func select(_ tab: AuraTab) {
        if !visited.contains(tab) { visited.insert(tab) }
        guard selectedTab != tab else { return }
        // 轻量淡入，避免整树 spring 每帧重排
        withAnimation(.easeOut(duration: 0.16)) { selectedTab = tab }
    }

    @ViewBuilder
    private func tabContainer<Content: View>(_ tab: AuraTab, @ViewBuilder content: () -> Content) -> some View {
        let isActive = selectedTab == tab
        NavigationStack {
            content()
                .toolbar(.hidden, for: .navigationBar)
        }
        .opacity(isActive ? 1 : 0)
        .allowsHitTesting(isActive)
        .accessibilityHidden(!isActive)
        .zIndex(isActive ? 1 : 0)
    }

    private var floatingTabBar: some View {
        let accent = sourceStore.currentTheme.primaryColor
        return HStack(spacing: 6) {
            ForEach(AuraTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    select(tab)
                } label: {
                    HStack(spacing: 6) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 15, weight: isSelected ? .semibold : .regular))
                            if tab == .shelf && !downloadManager.activeTasks.isEmpty {
                                Circle()
                                    .fill(accent)
                                    .frame(width: 6, height: 6)
                                    .offset(x: 4, y: -2)
                            }
                        }
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: isSelected ? .bold : .medium, design: .rounded))
                    }
                    .foregroundStyle(isSelected ? accent : .white.opacity(0.66))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(accent.opacity(0.16))
                                .overlay(
                                    Capsule().strokeBorder(accent.opacity(0.45), lineWidth: 0.8)
                                )
                        }
                    }
                }
                .buttonStyle(LiquidGlassButtonStyle(haptic: .pillSwitch, scale: 0.94))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .liquidGlassCapsule(tint: .white, tintOpacity: 0.09)
    }
}
