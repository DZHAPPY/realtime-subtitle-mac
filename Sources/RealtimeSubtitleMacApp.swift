import SwiftUI
import AppKit

@main
struct RealtimeSubtitleMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState.shared

    var body: some Scene {
        Window("Realtime Subtitle Mac", id: "main") {
            ContentView()
                .environmentObject(state)
        }
        .defaultSize(width: 800, height: 900)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("开始 / 停止字幕") {
                    if state.isRunning {
                        state.stop()
                    } else {
                        state.start()
                    }
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(state)
        } label: {
            Image(systemName: state.isRunning ? "captions.bubble.fill" : "captions.bubble")
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        applyCLIOverrides()
        DebugSnapshot.runIfRequested(state: AppState.shared)
        if CommandLine.arguments.contains("--autostart") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                AppState.shared.start()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        LocalTranslationService.shared.stop()
        FinalPolishService.shared.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            sender.windows.first(where: { $0.title == "Realtime Subtitle Mac" })?
                .makeKeyAndOrderFront(nil)
        }
        return true
    }

    private func applyCLIOverrides() {
        let arguments = CommandLine.arguments
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        if let source = value(after: "--source-lang") {
            AppState.shared.settings.sourceLocale = source
        }
        if let target = value(after: "--target-lang") {
            AppState.shared.settings.targetLocale = target
        }
        if arguments.contains("--use-7b") {
            AppState.shared.settings.use7BFinalPolish = true
        }
        if let provider = value(after: "--provider") {
            if provider == "local" { AppState.shared.settings.provider = .local }
            if provider == "openai" { AppState.shared.settings.provider = .openAI }
            if provider == "google" { AppState.shared.settings.provider = .google }
        }
    }
}
