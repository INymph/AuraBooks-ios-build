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
                    if url.isFileURL {
                        downloadManager.importExternalFile(from: url, sourceName: "外部导入")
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
