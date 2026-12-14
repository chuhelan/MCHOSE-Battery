import AppKit
import Combine
import IOKit.hid
import ServiceManagement
import SwiftUI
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
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private let model = BatteryModel()
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var headerHostingView: NSHostingView<MenuHeaderView>!
    private var headerItem: NSMenuItem!
    private var closeWindowMenuItem: NSMenuItem!
    private var copyMenuItem: NSMenuItem!
    private var appQuitMenuItem: NSMenuItem!
    private var refreshItem: NSMenuItem!
    private var launchAtLoginItem: NSMenuItem!
    private var settingsItem: NSMenuItem!
    private var logItem: NSMenuItem!
    private var quitItem: NSMenuItem!
    private var settingsWindow: NSWindow?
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

        launchAtLoginItem = NSMenuItem(title: "", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchAtLoginItem.target = self
        menu.addItem(launchAtLoginItem)

        settingsItem = NSMenuItem(title: "", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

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

        switch model.menuBarStyle {
        case .iconAndText:
            let img = NSImage(systemSymbolName: model.menuBarIconName, accessibilityDescription: "MCHOSE Battery")
            img?.isTemplate = true
            button.image = img
            button.imagePosition = .imageLeading
            button.attributedTitle = NSAttributedString(
                string: model.menuBarText,
                attributes: [.font: titleFont]
            )
        case .textOnly:
            button.image = nil
            button.imagePosition = .noImage
            button.attributedTitle = NSAttributedString(
                string: model.menuBarTextOnly,
                attributes: [.font: titleFont]
            )
        case .iconOnly:
            let img = NSImage(systemSymbolName: model.menuBarIconName, accessibilityDescription: "MCHOSE Battery")
            img?.isTemplate = true
            button.image = img
            button.imagePosition = .imageOnly
            button.title = ""
        }
    }

    private func updateMenuItems() {
        let s = model.strings
        refreshItem.title = model.isScanning ? s.scanning : s.refreshNow
        refreshItem.isEnabled = !model.isScanning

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
        logItem.title = s.revealLogMenu
        quitItem.title = s.quitApp
    }

    func menuWillOpen(_ menu: NSMenu) {
        model.refreshLoginItemStatus()
        model.scanIfStale(minInterval: 5)
        updateMenuItems()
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
            let hostingController = NSHostingController(rootView: SettingsView(model: model))
            let window = NSWindow(contentViewController: hostingController)
            window.title = model.strings.settingsWindowTitle
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 460, height: 536))
            window.center()
            settingsWindow = window
        } else {
            settingsWindow?.title = model.strings.settingsWindowTitle
        }
        model.refreshLoginItemStatus()
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

// MARK: - Native Control Center-Style Menu Header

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
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(width: 292, alignment: .leading)
    }
}

// MARK: - Native macOS Grouped Settings Window

private struct SettingsView: View {
    @ObservedObject var model: BatteryModel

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
                LabeledContent(s.githubRepoLabel) {
                    Link("chuhelan/MCHOSE-Battery", destination: AppMetadata.githubURL)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 536)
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
    var revealLogMenu: String { tr("在访达中显示日志", "Reveal Diagnostics Log") }
    var settingsWindowTitle: String { tr("MCHOSE Battery 设置", "MCHOSE Battery Settings") }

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
    var lastReadingLabel: String { tr("最近读数", "Last Reading") }
    var revealLogButton: String { tr("显示日志", "Reveal Log") }

    var aboutSection: String { tr("关于", "About") }
    var versionLabel: String { tr("版本号", "Version") }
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
}

private enum AppMetadata {
    static let fallbackVersion = "1.0.0"
    static let githubURL = URL(string: "https://github.com/chuhelan/MCHOSE-Battery")!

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
        static let appLanguage = "appLanguage"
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

    var strings: AppStrings {
        AppStrings(lang: language.resolved)
    }

    private let scanner = HIDScanner()
    private var hotplugMonitor: HIDHotplugMonitor?
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var hotplugTask: Task<Void, Never>?
    private var lastScanDate: Date?
    private var lastKnownBattery: (level: Int, charging: Bool, date: Date)?
    private var lastNotifiedLowLevel = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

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

        let savedLang = defaults.string(forKey: DefaultsKey.appLanguage).flatMap(AppLanguage.init(rawValue:))
        self.language = savedLang ?? .system

        refreshLoginItemStatus()
        scan()
        rescheduleTimer()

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
            usagePages: HIDScanner.vendorUsagePageValues
        ) { [weak self] in
            Task { @MainActor in
                self?.scheduleHotplugScan()
            }
        }
        monitor.start()
        self.hotplugMonitor = monitor
    }

    deinit {
        timer?.invalidate()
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

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        lastScanDate = Date()
        Task {
            let result = await scanner.scan()
            apply(result)
            isScanning = false
        }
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

    private func apply(_ result: ScanResult) {
        if result.matches.isEmpty {
            lastKnownBattery = nil
            lastNotifiedLowLevel = false
            state = .disconnected
            deviceBadgeText = nil
            return
        }

        deviceBadgeText = result.shortDeviceID

        if let level = result.batteryLevel {
            let now = Date()
            lastKnownBattery = (level, result.charging, now)
            state = .connected(level: level, charging: result.charging, updatedAt: now)
            if lowBatteryAlertEnabled && level <= lowBatteryThreshold && !result.charging {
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
        } else if let cached = lastKnownBattery {
            state = .sleeping(lastLevel: cached.level, lastCharging: cached.charging, lastUpdatedAt: cached.date)
        } else {
            state = .receiverReadyNoReading
        }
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
}

// MARK: - HID Hotplug Monitor

final class HIDHotplugMonitor {
    private let vendorID: Int
    private let usagePages: [Int]
    private let onChange: () -> Void
    private var manager: IOHIDManager?

    init(vendorID: Int, usagePages: [Int], onChange: @escaping () -> Void) {
        self.vendorID = vendorID
        self.usagePages = usagePages
        self.onChange = onChange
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
        let callback: IOHIDDeviceCallback = { context, _, _, _ in
            guard let context else { return }
            let monitor = Unmanaged<HIDHotplugMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.onChange()
        }
        IOHIDManagerRegisterDeviceMatchingCallback(hidManager, callback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(hidManager, callback, context)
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

struct ScanResult: Sendable {
    let matches: [String]
    let batteryLevel: Int?
    let charging: Bool
    let shortDeviceID: String?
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

    func scan() async -> ScanResult {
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
            append(String(format: "HID scan failed: manager open failed (0x%08X)", openStatus))
            return ScanResult(matches: [], batteryLevel: nil, charging: false, shortDeviceID: nil)
        }
        defer { IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone)) }

        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []

        var seenServices = Set<io_service_t>()
        var lines: [String] = []
        var batteryLevel: Int?
        var charging = false
        var shortDeviceID: String?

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
            if match, let reading = await readBattery(device) {
                batteryLevel = reading.level
                charging = reading.charging
                append("A7 Pro battery read: \(reading.level)% charging=\(reading.charging)")
            }
        }

        append("--- Scan \(ISO8601DateFormatter().string(from: Date())) ---")
        if lines.isEmpty { append("No devices found for VID 0x5253") }
        lines.forEach(append)
        return ScanResult(
            matches: lines.filter { $0.contains("candidate") },
            batteryLevel: batteryLevel,
            charging: charging,
            shortDeviceID: shortDeviceID
        )
    }

    private func readBattery(_ device: IOHIDDevice) async -> (level: Int, charging: Bool)? {
        let openStatus = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openStatus == kIOReturnSuccess else {
            append(String(format: "A7 Pro open failed (0x%08X)", openStatus))
            return nil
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
            append(String(format: "Feature 0x11/0x06 request failed: 0x%08X", setResult))
            return nil
        }

        var response = [UInt8](repeating: 0, count: 21)
        var length = response.count
        var getResult: IOReturn = kIOReturnError
        var sawEchoWithoutData = false

        for _ in 0..<4 {
            try? await Task.sleep(nanoseconds: 25_000_000)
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
                append("Battery value out of range: \(level)")
                return nil
            }
            return (level, decoded[10] != 0)
        }

        if sawEchoWithoutData {
            append("A7 Pro battery unavailable yet (mouse may be asleep)")
        } else {
            append(String(format: "Feature 0x11 response invalid/timeout: result=0x%08X length=%d", getResult, length))
        }
        return nil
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
