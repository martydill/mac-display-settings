import Foundation
import CoreGraphics
import AppKit
import Combine

/// A snapshot of one active display. Rebuilt on every reload, so it never changes after init.
struct DisplayInfo: Identifiable {
    let id: CGDirectDisplayID
    let name: String
    let frame: CGRect
    let isMain: Bool
    /// True when this display shows another display's picture. False for the display being mirrored.
    let isMirrored: Bool
    let nativePixelSize: (width: Int, height: Int)?
    let currentMode: DisplayMode?
    let availableModes: [DisplayMode]
    let resolutionOptions: [DisplayResolutionOption]
    let refreshRateOptions: [DisplayRefreshRateOption]
    let currentResolutionOption: DisplayResolutionOption?
    let recommendedResolution: DisplayResolutionOption?

    init(id: CGDirectDisplayID) {
        self.id = id
        self.name = DisplayInfo.displayName(for: id)
        self.frame = CGDisplayBounds(id)
        self.isMain = CGDisplayIsMain(id) != 0
        self.isMirrored = CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay

        let options: [String: Any] = [kCGDisplayShowDuplicateLowResolutionModes as String: true]
        let rawModes = CGDisplayCopyAllDisplayModes(id, options as CFDictionary) as? [CGDisplayMode] ?? []
        let allModes = rawModes.map(DisplayMode.init(raw:))
        let current = CGDisplayCopyDisplayMode(id).map(DisplayMode.init(raw:))
        let modes = DisplayModeCatalog.usableModes(allModes)
        let resolutions = DisplayModeCatalog.resolutionOptions(for: modes)

        self.nativePixelSize = DisplayModeCatalog.nativePixelSize(in: allModes)
        self.currentMode = current
        self.availableModes = modes
        self.resolutionOptions = resolutions
        self.refreshRateOptions = DisplayModeCatalog.refreshRateOptions(for: modes, current: current)
        self.currentResolutionOption = DisplayModeCatalog.currentOption(in: resolutions, current: current)
        self.recommendedResolution = DisplayModeCatalog.recommendedOption(in: resolutions)
    }

    var physicalResolutionLabel: String {
        // Not CGDisplayPixelsWide/High: in a scaled mode those return the effective size.
        guard let nativePixelSize else { return "Unknown" }
        return "\(nativePixelSize.width) × \(nativePixelSize.height) pixels"
    }

    var effectiveResolutionLabel: String {
        currentMode?.resolutionLabel ?? "Unknown"
    }

    var currentRefreshRateLabel: String {
        currentMode?.refreshRateLabel ?? "Unknown"
    }

    var connectionDescription: String {
        CGDisplayIsBuiltin(id) != 0 ? "Built-in" : "External"
    }

    var vendorNumber: UInt32 { CGDisplayVendorNumber(id) }
    var modelNumber: UInt32 { CGDisplayModelNumber(id) }
    var serialNumber: UInt32 { CGDisplaySerialNumber(id) }

    var colorSpaceName: String {
        let colorSpace = CGDisplayCopyColorSpace(id)
        return colorSpace.name as String? ?? "Display profile"
    }

    var physicalSizeLabel: String {
        let size = CGDisplayScreenSize(id)
        guard size.width > 0, size.height > 0 else { return "Unknown" }
        let widthInches = size.width / 25.4
        let heightInches = size.height / 25.4
        return String(format: "%.1f × %.1f in", widthInches, heightInches)
    }

    static func displayName(for id: CGDirectDisplayID) -> String {
        if let screen = NSScreen.screens.first(where: { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return number.uint32Value == id
        }) {
            return screen.localizedName
        }
        return CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display \(id)"
    }
}

enum PendingDisplayChangeKind {
    case resolution
    case refreshRate
    case displayMode
    case arrangement
    case mainDisplay
}

struct PendingDisplayChange: Identifiable {
    let id = UUID()
    let displayName: String
    let kind: PendingDisplayChangeKind
    var secondsRemaining: Int

    var prompt: String {
        switch kind {
        case .resolution: return "Keep this resolution on \(displayName)?"
        case .refreshRate: return "Keep this refresh rate on \(displayName)?"
        case .displayMode: return "Keep this display mode?"
        case .arrangement: return "Keep this display arrangement?"
        case .mainDisplay: return "Keep \(displayName) as the main display?"
        }
    }
}

/// Called by CoreGraphics, on any thread, before and after each display reconfiguration.
/// A plain function rather than a closure stored on DisplayManager, so it carries no actor isolation.
private func displayReconfigured(
    _ display: CGDirectDisplayID,
    _ flags: CGDisplayChangeSummaryFlags,
    _ userInfo: UnsafeMutableRawPointer?
) {
    guard let userInfo else { return }
    // Never rebuild the model from the transient pre-change state.
    if flags.rawValue & CGDisplayChangeSummaryFlags.beginConfigurationFlag.rawValue != 0 {
        return
    }
    let manager = Unmanaged<DisplayManager>.fromOpaque(userInfo).takeUnretainedValue()
    DispatchQueue.main.async { [weak manager] in
        manager?.displaysDidChange()
    }
}

@MainActor
final class DisplayManager: ObservableObject {
    @Published private(set) var displays: [DisplayInfo] = []
    @Published var selectedDisplayID: CGDirectDisplayID?
    /// Nil when only some of the displays are mirrored.
    @Published private(set) var multiDisplayMode: MultiDisplayMode? = .extend
    /// Connected displays, including mirrored ones that CoreGraphics does not list as active.
    @Published private(set) var onlineDisplayCount = 0
    @Published var lastError: String?
    @Published private(set) var pendingChange: PendingDisplayChange?

    enum MultiDisplayMode: String, CaseIterable, Identifiable {
        case extend = "Extend these displays"
        case mirror = "Duplicate these displays"
        var id: String { rawValue }
    }

    private var countdownTask: Task<Void, Never>?
    private var reloadTask: Task<Void, Never>?
    private var screenChanges: AnyCancellable?
    private var identifyWindows: [NSWindow] = []
    private var identifyEventMonitor: Any?
    private var identifyDismissWork: DispatchWorkItem?
    private static let revertWindowSeconds = 15

    init() {
        reload()
        CGDisplayRegisterReconfigurationCallback(displayReconfigured, Unmanaged.passUnretained(self).toOpaque())
        // AppKit can update NSScreen, the source of display names, after CoreGraphics reports a change.
        screenChanges = NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.displaysDidChange() }
    }

    deinit {
        // The countdown and reload tasks hold self weakly, so they end on their own.
        CGDisplayRemoveReconfigurationCallback(displayReconfigured, Unmanaged.passUnretained(self).toOpaque())
    }

    var hasPendingChange: Bool { pendingChange != nil }

    /// Arrangement changes may be repeated while their own countdown runs; each drag restarts it.
    var canRearrange: Bool { pendingChange == nil || pendingChange?.kind == .arrangement }

    var canChangeMultiDisplayMode: Bool { pendingChange == nil && onlineDisplayCount > 1 }

    var selectedDisplay: DisplayInfo? {
        displays.first { $0.id == selectedDisplayID }
    }

    func reload() {
        guard let ids = Self.displayIDs(online: false) else {
            // Preserve a known-good model during transient hot-plug errors.
            if displays.isEmpty {
                lastError = "Could not read the active displays."
            }
            return
        }

        let oldSelection = selectedDisplayID
        displays = ids.map(DisplayInfo.init(id:))

        if let oldSelection, ids.contains(oldSelection) {
            selectedDisplayID = oldSelection
        } else {
            selectedDisplayID = ids.first
        }

        // While mirroring in hardware, only the main display is active, so judge
        // the mode from every connected display, not just the active ones.
        let onlineIDs = Self.displayIDs(online: true) ?? ids
        onlineDisplayCount = onlineIDs.count
        multiDisplayMode = Self.multiDisplayMode(of: onlineIDs)
    }

    private static func multiDisplayMode(of onlineIDs: [CGDirectDisplayID]) -> MultiDisplayMode? {
        let mirroring = onlineIDs.filter { CGDisplayMirrorsDisplay($0) != kCGNullDirectDisplay }
        guard !mirroring.isEmpty else { return .extend }
        // Displays that are asleep or otherwise inactive take no part in either mode.
        let independent = onlineIDs.filter { !mirroring.contains($0) && CGDisplayIsActive($0) != 0 }
        return independent.count <= 1 ? .mirror : nil
    }

    /// Called when CoreGraphics or AppKit reports a display change, often several times per change.
    func displaysDidChange() {
        scheduleReload(after: 0.1)
    }

    private static func displayIDs(online: Bool) -> [CGDirectDisplayID]? {
        var count: UInt32 = 0
        let sizeErr = online ? CGGetOnlineDisplayList(0, nil, &count) : CGGetActiveDisplayList(0, nil, &count)
        guard sizeErr == .success else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let listErr = online ? CGGetOnlineDisplayList(count, &ids, &count) : CGGetActiveDisplayList(count, &ids, &count)
        guard listErr == .success else { return nil }
        return Array(ids.prefix(Int(count)))
    }

    /// Coalesces the burst of reload requests a single reconfiguration produces into one reload.
    private func scheduleReload(after delay: TimeInterval = 0.35) {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.reload()
        }
    }

    // MARK: - Transaction / safety

    // Unconfirmed changes are applied .forAppOnly, so macOS itself reverts them to
    // the permanent configuration if this process quits or crashes mid-countdown.
    private func beginRevertCountdown(displayName: String, kind: PendingDisplayChangeKind) {
        countdownTask?.cancel()
        pendingChange = PendingDisplayChange(
            displayName: displayName,
            kind: kind,
            secondsRemaining: Self.revertWindowSeconds
        )

        // Main-actor tasks run on the main queue, which keeps running while menus are tracking.
        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self, self.tickCountdown() else { return }
            }
        }
    }

    /// Counts down one second. Returns false once the countdown is over.
    private func tickCountdown() -> Bool {
        guard var change = pendingChange else { return false }
        change.secondsRemaining -= 1
        guard change.secondsRemaining > 0 else {
            revertPendingChange()
            return false
        }
        pendingChange = change
        return true
    }

    func confirmPendingChange() {
        countdownTask?.cancel()
        countdownTask = nil
        guard pendingChange != nil else { return }
        pendingChange = nil
        if !persistCurrentConfiguration() {
            lastError = "The display change could not be saved. It will be undone when Display Settings quits."
        }
        reload()
    }

    func revertPendingChange() {
        countdownTask?.cancel()
        countdownTask = nil
        guard pendingChange != nil else { return }
        pendingChange = nil
        CGRestorePermanentDisplayConfiguration()
        scheduleReload(after: 0.7)
    }

    private func persistCurrentConfiguration() -> Bool {
        guard let ids = Self.displayIDs(online: true) else { return false }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }

        var success = true
        for id in ids {
            let master = CGDisplayMirrorsDisplay(id)
            guard CGDisplayIsActive(id) != 0 || master != kCGNullDirectDisplay else { continue }
            if CGConfigureDisplayMirrorOfDisplay(config, id, master) != .success { success = false }
            guard master == kCGNullDirectDisplay else { continue }
            if let mode = CGDisplayCopyDisplayMode(id),
               CGConfigureDisplayWithDisplayMode(config, id, mode, nil) != .success {
                success = false
            }
            let origin = CGDisplayBounds(id).origin
            if CGConfigureDisplayOrigin(config, id, Int32(origin.x), Int32(origin.y)) != .success {
                success = false
            }
        }

        guard success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }

    // MARK: - Resolution and refresh rate

    func setResolution(_ option: DisplayResolutionOption, for display: DisplayInfo) {
        guard pendingChange == nil else { return }
        guard !display.isMirrored else {
            lastError = "A mirrored display's resolution is controlled by the display it mirrors."
            return
        }
        let currentRate = display.currentMode?.refreshRate ?? 0
        guard let selected = DisplayModeCatalog.preferredMode(in: option, currentRefreshRate: currentRate) else { return }
        setMode(selected, for: display, kind: .resolution)
    }

    func setRefreshRate(_ option: DisplayRefreshRateOption, for display: DisplayInfo) {
        guard pendingChange == nil else { return }
        guard !display.isMirrored else {
            lastError = "A mirrored display's refresh rate is controlled by the display it mirrors."
            return
        }
        guard let current = display.currentMode else { return }
        guard abs(current.refreshRate - option.rate) > 0.01 else { return }
        setMode(option.mode, for: display, kind: .refreshRate)
    }

    private func setMode(_ mode: DisplayMode, for display: DisplayInfo, kind: PendingDisplayChangeKind) {
        guard let previous = display.currentMode, previous != mode else { return }
        guard displays.contains(where: { $0.id == display.id }), let raw = mode.raw else { return }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            lastError = "Could not begin display configuration."
            return
        }

        guard CGConfigureDisplayWithDisplayMode(config, display.id, raw, nil) == .success else {
            CGCancelDisplayConfiguration(config)
            lastError = "Could not set that resolution on \(display.name)."
            return
        }

        guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success else {
            lastError = "Failed to apply the resolution change to \(display.name)."
            return
        }

        beginRevertCountdown(displayName: display.name, kind: kind)
        scheduleReload()
    }

    // MARK: - Arrangement

    /// Moving a display can take it out of its mirror set, so restate every mirror
    /// relationship in the same transaction that sets the origins.
    private func keepMirroring(in config: CGDisplayConfigRef) -> Bool {
        for id in Self.displayIDs(online: true) ?? [] {
            let source = CGDisplayMirrorsDisplay(id)
            guard source != kCGNullDirectDisplay else { continue }
            guard CGConfigureDisplayMirrorOfDisplay(config, id, source) == .success else { return false }
        }
        return true
    }

    func snappedOrigin(for display: DisplayInfo, proposedOrigin: CGPoint) -> CGPoint {
        // A mirroring display shares its source's frame, so only the source counts.
        let others = displays.filter { $0.id != display.id && !$0.isMirrored }.map(\.frame)
        // With nowhere valid to go, the display stays where it is.
        return DisplayArrangement.snappedOrigin(size: display.frame.size, proposed: proposedOrigin, others: others)
            ?? display.frame.origin
    }

    @discardableResult
    func moveDisplay(_ display: DisplayInfo, to newOrigin: CGPoint) -> Bool {
        guard canRearrange else { return false }
        // The main display must remain at (0,0). Let the explicit "Make this
        // my main display" operation change the primary display instead of
        // pretending a dragged main tile can be moved independently.
        guard !display.isMain else {
            lastError = "The main display stays at (0,0). Select another display and make it the main display first."
            return false
        }
        guard !display.isMirrored else {
            lastError = "Mirrored displays move with the display they mirror."
            return false
        }

        let snapped = snappedOrigin(for: display, proposedOrigin: newOrigin)
        guard snapped != display.frame.origin else { return false }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            lastError = "Could not begin display configuration."
            return false
        }

        let err = CGConfigureDisplayOrigin(config, display.id, Int32(snapped.x.rounded()), Int32(snapped.y.rounded()))
        guard err == .success, keepMirroring(in: config) else {
            CGCancelDisplayConfiguration(config)
            lastError = "Could not move \(display.name)."
            return false
        }

        guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success else {
            lastError = "Could not apply the new display arrangement."
            return false
        }
        beginRevertCountdown(displayName: "your displays", kind: .arrangement)
        scheduleReload()
        return true
    }

    func makeMain(_ display: DisplayInfo) {
        guard pendingChange == nil, !display.isMain, !display.isMirrored else { return }

        // Moving the selected display to (0,0) and translating every other
        // display by the same amount preserves the relative arrangement.
        let delta = CGPoint(x: -display.frame.origin.x, y: -display.frame.origin.y)
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            lastError = "Could not begin display configuration."
            return
        }

        for d in displays where !d.isMirrored {
            let newOrigin = CGPoint(x: d.frame.origin.x + delta.x, y: d.frame.origin.y + delta.y)
            let err = CGConfigureDisplayOrigin(config, d.id, Int32(newOrigin.x.rounded()), Int32(newOrigin.y.rounded()))
            guard err == .success else {
                CGCancelDisplayConfiguration(config)
                lastError = "Could not make \(display.name) the main display."
                return
            }
        }
        guard keepMirroring(in: config) else {
            CGCancelDisplayConfiguration(config)
            lastError = "Could not make \(display.name) the main display."
            return
        }

        guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success else {
            lastError = "Could not apply the new main display."
            return
        }
        beginRevertCountdown(displayName: display.name, kind: .mainDisplay)
        scheduleReload()
    }

    // MARK: - Mirroring

    func setMultiDisplayMode(_ mode: MultiDisplayMode) {
        guard pendingChange == nil, mode != multiDisplayMode else { return }
        // Use the online list: while mirroring, only the main display is active.
        guard let onlineIDs = Self.displayIDs(online: true), onlineIDs.count > 1 else { return }
        let mainID = CGMainDisplayID()

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            lastError = "Could not begin display configuration."
            return
        }

        for id in onlineIDs where id != mainID {
            let isMirroring = CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay
            let err: CGError
            switch mode {
            case .mirror:
                // Skip displays that are asleep or otherwise inactive.
                guard CGDisplayIsActive(id) != 0 || isMirroring else { continue }
                err = CGConfigureDisplayMirrorOfDisplay(config, id, mainID)
            case .extend:
                guard isMirroring else { continue }
                err = CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay)
            }
            guard err == .success else {
                CGCancelDisplayConfiguration(config)
                lastError = "Could not change the multiple-display mode."
                return
            }
        }

        guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success else {
            lastError = "Could not apply the multiple-display mode."
            return
        }

        multiDisplayMode = mode
        beginRevertCountdown(displayName: "your displays", kind: .displayMode)
        scheduleReload()
    }

    // MARK: - Identify

    func identifyDisplays() {
        dismissIdentify()
        identifyWindows = displays.compactMap(makeIdentifyOverlay(for:))
        guard !identifyWindows.isEmpty else { return }
        identifyWindows.forEach { $0.orderFrontRegardless() }

        // The overlays cover every screen, so any click lands in this app; key presses
        // arrive because the app is active after the Identify button was clicked.
        identifyEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        ) { [weak self] _ in
            self?.dismissIdentify()
            return nil
        }

        let work = DispatchWorkItem { [weak self] in self?.dismissIdentify() }
        identifyDismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    private func dismissIdentify() {
        identifyDismissWork?.cancel()
        identifyDismissWork = nil
        if let monitor = identifyEventMonitor {
            NSEvent.removeMonitor(monitor)
            identifyEventMonitor = nil
        }
        identifyWindows.forEach { $0.orderOut(nil) }
        identifyWindows = []
    }

    private func makeIdentifyOverlay(for display: DisplayInfo) -> NSWindow? {
        guard let screen = NSScreen.screens.first(where: { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return number.uint32Value == display.id
        }) else { return nil }

        let window = NSWindow(contentRect: NSRect(origin: .zero, size: screen.frame.size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.setFrame(screen.frame, display: true)
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let bg = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor

        let label = NSTextField(labelWithString: display.isMain ? "\(display.name) (Main)" : display.name)
        label.font = .systemFont(ofSize: min(96, max(36, screen.frame.height * 0.09)), weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: bg.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: bg.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: bg.leadingAnchor, constant: 30),
            label.trailingAnchor.constraint(lessThanOrEqualTo: bg.trailingAnchor, constant: -30)
        ])

        window.contentView = bg
        return window
    }
}
