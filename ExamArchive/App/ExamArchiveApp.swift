import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@main
struct ExamArchiveApp: App {
    @State private var store: ArchiveStore
    @State private var cloud: CloudStatusMonitor
    @State private var importer: ImportCoordinator
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    init() {
        if !AppIdentity.isRunningTests {
            UserDefaults.standard.set(["zh-Hans"], forKey: "AppleLanguages")
        }
        let store = ArchiveStore()
        _store = State(initialValue: store)
        _cloud = State(initialValue: CloudStatusMonitor(storeMode: store.mode))
        _importer = State(initialValue: ImportCoordinator())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(cloud)
                .environment(importer)
                .modelContainer(store.container)
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 780)
        .windowToolbarStyle(.unified)
        #endif
        .commands {
            ImportCommands(importer: importer)
        }
    }
}

private struct ImportCommands: Commands {
    let importer: ImportCoordinator

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("导入报告…") { importer.showFiles = true }
                .keyboardShortcut("n")
            Button("手动建档") { importer.beginManual() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
    }
}

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            Task { @MainActor in
                InboxRelay.shared.accept(url)
            }
        }
    }
}
#endif
