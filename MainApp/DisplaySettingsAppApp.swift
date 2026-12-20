import SwiftUI

@main
struct DisplaySettingsAppApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var displayManager = DisplayManager()
    @State private var showOnboarding = !UserDefaults.standard.bool(forKey: "hasSeenOnboarding")

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(displayManager)
                .frame(minWidth: 700, idealWidth: 700, minHeight: 620)
                .onOpenURL { url in
                    // Fired when the Finder extension launches us via
                    // the "displaysettings://" custom URL scheme.
                    handleIncomingURL(url)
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
            CommandGroup(replacing: .newItem) {} // single-window utility app
            CommandGroup(after: .appInfo) {
                Button {
                    FinderExtensionHelper.openExtensionPreferences()
                } label: {
                    Text("Enable Desktop Menu…")
                }
                .keyboardShortcut("O", modifiers: [.command, .option, .shift])
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        // displaysettings://open  -> just bring to front (default behavior)
        // displaysettings://open?display=<id> -> could preselect a display later
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first(where: \.canBecomeKey)?.makeKeyAndOrderFront(nil)
    }
}

/// Handles being launched/activated by the Finder Sync extension and
/// makes sure only one window is ever shown (utility-app behavior).
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            // AppKit keeps private helper windows (e.g. glass effect windows) that can't become key.
            sender.windows.first(where: \.canBecomeKey)?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    // This is a single-purpose utility window, not a document-based app —
    // closing the window should feel like quitting, not leaving a
    // windowless app lingering in the Dock.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
