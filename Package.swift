// swift-tools-version:5.9
// Unit tests for the app's pure display logic: run `swift test`.
// The app itself is built from DisplaySettingsApp.xcodeproj, which compiles these same files.
import PackageDescription

let package = Package(
    name: "DisplaySettingsCore",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "DisplaySettingsCore",
            path: "MainApp",
            exclude: [
                "Assets.xcassets",
                "ContentView.swift",
                "DisplayManager.swift",
                "DisplaySettingsApp.entitlements",
                "DisplaySettingsAppApp.swift",
                "FinderExtensionHelper.swift",
                "Info.plist",
                "OnboardingView.swift",
            ],
            sources: ["DisplayModes.swift", "DisplayArrangement.swift"]
        ),
        .testTarget(
            name: "DisplaySettingsCoreTests",
            dependencies: ["DisplaySettingsCore"],
            path: "Tests/DisplaySettingsCoreTests"
        ),
    ]
)
