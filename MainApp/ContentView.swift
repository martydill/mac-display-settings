import SwiftUI

struct ContentView: View {
    @EnvironmentObject var manager: DisplayManager

    var body: some View {
        ZStack(alignment: .top) {
            detailPane
            if let change = manager.pendingChange {
                // At the top, because a new low resolution can push the window's bottom edge off the screen.
                RevertConfirmationBar(change: change)
                    .environmentObject(manager)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: manager.pendingChange?.id)
        .alert("Display Settings", isPresented: errorBinding) {
            Button("OK", role: .cancel) { manager.lastError = nil }
        } message: {
            Text(manager.lastError ?? "")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { manager.lastError != nil }, set: { if !$0 { manager.lastError = nil } })
    }

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Display")
                    .font(.system(size: 28, weight: .bold))

                if manager.displays.isEmpty {
                    emptyState
                } else {
                    arrangementSection

                    if let display = manager.selectedDisplay {
                        Divider()
                        selectedDisplayHeader(display)
                        scaleSection(display)
                        refreshRateSection(display)
                        displayModeSection
                        advancedDisplaySection(display)
                    }
                }
            }
            .padding(28)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("No displays detected", systemImage: "display.trianglebadge.exclamationmark")
                .font(.title3.bold())
            Text("This can happen right after a monitor is connected or disconnected. Try Detect, or check your cable/dock connection.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Button("Detect") { manager.reload() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 40)
    }

    private var arrangementSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Rearrange your displays")
                    .font(.title3.bold())
                Spacer()
                Button("Identify") { manager.identifyDisplays() }
                Button("Detect") { manager.reload() }
                    .disabled(manager.hasPendingChange)
            }
            if !manager.canRearrange {
                Text("Finish or revert the pending display change before rearranging displays.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ArrangementCanvas()
                .environmentObject(manager)
                .frame(height: 260)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .underPageBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.25)))
                .opacity(manager.canRearrange ? 1 : 0.6)
        }
    }

    private func selectedDisplayHeader(_ display: DisplayInfo) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if manager.displays.count > 1 {
                    // Keyboard and VoiceOver path for switching displays; the canvas is pointer-driven.
                    Picker("Display", selection: $manager.selectedDisplayID) {
                        ForEach(manager.displays) { d in
                            Text(d.name).tag(Optional(d.id))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .font(.title3.bold())
                    .accessibilityLabel("Selected display")
                } else {
                    Text(display.name).font(.title3.bold())
                }
                Text(display.isMain ? "Main display" : (display.isMirrored ? "Mirrored display" : "Extended display"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !display.isMain && !display.isMirrored {
                Button("Make this my main display") { manager.makeMain(display) }
                    .disabled(manager.hasPendingChange)
            }
        }
    }

    private func scaleSection(_ display: DisplayInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Scale").font(.headline)

            Picker("", selection: currentResolutionBinding(display)) {
                ForEach(display.resolutionOptions) { option in
                    Text(scaleLabel(option, for: display))
                        .tag(Optional(option))
                }
            }
            .labelsHidden()
            .frame(maxWidth: 380, alignment: .leading)
            .accessibilityLabel("Display scale and effective resolution")
            .disabled(manager.hasPendingChange || display.isMirrored)
        }
    }

    private func scaleLabel(_ option: DisplayResolutionOption, for display: DisplayInfo) -> String {
        var label = option.label
        if display.recommendedResolution?.id == option.id {
            label += "  — Recommended"
        }
        return label
    }

    private func currentResolutionBinding(_ display: DisplayInfo) -> Binding<DisplayResolutionOption?> {
        Binding(
            get: { display.currentResolutionOption },
            set: { newValue in
                guard let newValue else { return }
                manager.setResolution(newValue, for: display)
            }
        )
    }

    private func refreshRateSection(_ display: DisplayInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Refresh rate").font(.headline)

            Picker("", selection: currentRefreshRateBinding(display)) {
                ForEach(display.refreshRateOptions) { option in
                    Text(option.label).tag(Optional(option))
                }
            }
            .labelsHidden()
            .frame(maxWidth: 240, alignment: .leading)
            .accessibilityLabel("Refresh rate")
            .disabled(manager.hasPendingChange || display.isMirrored)
        }
    }

    private func currentRefreshRateBinding(_ display: DisplayInfo) -> Binding<DisplayRefreshRateOption?> {
        Binding(
            get: {
                guard let current = display.currentMode else { return nil }
                return display.refreshRateOptions.first { abs($0.rate - current.refreshRate) < 0.01 }
            },
            set: { newValue in
                guard let newValue else { return }
                manager.setRefreshRate(newValue, for: display)
            }
        )
    }

    private var displayModeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Display mode").font(.headline)
            Picker("", selection: Binding(
                get: { manager.multiDisplayMode },
                set: { if let mode = $0 { manager.setMultiDisplayMode(mode) } }
            )) {
                if manager.multiDisplayMode == nil {
                    Text("Some displays duplicated").tag(DisplayManager.MultiDisplayMode?.none)
                }
                ForEach(DisplayManager.MultiDisplayMode.allCases) { mode in
                    Text(mode.rawValue).tag(Optional(mode))
                }
            }
            .labelsHidden()
            .frame(maxWidth: 300, alignment: .leading)
            .accessibilityLabel("Display mode")
            .disabled(!manager.canChangeMultiDisplayMode)
        }
    }

    private func advancedDisplaySection(_ display: DisplayInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Advanced display").font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 7) {
                GridRow { Text("Display").foregroundStyle(.secondary); Text(display.name) }
                GridRow { Text("Connection").foregroundStyle(.secondary); Text(display.connectionDescription) }
                GridRow { Text("Effective resolution").foregroundStyle(.secondary); Text(display.effectiveResolutionLabel) }
                GridRow { Text("Physical resolution").foregroundStyle(.secondary); Text(display.physicalResolutionLabel) }
                GridRow { Text("Refresh rate").foregroundStyle(.secondary); Text(display.currentRefreshRateLabel) }
                GridRow { Text("Physical size").foregroundStyle(.secondary); Text(display.physicalSizeLabel) }
                GridRow { Text("Color space").foregroundStyle(.secondary); Text(display.colorSpaceName) }
                GridRow { Text("Vendor / model").foregroundStyle(.secondary); Text("\(display.vendorNumber) / \(display.modelNumber)") }
                if display.serialNumber != 0 && display.serialNumber != UInt32.max {
                    GridRow { Text("Serial").foregroundStyle(.secondary); Text(String(display.serialNumber)) }
                }
                GridRow { Text("Display ID").foregroundStyle(.secondary); Text(String(display.id)) }
            }
            .font(.callout)
        }
        .padding(.top, 4)
    }

}

private struct RevertConfirmationBar: View {
    @EnvironmentObject var manager: DisplayManager
    let change: PendingDisplayChange

    var body: some View {
        HStack(spacing: 16) {
            Text("\(change.prompt) Reverting in \(change.secondsRemaining)s.")
                .font(.callout)
            // Return deliberately does nothing: pressed blindly on an unreadable screen, it must not save the change.
            Button("Revert") { manager.revertPendingChange() }
                .keyboardShortcut(.cancelAction)
                .accessibilityHint("Undoes the change immediately")
            Button("Keep Changes") { manager.confirmPendingChange() }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(radius: 8)
        .accessibilityElement(children: .contain)
    }
}

private struct ArrangementCanvas: View {
    @EnvironmentObject var manager: DisplayManager
    @State private var dragOffsets: [CGDirectDisplayID: CGSize] = [:]

    var body: some View {
        GeometryReader { geo in
            let bounds = unionFrame()
            let scale = canvasScale(for: bounds, size: geo.size)
            let canvasCenter = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let contentCenter = CGPoint(x: bounds.midX * scale, y: bounds.midY * scale)

            ZStack {
                ForEach(manager.displays) { display in
                    let rect = CGRect(
                        x: display.frame.origin.x * scale,
                        y: display.frame.origin.y * scale,
                        width: display.frame.width * scale,
                        height: display.frame.height * scale
                    )
                    let offset = dragOffsets[display.id] ?? .zero
                    let isDraggable = !display.isMain && !display.isMirrored && manager.canRearrange

                    DisplayTile(display: display, isSelected: display.id == manager.selectedDisplayID)
                        .frame(width: max(rect.width, 60), height: max(rect.height, 40))
                        .position(
                            x: canvasCenter.x - contentCenter.x + rect.midX + offset.width,
                            y: canvasCenter.y - contentCenter.y + rect.midY + offset.height
                        )
                        .onTapGesture { manager.selectedDisplayID = display.id }
                        .accessibilityAction { manager.selectedDisplayID = display.id }
                        .accessibilityLabel("\(display.name)\(display.isMain ? ", main display" : "")")
                        .accessibilityHint(accessibilityHint(for: display))
                        .accessibilityAddTraits(display.id == manager.selectedDisplayID ? [.isButton, .isSelected] : .isButton)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    guard isDraggable else { return }
                                    dragOffsets[display.id] = snappedOffset(for: display, translation: value.translation, scale: scale)
                                }
                                .onEnded { value in
                                    guard isDraggable else { return }
                                    let newOrigin = CGPoint(
                                        x: display.frame.origin.x + value.translation.width / scale,
                                        y: display.frame.origin.y + value.translation.height / scale
                                    )
                                    dragOffsets[display.id] = snappedOffset(for: display, translation: value.translation, scale: scale)
                                    // On success, hold the tile in place until the reload delivers the new frame.
                                    if !manager.moveDisplay(display, to: newOrigin) {
                                        dragOffsets[display.id] = nil
                                    }
                                }
                        )
                }
            }
        }
        .padding(20)
        .onReceive(manager.$displays) { _ in dragOffsets = [:] }
    }

    private func accessibilityHint(for display: DisplayInfo) -> String {
        if display.isMain { return "Selects this display. The main display cannot be dragged." }
        if display.isMirrored { return "Selects this display. Mirrored displays cannot be dragged." }
        return "Selects this display. Drag to reposition it."
    }

    private func snappedOffset(for display: DisplayInfo, translation: CGSize, scale: CGFloat) -> CGSize {
        let proposed = CGPoint(
            x: display.frame.origin.x + translation.width / scale,
            y: display.frame.origin.y + translation.height / scale
        )
        let snapped = manager.snappedOrigin(for: display, proposedOrigin: proposed)
        return CGSize(
            width: (snapped.x - display.frame.origin.x) * scale,
            height: (snapped.y - display.frame.origin.y) * scale
        )
    }

    private func unionFrame() -> CGRect {
        manager.displays.reduce(CGRect.null) { $0.union($1.frame) }
    }

    private func canvasScale(for bounds: CGRect, size: CGSize) -> CGFloat {
        guard bounds.width > 0, bounds.height > 0 else { return 0.1 }
        let horizontal = max(0.01, (size.width - 40) / bounds.width)
        let vertical = max(0.01, (size.height - 40) / bounds.height)
        return min(0.22, horizontal, vertical)
    }
}

private struct DisplayTile: View {
    let display: DisplayInfo
    let isSelected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.2))
            .overlay(
                VStack(spacing: 2) {
                    Image(systemName: display.isMain ? "menubar.rectangle" : "display")
                    Text(display.name)
                        .font(.caption2)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                }
                .foregroundStyle(isSelected ? Color.white : Color.primary)
            )
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.6), lineWidth: isSelected ? 2 : 0))
            .shadow(radius: 2)
    }
}
