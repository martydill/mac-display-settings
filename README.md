# MacOS Display Settings

A SwiftUI app modelled on the Windows "Display Settings" panel: scale
(effective resolution), refresh rate, arrangement, main display, and
extend/mirror mode. A Finder Sync extension adds a **"Display Settings"**
item to the right-click menu on your Desktop.

Resolution, refresh rate, mirroring, arrangement and main-display changes all
take effect for 15 seconds first. Choose **Keep Changes** to save them, or they
are undone automatically.

## Install

Download the zip from the latest release, unzip it, and move
**Display Settings.app** to `/Applications`.

The release builds are ad-hoc signed and not notarized, so macOS blocks the
first launch:

1. Open the app once and dismiss the warning.
2. Open **System Settings › Privacy & Security**, scroll down, and choose
   **Open Anyway** next to "Display Settings".

   Or, in Terminal: `xattr -dr com.apple.quarantine "/Applications/Display Settings.app"`

### Turn on the Desktop menu

1. Launch the app once, from `/Applications`, so macOS registers its extension.
2. Open **System Settings › General › Login Items & Extensions**, then
   **Finder** under Extensions (the app's **Help › Enable Desktop Menu…**
   opens this for you), and turn on **Display Settings**.

If the extension isn't listed, which can happen with ad-hoc signed builds,
register and enable it from Terminal, then relaunch Finder:

```sh
pluginkit -a "/Applications/Display Settings.app/Contents/PlugIns/DisplaySettingsFinderExtension.appex"
pluginkit -e use -i com.marty.displaysettingsapp.finderextension
killall Finder
```

A build signed with a Developer ID certificate and notarized avoids both steps.

## Build

Open `DisplaySettingsApp.xcodeproj` in Xcode and run the **DisplaySettingsApp** scheme.

## Tests

The display-mode grouping and arrangement-snapping logic lives in
`MainApp/DisplayModes.swift` and `MainApp/DisplayArrangement.swift`, which
`Package.swift` also builds as a library for unit tests. Run them with:

```sh
swift test
```
