import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
typealias PlatformDisplayMode = CGDisplayMode
#else
// Lets the pure mode logic build and run its tests where CoreGraphics is unavailable.
typealias PlatformDisplayMode = AnyObject
#endif

/// One display mode, with its geometry copied out of CoreGraphics so the
/// grouping logic below can be tested without a real display.
struct DisplayMode: Identifiable, Hashable {
    /// IOKit's kDisplayModeDefaultFlag: the mode the display reports as its native default.
    static let defaultModeFlag: UInt32 = 0x0000_0004
    /// IOKit's kDisplayModeNativeFlag: the mode's pixels match the panel's own.
    static let nativeModeFlag: UInt32 = 0x0200_0000

    let ioDisplayModeID: Int32
    let pixelWidth: Int
    let pixelHeight: Int
    let pointWidth: Int
    let pointHeight: Int
    let refreshRate: Double
    let isUsableForDesktopGUI: Bool
    let ioFlags: UInt32
    /// The CoreGraphics mode to apply. Nil only for modes built in tests.
    let raw: PlatformDisplayMode?

    init(
        ioDisplayModeID: Int32 = 0,
        pixelWidth: Int,
        pixelHeight: Int,
        pointWidth: Int,
        pointHeight: Int,
        refreshRate: Double,
        isUsableForDesktopGUI: Bool = true,
        ioFlags: UInt32 = 0,
        raw: PlatformDisplayMode? = nil
    ) {
        self.ioDisplayModeID = ioDisplayModeID
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.pointWidth = pointWidth
        self.pointHeight = pointHeight
        self.refreshRate = refreshRate
        self.isUsableForDesktopGUI = isUsableForDesktopGUI
        self.ioFlags = ioFlags
        self.raw = raw
    }

    var id: String {
        [
            String(ioDisplayModeID),
            String(pixelWidth), String(pixelHeight),
            String(pointWidth), String(pointHeight),
            String(format: "%.3f", refreshRate)
        ].joined(separator: ":")
    }

    var isHiDPI: Bool { pixelWidth > pointWidth || pixelHeight > pointHeight }
    var isDefault: Bool { ioFlags & Self.defaultModeFlag != 0 }
    var isNative: Bool { ioFlags & Self.nativeModeFlag != 0 }

    var resolutionLabel: String {
        "\(pointWidth) × \(pointHeight)" + (isHiDPI ? "  (HiDPI)" : "")
    }

    var refreshRateLabel: String { Self.label(forRefreshRate: refreshRate) }

    /// Fractional rates keep two decimals, so 59.94 Hz and 60 Hz can be told apart.
    static func label(forRefreshRate rate: Double) -> String {
        guard rate > 0 else { return "Default" }
        let isWhole = abs(rate - rate.rounded()) < 0.01
        return isWhole ? "\(Int(rate.rounded())) Hz" : String(format: "%.2f Hz", rate)
    }

    static func == (lhs: DisplayMode, rhs: DisplayMode) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

#if canImport(CoreGraphics)
extension DisplayMode {
    init(raw: CGDisplayMode) {
        self.init(
            ioDisplayModeID: raw.ioDisplayModeID,
            pixelWidth: raw.pixelWidth,
            pixelHeight: raw.pixelHeight,
            pointWidth: raw.width,
            pointHeight: raw.height,
            refreshRate: raw.refreshRate,
            isUsableForDesktopGUI: raw.isUsableForDesktopGUI(),
            ioFlags: raw.ioFlags,
            raw: raw
        )
    }
}
#endif

/// One effective resolution. A size offered both in HiDPI and in low resolution gives two options.
struct DisplayResolutionOption: Identifiable, Hashable {
    let pointWidth: Int
    let pointHeight: Int
    let isHiDPI: Bool
    let modes: [DisplayMode]

    var id: String { "\(pointWidth)x\(pointHeight)" + (isHiDPI ? "@HiDPI" : "") }
    var label: String {
        "\(pointWidth) × \(pointHeight)" + (isHiDPI ? "  (HiDPI)" : "")
    }
}

struct DisplayRefreshRateOption: Identifiable, Hashable {
    let rate: Double
    let mode: DisplayMode

    var id: String { String(format: "%.3f", rate) }
    var label: String { DisplayMode.label(forRefreshRate: rate) }
}

/// Pure functions that turn a display's raw mode list into the choices the UI shows.
enum DisplayModeCatalog {
    /// Drops duplicate modes and modes with no usable desktop geometry, largest first.
    /// Refresh rate is part of a mode's identity, so 60 Hz and 120 Hz variants both stay.
    static func usableModes(_ modes: [DisplayMode]) -> [DisplayMode] {
        var seen = Set<String>()
        return modes
            .filter { $0.pointWidth > 0 && $0.pointHeight > 0 && $0.isUsableForDesktopGUI }
            .filter { seen.insert($0.id).inserted }
            .sorted {
                let lhsPoints = $0.pointWidth * $0.pointHeight
                let rhsPoints = $1.pointWidth * $1.pointHeight
                if lhsPoints != rhsPoints { return lhsPoints > rhsPoints }
                return $0.refreshRate > $1.refreshRate
            }
    }

    /// Groups modes by effective (point) size and by HiDPI, largest first and HiDPI before
    /// low resolution, so each option's label is true of every mode in it.
    static func resolutionOptions(for modes: [DisplayMode]) -> [DisplayResolutionOption] {
        let groups = Dictionary(grouping: modes) { "\($0.pointWidth)x\($0.pointHeight):\($0.isHiDPI)" }
        return groups.values.compactMap { modes in
            guard let first = modes.first else { return nil }
            return DisplayResolutionOption(
                pointWidth: first.pointWidth,
                pointHeight: first.pointHeight,
                isHiDPI: first.isHiDPI,
                modes: modes.sorted {
                    if $0.refreshRate != $1.refreshRate { return $0.refreshRate > $1.refreshRate }
                    return $0.pixelWidth * $0.pixelHeight > $1.pixelWidth * $1.pixelHeight
                }
            )
        }.sorted {
            let lhs = $0.pointWidth * $0.pointHeight
            let rhs = $1.pointWidth * $1.pointHeight
            if lhs != rhs { return lhs > rhs }
            if $0.pointWidth != $1.pointWidth { return $0.pointWidth > $1.pointWidth }
            return $0.isHiDPI && !$1.isHiDPI
        }
    }

    /// Refresh rates available without changing the current mode's point or pixel size,
    /// so changing the rate never swaps HiDPI for a same-point-size low-resolution mode.
    static func refreshRateOptions(for modes: [DisplayMode], current: DisplayMode?) -> [DisplayRefreshRateOption] {
        guard let current else { return [] }
        var seen = Set<String>()
        return modes
            .filter {
                $0.pointWidth == current.pointWidth && $0.pointHeight == current.pointHeight
                    && $0.pixelWidth == current.pixelWidth && $0.pixelHeight == current.pixelHeight
            }
            .sorted { $0.refreshRate > $1.refreshRate }
            .compactMap { mode in
                let option = DisplayRefreshRateOption(rate: mode.refreshRate, mode: mode)
                return seen.insert(option.id).inserted ? option : nil
            }
    }

    static func currentOption(in options: [DisplayResolutionOption], current: DisplayMode?) -> DisplayResolutionOption? {
        guard let current else { return nil }
        return options.first {
            $0.pointWidth == current.pointWidth && $0.pointHeight == current.pointHeight && $0.isHiDPI == current.isHiDPI
        }
    }

    /// The display's default size, in HiDPI when that size is offered both ways.
    static func recommendedOption(in options: [DisplayResolutionOption]) -> DisplayResolutionOption? {
        guard let flagged = options.first(where: { $0.modes.contains(where: \.isDefault) }) else { return nil }
        return options.first {
            $0.pointWidth == flagged.pointWidth && $0.pointHeight == flagged.pointHeight && $0.isHiDPI
        } ?? flagged
    }

    /// The panel's own pixel dimensions, whatever mode is in use. Nil when the display does not report them.
    static func nativePixelSize(in modes: [DisplayMode]) -> (width: Int, height: Int)? {
        modes.filter(\.isNative)
            .max { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }
            .map { ($0.pixelWidth, $0.pixelHeight) }
    }

    /// The mode to switch to for a resolution choice: the refresh rate closest to the current
    /// one (the higher rate on a tie), or the highest rate when the current one is unknown.
    static func preferredMode(in option: DisplayResolutionOption, currentRefreshRate: Double) -> DisplayMode? {
        guard currentRefreshRate > 0 else {
            return option.modes.max { $0.refreshRate < $1.refreshRate }
        }
        return option.modes.min { lhs, rhs in
            let lhsDistance = abs(lhs.refreshRate - currentRefreshRate)
            let rhsDistance = abs(rhs.refreshRate - currentRefreshRate)
            if lhsDistance != rhsDistance { return lhsDistance < rhsDistance }
            return lhs.refreshRate > rhs.refreshRate
        }
    }
}
