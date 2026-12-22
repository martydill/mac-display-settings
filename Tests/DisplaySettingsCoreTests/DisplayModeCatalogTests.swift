import XCTest
@testable import DisplaySettingsCore

final class DisplayModeCatalogTests: XCTestCase {
    private func mode(
        _ pointWidth: Int, _ pointHeight: Int, scale: Int = 1, hz: Double = 60,
        usable: Bool = true, isDefault: Bool = false, isNative: Bool = false, id: Int32 = 0
    ) -> DisplayMode {
        DisplayMode(
            ioDisplayModeID: id,
            pixelWidth: pointWidth * scale,
            pixelHeight: pointHeight * scale,
            pointWidth: pointWidth,
            pointHeight: pointHeight,
            refreshRate: hz,
            isUsableForDesktopGUI: usable,
            ioFlags: (isDefault ? DisplayMode.defaultModeFlag : 0) | (isNative ? DisplayMode.nativeModeFlag : 0)
        )
    }

    func testUsableModesDropsDuplicatesAndUnusableAndSortsLargestFirst() {
        let modes = DisplayModeCatalog.usableModes([
            mode(1280, 800),
            mode(1920, 1080, hz: 60),
            mode(1920, 1080, hz: 60), // duplicate
            mode(1920, 1080, hz: 120),
            mode(2560, 1440, usable: false),
            mode(0, 0),
        ])
        XCTAssertEqual(modes.map(\.pointWidth), [1920, 1920, 1280])
        XCTAssertEqual(modes.map(\.refreshRate), [120, 60, 60])
    }

    func testResolutionOptionsGroupByPointSizeAndHiDPI() {
        let options = DisplayModeCatalog.resolutionOptions(for: [
            mode(1440, 900, scale: 2, hz: 60),
            mode(1440, 900, scale: 1, hz: 60),
            mode(1920, 1080, hz: 60),
            mode(1440, 900, scale: 2, hz: 120),
            mode(1280, 800),
        ])
        XCTAssertEqual(options.map(\.id), ["1920x1080", "1440x900@HiDPI", "1440x900", "1280x800"])

        // The same size in HiDPI and in low resolution is two choices, fastest mode first in each.
        XCTAssertEqual(options.map(\.isHiDPI), [false, true, false, false])
        XCTAssertEqual(options[1].modes.map(\.refreshRate), [120, 60])
        XCTAssertTrue(options[1].modes.allSatisfy(\.isHiDPI))
        XCTAssertEqual(options[2].modes.map(\.isHiDPI), [false])
    }

    func testResolutionOptionsBreakAreaTiesByWidth() {
        let options = DisplayModeCatalog.resolutionOptions(for: [mode(1000, 2000), mode(2000, 1000)])
        XCTAssertEqual(options.map(\.id), ["2000x1000", "1000x2000"])
    }

    func testRefreshRatesKeepCurrentPixelSize() {
        let current = mode(1440, 900, scale: 2, hz: 60)
        let options = DisplayModeCatalog.refreshRateOptions(for: [
            current,
            mode(1440, 900, scale: 2, hz: 120),
            mode(1440, 900, scale: 2, hz: 120, id: 7), // same rate, different mode ID
            mode(1440, 900, scale: 1, hz: 144),        // low resolution: excluded
            mode(1920, 1080, hz: 75),
        ], current: current)
        XCTAssertEqual(options.map(\.rate), [120, 60])
        XCTAssertTrue(options.allSatisfy(\.mode.isHiDPI))
    }

    func testRefreshRatesEmptyWithoutCurrentMode() {
        XCTAssertTrue(DisplayModeCatalog.refreshRateOptions(for: [mode(1920, 1080)], current: nil).isEmpty)
    }

    func testPreferredModeChoosesClosestRate() {
        let option = DisplayModeCatalog.resolutionOptions(for: [
            mode(1440, 900, scale: 2, hz: 120),
            mode(1440, 900, scale: 2, hz: 60),
        ])[0]
        let preferred = DisplayModeCatalog.preferredMode(in: option, currentRefreshRate: 59.94)
        XCTAssertEqual(preferred?.refreshRate, 60)
    }

    func testPreferredModeIsFastestWhenCurrentRateIsUnknown() {
        let option = DisplayModeCatalog.resolutionOptions(for: [mode(1920, 1080, hz: 24), mode(1920, 1080, hz: 60)])[0]
        XCTAssertEqual(DisplayModeCatalog.preferredMode(in: option, currentRefreshRate: 0)?.refreshRate, 60)
    }

    func testPreferredModeBreaksTiesTowardHigherRate() {
        let option = DisplayModeCatalog.resolutionOptions(for: [mode(1920, 1080, hz: 50), mode(1920, 1080, hz: 70)])[0]
        XCTAssertEqual(DisplayModeCatalog.preferredMode(in: option, currentRefreshRate: 60)?.refreshRate, 70)
    }

    func testCurrentOptionTellsHiDPIFromLowResolution() {
        let low = mode(1440, 900, scale: 1)
        let high = mode(1440, 900, scale: 2)
        let options = DisplayModeCatalog.resolutionOptions(for: [low, high])
        XCTAssertEqual(DisplayModeCatalog.currentOption(in: options, current: low)?.isHiDPI, false)
        XCTAssertEqual(DisplayModeCatalog.currentOption(in: options, current: high)?.isHiDPI, true)
    }

    func testRecommendedPrefersHiDPIAtTheDefaultSize() {
        let options = DisplayModeCatalog.resolutionOptions(for: [
            mode(1440, 900, scale: 1, isDefault: true),
            mode(1440, 900, scale: 2),
        ])
        XCTAssertEqual(DisplayModeCatalog.recommendedOption(in: options)?.isHiDPI, true)
    }

    func testRefreshRateLabelsKeepFractionalRatesApart() {
        let labels = [60, 59.94, 60.0002, 23.976, 0].map(DisplayMode.label(forRefreshRate:))
        XCTAssertEqual(labels, ["60 Hz", "59.94 Hz", "60 Hz", "23.98 Hz", "Default"])
    }

    func testNativePixelSizeIgnoresScaledModes() {
        let size = DisplayModeCatalog.nativePixelSize(in: [
            mode(1920, 1200, scale: 2), // larger backing store than the panel itself
            mode(1440, 900, scale: 2, isNative: true),
            mode(1440, 900),
        ])
        XCTAssertEqual(size?.width, 2880)
        XCTAssertEqual(size?.height, 1800)
        XCTAssertNil(DisplayModeCatalog.nativePixelSize(in: [mode(1920, 1080)]))
    }

    func testRecommendedAndCurrentOptions() {
        let current = mode(1280, 800, hz: 60)
        let options = DisplayModeCatalog.resolutionOptions(for: [
            mode(1920, 1080),
            mode(1440, 900, scale: 2, isDefault: true),
            current,
        ])
        XCTAssertEqual(DisplayModeCatalog.recommendedOption(in: options)?.id, "1440x900@HiDPI")
        XCTAssertEqual(DisplayModeCatalog.currentOption(in: options, current: current)?.id, "1280x800")
        XCTAssertNil(DisplayModeCatalog.currentOption(in: options, current: nil))
    }
}
