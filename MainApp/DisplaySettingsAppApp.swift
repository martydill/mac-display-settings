import SwiftUI
import FinderSync

@main
struct DisplaySettingsAppApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var displayManager = DisplayManager()
    @State private var showOnboarding = !UserDefaults.standard.bool(forKey: "hasSeenOnboarding")
        && !FIFinderSyncController.isExtensionEnabled

    var body: some Scene {
        // A single Window scene (not WindowGroup) so opening displaysettings:// reuses the window.
        Window("Display Settings", id: "main") {
            ContentView()
                .environmentObject(displayManager)
                // Short enough to fit the smallest resolutions this app can switch to; the content scrolls.
                .frame(minWidth: 700, idealWidth: 700, minHeight: 400)
                .onOpenURL { _ in
                    // Fired when the Finder extension launches us via displaysettings://open.
                    activateMainWindow()
                }
                .sheet(isPresented: $showOnboarding) {
                    OnboardingView {
                        UserDefaults.standard.set(true, forKey: "hasSeenOnboarding")
                        showOnboarding = false
                    }
                }
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .help) {
                Button("Enable Desktop Menu…") {
                    FinderExtensionHelper.openExtensionPreferences()
                }
                .keyboardShortcut("O", modifiers: [.command, .option, .shift])
            }
        }
    }

    private func activateMainWindow() {
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        // AppKit keeps private helper windows (e.g. glass effect windows) that can't become key.
        NSApp.windows.first(where: \.canBecomeKey)?.makeKeyAndOrderFront(nil)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // A single-purpose utility window: closing it quits rather than leaving a windowless app in the Dock.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
