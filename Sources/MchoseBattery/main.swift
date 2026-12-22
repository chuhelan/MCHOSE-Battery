import AppKit
import Combine
import CryptoKit
import IOKit.hid
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
@preconcurrency import UserNotifications

// MARK: - App Entry Point

private var appDelegate: AppDelegate?

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    appDelegate = delegate
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}

// MARK: - App Delegate & Native Menu Bar

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private let model = BatteryModel()
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var headerHostingView: NSHostingView<MenuHeaderView>!
    private var headerItem: NSMenuItem!
    private var closeWindowMenuItem: NSMenuItem!
    private var copyMenuItem: NSMenuItem!
    private var appQuitMenuItem: NSMenuItem!
    private var refreshItem: NSMenuItem!
    private var stabilityItem: NSMenuItem!
    private var batteryHistoryItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!
    private var settingsItem: NSMenuItem!
    private var updatesItem: NSMenuItem!
    private var logItem: NSMenuItem!
    private var quitItem: NSMenuItem!
    private var settingsWindow: NSWindow?
    private var stabilityWindow: NSWindow?
    private var batteryHistoryWindow: NSWindow?
    private var updatesWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
        }

        setupHiddenMainMenu()
        setupStatusBarMenu()
        bindModel()
    }

    private func setupHiddenMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        closeWindowMenuItem = appMenu.addItem(withTitle: "", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        copyMenuItem = appMenu.addItem(withTitle: "", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        appMenu.addItem(.separator())
        appQuitMenuItem = appMenu.addItem(withTitle: "", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApp.mainMenu = mainMenu
        updateMainMenuTitles()
    }

    private func setupStatusBarMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        headerHostingView = NSHostingView(rootView: MenuHeaderView(model: model))
        let headerSize = headerHostingView.fittingSize
        headerHostingView.frame = NSRect(x: 0, y: 0, width: max(292, headerSize.width), height: headerSize.height)
        headerItem = NSMenuItem()
        headerItem.view = headerHostingView
        menu.addItem(headerItem)

        menu.addItem(.separator())

        refreshItem = NSMenuItem(title: "", action: #selector(refreshClicked), keyEquivalent: "r")
        refreshItem.target = self
        refreshItem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        menu.addItem(refreshItem)

        stabilityItem = NSMenuItem(title: "", action: #selector(openStability), keyEquivalent: "d")
        stabilityItem.target = self
        stabilityItem.image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: nil)
        menu.addItem(stabilityItem)

        batteryHistoryItem = NSMenuItem(title: "", action: #selector(openBatteryHistory), keyEquivalent: "b")
        batteryHistoryItem.target = self
        batteryHistoryItem.image = NSImage(systemSymbolName: "chart.xyaxis.line", accessibilityDescription: nil)
        menu.addItem(batteryHistoryItem)

        menu.addItem(.separator())

        launchAtLoginItem = NSMenuItem(title: "", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        settingsItem = NSMenuItem(title: "", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        updatesItem = NSMenuItem(title: "", action: #selector(openUpdates), keyEquivalent: "u")
        updatesItem.target = self
        updatesItem.image = NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: nil)
        menu.addItem(updatesItem)

        menu.addItem(.separator())

        logItem = NSMenuItem(title: "", action: #selector(revealLog), keyEquivalent: "l")
        logItem.target = self
        logItem.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
        menu.addItem(logItem)

        menu.addItem(.separator())

        quitItem = NSMenuItem(title: "", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        updateStatusBarButton()
        updateMenuItems()
    }

    private func bindModel() {
        model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updateLocalizedChrome()
                }
            }
            .store(in: &cancellables)
    }

    private func updateLocalizedChrome() {
        updateMainMenuTitles()
        updateStatusBarButton()
        updateMenuItems()
        settingsWindow?.title = model.strings.settingsWindowTitle
        stabilityWindow?.title = model.strings.stabilityWindowTitle
        batteryHistoryWindow?.title = model.strings.batteryHistoryWindowTitle
        updatesWindow?.title = model.strings.updatesWindowTitle
    }

    private func updateMainMenuTitles() {
        let s = model.strings
        closeWindowMenuItem?.title = s.closeWindow
        copyMenuItem?.title = s.copy
        appQuitMenuItem?.title = s.quitApp
    }

    private func updateStatusBarButton() {
        guard let button = statusItem.button else { return }
        let titleFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let showSignal = model.signalDisplayMode.showInMenuBar
        let signalBars = model.signalBars
        let signalActive = model.isSignalBarActive

        switch model.menuBarStyle {
        case .iconAndText:
            let img = makeMenuBarIcon(
                symbolName: model.menuBarIconName,
                includeSignal: showSignal,
                signalBars: signalBars,
                signalActive: signalActive
            )
            button.image = img
            button.imagePosition = .imageLeading
            button.attributedTitle = NSAttributedString(
                string: model.menuBarText,
                attributes: [.font: titleFont]
            )
        case .textOnly:
            if showSignal {
                button.image = makeSignalBarsImage(bars: signalBars, active: signalActive)
                button.imagePosition = .imageTrailing
            } else {
                button.image = nil
                button.imagePosition = .noImage
            }
            button.attributedTitle = NSAttributedString(
                string: model.menuBarTextOnly,
                attributes: [.font: titleFont]
            )
        case .iconOnly:
            let img = makeMenuBarIcon(
                symbolName: model.menuBarIconName,
                includeSignal: showSignal,
                signalBars: signalBars,
                signalActive: signalActive
            )
            button.image = img
            button.imagePosition = .imageOnly
            button.title = ""
        }
    }

    private func makeMenuBarIcon(
        symbolName: String,
        includeSignal: Bool,
        signalBars: Int,
        signalActive: Bool
    ) -> NSImage? {
        guard let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: "MCHOSE Battery") else {
            return nil
        }
        base.isTemplate = true
        guard includeSignal else { return base }

        let signalSize = NSSize(width: 13, height: 11)
        let gap: CGFloat = 3.5
        let baseSize = base.size
        let totalSize = NSSize(
            width: ceil(baseSize.width + gap + signalSize.width),
            height: ceil(max(baseSize.height, signalSize.height))
        )

        let combined = NSImage(size: totalSize, flipped: false) { rect in
            let baseY = (rect.height - baseSize.height) / 2
            base.draw(
                in: NSRect(x: 0, y: baseY, width: baseSize.width, height: baseSize.height),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )
            let sigOrigin = NSPoint(x: baseSize.width + gap, y: (rect.height - signalSize.height) / 2)
            Self.drawSignalBars(
                in: NSRect(origin: sigOrigin, size: signalSize),
                litBars: signalBars,
                active: signalActive
            )
            return true
        }
        combined.isTemplate = true
        return combined
    }

    private func makeSignalBarsImage(bars: Int, active: Bool) -> NSImage {
        let size = NSSize(width: 13, height: 11)
        let image = NSImage(size: size, flipped: false) { rect in
            Self.drawSignalBars(in: rect, litBars: bars, active: active)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawSignalBars(in rect: NSRect, litBars: Int, active: Bool) {
        let totalBars = 4
        let barWidth: CGFloat = 2.1
        let spacing: CGFloat = (rect.width - CGFloat(totalBars) * barWidth) / CGFloat(totalBars - 1)
        let heights: [CGFloat] = [0.30, 0.52, 0.76, 1.0]

        for index in 0..<totalBars {
            let x = rect.minX + CGFloat(index) * (barWidth + spacing)
            let h = max(2.5, rect.height * heights[index])
            let barRect = NSRect(x: x, y: rect.minY, width: barWidth, height: h)
            let path = NSBezierPath(roundedRect: barRect, xRadius: barWidth / 2, yRadius: barWidth / 2)
            let isLit = active && index < litBars
            let alpha: CGFloat = isLit ? 1.0 : 0.28
            NSColor.black.withAlphaComponent(alpha).setFill()
            path.fill()
        }
    }

    private func updateMenuItems() {
        let s = model.strings
        refreshItem.title = model.isScanning ? s.scanning : s.refreshNow
        refreshItem.isEnabled = !model.isScanning
        stabilityItem.title = s.stabilityMenu
        batteryHistoryItem.title = s.batteryHistoryMenu

        launchAtLoginItem.isEnabled = model.canConfigureLaunchAtLogin
        launchAtLoginItem.state = model.launchAtLoginEnabled ? .on : .off
        if !model.canConfigureLaunchAtLogin {
            launchAtLoginItem.title = s.launchAtLoginRequiresApp
        } else if model.launchAtLoginNeedsApproval {
            launchAtLoginItem.title = s.launchAtLoginNeedsApprovalMenu
        } else {
            launchAtLoginItem.title = s.launchAtLogin
        }

        settingsItem.title = s.settingsMenu
        updatesItem.title = model.updatesMenuItemTitle
        updatesItem.image = NSImage(
            systemSymbolName: model.hasAvailableUpdate ? "arrow.down.circle.fill" : "arrow.down.circle",
            accessibilityDescription: nil
        )
        logItem.title = s.revealLogMenu
        quitItem.title = s.quitApp
    }

    func menuWillOpen(_ menu: NSMenu) {
        model.refreshLoginItemStatus()
        model.scanIfStale(minInterval: 5)
        updateMenuItems()
        let headerSize = headerHostingView.fittingSize
        headerHostingView.frame = NSRect(
            x: 0,
            y: 0,
            width: max(model.signalDisplayMode.showInDropdown ? 296 : 278, headerSize.width),
            height: headerSize.height
        )
        headerHostingView.layoutSubtreeIfNeeded()
    }

    @objc private func refreshClicked() {
        model.scan()
    }

    @objc private func toggleLaunchAtLogin() {
        if model.launchAtLoginNeedsApproval {
            model.openLoginItemsSettings()
            return
        }
        model.setLaunchAtLogin(!model.launchAtLoginEnabled)
    }

    @objc private func revealLog() {
        model.revealLog()
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let hostingController = NSHostingController(
                rootView: SettingsView(
                    model: model,
                    onOpenStability: { [weak self] in self?.openStability() },
                    onOpenBatteryHistory: { [weak self] in self?.openBatteryHistory() },
                    onOpenUpdates: { [weak self] in self?.openUpdates() }
                )
            )
            let window = NSWindow(contentViewController: hostingController)
            window.title = model.strings.settingsWindowTitle
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 460, height: 646))
            window.center()
            settingsWindow = window
        } else {
            settingsWindow?.title = model.strings.settingsWindowTitle
        }
        model.refreshLoginItemStatus()
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openBatteryHistory() {
        if batteryHistoryWindow == nil {
            let hostingController = NSHostingController(rootView: BatteryHistoryView(model: model))
            let window = NSWindow(contentViewController: hostingController)
            window.title = model.strings.batteryHistoryWindowTitle
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 500, height: 632))
            window.center()
            batteryHistoryWindow = window
        } else {
            batteryHistoryWindow?.title = model.strings.batteryHistoryWindowTitle
        }
        batteryHistoryWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openUpdates() {
        if updatesWindow == nil {
            let hostingController = NSHostingController(rootView: UpdatesView(model: model))
            let window = NSWindow(contentViewController: hostingController)
            window.title = model.strings.updatesWindowTitle
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 450, height: 420))
            window.center()
            updatesWindow = window
        } else {
            updatesWindow?.title = model.strings.updatesWindowTitle
        }
        updatesWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.checkForUpdatesIfNeededForManualOpen()
    }

    @objc private func openStability() {
        if stabilityWindow == nil {
            let view = StabilityView(model: model)
            let hostingController = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: hostingController)
            window.title = model.strings.stabilityWindowTitle
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 480, height: 620))
            window.center()
            stabilityWindow = window
        } else {
            stabilityWindow?.title = model.strings.stabilityWindowTitle
        }
        stabilityWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === stabilityWindow {
            model.cancelBurstStabilityTest()
            model.setLiveStabilityMonitoring(false)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = response.notification.request.identifier
        if id == "mchose-update-available" {
            Task { @MainActor [weak self] in
                self?.openUpdates()
            }
        }
        completionHandler()
    }
}

// MARK: - Native Control Center-Style Menu Header

private struct SignalBarsView: View {
    let bars: Int
    let active: Bool
    let tint: Color
    var barWidth: CGFloat = 2.5
    var spacing: CGFloat = 2
    var height: CGFloat = 12

    var body: some View {
        let fractions: [CGFloat] = [0.30, 0.52, 0.76, 1.0]
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(0..<4, id: \.self) { index in
                let isLit = active && index < bars
                RoundedRectangle(cornerRadius: barWidth / 2)
                    .fill(isLit ? tint : Color.primary.opacity(0.18))
                    .frame(width: barWidth, height: max(3, height * fractions[index]))
            }
        }
        .frame(height: height, alignment: .bottom)
    }
}

private struct MenuHeaderView: View {
    @ObservedObject var model: BatteryModel

    var body: some View {
        let s = model.strings
        VStack(alignment: .leading, spacing: 6) {
            Text(s.deviceHeader)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(model.headerCircleColor)
                        .frame(width: 28, height: 28)
                    Image(systemName: "computermouse.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(model.headerIconColor)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("MCHOSE A7 Pro")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(model.statusSubtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if let level = model.displayedLevel {
                    HStack(spacing: 4) {
                        Text("\(level)%")
                            .font(.system(size: 12, weight: .regular))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Image(systemName: model.batterySymbolName)
                            .font(.system(size: 14))
                            .foregroundStyle(model.batterySymbolColor)
                    }
                } else {
                    Text("—")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }
            }

            if model.signalDisplayMode.showInDropdown {
                HStack(spacing: 6) {
                    SignalBarsView(
                        bars: model.signalBars,
                        active: model.isSignalBarActive,
                        tint: model.signalTintColor,
                        barWidth: 2.2,
                        spacing: 1.6,
                        height: 10
                    )
                    Text(model.headerSignalLine)
                        .font(.system(size: 11))
                        .foregroundStyle(model.hasSignalWarning ? model.signalTintColor : .secondary)
                        .lineLimit(1)
                }
                .padding(.leading, 38)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(width: model.signalDisplayMode.showInDropdown ? 296 : 278, alignment: .leading)
    }
}

// MARK: - Connection Stability & Signal Monitor Window

private struct StabilityView: View {
    @ObservedObject var model: BatteryModel

    var body: some View {
        let s = model.strings
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Hero signal summary card
                GroupBox {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(model.signalTintColor.opacity(0.14))
                                    .frame(width: 52, height: 52)
                                SignalBarsView(
                                    bars: model.signalBars,
                                    active: model.isSignalBarActive,
                                    tint: model.signalTintColor,
                                    barWidth: 4.2,
                                    spacing: 3,
                                    height: 24
                                )
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(model.signalQualityTitle)
                                        .font(.system(size: 17, weight: .semibold))
                                    if let score = model.stabilityScore {
                                        Text(s.stabilityScoreBadge(score))
                                            .font(.system(size: 11, weight: .medium))
                                            .monospacedDigit()
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(model.signalTintColor.opacity(0.16), in: Capsule())
                                            .foregroundStyle(model.signalTintColor)
                                    }
                                }
                                Text(model.stabilitySubtitle)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }

                            Spacer()
                        }

                        Divider()

                        HStack(spacing: 8) {
                            if let progress = model.burstTestProgress {
                                Button {
                                    model.cancelBurstStabilityTest()
                                } label: {
                                    Label(
                                        model.isWaitingForMouseMovement
                                            ? s.waitingForMouseMoveProgress(progress.done, progress.total)
                                            : s.burstTestingProgress(progress.done, progress.total),
                                        systemImage: "stop.circle"
                                    )
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                                .controlSize(.small)
                            } else {
                                Button {
                                    model.runStabilityBurstTest()
                                } label: {
                                    Label(s.quickTestButton, systemImage: "bolt.horizontal.circle")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(model.isReceiverDisconnected)
                            }

                            Toggle(isOn: Binding(
                                get: { model.liveStabilityMonitoring },
                                set: { model.setLiveStabilityMonitoring($0) }
                            )) {
                                Label(
                                    model.liveStabilityMonitoring ? s.liveMonitorActive : s.liveMonitorButton,
                                    systemImage: model.liveStabilityMonitoring ? "pause.circle" : "waveform.path.ecg"
                                )
                            }
                            .toggleStyle(.button)
                            .controlSize(.small)
                            .disabled(model.burstTestProgress != nil || model.isReceiverDisconnected)

                            Spacer()

                            Button(s.resetStatsButton) {
                                model.resetStabilityStats()
                            }
                            .controlSize(.small)
                        }

                        if model.liveStabilityMonitoring && model.isWaitingForMouseMovement {
                            HStack(spacing: 6) {
                                Image(systemName: "computermouse")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(s.liveMonitorWaitingMouse)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Text(s.stabilityHowItWorksText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(4)
                }

                // 2x2 Key Metrics Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    MetricTile(
                        title: s.metricLatencyTitle,
                        value: model.latestLatencyText,
                        detail: model.latencyDetailText,
                        tint: model.latencyTintColor
                    )
                    MetricTile(
                        title: s.metricPacketLossTitle,
                        value: model.packetLossText,
                        detail: model.packetLossDetailText,
                        tint: model.packetLossTintColor
                    )
                    MetricTile(
                        title: s.metricUSBDropsTitle,
                        value: s.countTimes(model.usbDisconnectCount),
                        detail: model.usbDropsDetailText,
                        tint: model.usbDisconnectCount > 0 ? .orange : .secondary
                    )
                    MetricTile(
                        title: s.metricSamplesTitle,
                        value: s.countTimes(model.activeSampleCount),
                        detail: model.sleepSampleDetailText,
                        tint: .secondary
                    )
                }

                // Recent Sample Timeline
                GroupBox(s.timelineSectionTitle) {
                    VStack(alignment: .leading, spacing: 8) {
                        if model.timelineSamples.isEmpty {
                            Text(s.timelineEmptyHint)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 58, alignment: .center)
                        } else {
                            HStack(alignment: .bottom, spacing: 4) {
                                ForEach(model.timelineSamples) { sample in
                                    VStack(spacing: 2) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(sampleColor(sample))
                                            .frame(height: sampleHeight(sample))
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: 52, alignment: .bottom)
                                    .help(sampleTooltip(sample, s: s))
                                }
                            }
                            .frame(height: 54, alignment: .bottom)
                            .padding(.top, 4)

                            HStack(spacing: 12) {
                                LegendDot(color: .green, label: s.legendNormal)
                                LegendDot(color: .orange, label: s.legendSlow)
                                LegendDot(color: .red, label: s.legendDrop)
                                LegendDot(color: Color.secondary.opacity(0.45), label: s.legendSleep)
                                Spacer()
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(4)
                }

                // Diagnosis & Troubleshooting Tips
                GroupBox(s.diagnosisSectionTitle) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(model.diagnosticHints.enumerated()), id: \.offset) { _, hint in
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: hint.icon)
                                    .font(.system(size: 12))
                                    .foregroundStyle(hint.color)
                                    .frame(width: 16, alignment: .center)
                                    .padding(.top, 1)
                                Text(hint.text)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .frame(width: 480, height: 620)
    }

    private func sampleColor(_ sample: LinkSample) -> Color {
        switch sample.kind {
        case .success(let latencyMs, let attempts):
            if latencyMs > 25 || attempts > 1 { return .orange }
            return .green
        case .activeDrop:
            return .red
        case .sleep:
            return Color.secondary.opacity(0.4)
        }
    }

    private func sampleHeight(_ sample: LinkSample) -> CGFloat {
        switch sample.kind {
        case .success(let latencyMs, _):
            let clamped = min(max(latencyMs, 5), 80)
            return CGFloat(10 + (clamped / 80.0) * 34)
        case .activeDrop:
            return 50
        case .sleep:
            return 8
        }
    }

    private func sampleTooltip(_ sample: LinkSample, s: AppStrings) -> String {
        let time = BatteryModel.shortTimestamp(sample.timestamp)
        switch sample.kind {
        case .success(let latencyMs, let attempts):
            return "\(time) · \(Int(latencyMs.rounded())) ms (×\(attempts))"
        case .activeDrop(let latencyMs):
            return "\(time) · \(s.legendDrop) (\(Int(latencyMs.rounded())) ms)"
        case .sleep:
            return "\(time) · \(s.legendSleep)"
        }
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let detail: String
    let tint: Color

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 18, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint == .secondary ? .primary : tint)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
        }
    }
}

private struct LegendDot: View {
    let color: Color
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
        }
    }
}

// MARK: - GitHub Release Updates Window

private struct UpdatesView: View {
    @ObservedObject var model: BatteryModel

    var body: some View {
        let s = model.strings
        VStack(alignment: .leading, spacing: 14) {
            // App header
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("MCHOSE Battery")
                        .font(.system(size: 16, weight: .semibold))
                    Text(s.currentVersionText("v\(AppMetadata.version) (\(AppMetadata.buildNumber))"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // Status card
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        statusIcon
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.updateStatusTitle)
                                .font(.system(size: 13, weight: .semibold))
                            Text(model.updateStatusSubtitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }

                    if case .downloading(_, let progress, let received, let total) = model.updateState {
                        VStack(alignment: .leading, spacing: 4) {
                            if total > 0 {
                                ProgressView(value: progress)
                                Text("\(Int((progress * 100).rounded()))% · \(formatBytes(received)) / \(formatBytes(total))")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            } else {
                                ProgressView()
                                    .controlSize(.small)
                                Text(formatBytes(received))
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(4)
            }

            // Release notes (when release info is available)
            if let release = model.activeReleaseInfo {
                GroupBox(s.releaseNotesTitle(release.displayVersion)) {
                    ScrollView {
                        Text(release.notes.isEmpty ? s.noReleaseNotesText : release.notes)
                            .font(.system(size: 12))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(4)
                    }
                    .frame(minHeight: 110, maxHeight: 150)
                }
            } else {
                Spacer(minLength: 0)
            }

            // Auto-check toggle
            Toggle(s.autoCheckUpdatesLabel, isOn: $model.autoCheckForUpdates)
                .font(.system(size: 12))

            // Footer buttons
            HStack(spacing: 8) {
                Button(s.openReleasesPageButton) {
                    model.openGitHubReleasesPage()
                }
                .controlSize(.regular)

                Button(s.checkAgainButton) {
                    model.checkForUpdates(manual: true)
                }
                .controlSize(.regular)
                .disabled(model.isUpdateBusy)

                Spacer()

                if let actionTitle = model.primaryUpdateActionTitle {
                    Button(actionTitle) {
                        model.performPrimaryUpdateAction()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(model.isUpdateBusy)
                }
            }
        }
        .padding(20)
        .frame(width: 450, height: 420)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch model.updateState {
        case .idle, .checking, .installing:
            ProgressView()
                .controlSize(.small)
                .frame(width: 24, height: 24)
        case .upToDate:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.green)
        case .available, .downloading, .readyToInstall:
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.accentColor)
        case .noReleasesYet:
            Image(systemName: "info.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.orange)
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - Battery Usage & History Window

private struct BatteryHistoryView: View {
    @ObservedObject var model: BatteryModel

    var body: some View {
        let s = model.strings
        let records = model.filteredBatteryHistory
        let stats = model.batteryUsageStats

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                // Top bar: current battery + range selector
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: model.batterySymbolName)
                            .font(.system(size: 20))
                            .foregroundStyle(model.batterySymbolColor)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(model.displayedLevel.map { "\($0)%" } ?? "—")
                                .font(.system(size: 18, weight: .semibold))
                                .monospacedDigit()
                            Text(model.statusSubtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    Picker("", selection: $model.selectedHistoryRange) {
                        ForEach(BatteryHistoryRange.allCases) { range in
                            Text(range.title(in: s.lang)).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)
                }

                // 2x2 Usage Summary Tiles
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    MetricTile(
                        title: s.historyDrainTileTitle,
                        value: "-\(stats.totalDrained)%",
                        detail: s.historyChargedDetail(stats.totalCharged),
                        tint: stats.totalDrained > 0 ? .primary : .secondary
                    )
                    MetricTile(
                        title: s.historyRateTileTitle,
                        value: stats.drainRatePerHour.map { String(format: "%.1f%%/h", $0) } ?? "—",
                        detail: stats.drainRatePerHour != nil ? s.historyRateValidDetail : s.historyCollectingDetail,
                        tint: .secondary
                    )
                    MetricTile(
                        title: s.historyEstimateTileTitle,
                        value: model.formattedEstimatedRemaining(stats: stats),
                        detail: model.estimateDetailText(stats: stats),
                        tint: model.estimateTintColor(stats: stats)
                    )
                    MetricTile(
                        title: s.historyLastChargeTileTitle,
                        value: model.lastChargeValueText,
                        detail: model.lastChargeDetailText,
                        tint: model.lastChargeTintColor
                    )
                }

                // Battery Curve Chart
                GroupBox(s.historyChartTitle(records.count)) {
                    VStack(alignment: .leading, spacing: 6) {
                        if records.isEmpty {
                            Text(s.historyEmptyChartHint)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 132, alignment: .center)
                        } else {
                            BatteryCurveChart(
                                records: records,
                                range: model.selectedHistoryRange,
                                lowThreshold: model.lowBatteryThreshold
                            )
                            .frame(height: 128)

                            HStack {
                                Text(BatteryModel.shortDateTime(records.first!.timestamp))
                                Spacer()
                                if let minLvl = records.map(\.level).min(),
                                   let maxLvl = records.map(\.level).max() {
                                    Text(s.historyRangeMinMax(min: minLvl, max: maxLvl))
                                }
                                Spacer()
                                Text(BatteryModel.shortDateTime(records.last!.timestamp))
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        }
                    }
                    .padding(6)
                }

                // Recent Records List
                GroupBox(s.historyRecentRecordsTitle) {
                    if records.isEmpty {
                        Text(s.historyNoRecords)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 96, alignment: .center)
                    } else {
                        let displayItems = Array(records.reversed().prefix(80))
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(Array(displayItems.enumerated()), id: \.element.id) { index, item in
                                    let olderItem = index + 1 < displayItems.count ? displayItems[index + 1] : nil
                                    let delta = olderItem.map { item.level - $0.level }
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(item.charging ? Color.green : (item.level <= model.lowBatteryThreshold ? Color.red : Color.accentColor))
                                            .frame(width: 6, height: 6)
                                        Text(BatteryModel.shortDateTime(item.timestamp))
                                            .font(.system(size: 11.5))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                        Text(item.charging ? s.historyStateCharging : s.historyStateDischarging)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(item.charging ? .green : .secondary)
                                        Spacer()
                                        if let delta, delta != 0 {
                                            Text(delta > 0 ? "+\(delta)%" : "\(delta)%")
                                                .font(.system(size: 11))
                                                .monospacedDigit()
                                                .foregroundStyle(delta > 0 ? .green : .secondary)
                                        }
                                        Text("\(item.level)%")
                                            .font(.system(size: 12, weight: .semibold))
                                            .monospacedDigit()
                                            .frame(width: 38, alignment: .trailing)
                                    }
                                    .padding(.vertical, 2)
                                    .padding(.horizontal, 6)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .frame(height: 120)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 14)

            Spacer(minLength: 0)

            Divider()

            // Pinned Footer Actions with proper macOS bottom margin
            HStack(spacing: 10) {
                Button(s.exportCSVButton) {
                    model.exportBatteryHistoryCSV()
                }
                .controlSize(.regular)
                .disabled(model.batteryHistory.isEmpty)

                Spacer()

                Button(s.clearHistoryButton, role: .destructive) {
                    model.clearBatteryHistory()
                }
                .controlSize(.regular)
                .disabled(model.batteryHistory.isEmpty)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 500, height: 632)
    }
}

private struct BatteryCurveChart: View {
    let records: [BatteryRecord]
    let range: BatteryHistoryRange
    let lowThreshold: Int

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let height = max(1, geo.size.height)
            let leftPad: CGFloat = 34
            let rightPad: CGFloat = 6
            let topPad: CGFloat = 8
            let bottomPad: CGFloat = 8
            let plotW = max(1, width - leftPad - rightPad)
            let plotH = max(1, height - topPad - bottomPad)

            let startT = records.first?.timestamp.timeIntervalSince1970 ?? 0
            let endT = max(startT + 60, records.last?.timestamp.timeIntervalSince1970 ?? (startT + 60))
            let span = endT - startT

            let points: [(pt: CGPoint, record: BatteryRecord)] = records.map { rec in
                let xRatio: CGFloat = records.count == 1
                    ? 0.5
                    : CGFloat((rec.timestamp.timeIntervalSince1970 - startT) / span)
                let yRatio = CGFloat(1.0 - Double(min(100, max(0, rec.level))) / 100.0)
                return (
                    CGPoint(x: leftPad + xRatio * plotW, y: topPad + yRatio * plotH),
                    rec
                )
            }

            ZStack(alignment: .topLeading) {
                // Y-axis grid lines & labels (100%, 50%, 0%)
                ForEach([100, 50, 0], id: \.self) { tick in
                    let y = topPad + CGFloat(1.0 - Double(tick) / 100.0) * plotH
                    Path { p in
                        p.move(to: CGPoint(x: leftPad, y: y))
                        p.addLine(to: CGPoint(x: leftPad + plotW, y: y))
                    }
                    .stroke(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    Text("\(tick)%")
                        .font(.system(size: 9))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .frame(width: 28, alignment: .trailing)
                        .position(x: 14, y: y)
                }

                // Area fill under curve
                if points.count >= 2 {
                    Path { p in
                        p.move(to: CGPoint(x: points.first!.pt.x, y: topPad + plotH))
                        for item in points {
                            p.addLine(to: item.pt)
                        }
                        p.addLine(to: CGPoint(x: points.last!.pt.x, y: topPad + plotH))
                        p.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.24), Color.accentColor.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    // Curve line
                    Path { p in
                        p.move(to: points.first!.pt)
                        for item in points.dropFirst() {
                            p.addLine(to: item.pt)
                        }
                    }
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }

                // Highlight sample dots (decimated if very dense)
                let step = max(1, points.count / 45)
                ForEach(Array(points.enumerated()), id: \.offset) { idx, item in
                    if idx % step == 0 || idx == points.count - 1 || item.record.charging {
                        let dotColor: Color = item.record.charging
                            ? .green
                            : (item.record.level <= lowThreshold ? .red : Color.accentColor)
                        Circle()
                            .fill(dotColor)
                            .frame(width: idx == points.count - 1 ? 6 : 4, height: idx == points.count - 1 ? 6 : 4)
                            .position(item.pt)
                    }
                }
            }
        }
    }
}

// MARK: - Native macOS Grouped Settings Window

private struct SettingsView: View {
    @ObservedObject var model: BatteryModel
    var onOpenStability: () -> Void = {}
    var onOpenBatteryHistory: () -> Void = {}
    var onOpenUpdates: () -> Void = {}

    var body: some View {
        let s = model.strings
        Form {
            Section(s.generalSection) {
                Picker(s.languageLabel, selection: $model.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.pickerTitle(in: s.lang)).tag(lang)
                    }
                }

                Toggle(s.launchAtLogin, isOn: Binding(
                    get: { model.launchAtLoginEnabled },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .disabled(!model.canConfigureLaunchAtLogin)

                if let note = model.launchAtLoginNote {
                    HStack {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(model.launchAtLoginNeedsApproval ? .orange : .secondary)
                        Spacer()
                        if model.launchAtLoginNeedsApproval {
                            Button(s.openLoginItemsButton) {
                                model.openLoginItemsSettings()
                            }
                            .controlSize(.small)
                        }
                    }
                }

                Picker(s.menuBarDisplayLabel, selection: $model.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { style in
                        Text(style.title(in: s.lang)).tag(style)
                    }
                }

                Picker(s.signalDisplayLabel, selection: $model.signalDisplayMode) {
                    ForEach(SignalDisplayMode.allCases) { mode in
                        Text(mode.title(in: s.lang)).tag(mode)
                    }
                }

                Picker(s.refreshIntervalLabel, selection: $model.refreshIntervalSeconds) {
                    Text(s.interval15s).tag(15.0)
                    Text(s.interval30s).tag(30.0)
                    Text(s.interval1m).tag(60.0)
                    Text(s.interval5m).tag(300.0)
                }
            }

            Section(s.notificationsSection) {
                Toggle(s.lowBatteryAlertsLabel, isOn: $model.lowBatteryAlertEnabled)

                if model.lowBatteryAlertEnabled {
                    Picker(s.notifyBelowLabel, selection: $model.lowBatteryThreshold) {
                        Text("10%").tag(10)
                        Text("15%").tag(15)
                        Text("20%").tag(20)
                    }

                    HStack {
                        Text(model.notificationHelpText)
                            .font(.caption)
                            .foregroundStyle(model.notificationStatusIsError ? .orange : .secondary)
                        Spacer()
                        if model.notificationNeedsSettings {
                            Button(s.notificationSettingsButton) {
                                model.openNotificationSettings()
                            }
                            .controlSize(.small)
                        }
                        Button(s.testNotificationButton) {
                            model.sendTestNotification()
                        }
                        .controlSize(.small)
                        .disabled(!model.canSendNotifications)
                    }
                }
            }

            Section(s.deviceDiagnosticsSection) {
                LabeledContent(s.mouseModelLabel, value: "MCHOSE A7 Pro")
                LabeledContent(s.receiverIDLabel, value: model.deviceBadgeText ?? s.disconnectedBadge)
                LabeledContent(s.currentStatusLabel, value: model.statusSubtitle)
                LabeledContent(s.signalStatusLabel) {
                    HStack(spacing: 6) {
                        SignalBarsView(
                            bars: model.signalBars,
                            active: model.isSignalBarActive,
                            tint: model.signalTintColor,
                            barWidth: 2.2,
                            spacing: 1.6,
                            height: 10
                        )
                        Text(model.headerSignalLine)
                            .foregroundStyle(.secondary)
                        Button(s.inspectStabilityButton) {
                            onOpenStability()
                        }
                        .controlSize(.small)
                    }
                }
                LabeledContent(s.batteryHistorySettingLabel) {
                    HStack(spacing: 8) {
                        Text(s.historyRecordCountText(model.batteryHistory.count))
                            .foregroundStyle(.secondary)
                        Button(s.viewHistoryButton) {
                            onOpenBatteryHistory()
                        }
                        .controlSize(.small)
                    }
                }
                if let updated = model.lastUpdatedText {
                    LabeledContent(s.lastReadingLabel, value: updated)
                }
                HStack {
                    Text(model.logPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer()
                    Button(s.revealLogButton) {
                        model.revealLog()
                    }
                    .controlSize(.small)
                }
            }
            Section(s.aboutSection) {
                LabeledContent(s.versionLabel, value: "v\(AppMetadata.version) (\(AppMetadata.buildNumber))")
                Toggle(s.autoCheckUpdatesLabel, isOn: $model.autoCheckForUpdates)
                if model.autoCheckForUpdates {
                    Toggle(s.autoDownloadUpdatesLabel, isOn: $model.autoDownloadUpdates)
                }
                LabeledContent(s.updateStatusLabel) {
                    HStack(spacing: 8) {
                        Text(model.compactUpdateSummary)
                            .foregroundStyle(model.hasAvailableUpdate ? Color.accentColor : .secondary)
                            .lineLimit(1)
                        Button(s.checkUpdatesButton) {
                            onOpenUpdates()
                        }
                        .controlSize(.small)
                    }
                }
                LabeledContent(s.githubRepoLabel) {
                    Link("chuhelan/MCHOSE-Battery", destination: AppMetadata.githubURL)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 646)
    }
}

// MARK: - Localization

enum ResolvedLanguage {
    case zhHans
    case en
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case zhHans
    case en

    var id: String { rawValue }

    var resolved: ResolvedLanguage {
        switch self {
        case .zhHans:
            return .zhHans
        case .en:
            return .en
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
            return preferred.hasPrefix("zh") ? .zhHans : .en
        }
    }

    func pickerTitle(in uiLang: ResolvedLanguage) -> String {
        switch self {
        case .system: return uiLang == .zhHans ? "跟随系统" : "Follow System"
        case .zhHans: return "简体中文"
        case .en: return "English"
        }
    }
}

struct AppStrings {
    let lang: ResolvedLanguage

    private func tr(_ zh: String, _ en: String) -> String {
        lang == .zhHans ? zh : en
    }

    // Main & status bar menus
    var closeWindow: String { tr("关闭窗口", "Close Window") }
    var copy: String { tr("拷贝", "Copy") }
    var quitApp: String { tr("退出 MCHOSE Battery", "Quit MCHOSE Battery") }
    var refreshNow: String { tr("立即刷新", "Refresh Now") }
    var scanning: String { tr("正在扫描…", "Scanning…") }
    var launchAtLogin: String { tr("登录时自动打开", "Launch at Login") }
    var launchAtLoginRequiresApp: String { tr("登录时自动打开（需使用 .app）", "Launch at Login (Requires .app)") }
    var launchAtLoginNeedsApprovalMenu: String { tr("登录时自动打开（需在系统设置允许）", "Launch at Login (Allow in Settings)") }
    var settingsMenu: String { tr("设置…", "Settings…") }
    var stabilityMenu: String { tr("连接稳定性…", "Connection Stability…") }
    var batteryHistoryMenu: String { tr("电量记录…", "Battery Usage…") }
    var checkUpdatesMenu: String { tr("检查更新…", "Check for Updates…") }
    func updateAvailableMenu(_ version: String) -> String {
        tr("发现新版本 \(version)…", "Update Available: \(version)…")
    }
    func updateReadyMenu(_ version: String) -> String {
        tr("更新已就绪 \(version)…", "Update Ready: \(version)…")
    }
    var revealLogMenu: String { tr("在访达中显示日志", "Reveal Diagnostics Log") }
    var settingsWindowTitle: String { tr("MCHOSE Battery 设置", "MCHOSE Battery Settings") }
    var stabilityWindowTitle: String { tr("连接稳定性与信号监测", "Connection Stability & Signal") }
    var batteryHistoryWindowTitle: String { tr("电量记录与使用分析", "Battery Usage & History") }
    var updatesWindowTitle: String { tr("软件更新", "Software Update") }

    // Menu header
    var deviceHeader: String { tr("设备", "Device") }
    var textOnlyDisconnected: String { tr("鼠标 —", "Mouse —") }
    var textOnlyWaiting: String { tr("鼠标 …", "Mouse …") }
    var statusDisconnected: String { tr("未连接 2.4 GHz 接收器", "2.4 GHz Receiver Disconnected") }
    var statusReceiverReady: String { tr("接收器已就绪 · 等待鼠标唤醒", "Receiver Ready · Waiting for Mouse") }
    var statusCharging: String { tr("2.4 GHz · 正在充电", "2.4 GHz · Charging") }
    var statusConnected: String { tr("2.4 GHz · 已连接", "2.4 GHz · Connected") }
    func statusSleeping(time: String) -> String {
        tr("鼠标休眠中 · 上次 \(time)", "Mouse Asleep · Last \(time)")
    }

    // Settings
    var generalSection: String { tr("通用", "General") }
    var languageLabel: String { tr("语言", "Language") }
    var openLoginItemsButton: String { tr("打开登录项设置", "Open Login Items") }
    var menuBarDisplayLabel: String { tr("菜单栏显示", "Menu Bar Display") }
    var signalDisplayLabel: String { tr("连接信号显示", "Signal Display") }
    var refreshIntervalLabel: String { tr("自动刷新间隔", "Refresh Interval") }
    var interval15s: String { tr("15 秒", "15 sec") }
    var interval30s: String { tr("30 秒", "30 sec") }
    var interval1m: String { tr("1 分钟", "1 min") }
    var interval5m: String { tr("5 分钟", "5 min") }

    var notificationsSection: String { tr("通知", "Notifications") }
    var lowBatteryAlertsLabel: String { tr("低电量系统通知", "Low Battery Alerts") }
    var notifyBelowLabel: String { tr("低于以下电量时提醒", "Notify Below") }
    var notificationSettingsButton: String { tr("通知设置", "Notification Settings") }
    var testNotificationButton: String { tr("测试通知", "Send Test") }

    var deviceDiagnosticsSection: String { tr("设备与诊断", "Device & Diagnostics") }
    var mouseModelLabel: String { tr("鼠标型号", "Mouse Model") }
    var receiverIDLabel: String { tr("接收器标识", "Receiver ID") }
    var disconnectedBadge: String { tr("未连接", "Disconnected") }
    var currentStatusLabel: String { tr("当前状态", "Status") }
    var signalStatusLabel: String { tr("连接信号", "Link Signal") }
    var inspectStabilityButton: String { tr("详情…", "Inspect…") }
    var batteryHistorySettingLabel: String { tr("电量记录", "Battery History") }
    func historyRecordCountText(_ count: Int) -> String {
        tr("已记录 \(count) 条", "\(count) records")
    }
    var viewHistoryButton: String { tr("查看…", "View…") }
    var lastReadingLabel: String { tr("最近读数", "Last Reading") }
    var revealLogButton: String { tr("显示日志", "Reveal Log") }

    var aboutSection: String { tr("关于与更新", "About & Updates") }
    var versionLabel: String { tr("版本号", "Version") }
    var autoCheckUpdatesLabel: String { tr("自动从 GitHub 检查更新", "Check GitHub Releases Automatically") }
    var autoDownloadUpdatesLabel: String { tr("发现新版本时自动下载安装包", "Download Updates Automatically") }
    var updateStatusLabel: String { tr("更新状态", "Updates") }
    var checkUpdatesButton: String { tr("检查更新…", "Check Now…") }
    var githubRepoLabel: String { tr("GitHub 仓库", "GitHub Repository") }

    // Dynamic notes & notifications
    var launchAtLoginAppNote: String {
        tr("使用打包后的 MCHOSE Battery.app 打开即可设置开机自启动", "Open the packaged MCHOSE Battery.app to enable Launch at Login")
    }
    var launchAtLoginNeedsApprovalNote: String {
        tr("需要在「系统设置 → 通用 → 登录项」中允许", "Allow in System Settings → General → Login Items")
    }
    func launchAtLoginErrorNote(_ error: String) -> String {
        tr("自启动设置失败：\(error)", "Failed to update Launch at Login: \(error)")
    }

    var notificationRequiresApp: String {
        tr("需通过 MCHOSE Battery.app 运行以启用通知", "Run MCHOSE Battery.app to enable notifications")
    }
    var notificationDefaultHelp: String {
        tr("在电池电量低于阈值且未充电时提醒", "Notify when battery is below threshold and not charging")
    }
    var notificationRequesting: String { tr("正在请求通知权限…", "Requesting notification permission…") }
    var notificationDenied: String {
        tr("系统未允许通知，请在「系统设置 → 通知」中开启", "Notifications disabled; enable in System Settings → Notifications")
    }
    var notificationBundleBlocked: String {
        tr("通知服务拒绝（请通过访达或 open 启动 .app，建议先安装到「应用程序」）", "Notification service unavailable (launch .app via Finder or Applications)")
    }
    func notificationAuthError(_ msg: String) -> String {
        tr("通知权限错误：\(msg)", "Notification permission error: \(msg)")
    }
    var notificationNotAuthorized: String {
        tr("未授予通知权限，请在系统设置中允许", "Notification permission denied; allow in System Settings")
    }
    func notificationSendFailed(_ msg: String) -> String {
        tr("发送失败：\(msg)", "Failed to send: \(msg)")
    }
    var notificationTestSent: String { tr("已发送测试通知", "Test notification sent") }

    var lowBatteryTitle: String { tr("MCHOSE 鼠标电量低", "MCHOSE Mouse Battery Low") }
    func lowBatteryBody(level: Int) -> String {
        tr("当前电量 \(level)%，请及时充电。", "Battery is at \(level)%. Please charge soon.")
    }
    func testNotificationBody(level: Int?) -> String {
        if let level {
            return tr("当前鼠标电量为 \(level)%（测试通知）。", "Current mouse battery is \(level)% (test notification).")
        }
        return tr("低电量系统通知已就绪（测试通知）。", "Low battery notifications are ready (test notification).")
    }

    // Stability & signal
    var signalExcellent: String { tr("信号极佳", "Excellent") }
    var signalGood: String { tr("信号良好", "Good") }
    var signalFair: String { tr("信号波动", "Unstable") }
    var signalPoor: String { tr("信号较差", "Poor") }
    var signalStandby: String { tr("待机中", "Standby") }
    var signalDisconnected: String { tr("无信号", "No Signal") }

    func stabilityScoreBadge(_ score: Int) -> String {
        tr("稳定度 \(score)%", "Stability \(score)%")
    }
    var quickTestButton: String { tr("移动连测 (10次)", "Active Test (10×)") }
    func burstTestingProgress(_ done: Int, _ total: Int) -> String {
        tr("采样中 \(done)/\(total)（点击停止）", "Sampling \(done)/\(total) (Stop)")
    }
    func waitingForMouseMoveProgress(_ done: Int, _ total: Int) -> String {
        tr("请晃动鼠标 \(done)/\(total)（点击停止）", "Move Mouse \(done)/\(total) (Stop)")
    }
    var liveMonitorButton: String { tr("开启实时监测", "Live Monitor") }
    var liveMonitorActive: String { tr("停止实时监测", "Stop Monitor") }
    var liveMonitorWaitingMouse: String {
        tr("鼠标已静置省电 · 晃动鼠标自动继续采样", "Mouse idle (power-saving) · Move mouse to sample")
    }
    var stabilityHowItWorksText: String {
        tr("原理说明：MCHOSE 鼠标静止约 0.5 秒后会自动省电休眠（此时不响应查询，属于正常现象，不计入丢包）。请在测试期间持续轻晃鼠标，应用将测量 2.4 GHz HID 往返延迟（ms）、重传与活跃丢包率。",
           "How it works: The mouse enters power-saving sleep ~0.5s after stopping (not counted as packet loss). Move the mouse gently during testing to measure active 2.4 GHz HID latency (ms), retries, and drops.")
    }
    var resetStatsButton: String { tr("重置统计", "Reset") }

    var metricLatencyTitle: String { tr("当前响应延迟", "Response Latency") }
    var metricPacketLossTitle: String { tr("活跃期丢包率", "Active Packet Loss") }
    var metricUSBDropsTitle: String { tr("接收器断连", "USB Dropouts") }
    var metricSamplesTitle: String { tr("有效采样次数", "Active Probes") }

    func countTimes(_ count: Int) -> String {
        tr("\(count) 次", "\(count)")
    }
    func latencyDetail(avg: Int, jitter: Int) -> String {
        tr("均值 \(avg) ms · 抖动 ±\(jitter) ms", "Avg \(avg) ms · Jitter ±\(jitter) ms")
    }
    var latencyNoData: String { tr("暂无延迟数据", "No latency samples yet") }
    func packetLossDetail(drops: Int, total: Int) -> String {
        tr("\(drops) / \(total) 次活跃超时", "\(drops) / \(total) active timeouts")
    }
    var packetLossNoData: String { tr("等待唤醒后采样", "Waiting for active probe") }
    var usbDropsDetailHealthy: String { tr("本次运行未发生 USB 掉线", "No USB drops this session") }
    var usbDropsDetailWarn: String { tr("检测到接收器从 USB 总线移除", "Receiver detached from USB bus") }
    func sleepSampleDetail(_ sleepCount: Int) -> String {
        tr("另有 \(sleepCount) 次鼠标休眠跳过", "\(sleepCount) idle sleep polls skipped")
    }

    var timelineSectionTitle: String { tr("最近连接采样波形（最多 30 次）", "Recent Link Timeline (Last 30 Probes)") }
    var timelineEmptyHint: String {
        tr("点击「移动连测」或晃动鼠标时自动采样，可观测延迟波动与活跃丢包", "Click \"Active Test\" and move your mouse gently to inspect latency & drops")
    }
    var legendNormal: String { tr("正常 (≤25ms)", "Normal (≤25ms)") }
    var legendSlow: String { tr("波动/重传", "Slow / Retry") }
    var legendDrop: String { tr("活跃丢包", "Packet Drop") }
    var legendSleep: String { tr("鼠标休眠", "Asleep") }

    var diagnosisSectionTitle: String { tr("稳定性诊断与建议", "Diagnostics & Tips") }
    var stabilitySubtitleDisconnected: String {
        tr("未检测到 2.4 GHz 接收器", "2.4 GHz receiver not detected")
    }
    var stabilitySubtitleStandby: String {
        tr("接收器已连接，轻移鼠标或点击「快速连测」采集信号样本", "Receiver ready; move the mouse or run Quick Test to sample")
    }
    func stabilitySubtitleLive(lossPct: Int, avgMs: Int?) -> String {
        if let avgMs {
            return tr("近 \(avgMs) ms 响应 · 活跃丢包率 \(lossPct)%", "Avg \(avgMs) ms response · \(lossPct)% active packet loss")
        }
        return tr("活跃丢包率 \(lossPct)%", "\(lossPct)% active packet loss")
    }
    var headerSignalDisconnected: String { tr("无信号 · 接收器未连接", "No signal · Receiver disconnected") }
    var headerSignalStandby: String { tr("信号待机 · 等待活跃采样", "Signal standby · Waiting for wake") }
    func headerSignalActive(label: String, ms: Int?, lossPct: Int) -> String {
        if lossPct > 0 {
            if let ms {
                return tr("\(label) · \(ms) ms · 丢包 \(lossPct)%", "\(label) · \(ms) ms · \(lossPct)% loss")
            }
            return tr("\(label) · 丢包 \(lossPct)%", "\(label) · \(lossPct)% loss")
        }
        if let ms {
            return tr("\(label) · \(ms) ms · 稳定", "\(label) · \(ms) ms · Stable")
        }
        return label
    }

    var hintDisconnected: String {
        tr("未检测到 2.4 GHz 接收器，请检查 USB 接口、转接头或扩展坞连接。", "2.4 GHz receiver not detected. Check the USB port, adapter, or hub.")
    }
    func hintUSBDrops(_ count: Int) -> String {
        tr("检测到接收器曾发生 \(count) 次 USB 断开，建议更换主板/机身直连 USB 口或排查接口松动。", "Detected \(count) USB disconnect(s). Try a direct port instead of a hub or check cable contact.")
    }
    func hintPacketLoss(_ pct: Int) -> String {
        tr("检测到活跃期丢包（\(pct)%），可能导致指针卡顿/断流。建议避开 USB 3.0 邻近端口，并用延长线将接收器放在桌面靠近鼠标位置。", "Active packet loss (\(pct)%) detected, which causes cursor stutter. Avoid adjacent USB 3.0 ports and move the receiver closer via an extension cable.")
    }
    func hintHighLatency(_ avg: Int) -> String {
        tr("无线响应偏慢（均值 \(avg) ms），周围可能存在 Wi-Fi 2.4 GHz 路由器、蓝牙或金属遮挡干扰。", "Elevated wireless latency (avg \(avg) ms). Nearby 2.4 GHz Wi-Fi routers, Bluetooth, or metal enclosures may cause interference.")
    }
    func hintLowBattery(_ level: Int) -> String {
        tr("当前鼠标电量仅 \(level)%，低电量时无线发射功率下降或频繁节能休眠，可能加剧卡顿断连，建议及时充电。", "Battery is low (\(level)%). Low battery can trigger aggressive power-saving and link drops; charge soon.")
    }
    var hintSleepingOnly: String {
        tr("鼠标当前处于休眠状态；如需排查卡顿，请轻移鼠标唤醒后点击「快速连测」。", "Mouse is currently asleep. Move it slightly and run Quick Test to measure active stability.")
    }
    var hintHealthy: String {
        tr("当前 2.4 GHz 无线链路响应稳定，未检测到活跃期丢包或 USB 异常断开。", "2.4 GHz link is stable with normal latency and no active packet loss.")
    }

    // Updates
    func currentVersionText(_ version: String) -> String {
        tr("当前版本：\(version)", "Current version: \(version)")
    }
    func releaseNotesTitle(_ version: String) -> String {
        tr("更新说明（\(version)）", "Release Notes (\(version))")
    }
    var noReleaseNotesText: String {
        tr("此版本未附带更新说明。", "No release notes provided.")
    }
    var openReleasesPageButton: String { tr("在 GitHub 查看", "View on GitHub") }
    var checkAgainButton: String { tr("重新检查", "Check Again") }
    var downloadAndInstallButton: String { tr("下载并安装", "Download & Install") }
    var installAndRelaunchButton: String { tr("安装并重启", "Install & Relaunch") }
    var openDownloadedInstallerButton: String { tr("打开安装包", "Open Installer") }
    var downloadUpdateButton: String { tr("下载更新", "Download Update") }

    var updateCheckingTitle: String { tr("正在检查更新…", "Checking for Updates…") }
    var updateCheckingSubtitle: String { tr("正在请求 GitHub Releases 最新版本信息", "Fetching latest release from GitHub") }
    var updateIdleTitle: String { tr("尚未检查更新", "Update Check Ready") }
    var updateIdleSubtitle: String { tr("点击「重新检查」从 GitHub 获取最新版本", "Click Check Again to fetch the latest GitHub release") }
    var updateUpToDateTitle: String { tr("已是最新版本", "You're Up to Date") }
    func updateUpToDateSubtitle(latest: String, time: String) -> String {
        tr("GitHub 最新版本为 \(latest) · 检查于 \(time)", "Latest GitHub release is \(latest) · Checked \(time)")
    }
    var updateNoReleasesTitle: String { tr("暂无已发布的 Release", "No Releases Published Yet") }
    func updateNoReleasesSubtitle(time: String) -> String {
        tr("GitHub 仓库尚未发布任何 Release · 检查于 \(time)", "No published releases found on GitHub · Checked \(time)")
    }
    func updateAvailableTitle(_ version: String) -> String {
        tr("发现新版本 \(version)", "Update Available: \(version)")
    }
    func updateAvailableSubtitle(assetName: String?, sizeText: String?) -> String {
        if let assetName, let sizeText {
            return tr("安装包：\(assetName)（\(sizeText)）", "Package: \(assetName) (\(sizeText))")
        }
        return tr("该版本未附带安装包，可前往 GitHub Release 页面下载", "No attached installer; open GitHub Release page to download")
    }
    func updateDownloadingTitle(_ version: String) -> String {
        tr("正在下载 \(version)…", "Downloading \(version)…")
    }
    var updateDownloadingSubtitle: String {
        tr("正在从 GitHub Release 下载安装包", "Downloading installer from GitHub Release")
    }
    func updateReadyTitle(_ version: String) -> String {
        tr("新版本 \(version) 已准备就绪", "Update \(version) Ready to Install")
    }
    var updateReadySelfInstallSubtitle: String {
        tr("点击「安装并重启」将自动替换当前应用并重新打开", "Click Install & Relaunch to replace the app and restart")
    }
    var updateReadyManualSubtitle: String {
        tr("安装包已下载完成，点击「打开安装包」进行安装", "Installer downloaded; click Open Installer to install")
    }
    func updateInstallingTitle(_ version: String) -> String {
        tr("正在安装 \(version)…", "Installing \(version)…")
    }
    var updateInstallingSubtitle: String {
        tr("正在挂载并替换应用，完成后将自动重启", "Mounting and updating the app; it will relaunch automatically")
    }
    var updateFailedTitle: String { tr("更新操作未完成", "Update Could Not Complete") }
    var updateNotificationTitle: String { tr("发现 MCHOSE Battery 新版本", "MCHOSE Battery Update Available") }
    func updateNotificationBody(_ version: String) -> String {
        tr("GitHub 已发布 \(version)，点击查看详情或安装更新。", "Version \(version) is available on GitHub. Click to view or install.")
    }
    var compactUpToDate: String { tr("已是最新", "Up to date") }
    var compactChecking: String { tr("检查中…", "Checking…") }
    var compactNotChecked: String { tr("未检查", "Not checked") }
    func compactAvailable(_ version: String) -> String { tr("新版本 \(version)", "\(version) available") }
    func compactReady(_ version: String) -> String { tr("已下载 \(version)", "\(version) ready") }

    func updateErrorMessage(_ error: UpdateError) -> String {
        switch error {
        case .noReleasePublished:
            return tr("GitHub 仓库暂无已发布的 Release 版本。", "No published GitHub releases yet.")
        case .rateLimited:
            return tr("GitHub API 请求次数受限，请稍后再试或直接打开发布页。", "GitHub API rate limit reached. Try again later or open the Releases page.")
        case .httpError(let code):
            return tr("请求 GitHub Releases 失败（HTTP \(code)）。", "Failed to query GitHub Releases (HTTP \(code)).")
        case .networkError(let msg):
            return tr("网络请求失败：\(msg)", "Network error: \(msg)")
        case .invalidPayload:
            return tr("无法解析 GitHub Release 返回数据。", "Could not decode GitHub Release response.")
        case .noDownloadAsset:
            return tr("该 Release 未附带 .dmg 或 .zip 安装包，请前往 GitHub 下载。", "No .dmg or .zip installer attached to this release; open GitHub to download.")
        case .downloadVerificationFailed:
            return tr("下载文件大小或 SHA-256 校验未通过，请重新下载。", "Downloaded file size or SHA-256 verification failed. Please retry.")
        case .installPermissionFallback:
            return tr("当前路径不支持自动覆盖，已为你打开安装包，请拖入 Applications 完成更新。", "Automatic replacement unavailable here; opened installer so you can drag to Applications.")
        case .installFailed(let msg):
            return tr("安装更新失败：\(msg)", "Failed to install update: \(msg)")
        }
    }

    // Battery usage & history
    var historyDrainTileTitle: String { tr("区间消耗电量", "Period Drain") }
    func historyChargedDetail(_ charged: Int) -> String {
        tr("期间累计充入 +\(charged)%", "Charged +\(charged)% in period")
    }
    var historyRateTileTitle: String { tr("平均耗电速率", "Avg Drain Rate") }
    var historyRateValidDetail: String { tr("基于有效放电时段估算", "Based on discharge intervals") }
    var historyCollectingDetail: String { tr("持续使用中，采样积累中", "Collecting more discharge data") }
    var historyEstimateTileTitle: String { tr("预估剩余续航", "Est. Remaining") }
    var historyEstimateCharging: String { tr("正在充电", "Charging") }
    var historyEstimateChargingDetail: String { tr("已连接充电线", "Power connected") }
    func historyEstimateHours(_ hours: Double) -> String {
        if hours >= 48 {
            return tr("约 \(Int((hours / 24.0).rounded())) 天", "~\(Int((hours / 24.0).rounded())) days")
        }
        if hours >= 10 {
            return tr("约 \(Int(hours.rounded())) 小时", "~\(Int(hours.rounded())) hrs")
        }
        return tr(String(format: "约 %.1f 小时", hours), String(format: "~%.1f hrs", hours))
    }
    var historyEstimateDetail: String { tr("按当前区间平均速率推算", "At current average drain rate") }
    var historyEstimateLowDrainDetail: String { tr("耗电率极低，暂无估算", "Drain too low to estimate") }
    var historyEstimatePendingDetail: String { tr("需至少 15 分钟放电样本", "Needs ≥15 min of drain samples") }
    var historyLastChargeTileTitle: String { tr("最近充电记录", "Last Charge") }
    var historyNoChargeRecorded: String { tr("暂无记录", "None") }
    var historyNoChargeDetail: String { tr("尚未观测到充电或电量回升", "No charge session observed yet") }
    func historyLastChargeDetail(level: Int) -> String {
        tr("记录峰值 \(level)%", "Recorded up to \(level)%")
    }
    func historyChartTitle(_ count: Int) -> String {
        tr("电量变化曲线（\(count) 个记录点）", "Battery Curve (\(count) samples)")
    }
    var historyEmptyChartHint: String {
        tr("当前时间范围内暂无电量记录；连接鼠标使用后会自动按变化与间隔留存。", "No records in this range yet; readings save automatically on changes or every 15 min.")
    }
    func historyRangeMinMax(min: Int, max: Int) -> String {
        tr("区间最低 \(min)% · 最高 \(max)%", "Min \(min)% · Max \(max)%")
    }
    var historyRecentRecordsTitle: String { tr("最近电量记录明细", "Recent Readings") }
    var historyNoRecords: String { tr("暂无记录", "No records") }
    var historyStateCharging: String { tr("充电中", "Charging") }
    var historyStateDischarging: String { tr("使用中", "Discharging") }
    var exportCSVButton: String { tr("导出 CSV…", "Export CSV…") }
    var clearHistoryButton: String { tr("清空记录", "Clear History") }
}

private enum AppMetadata {
    static let fallbackVersion = "1.0.2"
    static let githubURL = URL(string: "https://github.com/chuhelan/MCHOSE-Battery")!
    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/chuhelan/MCHOSE-Battery/releases/latest")!
    static let releasesPageURL = URL(string: "https://github.com/chuhelan/MCHOSE-Battery/releases")!

    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? fallbackVersion
    }

    static var buildNumber: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }
}

// MARK: - View Model

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case iconAndText
    case textOnly
    case iconOnly

    var id: String { rawValue }

    func title(in lang: ResolvedLanguage) -> String {
        switch self {
        case .iconAndText: return lang == .zhHans ? "图标 + 电量" : "Icon + %"
        case .textOnly: return lang == .zhHans ? "仅电量" : "% Only"
        case .iconOnly: return lang == .zhHans ? "仅图标" : "Icon Only"
        }
    }
}

enum SignalDisplayMode: String, CaseIterable, Identifiable {
    case menuBarAndMenu
    case menuOnly
    case hidden

    var id: String { rawValue }

    var showInMenuBar: Bool { self == .menuBarAndMenu }
    var showInDropdown: Bool { self != .hidden }

    func title(in lang: ResolvedLanguage) -> String {
        switch self {
        case .menuBarAndMenu: return lang == .zhHans ? "菜单栏与下拉菜单" : "Menu Bar & Dropdown"
        case .menuOnly: return lang == .zhHans ? "仅下拉菜单" : "Dropdown Only"
        case .hidden: return lang == .zhHans ? "不显示" : "Off"
        }
    }
}

enum SignalQuality {
    case excellent
    case good
    case fair
    case poor
    case standby
    case disconnected
}

struct LinkSample: Identifiable {
    enum Kind {
        case success(latencyMs: Double, attempts: Int)
        case activeDrop(latencyMs: Double)
        case sleep
    }

    let id = UUID()
    let timestamp: Date
    let kind: Kind
}

struct DiagnosticHint {
    let icon: String
    let color: Color
    let text: String
}

struct BatteryRecord: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let level: Int
    let charging: Bool

    init(id: UUID = UUID(), timestamp: Date, level: Int, charging: Bool) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.charging = charging
    }
}

enum BatteryHistoryRange: String, CaseIterable, Identifiable {
    case day
    case week
    case month

    var id: String { rawValue }

    var seconds: TimeInterval {
        switch self {
        case .day: return 24 * 3600
        case .week: return 7 * 24 * 3600
        case .month: return 30 * 24 * 3600
        }
    }

    func title(in lang: ResolvedLanguage) -> String {
        switch self {
        case .day: return lang == .zhHans ? "24 小时" : "24h"
        case .week: return lang == .zhHans ? "7 天" : "7d"
        case .month: return lang == .zhHans ? "30 天" : "30d"
        }
    }
}

struct BatteryUsageStats {
    let totalDrained: Int
    let totalCharged: Int
    let drainRatePerHour: Double?
    let estimatedRemainingHours: Double?
}

struct GitHubReleaseAsset: Sendable, Equatable {
    let name: String
    let size: Int64
    let downloadURL: URL
    let sha256Hex: String?

    var isDMG: Bool { name.lowercased().hasSuffix(".dmg") }
    var isZIP: Bool { name.lowercased().hasSuffix(".zip") }
}

struct ReleaseInfo: Sendable, Equatable {
    let tagName: String
    let displayVersion: String
    let notes: String
    let htmlURL: URL
    let primaryAsset: GitHubReleaseAsset?
}

enum UpdateError: Error, Sendable, Equatable {
    case noReleasePublished
    case rateLimited
    case httpError(Int)
    case networkError(String)
    case invalidPayload
    case noDownloadAsset
    case downloadVerificationFailed
    case installPermissionFallback(URL)
    case installFailed(String)
}

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(latestVersion: String, checkedAt: Date)
    case noReleasesYet(checkedAt: Date)
    case available(release: ReleaseInfo)
    case downloading(release: ReleaseInfo, progress: Double, receivedBytes: Int64, totalBytes: Int64)
    case readyToInstall(release: ReleaseInfo, fileURL: URL)
    case installing(release: ReleaseInfo)
    case failed(error: UpdateError, release: ReleaseInfo?)
}

struct SemanticVersion: Comparable {
    let components: [Int]

    init?(_ raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        if let dashIndex = trimmed.firstIndex(of: "-") {
            trimmed = String(trimmed[..<dashIndex])
        }
        let parts = trimmed.split(separator: ".").map { part -> Int? in
            let digits = part.prefix(while: { $0.isNumber })
            return digits.isEmpty ? nil : Int(digits)
        }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        self.components = parts.compactMap { $0 }
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let a = index < lhs.components.count ? lhs.components[index] : 0
            let b = index < rhs.components.count ? rhs.components[index] : 0
            if a != b { return a < b }
        }
        return false
    }
}

@MainActor
final class BatteryModel: ObservableObject {
    enum ConnectionState {
        case disconnected
        case receiverReadyNoReading
        case connected(level: Int, charging: Bool, updatedAt: Date)
        case sleeping(lastLevel: Int, lastCharging: Bool, lastUpdatedAt: Date)
    }

    private enum NotificationFeedback {
        case requesting
        case denied
        case bundleBlocked
        case authError(String)
        case notAuthorized
        case sendFailed(String)
        case testSent
    }

    private enum DefaultsKey {
        static let refreshInterval = "refreshIntervalSeconds"
        static let lowBatteryAlertEnabled = "lowBatteryAlertEnabled"
        static let lowBatteryThreshold = "lowBatteryThreshold"
        static let menuBarStyle = "menuBarStyle"
        static let showSignalInMenuBar = "showSignalInMenuBar"
        static let signalDisplayMode = "signalDisplayMode"
        static let appLanguage = "appLanguage"
        static let autoCheckForUpdates = "autoCheckForUpdates"
        static let autoDownloadUpdates = "autoDownloadUpdates"
        static let lastUpdateCheckAt = "lastUpdateCheckAt"
        static let lastNotifiedUpdateTag = "lastNotifiedUpdateTag"
    }

    @Published private(set) var state: ConnectionState = .disconnected
    @Published private(set) var isScanning = false
    @Published private(set) var deviceBadgeText: String?
    @Published private(set) var launchAtLoginEnabled = false
    @Published private(set) var launchAtLoginNeedsApproval = false
    @Published private(set) var launchAtLoginErrorMessage: String?
    @Published private var notificationFeedback: NotificationFeedback?
    @Published private(set) var notificationStatusIsError = false
    @Published private(set) var notificationNeedsSettings = false

    // Stability & signal state
    @Published private(set) var activeSamples: [LinkSample] = []
    @Published private(set) var timelineSamples: [LinkSample] = []
    @Published private(set) var sleepSampleCount = 0
    @Published private(set) var usbDisconnectCount = 0
    @Published private(set) var liveStabilityMonitoring = false
    @Published private(set) var isWaitingForMouseMovement = false
    @Published private(set) var burstTestProgress: (done: Int, total: Int)?

    // Software update state
    @Published private(set) var updateState: UpdateState = .idle
    @Published private(set) var lastUpdateCheckDate: Date?

    // Battery history & usage state
    @Published private(set) var batteryHistory: [BatteryRecord] = []
    @Published var selectedHistoryRange: BatteryHistoryRange = .day

    @Published var autoCheckForUpdates: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckForUpdates, forKey: DefaultsKey.autoCheckForUpdates)
            rescheduleUpdateTimer()
        }
    }

    @Published var autoDownloadUpdates: Bool {
        didSet {
            UserDefaults.standard.set(autoDownloadUpdates, forKey: DefaultsKey.autoDownloadUpdates)
        }
    }

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: DefaultsKey.appLanguage)
        }
    }

    @Published var refreshIntervalSeconds: Double {
        didSet {
            UserDefaults.standard.set(refreshIntervalSeconds, forKey: DefaultsKey.refreshInterval)
            rescheduleTimer()
        }
    }

    @Published var lowBatteryAlertEnabled: Bool {
        didSet {
            UserDefaults.standard.set(lowBatteryAlertEnabled, forKey: DefaultsKey.lowBatteryAlertEnabled)
            if !lowBatteryAlertEnabled {
                lastNotifiedLowLevel = false
            }
        }
    }

    @Published var lowBatteryThreshold: Int {
        didSet {
            UserDefaults.standard.set(lowBatteryThreshold, forKey: DefaultsKey.lowBatteryThreshold)
            lastNotifiedLowLevel = false
        }
    }

    @Published var menuBarStyle: MenuBarStyle {
        didSet {
            UserDefaults.standard.set(menuBarStyle.rawValue, forKey: DefaultsKey.menuBarStyle)
        }
    }

    @Published var signalDisplayMode: SignalDisplayMode {
        didSet {
            UserDefaults.standard.set(signalDisplayMode.rawValue, forKey: DefaultsKey.signalDisplayMode)
        }
    }

    var strings: AppStrings {
        AppStrings(lang: language.resolved)
    }

    private let scanner = HIDScanner()
    private let historyStore = BatteryHistoryStore()
    private let updater = GitHubReleaseUpdater()
    private var hotplugMonitor: HIDHotplugMonitor?
    private var timer: Timer?
    private var updateCheckTimer: Timer?
    private var updateTask: Task<Void, Never>?
    private var liveMonitorTimer: Timer?
    private var burstTestTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var hotplugTask: Task<Void, Never>?
    private var lastScanDate: Date?
    private var lastUSBRemovalAt: Date?
    private var hasSeenReceiverConnected = false
    private var lastKnownBattery: (level: Int, charging: Bool, date: Date)?
    private var lastNotifiedLowLevel = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let detailTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private static let dateAndTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    static func shortTimestamp(_ date: Date) -> String {
        detailTimeFormatter.string(from: date)
    }

    static func shortDateTime(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return timeFormatter.string(from: date)
        }
        return dateAndTimeFormatter.string(from: date)
    }

    static func currentMouseMovementIdleSeconds() -> TimeInterval {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel]
        return types.map {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
        }.min() ?? .infinity
    }

    init() {
        let defaults = UserDefaults.standard
        let savedInterval = defaults.double(forKey: DefaultsKey.refreshInterval)
        self.refreshIntervalSeconds = savedInterval > 0 ? savedInterval : 30

        if defaults.object(forKey: DefaultsKey.lowBatteryAlertEnabled) == nil {
            self.lowBatteryAlertEnabled = true
        } else {
            self.lowBatteryAlertEnabled = defaults.bool(forKey: DefaultsKey.lowBatteryAlertEnabled)
        }

        let savedThreshold = defaults.integer(forKey: DefaultsKey.lowBatteryThreshold)
        self.lowBatteryThreshold = savedThreshold > 0 ? savedThreshold : 20

        let savedStyle = defaults.string(forKey: DefaultsKey.menuBarStyle).flatMap(MenuBarStyle.init(rawValue:))
        self.menuBarStyle = savedStyle ?? .iconAndText

        if let savedSignalMode = defaults.string(forKey: DefaultsKey.signalDisplayMode).flatMap(SignalDisplayMode.init(rawValue:)) {
            self.signalDisplayMode = savedSignalMode
        } else if defaults.object(forKey: DefaultsKey.showSignalInMenuBar) != nil {
            self.signalDisplayMode = defaults.bool(forKey: DefaultsKey.showSignalInMenuBar) ? .menuBarAndMenu : .menuOnly
        } else {
            self.signalDisplayMode = .menuBarAndMenu
        }

        let savedLang = defaults.string(forKey: DefaultsKey.appLanguage).flatMap(AppLanguage.init(rawValue:))
        self.language = savedLang ?? .system

        if defaults.object(forKey: DefaultsKey.autoCheckForUpdates) == nil {
            self.autoCheckForUpdates = true
        } else {
            self.autoCheckForUpdates = defaults.bool(forKey: DefaultsKey.autoCheckForUpdates)
        }

        if defaults.object(forKey: DefaultsKey.autoDownloadUpdates) == nil {
            self.autoDownloadUpdates = true
        } else {
            self.autoDownloadUpdates = defaults.bool(forKey: DefaultsKey.autoDownloadUpdates)
        }

        let lastCheckTimestamp = defaults.double(forKey: DefaultsKey.lastUpdateCheckAt)
        self.lastUpdateCheckDate = lastCheckTimestamp > 0 ? Date(timeIntervalSince1970: lastCheckTimestamp) : nil

        refreshLoginItemStatus()
        loadInitialBatteryHistory()
        scan()
        rescheduleTimer()
        rescheduleUpdateTimer()
        scheduleInitialAutoUpdateCheck()

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.scan()
            }
        }

        let monitor = HIDHotplugMonitor(
            vendorID: HIDScanner.vendorIDValue,
            usagePages: HIDScanner.vendorUsagePageValues,
            onAttach: { [weak self] in
                Task { @MainActor in
                    self?.scheduleHotplugScan()
                }
            },
            onRemove: { [weak self] in
                Task { @MainActor in
                    self?.handleReceiverRemoval()
                }
            }
        )
        monitor.start()
        self.hotplugMonitor = monitor
    }

    deinit {
        timer?.invalidate()
        updateCheckTimer?.invalidate()
        updateTask?.cancel()
        liveMonitorTimer?.invalidate()
        burstTestTask?.cancel()
        hotplugTask?.cancel()
        hotplugMonitor?.stop()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    var logPath: String { scanner.logURL.path }

    var canConfigureLaunchAtLogin: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    var canSendNotifications: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    var launchAtLoginNote: String? {
        if !canConfigureLaunchAtLogin {
            return strings.launchAtLoginAppNote
        }
        if let launchAtLoginErrorMessage {
            return strings.launchAtLoginErrorNote(launchAtLoginErrorMessage)
        }
        if launchAtLoginNeedsApproval {
            return strings.launchAtLoginNeedsApprovalNote
        }
        return nil
    }

    func refreshLoginItemStatus() {
        guard canConfigureLaunchAtLogin else {
            launchAtLoginEnabled = false
            launchAtLoginNeedsApproval = false
            return
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            launchAtLoginEnabled = true
            launchAtLoginNeedsApproval = false
            launchAtLoginErrorMessage = nil
        case .requiresApproval:
            launchAtLoginEnabled = true
            launchAtLoginNeedsApproval = true
            launchAtLoginErrorMessage = nil
        case .notRegistered, .notFound:
            launchAtLoginEnabled = false
            launchAtLoginNeedsApproval = false
        @unknown default:
            launchAtLoginEnabled = false
            launchAtLoginNeedsApproval = false
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard canConfigureLaunchAtLogin else { return }
        launchAtLoginErrorMessage = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginErrorMessage = error.localizedDescription
        }
        refreshLoginItemStatus()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func scanIfStale(minInterval: TimeInterval) {
        if let lastScanDate, Date().timeIntervalSince(lastScanDate) < minInterval {
            return
        }
        scan()
    }

    func scan(logDetails: Bool = true) {
        guard !isScanning else { return }
        isScanning = true
        lastScanDate = Date()
        Task {
            let result = await scanner.scan(logDetails: logDetails)
            _ = apply(result)
            isScanning = false
        }
    }

    func setLiveStabilityMonitoring(_ enabled: Bool) {
        liveStabilityMonitoring = enabled
        liveMonitorTimer?.invalidate()
        liveMonitorTimer = nil
        if enabled {
            isWaitingForMouseMovement = Self.currentMouseMovementIdleSeconds() >= 0.30
            if !isWaitingForMouseMovement {
                scan(logDetails: false)
            }
            liveMonitorTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.liveStabilityMonitoring else { return }
                    let idle = Self.currentMouseMovementIdleSeconds()
                    self.isWaitingForMouseMovement = idle >= 0.30
                    if idle < 0.30 {
                        self.scan(logDetails: false)
                    }
                }
            }
        } else {
            isWaitingForMouseMovement = false
        }
    }

    func cancelBurstStabilityTest() {
        burstTestTask?.cancel()
        burstTestTask = nil
        burstTestProgress = nil
        isWaitingForMouseMovement = false
    }

    func runStabilityBurstTest() {
        guard burstTestProgress == nil else { return }
        if liveStabilityMonitoring {
            setLiveStabilityMonitoring(false)
        }
        burstTestTask?.cancel()
        let total = 10
        burstTestProgress = (0, total)
        isWaitingForMouseMovement = true
        burstTestTask = Task { [weak self] in
            guard let self else { return }
            var collected = 0
            var idleWaitTicks = 0
            let maxIdleWaitTicks = 250 // ~20s without moving mouse auto-finishes

            while collected < total && !Task.isCancelled {
                let idle = Self.currentMouseMovementIdleSeconds()
                if idle >= 0.25 {
                    self.isWaitingForMouseMovement = true
                    idleWaitTicks += 1
                    if idleWaitTicks >= maxIdleWaitTicks {
                        break
                    }
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    continue
                }

                idleWaitTicks = 0
                self.isWaitingForMouseMovement = false
                while self.isScanning && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 25_000_000)
                }
                if Task.isCancelled { break }

                self.isScanning = true
                let result = await self.scanner.scan(logDetails: false)
                let recordedActive = self.apply(result)
                self.isScanning = false

                if result.matches.isEmpty {
                    break
                }
                if recordedActive {
                    collected += 1
                    self.burstTestProgress = (collected, total)
                }
                if collected < total {
                    try? await Task.sleep(nanoseconds: 160_000_000)
                }
            }
            self.isWaitingForMouseMovement = false
            self.burstTestProgress = nil
            await self.scanner.logStabilitySummary(
                activeCount: self.activeSampleCount,
                lossPct: self.packetLossPercent ?? 0,
                avgLatencyMs: self.averageLatencyMs,
                usbDrops: self.usbDisconnectCount
            )
        }
    }

    func resetStabilityStats() {
        activeSamples.removeAll()
        timelineSamples.removeAll()
        sleepSampleCount = 0
        usbDisconnectCount = 0
    }

    private func handleReceiverRemoval() {
        let now = Date()
        if let lastUSBRemovalAt, now.timeIntervalSince(lastUSBRemovalAt) < 1.0 {
            scheduleHotplugScan()
            return
        }
        lastUSBRemovalAt = now
        if hasSeenReceiverConnected {
            usbDisconnectCount += 1
            Task {
                await scanner.logEvent("USB receiver removed/disconnected (session drops=\(usbDisconnectCount))")
            }
        }
        scheduleHotplugScan()
    }

    private func scheduleHotplugScan() {
        hotplugTask?.cancel()
        hotplugTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            self?.scan()
        }
    }

    private func rescheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: refreshIntervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
    }

    private func recordTimelineSample(_ sample: LinkSample, isActive: Bool) {
        timelineSamples.append(sample)
        if timelineSamples.count > 30 {
            timelineSamples.removeFirst(timelineSamples.count - 30)
        }
        if isActive {
            activeSamples.append(sample)
            if activeSamples.count > 30 {
                activeSamples.removeFirst(activeSamples.count - 30)
            }
        }
    }

    @discardableResult
    private func apply(_ result: ScanResult) -> Bool {
        if result.matches.isEmpty {
            lastKnownBattery = nil
            lastNotifiedLowLevel = false
            state = .disconnected
            deviceBadgeText = nil
            return false
        }

        hasSeenReceiverConnected = true
        deviceBadgeText = result.shortDeviceID
        let now = Date()

        switch result.probeOutcome {
        case .success(let level, let charging, let latencyMs, let attempts):
            lastKnownBattery = (level, charging, now)
            state = .connected(level: level, charging: charging, updatedAt: now)
            recordTimelineSample(
                LinkSample(timestamp: now, kind: .success(latencyMs: latencyMs, attempts: attempts)),
                isActive: true
            )
            recordBatteryHistory(level: level, charging: charging, at: now)
            if lowBatteryAlertEnabled && level <= lowBatteryThreshold && !charging {
                if !lastNotifiedLowLevel {
                    sendNotification(
                        title: strings.lowBatteryTitle,
                        body: strings.lowBatteryBody(level: level)
                    )
                    lastNotifiedLowLevel = true
                }
            } else {
                lastNotifiedLowLevel = false
            }
            return true

        case .echoWithoutData(let latencyMs):
            // Mouse firmware puts 2.4 GHz radio into idle sleep within ~0.5s when stationary.
            // Only count a missing response as an active drop if the cursor was actively moving right during the probe.
            let movementIdle = Self.currentMouseMovementIdleSeconds()
            if movementIdle < 0.35 {
                recordTimelineSample(
                    LinkSample(timestamp: now, kind: .activeDrop(latencyMs: latencyMs)),
                    isActive: true
                )
                Task {
                    await scanner.logEvent(String(format: "Active link drop detected while moving (idle=%.2fs, probe=%.1f ms)", movementIdle, latencyMs))
                }
                if let cached = lastKnownBattery {
                    state = .sleeping(lastLevel: cached.level, lastCharging: cached.charging, lastUpdatedAt: cached.date)
                } else {
                    state = .receiverReadyNoReading
                }
                return true
            } else {
                sleepSampleCount += 1
                recordTimelineSample(
                    LinkSample(timestamp: now, kind: .sleep),
                    isActive: false
                )
                if let cached = lastKnownBattery {
                    state = .sleeping(lastLevel: cached.level, lastCharging: cached.charging, lastUpdatedAt: cached.date)
                } else {
                    state = .receiverReadyNoReading
                }
                return false
            }

        case .error(let reason, let latencyMs):
            recordTimelineSample(
                LinkSample(timestamp: now, kind: .activeDrop(latencyMs: latencyMs)),
                isActive: true
            )
            Task {
                await scanner.logEvent("Probe error: \(reason)")
            }
            if let cached = lastKnownBattery {
                state = .sleeping(lastLevel: cached.level, lastCharging: cached.charging, lastUpdatedAt: cached.date)
            } else {
                state = .receiverReadyNoReading
            }
            return true

        case .noDevice:
            lastKnownBattery = nil
            lastNotifiedLowLevel = false
            state = .disconnected
            deviceBadgeText = nil
            return false
        }
    }

    // MARK: Stability & Signal Metrics

    var isReceiverDisconnected: Bool {
        if case .disconnected = state { return true }
        return false
    }

    private var recentActiveWindow: [LinkSample] {
        Array(activeSamples.suffix(20))
    }

    var activeSampleCount: Int {
        activeSamples.count
    }

    var latestLatencyMs: Double? {
        for sample in activeSamples.reversed() {
            if case .success(let ms, _) = sample.kind {
                return ms
            }
        }
        return nil
    }

    var averageLatencyMs: Double? {
        let values = recentActiveWindow.compactMap { sample -> Double? in
            if case .success(let ms, _) = sample.kind { return ms }
            return nil
        }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    var jitterMs: Double? {
        let values = recentActiveWindow.compactMap { sample -> Double? in
            if case .success(let ms, _) = sample.kind { return ms }
            return nil
        }
        guard values.count >= 2 else { return nil }
        let avg = values.reduce(0, +) / Double(values.count)
        let meanAbsDev = values.map { abs($0 - avg) }.reduce(0, +) / Double(values.count)
        return meanAbsDev
    }

    var activeDropCount: Int {
        recentActiveWindow.reduce(0) { count, sample in
            if case .activeDrop = sample.kind { return count + 1 }
            return count
        }
    }

    var packetLossPercent: Int? {
        let total = recentActiveWindow.count
        guard total > 0 else { return nil }
        return Int(((Double(activeDropCount) / Double(total)) * 100.0).rounded())
    }

    var stabilityScore: Int? {
        guard !isReceiverDisconnected else { return 0 }
        let window = recentActiveWindow
        guard !window.isEmpty else { return nil }

        let total = Double(window.count)
        let drops = Double(activeDropCount)
        let lossRate = drops / total
        let retries = Double(window.reduce(0) { acc, s in
            if case .success(_, let attempts) = s.kind, attempts > 1 { return acc + 1 }
            return acc
        })

        var score = 100.0
        score -= lossRate * 140.0
        if let avg = averageLatencyMs, avg > 20.0 {
            score -= min(25.0, (avg - 20.0) * 0.5)
        }
        if let jitter = jitterMs, jitter > 8.0 {
            score -= min(15.0, (jitter - 8.0) * 0.8)
        }
        score -= min(10.0, (retries / total) * 20.0)
        return max(0, min(100, Int(score.rounded())))
    }

    var signalQuality: SignalQuality {
        if isReceiverDisconnected { return .disconnected }
        guard let score = stabilityScore else { return .standby }

        let tail = activeSamples.suffix(2)
        let consecutiveDrops = tail.count == 2 && tail.allSatisfy {
            if case .activeDrop = $0.kind { return true }
            return false
        }
        if consecutiveDrops { return .poor }

        let latestDropped: Bool = {
            if case .activeDrop = activeSamples.last?.kind { return true }
            return false
        }()

        if score >= 85 && !latestDropped { return .excellent }
        if score >= 65 { return latestDropped ? .fair : .good }
        if score >= 40 { return .fair }
        return .poor
    }

    var signalBars: Int {
        switch signalQuality {
        case .excellent: return 4
        case .good: return 3
        case .fair: return 2
        case .poor: return 1
        case .standby, .disconnected: return 0
        }
    }

    var isSignalBarActive: Bool {
        signalBars > 0
    }

    var hasSignalWarning: Bool {
        switch signalQuality {
        case .fair, .poor, .disconnected: return true
        case .excellent, .good, .standby: return false
        }
    }

    var signalTintColor: Color {
        switch signalQuality {
        case .excellent, .good: return .green
        case .fair: return .orange
        case .poor: return .red
        case .standby, .disconnected: return .secondary
        }
    }

    var signalQualityTitle: String {
        switch signalQuality {
        case .excellent: return strings.signalExcellent
        case .good: return strings.signalGood
        case .fair: return strings.signalFair
        case .poor: return strings.signalPoor
        case .standby: return strings.signalStandby
        case .disconnected: return strings.signalDisconnected
        }
    }

    var headerSignalLine: String {
        switch signalQuality {
        case .disconnected:
            return strings.headerSignalDisconnected
        case .standby:
            return strings.headerSignalStandby
        case .excellent, .good, .fair, .poor:
            let ms = latestLatencyMs.map { Int($0.rounded()) }
            return strings.headerSignalActive(
                label: signalQualityTitle,
                ms: ms,
                lossPct: packetLossPercent ?? 0
            )
        }
    }

    var stabilitySubtitle: String {
        switch signalQuality {
        case .disconnected:
            return strings.stabilitySubtitleDisconnected
        case .standby:
            return strings.stabilitySubtitleStandby
        case .excellent, .good, .fair, .poor:
            let avg = averageLatencyMs.map { Int($0.rounded()) }
            return strings.stabilitySubtitleLive(lossPct: packetLossPercent ?? 0, avgMs: avg)
        }
    }

    var latestLatencyText: String {
        guard let ms = latestLatencyMs else { return "—" }
        return "\(Int(ms.rounded())) ms"
    }

    var latencyDetailText: String {
        guard let avg = averageLatencyMs else { return strings.latencyNoData }
        let jitter = Int((jitterMs ?? 0).rounded())
        return strings.latencyDetail(avg: Int(avg.rounded()), jitter: jitter)
    }

    var latencyTintColor: Color {
        guard let ms = averageLatencyMs else { return .secondary }
        if ms > 35 { return .red }
        if ms > 22 { return .orange }
        return .green
    }

    var packetLossText: String {
        guard let pct = packetLossPercent else { return "—" }
        return "\(pct)%"
    }

    var packetLossDetailText: String {
        let total = recentActiveWindow.count
        guard total > 0 else { return strings.packetLossNoData }
        return strings.packetLossDetail(drops: activeDropCount, total: total)
    }

    var packetLossTintColor: Color {
        guard let pct = packetLossPercent else { return .secondary }
        if pct >= 15 { return .red }
        if pct > 0 { return .orange }
        return .green
    }

    var usbDropsDetailText: String {
        usbDisconnectCount > 0 ? strings.usbDropsDetailWarn : strings.usbDropsDetailHealthy
    }

    var sleepSampleDetailText: String {
        strings.sleepSampleDetail(sleepSampleCount)
    }

    var diagnosticHints: [DiagnosticHint] {
        var hints: [DiagnosticHint] = []
        if isReceiverDisconnected {
            hints.append(DiagnosticHint(icon: "cable.connector.slash", color: .red, text: strings.hintDisconnected))
            return hints
        }
        if usbDisconnectCount > 0 {
            hints.append(DiagnosticHint(icon: "exclamationmark.triangle.fill", color: .orange, text: strings.hintUSBDrops(usbDisconnectCount)))
        }
        if let loss = packetLossPercent, loss > 5 {
            hints.append(DiagnosticHint(icon: "wifi.exclamationmark", color: loss >= 15 ? .red : .orange, text: strings.hintPacketLoss(loss)))
        }
        if let avg = averageLatencyMs, avg >= 25 {
            hints.append(DiagnosticHint(icon: "waveform.path.ecg", color: .orange, text: strings.hintHighLatency(Int(avg.rounded()))))
        }
        if let level = displayedLevel, level <= 15 {
            hints.append(DiagnosticHint(icon: "battery.25", color: .orange, text: strings.hintLowBattery(level)))
        }
        if activeSamples.isEmpty && sleepSampleCount > 0 {
            hints.append(DiagnosticHint(icon: "moon.zzz", color: .secondary, text: strings.hintSleepingOnly))
        }
        if hints.isEmpty {
            hints.append(DiagnosticHint(icon: "checkmark.shield.fill", color: .green, text: strings.hintHealthy))
        }
        return hints
    }

    var displayedLevel: Int? {
        switch state {
        case .connected(let level, _, _):
            return level
        case .sleeping(let lastLevel, _, _):
            return lastLevel
        case .disconnected, .receiverReadyNoReading:
            return nil
        }
    }

    var menuBarIconName: String {
        switch state {
        case .disconnected:
            return "computermouse"
        case .connected(_, let charging, _):
            return charging ? "battery.100.bolt" : "computermouse.fill"
        case .receiverReadyNoReading, .sleeping:
            return "computermouse.fill"
        }
    }

    var menuBarText: String {
        switch state {
        case .disconnected:
            return "—"
        case .receiverReadyNoReading:
            return "…"
        case .connected(let level, _, _), .sleeping(let level, _, _):
            return "\(level)%"
        }
    }

    var menuBarTextOnly: String {
        switch state {
        case .disconnected:
            return strings.textOnlyDisconnected
        case .receiverReadyNoReading:
            return strings.textOnlyWaiting
        case .connected(let level, let charging, _):
            return charging ? "\(level)% ⚡" : "\(level)%"
        case .sleeping(let level, _, _):
            return "\(level)%"
        }
    }

    var statusSubtitle: String {
        switch state {
        case .disconnected:
            return strings.statusDisconnected
        case .receiverReadyNoReading:
            return strings.statusReceiverReady
        case .connected(_, let charging, _):
            return charging ? strings.statusCharging : strings.statusConnected
        case .sleeping(_, _, let date):
            return strings.statusSleeping(time: Self.timeFormatter.string(from: date))
        }
    }

    var lastUpdatedText: String? {
        switch state {
        case .connected(_, _, let date), .sleeping(_, _, let date):
            return Self.timeFormatter.string(from: date)
        case .disconnected, .receiverReadyNoReading:
            return nil
        }
    }

    var headerCircleColor: Color {
        switch state {
        case .connected:
            return Color.accentColor
        case .sleeping, .receiverReadyNoReading:
            return Color.primary.opacity(0.10)
        case .disconnected:
            return Color.primary.opacity(0.07)
        }
    }

    var headerIconColor: Color {
        switch state {
        case .connected:
            return .white
        case .sleeping, .receiverReadyNoReading:
            return .primary
        case .disconnected:
            return .secondary
        }
    }

    var batterySymbolName: String {
        switch state {
        case .disconnected:
            return "cable.connector"
        case .receiverReadyNoReading:
            return "antenna.radiowaves.left.and.right"
        case .sleeping(let level, _, _):
            return batteryIcon(for: level, charging: false)
        case .connected(let level, let charging, _):
            return batteryIcon(for: level, charging: charging)
        }
    }

    private func batteryIcon(for level: Int, charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        switch level {
        case 80...100: return "battery.100"
        case 55..<80: return "battery.75"
        case 30..<55: return "battery.50"
        case 15..<30: return "battery.25"
        default: return "battery.0"
        }
    }

    var batterySymbolColor: Color {
        switch state {
        case .disconnected, .receiverReadyNoReading, .sleeping:
            return .secondary
        case .connected(let level, let charging, _):
            if charging { return .green }
            if level <= lowBatteryThreshold { return .red }
            return .secondary
        }
    }

    var notificationHelpText: String {
        if !canSendNotifications {
            return strings.notificationRequiresApp
        }
        guard let feedback = notificationFeedback else {
            return strings.notificationDefaultHelp
        }
        switch feedback {
        case .requesting: return strings.notificationRequesting
        case .denied: return strings.notificationDenied
        case .bundleBlocked: return strings.notificationBundleBlocked
        case .authError(let msg): return strings.notificationAuthError(msg)
        case .notAuthorized: return strings.notificationNotAuthorized
        case .sendFailed(let msg): return strings.notificationSendFailed(msg)
        case .testSent: return strings.notificationTestSent
        }
    }

    func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
            NSWorkspace.shared.open(url)
        }
    }

    func sendTestNotification() {
        sendNotification(
            title: "MCHOSE Battery",
            body: strings.testNotificationBody(level: displayedLevel),
            isTest: true
        )
    }

    private func sendNotification(title: String, body: String, isTest: Bool = false) {
        guard canSendNotifications else { return }
        if isTest {
            notificationFeedback = .requesting
            notificationStatusIsError = false
            notificationNeedsSettings = false
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            if settings.authorizationStatus == .denied {
                Task { @MainActor [weak self] in
                    self?.notificationFeedback = .denied
                    self?.notificationStatusIsError = true
                    self?.notificationNeedsSettings = true
                }
                return
            }

            center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, authError in
                if let authError {
                    Task { @MainActor [weak self] in
                        let nsError = authError as NSError
                        if nsError.domain == UNErrorDomain && nsError.code == 1 {
                            self?.notificationFeedback = .bundleBlocked
                        } else {
                            self?.notificationFeedback = .authError(authError.localizedDescription)
                        }
                        self?.notificationStatusIsError = true
                        self?.notificationNeedsSettings = false
                    }
                    return
                }

                guard granted else {
                    Task { @MainActor [weak self] in
                        self?.notificationFeedback = .notAuthorized
                        self?.notificationStatusIsError = true
                        self?.notificationNeedsSettings = true
                    }
                    return
                }

                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                let identifier = isTest ? "mchose-test-\(UUID().uuidString)" : "mchose-low-battery"
                let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
                center.add(request) { [weak self] addError in
                    Task { @MainActor [weak self] in
                        if let addError {
                            self?.notificationFeedback = .sendFailed(addError.localizedDescription)
                            self?.notificationStatusIsError = true
                        } else if isTest {
                            self?.notificationFeedback = .testSent
                            self?.notificationStatusIsError = false
                            self?.notificationNeedsSettings = false
                        }
                    }
                }
            }
        }
    }

    func revealLog() {
        NSWorkspace.shared.activateFileViewerSelecting([scanner.logURL])
    }

    // MARK: Battery Usage & History

    var filteredBatteryHistory: [BatteryRecord] {
        let cutoff = Date().addingTimeInterval(-selectedHistoryRange.seconds)
        return batteryHistory.filter { $0.timestamp >= cutoff }
    }

    var batteryUsageStats: BatteryUsageStats {
        let records = filteredBatteryHistory
        var drained = 0
        var charged = 0
        var dischargeHours = 0.0

        if records.count >= 2 {
            for index in 1..<records.count {
                let prev = records[index - 1]
                let curr = records[index]
                let dt = curr.timestamp.timeIntervalSince(prev.timestamp)
                guard dt > 0 else { continue }
                if !curr.charging && curr.level <= prev.level {
                    drained += (prev.level - curr.level)
                    if dt <= 24 * 3600 {
                        dischargeHours += dt / 3600.0
                    }
                } else if curr.level > prev.level {
                    charged += (curr.level - prev.level)
                }
            }
        }

        let rate: Double? = (drained >= 2 && dischargeHours >= 0.25)
            ? (Double(drained) / dischargeHours)
            : nil

        let estHours: Double? = {
            if case .connected(_, let charging, _) = state, charging {
                return nil
            }
            guard let rate, rate > 0.05, let level = displayedLevel else {
                return nil
            }
            return Double(level) / rate
        }()

        return BatteryUsageStats(
            totalDrained: drained,
            totalCharged: charged,
            drainRatePerHour: rate,
            estimatedRemainingHours: estHours
        )
    }

    private var lastChargeEvent: (date: Date, peakLevel: Int)? {
        guard !batteryHistory.isEmpty else { return nil }
        for index in stride(from: batteryHistory.count - 1, through: 0, by: -1) {
            let curr = batteryHistory[index]
            let prev = index > 0 ? batteryHistory[index - 1] : nil
            let jumpedUp = prev.map { curr.level - $0.level >= 3 } ?? false
            if curr.charging || jumpedUp {
                return (curr.timestamp, curr.level)
            }
        }
        return nil
    }

    var lastChargeValueText: String {
        guard let event = lastChargeEvent else {
            return strings.historyNoChargeRecorded
        }
        return Self.shortDateTime(event.date)
    }

    var lastChargeDetailText: String {
        guard let event = lastChargeEvent else {
            return strings.historyNoChargeDetail
        }
        return strings.historyLastChargeDetail(level: event.peakLevel)
    }

    var lastChargeTintColor: Color {
        lastChargeEvent != nil ? .green : .secondary
    }

    func formattedEstimatedRemaining(stats: BatteryUsageStats) -> String {
        if case .connected(_, let charging, _) = state, charging {
            return strings.historyEstimateCharging
        }
        guard let hours = stats.estimatedRemainingHours else {
            return "—"
        }
        return strings.historyEstimateHours(hours)
    }

    func estimateDetailText(stats: BatteryUsageStats) -> String {
        if case .connected(_, let charging, _) = state, charging {
            return strings.historyEstimateChargingDetail
        }
        if stats.estimatedRemainingHours != nil {
            return strings.historyEstimateDetail
        }
        if stats.drainRatePerHour != nil {
            return strings.historyEstimateLowDrainDetail
        }
        return strings.historyEstimatePendingDetail
    }

    func estimateTintColor(stats: BatteryUsageStats) -> Color {
        if case .connected(_, let charging, _) = state, charging {
            return .green
        }
        guard let hours = stats.estimatedRemainingHours else {
            return .secondary
        }
        return hours < 8 ? .orange : .primary
    }

    func exportBatteryHistoryCSV() {
        let records = batteryHistory
        guard !records.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "MCHOSE-Battery-History.csv"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let formatter = ISO8601DateFormatter()
            var lines = ["timestamp,level,charging"]
            for record in records {
                lines.append("\(formatter.string(from: record.timestamp)),\(record.level),\(record.charging)")
            }
            try? lines.joined(separator: "\n").data(using: .utf8)?.write(to: url, options: .atomic)
        }
    }

    func clearBatteryHistory() {
        batteryHistory.removeAll()
        Task {
            await historyStore.clear()
        }
    }

    private func loadInitialBatteryHistory() {
        let logURL = scanner.logURL
        Task { [weak self] in
            guard let self else { return }
            let loaded = await self.historyStore.loadOrMigrate(diagnosticsLogURL: logURL)
            self.batteryHistory = loaded
        }
    }

    private func recordBatteryHistory(level: Int, charging: Bool, at date: Date) {
        Task { [weak self] in
            guard let self else { return }
            if let updated = await self.historyStore.record(level: level, charging: charging, at: date) {
                self.batteryHistory = updated
            }
        }
    }

    // MARK: GitHub Release Updates

    var canSelfReplaceCurrentApp: Bool {
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app",
              !appURL.path.hasPrefix("/Volumes/") else {
            return false
        }
        return FileManager.default.isWritableFile(atPath: appURL.deletingLastPathComponent().path)
    }

    var isUpdateBusy: Bool {
        switch updateState {
        case .checking, .downloading, .installing:
            return true
        case .idle, .upToDate, .noReleasesYet, .available, .readyToInstall, .failed:
            return false
        }
    }

    var hasAvailableUpdate: Bool {
        switch updateState {
        case .available, .downloading, .readyToInstall, .installing:
            return true
        case .idle, .checking, .upToDate, .noReleasesYet, .failed:
            return false
        }
    }

    var activeReleaseInfo: ReleaseInfo? {
        switch updateState {
        case .available(let release),
             .downloading(let release, _, _, _),
             .readyToInstall(let release, _),
             .installing(let release):
            return release
        case .failed(_, let release):
            return release
        case .idle, .checking, .upToDate, .noReleasesYet:
            return nil
        }
    }

    var updatesMenuItemTitle: String {
        switch updateState {
        case .available(let release), .downloading(let release, _, _, _):
            return strings.updateAvailableMenu(release.displayVersion)
        case .readyToInstall(let release, _), .installing(let release):
            return strings.updateReadyMenu(release.displayVersion)
        case .idle, .checking, .upToDate, .noReleasesYet, .failed:
            return strings.checkUpdatesMenu
        }
    }

    var compactUpdateSummary: String {
        switch updateState {
        case .checking:
            return strings.compactChecking
        case .upToDate:
            return strings.compactUpToDate
        case .available(let release), .downloading(let release, _, _, _):
            return strings.compactAvailable(release.displayVersion)
        case .readyToInstall(let release, _), .installing(let release):
            return strings.compactReady(release.displayVersion)
        case .noReleasesYet, .idle, .failed:
            return strings.compactNotChecked
        }
    }

    var updateStatusTitle: String {
        switch updateState {
        case .idle:
            return strings.updateIdleTitle
        case .checking:
            return strings.updateCheckingTitle
        case .upToDate:
            return strings.updateUpToDateTitle
        case .noReleasesYet:
            return strings.updateNoReleasesTitle
        case .available(let release):
            return strings.updateAvailableTitle(release.displayVersion)
        case .downloading(let release, _, _, _):
            return strings.updateDownloadingTitle(release.displayVersion)
        case .readyToInstall(let release, _):
            return strings.updateReadyTitle(release.displayVersion)
        case .installing(let release):
            return strings.updateInstallingTitle(release.displayVersion)
        case .failed:
            return strings.updateFailedTitle
        }
    }

    var updateStatusSubtitle: String {
        switch updateState {
        case .idle:
            return strings.updateIdleSubtitle
        case .checking:
            return strings.updateCheckingSubtitle
        case .upToDate(let latest, let checkedAt):
            return strings.updateUpToDateSubtitle(latest: latest, time: Self.timeFormatter.string(from: checkedAt))
        case .noReleasesYet(let checkedAt):
            return strings.updateNoReleasesSubtitle(time: Self.timeFormatter.string(from: checkedAt))
        case .available(let release):
            let sizeText = release.primaryAsset.map {
                ByteCountFormatter.string(fromByteCount: $0.size, countStyle: .file)
            }
            return strings.updateAvailableSubtitle(assetName: release.primaryAsset?.name, sizeText: sizeText)
        case .downloading:
            return strings.updateDownloadingSubtitle
        case .readyToInstall:
            return canSelfReplaceCurrentApp ? strings.updateReadySelfInstallSubtitle : strings.updateReadyManualSubtitle
        case .installing:
            return strings.updateInstallingSubtitle
        case .failed(let error, _):
            return strings.updateErrorMessage(error)
        }
    }

    var primaryUpdateActionTitle: String? {
        switch updateState {
        case .available(let release):
            guard release.primaryAsset != nil else { return strings.openReleasesPageButton }
            return canSelfReplaceCurrentApp ? strings.downloadAndInstallButton : strings.downloadUpdateButton
        case .readyToInstall:
            return canSelfReplaceCurrentApp ? strings.installAndRelaunchButton : strings.openDownloadedInstallerButton
        case .failed(_, let release) where release != nil:
            return release?.primaryAsset != nil ? strings.downloadAndInstallButton : strings.openReleasesPageButton
        case .idle, .checking, .upToDate, .noReleasesYet, .downloading, .installing, .failed:
            return nil
        }
    }

    func openGitHubReleasesPage() {
        let targetURL = activeReleaseInfo?.htmlURL ?? AppMetadata.releasesPageURL
        NSWorkspace.shared.open(targetURL)
    }

    func checkForUpdatesIfNeededForManualOpen() {
        switch updateState {
        case .idle, .failed(_, nil), .noReleasesYet:
            checkForUpdates(manual: true)
        case .upToDate(_, let checkedAt):
            if Date().timeIntervalSince(checkedAt) > 60 {
                checkForUpdates(manual: true)
            }
        case .checking, .available, .downloading, .readyToInstall, .installing, .failed(_, .some):
            break
        }
    }

    func checkForUpdates(manual: Bool) {
        guard !isUpdateBusy else { return }
        if case .readyToInstall(let release, let url) = updateState, !manual {
            _ = (release, url)
            return
        }
        updateState = .checking
        updateTask?.cancel()
        updateTask = Task { [weak self] in
            guard let self else { return }
            do {
                let release = try await self.updater.fetchLatestRelease()
                let now = Date()
                self.lastUpdateCheckDate = now
                UserDefaults.standard.set(now.timeIntervalSince1970, forKey: DefaultsKey.lastUpdateCheckAt)

                if self.isNewerRelease(release) {
                    if let cachedURL = await self.updater.cachedInstallerURL(for: release) {
                        self.updateState = .readyToInstall(release: release, fileURL: cachedURL)
                    } else {
                        self.updateState = .available(release: release)
                    }
                    if !manual {
                        self.notifyUpdateAvailableIfAuthorized(release)
                        if self.autoDownloadUpdates, release.primaryAsset != nil,
                           case .available = self.updateState {
                            await self.downloadRelease(release, autoInstall: false)
                        }
                    }
                } else {
                    self.updateState = .upToDate(latestVersion: release.displayVersion, checkedAt: now)
                }
            } catch let updateError as UpdateError {
                let now = Date()
                if updateError == .noReleasePublished {
                    self.lastUpdateCheckDate = now
                    UserDefaults.standard.set(now.timeIntervalSince1970, forKey: DefaultsKey.lastUpdateCheckAt)
                    self.updateState = .noReleasesYet(checkedAt: now)
                } else if manual {
                    self.updateState = .failed(error: updateError, release: nil)
                } else {
                    self.updateState = .idle
                }
            } catch {
                if manual {
                    self.updateState = .failed(error: .networkError(error.localizedDescription), release: nil)
                } else {
                    self.updateState = .idle
                }
            }
        }
    }

    func performPrimaryUpdateAction() {
        switch updateState {
        case .available(let release):
            guard release.primaryAsset != nil else {
                openGitHubReleasesPage()
                return
            }
            updateTask?.cancel()
            updateTask = Task { [weak self] in
                await self?.downloadRelease(release, autoInstall: true)
            }
        case .readyToInstall(let release, let fileURL):
            updateTask?.cancel()
            updateTask = Task { [weak self] in
                await self?.installRelease(release, installerURL: fileURL)
            }
        case .failed(_, let release):
            if let release {
                if release.primaryAsset != nil {
                    updateTask?.cancel()
                    updateTask = Task { [weak self] in
                        await self?.downloadRelease(release, autoInstall: true)
                    }
                } else {
                    openGitHubReleasesPage()
                }
            }
        case .idle, .checking, .upToDate, .noReleasesYet, .downloading, .installing:
            break
        }
    }

    private func downloadRelease(_ release: ReleaseInfo, autoInstall: Bool) async {
        guard let asset = release.primaryAsset else {
            updateState = .failed(error: .noDownloadAsset, release: release)
            return
        }
        updateState = .downloading(release: release, progress: 0, receivedBytes: 0, totalBytes: asset.size)
        do {
            let fileURL = try await updater.downloadAsset(asset, tag: release.tagName) { [weak self] progress, received, total in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if case .downloading = self.updateState {
                        self.updateState = .downloading(
                            release: release,
                            progress: progress,
                            receivedBytes: received,
                            totalBytes: total
                        )
                    }
                }
            }
            updateState = .readyToInstall(release: release, fileURL: fileURL)
            if autoInstall {
                await installRelease(release, installerURL: fileURL)
            }
        } catch let updateError as UpdateError {
            updateState = .failed(error: updateError, release: release)
        } catch {
            updateState = .failed(error: .networkError(error.localizedDescription), release: release)
        }
    }

    private func installRelease(_ release: ReleaseInfo, installerURL: URL) async {
        updateState = .installing(release: release)
        do {
            let result = try await updater.installFromInstaller(
                installerURL,
                canSelfReplace: canSelfReplaceCurrentApp
            )
            switch result {
            case .replacedAppAndReadyToRelaunch(let appPath):
                launchDetachedAndTerminate(appPath: appPath)
            case .openedInstallerForManualCopy(let openedURL):
                NSWorkspace.shared.open(openedURL)
                updateState = .failed(error: .installPermissionFallback(openedURL), release: release)
            }
        } catch let updateError as UpdateError {
            if case .installPermissionFallback(let openedURL) = updateError {
                NSWorkspace.shared.open(openedURL)
            }
            updateState = .failed(error: updateError, release: release)
        } catch {
            updateState = .failed(error: .installFailed(error.localizedDescription), release: release)
        }
    }

    private func launchDetachedAndTerminate(appPath: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 0.6; open -n \"$1\"", "_", appPath]
        try? process.run()
        NSApplication.shared.terminate(nil)
    }

    private func isNewerRelease(_ release: ReleaseInfo) -> Bool {
        if let remote = SemanticVersion(release.tagName),
           let current = SemanticVersion(AppMetadata.version) {
            return remote > current
        }
        let normalizedRemote = release.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        return normalizedRemote != AppMetadata.version
    }

    private func scheduleInitialAutoUpdateCheck() {
        guard autoCheckForUpdates else { return }
        let checkInterval: TimeInterval = 12 * 3600
        if let lastUpdateCheckDate, Date().timeIntervalSince(lastUpdateCheckDate) < checkInterval {
            return
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, self.autoCheckForUpdates else { return }
            self.checkForUpdates(manual: false)
        }
    }

    private func rescheduleUpdateTimer() {
        updateCheckTimer?.invalidate()
        guard autoCheckForUpdates else {
            updateCheckTimer = nil
            return
        }
        updateCheckTimer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.autoCheckForUpdates else { return }
                self.checkForUpdates(manual: false)
            }
        }
    }

    private func notifyUpdateAvailableIfAuthorized(_ release: ReleaseInfo) {
        guard canSendNotifications else { return }
        let lastNotified = UserDefaults.standard.string(forKey: DefaultsKey.lastNotifiedUpdateTag)
        guard lastNotified != release.tagName else { return }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                UserDefaults.standard.set(release.tagName, forKey: DefaultsKey.lastNotifiedUpdateTag)
                let content = UNMutableNotificationContent()
                content.title = self.strings.updateNotificationTitle
                content.body = self.strings.updateNotificationBody(release.displayVersion)
                content.sound = .default
                let request = UNNotificationRequest(identifier: "mchose-update-available", content: content, trigger: nil)
                try? await center.add(request)
            }
        }
    }
}

// MARK: - GitHub Release Updater Service

actor GitHubReleaseUpdater {
    enum InstallResult: Sendable {
        case replacedAppAndReadyToRelaunch(appPath: String)
        case openedInstallerForManualCopy(openedURL: URL)
    }

    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let size: Int64
            let browser_download_url: URL
            let digest: String?
        }

        let tag_name: String
        let name: String?
        let body: String?
        let html_url: URL
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    private var updatesCacheRoot: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("MCHOSE Battery/Updates", isDirectory: true)
    }

    func fetchLatestRelease() async throws -> ReleaseInfo {
        var request = URLRequest(url: AppMetadata.latestReleaseAPIURL)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MCHOSE-Battery/\(AppMetadata.version)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw UpdateError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidPayload
        }
        switch http.statusCode {
        case 200...299:
            break
        case 404:
            throw UpdateError.noReleasePublished
        case 403, 429:
            throw UpdateError.rateLimited
        default:
            throw UpdateError.httpError(http.statusCode)
        }

        let payload: GitHubReleasePayload
        do {
            payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        } catch {
            throw UpdateError.invalidPayload
        }

        let mappedAssets = payload.assets.map { asset -> GitHubReleaseAsset in
            let sha256Hex: String?
            if let digest = asset.digest, digest.lowercased().hasPrefix("sha256:") {
                sha256Hex = String(digest.dropFirst("sha256:".count)).lowercased()
            } else {
                sha256Hex = nil
            }
            return GitHubReleaseAsset(
                name: asset.name,
                size: asset.size,
                downloadURL: asset.browser_download_url,
                sha256Hex: sha256Hex
            )
        }
        let chosenAsset = mappedAssets.first(where: { $0.isDMG }) ?? mappedAssets.first(where: { $0.isZIP })
        let displayVer = payload.tag_name.hasPrefix("v") || payload.tag_name.hasPrefix("V")
            ? payload.tag_name
            : "v\(payload.tag_name)"

        return ReleaseInfo(
            tagName: payload.tag_name,
            displayVersion: displayVer,
            notes: (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            htmlURL: payload.html_url,
            primaryAsset: chosenAsset
        )
    }

    func cachedInstallerURL(for release: ReleaseInfo) -> URL? {
        guard let asset = release.primaryAsset else { return nil }
        let target = installerDestination(tag: release.tagName, fileName: asset.name)
        return verifyFile(at: target, asset: asset) ? target : nil
    }

    func downloadAsset(
        _ asset: GitHubReleaseAsset,
        tag: String,
        onProgress: @Sendable (Double, Int64, Int64) -> Void
    ) async throws -> URL {
        let targetURL = installerDestination(tag: tag, fileName: asset.name)
        if verifyFile(at: targetURL, asset: asset) {
            return targetURL
        }

        try FileManager.default.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let partURL = targetURL.appendingPathExtension("part")
        try? FileManager.default.removeItem(at: partURL)

        var request = URLRequest(url: asset.downloadURL)
        request.timeoutInterval = 120
        request.setValue("MCHOSE-Battery/\(AppMetadata.version)", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw UpdateError.httpError(code)
        }

        let expectedTotal = asset.size > 0 ? asset.size : max(0, response.expectedContentLength)
        FileManager.default.createFile(atPath: partURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: partURL)
        var received: Int64 = 0
        var buffer = [UInt8]()
        buffer.reserveCapacity(65_536)
        var lastReportedBytes: Int64 = 0

        do {
            for try await byte in bytes {
                try Task.checkCancellation()
                buffer.append(byte)
                if buffer.count >= 65_536 {
                    try handle.write(contentsOf: buffer)
                    received += Int64(buffer.count)
                    buffer.removeAll(keepingCapacity: true)
                    if received - lastReportedBytes >= 65_536 {
                        lastReportedBytes = received
                        let progress = expectedTotal > 0 ? min(1.0, Double(received) / Double(expectedTotal)) : 0
                        onProgress(progress, received, expectedTotal)
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
            }
            try handle.close()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: partURL)
            throw error
        }

        onProgress(1.0, received, expectedTotal > 0 ? expectedTotal : received)

        guard verifyFile(at: partURL, asset: asset) else {
            try? FileManager.default.removeItem(at: partURL)
            throw UpdateError.downloadVerificationFailed
        }

        try? FileManager.default.removeItem(at: targetURL)
        try FileManager.default.moveItem(at: partURL, to: targetURL)
        return targetURL
    }

    func installFromInstaller(_ installerURL: URL, canSelfReplace: Bool) async throws -> InstallResult {
        guard canSelfReplace else {
            let openedURL = copyToDownloadsIfPossible(installerURL)
            return .openedInstallerForManualCopy(openedURL: openedURL)
        }

        let currentAppURL = Bundle.main.bundleURL
        let parentDir = currentAppURL.deletingLastPathComponent()
        let lowerName = installerURL.lastPathComponent.lowercased()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mchose-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        var attachedMountPoint: URL?
        defer {
            if let mountPoint = attachedMountPoint {
                _ = runProcess("/usr/bin/hdiutil", ["detach", mountPoint.path, "-quiet"])
            }
            try? FileManager.default.removeItem(at: tempDir)
        }

        let searchRoot: URL
        if lowerName.hasSuffix(".dmg") {
            let mountPoint = tempDir.appendingPathComponent("mount", isDirectory: true)
            try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
            let attach = runProcess("/usr/bin/hdiutil", [
                "attach", installerURL.path,
                "-nobrowse", "-readonly", "-noverify",
                "-mountpoint", mountPoint.path
            ])
            guard attach.status == 0 else {
                let opened = copyToDownloadsIfPossible(installerURL)
                throw UpdateError.installPermissionFallback(opened)
            }
            attachedMountPoint = mountPoint
            searchRoot = mountPoint
        } else if lowerName.hasSuffix(".zip") {
            let extractDir = tempDir.appendingPathComponent("extract", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            let unzip = runProcess("/usr/bin/ditto", ["-x", "-k", installerURL.path, extractDir.path])
            guard unzip.status == 0 else {
                throw UpdateError.installFailed(unzip.output)
            }
            searchRoot = extractDir
        } else {
            let opened = copyToDownloadsIfPossible(installerURL)
            return .openedInstallerForManualCopy(openedURL: opened)
        }

        guard let sourceAppURL = findAppBundle(in: searchRoot) else {
            throw UpdateError.installFailed("No .app bundle found inside update archive.")
        }

        let expectedBundleID = Bundle.main.bundleIdentifier ?? "local.mchose.battery"
        if let newBundleID = Bundle(url: sourceAppURL)?.bundleIdentifier, newBundleID != expectedBundleID {
            throw UpdateError.installFailed("Bundle identifier mismatch (\(newBundleID)).")
        }

        let stagedAppURL = parentDir.appendingPathComponent(".MCHOSE-Battery-update-\(UUID().uuidString).app", isDirectory: true)
        let copyResult = runProcess("/usr/bin/ditto", [sourceAppURL.path, stagedAppURL.path])
        guard copyResult.status == 0 else {
            try? FileManager.default.removeItem(at: stagedAppURL)
            let opened = copyToDownloadsIfPossible(installerURL)
            throw UpdateError.installPermissionFallback(opened)
        }

        do {
            try FileManager.default.trashItem(at: currentAppURL, resultingItemURL: nil)
            try FileManager.default.moveItem(at: stagedAppURL, to: currentAppURL)
        } catch {
            try? FileManager.default.removeItem(at: stagedAppURL)
            let opened = copyToDownloadsIfPossible(installerURL)
            throw UpdateError.installPermissionFallback(opened)
        }

        try? FileManager.default.removeItem(at: installerURL.deletingLastPathComponent())
        return .replacedAppAndReadyToRelaunch(appPath: currentAppURL.path)
    }

    private func installerDestination(tag: String, fileName: String) -> URL {
        let safeTag = tag.replacingOccurrences(of: "/", with: "_")
        let safeName = URL(fileURLWithPath: fileName).lastPathComponent
        return updatesCacheRoot
            .appendingPathComponent(safeTag, isDirectory: true)
            .appendingPathComponent(safeName)
    }

    private func verifyFile(at url: URL, asset: GitHubReleaseAsset) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let fileSize = attrs[.size] as? Int64,
              fileSize > 0 else {
            return false
        }
        if asset.size > 0 && fileSize != asset.size {
            return false
        }
        if let expectedSHA = asset.sha256Hex,
           let actualSHA = sha256Hex(of: url),
           actualSHA != expectedSHA {
            return false
        }
        return true
    }

    private func sha256Hex(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = (try? handle.read(upToCount: 65_536)) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func copyToDownloadsIfPossible(_ sourceURL: URL) -> URL {
        if let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            let dest = downloads.appendingPathComponent(sourceURL.lastPathComponent)
            try? FileManager.default.removeItem(at: dest)
            if (try? FileManager.default.copyItem(at: sourceURL, to: dest)) != nil {
                return dest
            }
        }
        return sourceURL
    }

    private func findAppBundle(in root: URL) -> URL? {
        let preferred = root.appendingPathComponent("MCHOSE Battery.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: preferred.path) {
            return preferred
        }
        let contents = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return contents.first(where: { $0.pathExtension.lowercased() == "app" })
    }

    private func runProcess(_ executablePath: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8) ?? ""
            return (process.terminationStatus, output)
        } catch {
            return (-1, error.localizedDescription)
        }
    }
}

// MARK: - HID Hotplug Monitor

final class HIDHotplugMonitor {
    private let vendorID: Int
    private let usagePages: [Int]
    private let onAttach: () -> Void
    private let onRemove: () -> Void
    private var manager: IOHIDManager?

    init(
        vendorID: Int,
        usagePages: [Int],
        onAttach: @escaping () -> Void,
        onRemove: @escaping () -> Void
    ) {
        self.vendorID = vendorID
        self.usagePages = usagePages
        self.onAttach = onAttach
        self.onRemove = onRemove
    }

    func start() {
        guard manager == nil else { return }
        let hidManager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let criteria: [[String: Any]] = usagePages.map { usagePage in
            [
                kIOHIDVendorIDKey as String: vendorID,
                kIOHIDDeviceUsagePageKey as String: usagePage
            ]
        }
        IOHIDManagerSetDeviceMatchingMultiple(hidManager, criteria as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()
        let attachCallback: IOHIDDeviceCallback = { context, _, _, _ in
            guard let context else { return }
            let monitor = Unmanaged<HIDHotplugMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.onAttach()
        }
        let removeCallback: IOHIDDeviceCallback = { context, _, _, _ in
            guard let context else { return }
            let monitor = Unmanaged<HIDHotplugMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.onRemove()
        }
        IOHIDManagerRegisterDeviceMatchingCallback(hidManager, attachCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(hidManager, removeCallback, context)
        IOHIDManagerScheduleWithRunLoop(hidManager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        guard IOHIDManagerOpen(hidManager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(hidManager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            return
        }
        self.manager = hidManager
    }

    func stop() {
        guard let hidManager = manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(hidManager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(hidManager, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = nil
    }
}

// MARK: - HID Scanner

enum ProbeOutcome: Sendable {
    case noDevice
    case success(level: Int, charging: Bool, latencyMs: Double, attempts: Int)
    case echoWithoutData(latencyMs: Double)
    case error(reason: String, latencyMs: Double)
}

struct ScanResult: Sendable {
    let matches: [String]
    let shortDeviceID: String?
    let probeOutcome: ProbeOutcome
}

/// Queries vendor HID collections for MCHOSE A7 Pro battery status without touching mouse/keyboard TCC interfaces.
actor HIDScanner {
    static let vendorIDValue = 0x5253
    static let vendorUsagePageValues = [0xFF01, 0xFF0B, 0xFF00]

    private let vendorID = HIDScanner.vendorIDValue
    // M HUB's A7 Pro model table uses decimal PID 16 (0x0010); the 2.4 GHz receiver uses 0x1021.
    private let candidateProductIDs: Set<Int> = [0x0010, 0x1021]
    // Match only vendor-defined HID usage pages so macOS does not block IOHIDManagerOpen with Input Monitoring TCC.
    private let vendorUsagePages = HIDScanner.vendorUsagePageValues
    private var loggedDeviceKeys = Set<String>()
    nonisolated let logURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MCHOSE Battery", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        logURL = support.appendingPathComponent("hid-diagnostics.log")
    }

    func logEvent(_ message: String) {
        append("[\(ISO8601DateFormatter().string(from: Date()))] \(message)")
    }

    func logStabilitySummary(activeCount: Int, lossPct: Int, avgLatencyMs: Double?, usbDrops: Int) {
        let avgText = avgLatencyMs.map { String(format: "%.1f ms", $0) } ?? "n/a"
        logEvent("Stability test finished: active=\(activeCount) loss=\(lossPct)% avg=\(avgText) usbDrops=\(usbDrops)")
    }

    func scan(logDetails: Bool = true) async -> ScanResult {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let criteria: [[String: Any]] = vendorUsagePages.map { usagePage in
            [
                kIOHIDVendorIDKey as String: vendorID,
                kIOHIDDeviceUsagePageKey as String: usagePage
            ]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, criteria as CFArray)
        let openStatus = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openStatus == kIOReturnSuccess else {
            let reason = String(format: "HID manager open failed (0x%08X)", openStatus)
            if logDetails { append(reason) }
            return ScanResult(matches: [], shortDeviceID: nil, probeOutcome: .error(reason: reason, latencyMs: 0))
        }
        defer { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []

        var seenServices = Set<io_service_t>()
        var lines: [String] = []
        var shortDeviceID: String?
        var bestOutcome: ProbeOutcome = .noDevice

        for device in devices {
            let service = IOHIDDeviceGetService(device)
            if service != 0, !seenServices.insert(service).inserted {
                continue
            }
            let vid = intProperty(device, kIOHIDVendorIDKey)
            guard vid == vendorID else { continue }
            let pid = intProperty(device, kIOHIDProductIDKey)
            let product = stringProperty(device, kIOHIDProductKey) ?? "(unknown product)"
            let transport = stringProperty(device, kIOHIDTransportKey) ?? "(unknown transport)"
            let usagePage = intProperty(device, kIOHIDPrimaryUsagePageKey)
            let usage = intProperty(device, kIOHIDPrimaryUsageKey)
            let match = candidateProductIDs.contains(pid)
            let summary = String(format: "VID:PID %04X:%04X · %@ · %@ · usage %04X:%04X%@",
                                 vid, pid, product, transport, usagePage, usage,
                                 match ? " · candidate" : "")
            lines.append(summary)
            if match, shortDeviceID == nil {
                shortDeviceID = String(format: "VID:PID %04X:%04X · %@", vid, pid, transport)
            }
            let deviceKey = String(format: "%04X:%04X:%04X:%04X", vid, pid, usagePage, usage)
            if loggedDeviceKeys.insert(deviceKey).inserted {
                if let descriptor = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data {
                    append("\(product): report descriptor (\(descriptor.count) bytes) = " +
                           descriptor.map { String(format: "%02X", $0) }.joined(separator: " "))
                } else {
                    append("\(product): report descriptor property unavailable")
                }
                describeElements(device, label: product)
            }
            if match {
                let outcome = await readBattery(device, logDetails: logDetails)
                switch outcome {
                case .success(let level, let charging, let latencyMs, let attempts):
                    bestOutcome = outcome
                    if logDetails {
                        append(String(format: "A7 Pro battery read: %d%% charging=%@ (%.1f ms, attempt=%d)",
                                      level, charging.description, latencyMs, attempts))
                    }
                case .echoWithoutData, .error:
                    if case .success = bestOutcome {
                        break
                    }
                    bestOutcome = outcome
                case .noDevice:
                    break
                }
            }
        }

        if logDetails {
            append("--- Scan \(ISO8601DateFormatter().string(from: Date())) ---")
            if lines.isEmpty { append("No devices found for VID 0x5253") }
            lines.forEach(append)
        }
        return ScanResult(
            matches: lines.filter { $0.contains("candidate") },
            shortDeviceID: shortDeviceID,
            probeOutcome: bestOutcome
        )
    }

    private func readBattery(_ device: IOHIDDevice, logDetails: Bool) async -> ProbeOutcome {
        let startTime = CFAbsoluteTimeGetCurrent()
        let openStatus = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openStatus == kIOReturnSuccess else {
            let elapsed = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            let msg = String(format: "A7 Pro open failed (0x%08X)", openStatus)
            if logDetails { append(msg) }
            return .error(reason: msg, latencyMs: elapsed)
        }
        defer { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }

        // M HUB sends Feature Report 0x11, command 0x06, with the payload XORed by 0xFF.
        // Include the leading report ID byte for AppleUserUSBHostHIDDevice.
        var request = [UInt8](repeating: 0xFF, count: 21)
        request[0] = 0x11
        request[1] = 0xF9 // 0x06 ^ 0xFF
        let setResult = request.withUnsafeMutableBufferPointer { buffer in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0x11, buffer.baseAddress!, buffer.count)
        }
        guard setResult == kIOReturnSuccess else {
            let elapsed = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            let msg = String(format: "Feature 0x11/0x06 request failed: 0x%08X", setResult)
            if logDetails { append(msg) }
            return .error(reason: msg, latencyMs: elapsed)
        }

        var response = [UInt8](repeating: 0, count: 21)
        var length = response.count
        var getResult: IOReturn = kIOReturnError
        var sawEchoWithoutData = false

        for attempt in 1...25 {
            try? await Task.sleep(nanoseconds: 4_000_000)
            length = response.count
            getResult = response.withUnsafeMutableBufferPointer { buffer in
                IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0x11, buffer.baseAddress!, &length)
            }
            guard getResult == kIOReturnSuccess else { continue }
            let offset = response.first == 0x11 ? 1 : 0
            guard length - offset >= 12 else { continue }
            let cmd = response[offset]
            let decoded: [UInt8]
            if cmd == 0xF9 {
                decoded = response[(offset + 1)..<length].map { $0 ^ 0xFF }
            } else if cmd == 0x06 {
                decoded = Array(response[(offset + 1)..<length])
            } else {
                continue
            }
            guard decoded.count >= 11 else { continue }
            guard decoded[0] != 0 || decoded[1] != 0 else {
                sawEchoWithoutData = true
                continue
            }
            let level = Int(decoded[9])
            guard (0...100).contains(level) else {
                let elapsed = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
                let msg = "Battery value out of range: \(level)"
                if logDetails { append(msg) }
                return .error(reason: msg, latencyMs: elapsed)
            }
            let elapsed = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
            return .success(level: level, charging: decoded[10] != 0, latencyMs: elapsed, attempts: attempt)
        }

        let elapsed = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
        if sawEchoWithoutData {
            if logDetails { append("A7 Pro battery unavailable yet (mouse may be asleep)") }
            return .echoWithoutData(latencyMs: elapsed)
        } else {
            let msg = String(format: "Feature 0x11 response invalid/timeout: result=0x%08X length=%d", getResult, length)
            if logDetails { append(msg) }
            return .error(reason: msg, latencyMs: elapsed)
        }
    }

    private func describeElements(_ device: IOHIDDevice, label: String) {
        guard let elements = IOHIDDeviceCopyMatchingElements(device, nil, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement] else {
            append("\(label): no HID elements returned")
            return
        }
        for element in elements {
            let type = IOHIDElementGetType(element)
            let reportID = IOHIDElementGetReportID(element)
            let page = IOHIDElementGetUsagePage(element)
            let usage = IOHIDElementGetUsage(element)
            let size = IOHIDElementGetReportSize(element) * IOHIDElementGetReportCount(element)
            append("  element type=\(type) reportID=\(reportID) " +
                   String(format: "usage=%04X:%04X bits=%u", page, usage, size))
        }
    }

    private func intProperty(_ device: IOHIDDevice, _ key: String) -> Int {
        (IOHIDDeviceGetProperty(device, key as CFString) as? NSNumber)?.intValue ?? 0
    }

    private func stringProperty(_ device: IOHIDDevice, _ key: String) -> String? {
        IOHIDDeviceGetProperty(device, key as CFString) as? String
    }

    private func append(_ line: String) {
        let maxBytes: UInt64 = 2 * 1024 * 1024
        if let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
           let size = attrs[.size] as? UInt64,
           size > maxBytes {
            let rotatedURL = logURL.appendingPathExtension("1")
            try? FileManager.default.removeItem(at: rotatedURL)
            try? FileManager.default.moveItem(at: logURL, to: rotatedURL)
        }
        let data = (line + "\n").data(using: .utf8)!
        if FileManager.default.fileExists(atPath: logURL.path),
           let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: logURL, options: .atomic)
        }
    }
}

// MARK: - Persistent Battery History Store

actor BatteryHistoryStore {
    private let historyURL: URL
    private var records: [BatteryRecord] = []
    private let retentionSeconds: TimeInterval = 30 * 24 * 3600
    private let periodicSampleInterval: TimeInterval = 900
    private let maxRecords = 2500

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MCHOSE Battery", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        historyURL = support.appendingPathComponent("battery-history.json")
    }

    func loadOrMigrate(diagnosticsLogURL: URL) -> [BatteryRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if FileManager.default.fileExists(atPath: historyURL.path),
           let data = try? Data(contentsOf: historyURL),
           let decoded = try? decoder.decode([BatteryRecord].self, from: data) {
            records = prune(decoded)
            return records
        }

        let migrated = migrateFromDiagnosticsLog(at: diagnosticsLogURL)
        records = prune(migrated)
        if !records.isEmpty {
            save()
        }
        return records
    }

    func record(level: Int, charging: Bool, at date: Date) -> [BatteryRecord]? {
        let shouldRecord: Bool
        if let last = records.last {
            shouldRecord = last.level != level
                || last.charging != charging
                || date.timeIntervalSince(last.timestamp) >= periodicSampleInterval
        } else {
            shouldRecord = true
        }
        guard shouldRecord else { return nil }

        records.append(BatteryRecord(timestamp: date, level: level, charging: charging))
        records = prune(records)
        save()
        return records
    }

    func clear() {
        records.removeAll()
        try? FileManager.default.removeItem(at: historyURL)
    }

    private func prune(_ items: [BatteryRecord]) -> [BatteryRecord] {
        let cutoff = Date().addingTimeInterval(-retentionSeconds)
        var filtered = items
            .filter { $0.timestamp >= cutoff }
            .sorted { $0.timestamp < $1.timestamp }
        if filtered.count > maxRecords {
            filtered.removeFirst(filtered.count - maxRecords)
        }
        return filtered
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(records) {
            try? data.write(to: historyURL, options: .atomic)
        }
    }

    private func migrateFromDiagnosticsLog(at url: URL) -> [BatteryRecord] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]

        var pendingReading: (level: Int, charging: Bool)?
        var migrated: [BatteryRecord] = []

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if line.hasPrefix("A7 Pro battery read: "),
               let pctIndex = line.firstIndex(of: "%") {
                let prefixLen = "A7 Pro battery read: ".count
                let startIdx = line.index(line.startIndex, offsetBy: prefixLen)
                if startIdx < pctIndex,
                   let level = Int(line[startIdx..<pctIndex]),
                   (0...100).contains(level) {
                    let isCharging = line.contains("charging=true")
                    pendingReading = (level, isCharging)
                }
            } else if line.hasPrefix("--- Scan "), line.hasSuffix(" ---"),
                      let reading = pendingReading {
                let tsStart = line.index(line.startIndex, offsetBy: "--- Scan ".count)
                let tsEnd = line.index(line.endIndex, offsetBy: -" ---".count)
                let tsString = String(line[tsStart..<tsEnd])
                if let date = isoWithFrac.date(from: tsString) ?? isoBasic.date(from: tsString) {
                    let shouldAppend: Bool
                    if let last = migrated.last {
                        shouldAppend = last.level != reading.level
                            || last.charging != reading.charging
                            || date.timeIntervalSince(last.timestamp) >= periodicSampleInterval
                    } else {
                        shouldAppend = true
                    }
                    if shouldAppend {
                        migrated.append(BatteryRecord(timestamp: date, level: reading.level, charging: reading.charging))
                    }
                }
                pendingReading = nil
            }
        }
        return migrated
    }
}
