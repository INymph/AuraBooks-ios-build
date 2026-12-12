import SwiftUI

@main
struct AuraBooksApp: App {
    @StateObject private var sourceStore = SourceStore.shared
    @StateObject private var downloadManager = DownloadManager.shared
    @StateObject private var hapticEngine = HapticEngine.shared
    @StateObject private var readingProgressStore = ReadingProgressStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(sourceStore)
                .environmentObject(downloadManager)
                .environmentObject(hapticEngine)
                .environmentObject(readingProgressStore)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    guard url.isFileURL else { return }
                    Task { @MainActor in
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        _ = downloadManager.importPicked(urls: [url])
                    }
                }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                HapticEngine.shared.prepareEngine()
            }
        }
    }
}
