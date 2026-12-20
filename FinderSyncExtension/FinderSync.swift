import Cocoa
import FinderSync
import os

private let log = Logger(subsystem: "com.marty.displaysettingsapp.finderextension", category: "FinderSync")

/// This class is instantiated by Finder itself (out-of-process) once the
/// extension is enabled in System Settings > General > Login Items &
/// Extensions > Finder Extensions. It watches the user's Desktop folder
/// and adds a contextual-menu item whenever they right-click its
/// background (or an item inside it).
class FinderSync: FIFinderSync {

    private var desktopPath: String?

    override init() {
        super.init()
        // In a sandboxed extension, FileManager's .desktopDirectory points inside
        // the container, so resolve the real home directory from the user database.
        guard let pw = getpwuid(getuid()), let home = pw.pointee.pw_dir else {
            assertionFailure("Could not resolve the user's home directory")
            return
        }
        let desktop = URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent("Desktop", isDirectory: true)
        desktopPath = desktop.resolvingSymlinksInPath().path
        // Finder only asks extensions about the desktop background when they watch
        // an ancestor of ~/Desktop, so watch the whole disk and filter in menu(for:).
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    // We don't need any badge icons — this extension exists purely to
    // add a menu item, not to decorate files.
    override func beginObservingDirectory(at url: URL) {}
    override func endObservingDirectory(at url: URL) {}

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")

        // .contextualMenuForContainer fires for a right-click on empty
        // desktop space — exactly the "right click on the desktop" case.
        // .contextualMenuForItems would fire for right-clicking a file/icon;
        // we skip that so the item only shows on background clicks, like
        // Windows' "Display settings" entry.
        guard menuKind == .contextualMenuForContainer,
              let target = FIFinderSyncController.default().targetedURL(),
              // Resolve symlinks on both sides, in case ~/Desktop is a link to another folder.
              target.resolvingSymlinksInPath().path == desktopPath else { return menu }

        let item = NSMenuItem(title: "Display Settings", action: #selector(openDisplaySettings(_:)), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "display", accessibilityDescription: nil)
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc func openDisplaySettings(_ sender: AnyObject) {
        // Launch (or bring to front) the main app via its custom URL scheme.
        // Using a URL scheme keeps the extension decoupled from the app's
        // exact bundle path and works whether or not the app is running.
        guard let url = URL(string: "displaysettings://open") else {
            log.error("Could not construct app URL")
            return
        }
        NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { app, error in
            if app == nil {
                log.error("Could not open displaysettings://open: \(error?.localizedDescription ?? "unknown error", privacy: .public)")
            }
        }
    }
}
