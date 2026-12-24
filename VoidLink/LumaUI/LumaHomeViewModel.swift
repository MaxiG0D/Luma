//
//  LumaHomeViewModel.swift
//  Luma
//

#if !os(tvOS)
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import Combine
import GameController

protocol LumaHostControlling: AnyObject {
    func lumaHostsSnapshot() -> [TemporaryHost]!
    func lumaDetectedUSBHostCount() -> Int
    func lumaRefreshApps(for host: TemporaryHost)
    func lumaBoxArt(for app: TemporaryApp) -> LumaPlatformImage?
    func lumaLaunchOrSelect(_ app: TemporaryApp)
    func lumaQuitRunningApp(for host: TemporaryHost)
    func lumaPairHost(_ host: TemporaryHost)
    func lumaWake(_ host: TemporaryHost)
    func lumaOpenHostSettings(_ host: TemporaryHost)
    func lumaShowHostContextMenu(_ host: TemporaryHost)
    func lumaShowAppContextMenu(_ app: TemporaryApp)
    func lumaAddHost()
    func lumaShowUSBHosts()
    func lumaShowHelp()
    func openLumaSettings()
}

#if os(iOS)
extension MainFrameViewController: LumaHostControlling {}
#endif

// Intentionally does NOT import SwiftUI so ObjC `State` and `PairState` never collide with `SwiftUI.State`.

enum LumaHostStatus: Equatable {
    case onlinePaired
    case onlineUnpaired
    case offline
    case discovering
}

struct LumaHostSummary: Identifiable {
    let id: String
    let host: TemporaryHost
    let name: String
    let address: String
    let status: LumaHostStatus
    let isUSB: Bool
    let runningAppID: String?
    let appCount: Int
}

struct LumaAppItem: Identifiable, Equatable {
    let id: String
    let appID: String
    let app: TemporaryApp
    let name: String
    let isRunning: Bool
    let hdrSupported: Bool

    static func == (lhs: LumaAppItem, rhs: LumaAppItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.name == rhs.name &&
        lhs.isRunning == rhs.isRunning &&
        lhs.hdrSupported == rhs.hdrSupported
    }
}

final class LumaHomeViewModel: ObservableObject {
    static let stateDidChangeNotification = Notification.Name("LumaHomeStateDidChangeNotification")
    static let settingsDrawerDidOpenNotification = Notification.Name("LumaSettingsDrawerDidOpenNotification")

    private static let lastHostUUIDKey = "LumaLastHostUUID"
    private static let lastAppIDPrefix = "LumaLastAppID_"

    weak var mainFrame: LumaHostControlling?
    let gamepadRouter = LumaGamepadRouter()

    @Published private(set) var hosts: [LumaHostSummary] = []
    @Published var selectedHostUUID: String?
    @Published private(set) var apps: [LumaAppItem] = []
    @Published var selectedAppID: String?
    @Published private(set) var boxArtImages: [String: LumaPlatformImage] = [:]
    @Published private(set) var streamSpecLine: String = ""
    @Published private(set) var connectedControllerName: String?
    @Published private(set) var detectedUSBCount: Int = 0
    @Published private(set) var isRefreshingApps: Bool = false

    private var autoFetchedHostUUIDs = Set<String>()
    private var loadingArtIDs = Set<String>()
    private var notificationTokens: [NSObjectProtocol] = []
    private let artQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.max.luma.homeBoxArt"
        queue.maxConcurrentOperationCount = 3
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private var isVisible = false

    init(mainFrame: LumaHostControlling) {
        self.mainFrame = mainFrame
        self.selectedHostUUID = UserDefaults.standard.string(forKey: Self.lastHostUUIDKey)
        registerObservers()
        refreshStreamSpec()
        updateConnectedController()
        reloadFromMainFrame()
    }

    deinit {
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        artQueue.cancelAllOperations()
        gamepadRouter.stop()
    }

    var activeHost: LumaHostSummary? {
        if let selectedHostUUID, let match = hosts.first(where: { $0.id == selectedHostUUID }) {
            return match
        }
        return hosts.first(where: { $0.status == .onlinePaired })
            ?? hosts.first(where: { $0.status == .onlineUnpaired })
            ?? hosts.first
    }

    var runningApp: LumaAppItem? {
        apps.first(where: { $0.isRunning })
    }

    var selectedApp: LumaAppItem? {
        if let selectedAppID, let match = apps.first(where: { $0.id == selectedAppID }) {
            return match
        }
        return runningApp ?? apps.first
    }

    var desktopShortcutApp: LumaAppItem? {
        let currentID = selectedApp?.id
        return apps.first { item in
            item.id != currentID && item.name.localizedCaseInsensitiveContains("desktop")
        }
    }

    var steamShortcutApp: LumaAppItem? {
        let currentID = selectedApp?.id
        return apps.first { item in
            item.id != currentID && item.name.localizedCaseInsensitiveContains("steam")
        }
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            refreshStreamSpec()
            updateConnectedController()
            reloadFromMainFrame()
            configureGamepad()
            gamepadRouter.start()
        } else {
            gamepadRouter.stop()
        }
    }

    func reloadFromMainFrame() {
        guard let mainFrame else { return }

        let rawHosts: [TemporaryHost] = mainFrame.lumaHostsSnapshot() ?? []
        let summaries = rawHosts.map { host -> LumaHostSummary in
            let status: LumaHostStatus
            switch host.state {
            case .online:
                status = (host.pairState == .paired) ? .onlinePaired : .onlineUnpaired
            case .offline:
                status = .offline
            default:
                status = .discovering
            }
            let addr = Utils.addressWithoutPort(host.activeAddress) ?? host.address ?? host.localAddress ?? ""
            let runningID: String? = {
                guard let current = host.currentGame, !current.isEmpty, current != "0" else { return nil }
                return current
            }()
            return LumaHostSummary(
                id: host.uuid,
                host: host,
                name: host.name.isEmpty ? "Desktop" : host.name,
                address: addr,
                status: status,
                isUSB: host.usesUSBStreamTunnel,
                runningAppID: runningID,
                appCount: host.appList.count
            )
        }

        self.hosts = summaries
        self.detectedUSBCount = mainFrame.lumaDetectedUSBHostCount()

        if let current = activeHost {
            if selectedHostUUID != current.id {
                selectedHostUUID = current.id
                UserDefaults.standard.set(current.id, forKey: Self.lastHostUUIDKey)
            }
            rebuildApps(for: current)

            if current.status == .onlinePaired && !autoFetchedHostUUIDs.contains(current.id) {
                autoFetchedHostUUIDs.insert(current.id)
                isRefreshingApps = true
                mainFrame.lumaRefreshApps(for: current.host)
            } else if current.status != .onlinePaired || !current.host.appList.isEmpty {
                isRefreshingApps = false
            }
        } else {
            apps = []
            selectedAppID = nil
            isRefreshingApps = false
        }

        if isVisible {
            configureGamepad()
        }
    }

    private func rebuildApps(for summary: LumaHostSummary) {
        let rawApps = (summary.host.appList as? Set<TemporaryApp>) ?? []
        let visibleApps = rawApps
            .filter { !$0.hidden }
            .sorted { ($0.name ?? "").localizedCaseInsensitiveCompare($1.name ?? "") == .orderedAscending }

        let items = visibleApps.compactMap { app -> LumaAppItem? in
            guard let appID = app.id, !appID.isEmpty else { return nil }
            let isRunning = (summary.runningAppID == appID)
            return LumaAppItem(
                id: "\(summary.id):\(appID)",
                appID: appID,
                app: app,
                name: app.name?.isEmpty == false ? (app.name ?? "App") : "App",
                isRunning: isRunning,
                hdrSupported: app.hdrSupported
            )
        }

        self.apps = items

        let savedKey = Self.lastAppIDPrefix + summary.id
        let savedID = UserDefaults.standard.string(forKey: savedKey)

        if let running = items.first(where: { $0.isRunning }) {
            if selectedAppID != running.id {
                selectedAppID = running.id
            }
        } else if let selectedAppID, items.contains(where: { $0.id == selectedAppID }) {
            // keep current selection
        } else if let savedID, items.contains(where: { $0.id == savedID }) {
            selectedAppID = savedID
        } else {
            selectedAppID = items.first?.id
        }

        loadMissingBoxArt(for: items)
    }

    private func loadMissingBoxArt(for items: [LumaAppItem]) {
        guard let mainFrame else { return }
        for item in items {
            if loadingArtIDs.contains(item.id) { continue }
            // Always allow checking for freshly downloaded artwork if not yet cached in dictionary
            if boxArtImages[item.id] != nil { continue }
            loadingArtIDs.insert(item.id)
            let app = item.app
            let key = item.id
            artQueue.addOperation { [weak self, weak mainFrame] in
                let image = mainFrame?.lumaBoxArt(for: app)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.loadingArtIDs.remove(key)
                    if let image {
                        self.boxArtImages[key] = image
                    }
                }
            }
        }
    }

    func refreshStreamSpec() {
        guard let settings = DataManager().getSettings() else {
            streamSpecLine = ""
            return
        }
        let width = settings.width?.intValue ?? 1920
        let height = settings.height?.intValue ?? 1080
        let fps = settings.framerate?.intValue ?? 60
        let mbps = Double(settings.bitrate?.intValue ?? 20000) / 1000.0
        let codec: String
        switch settings.preferredCodec {
        case 2: codec = "HEVC"
        case 3: codec = "AV1"
        case 1: codec = "H.264"
        default: codec = "HEVC"
        }
        var parts = [
            "\(width) × \(height)",
            "\(fps) FPS",
            String(format: "%.0f Mbps", mbps.rounded()),
            codec
        ]
        if settings.enableHdr {
            parts.append("HDR")
        }
        streamSpecLine = parts.joined(separator: "  ·  ")
    }

    // MARK: - Actions

    func selectHost(uuid: String) {
        selectedHostUUID = uuid
        UserDefaults.standard.set(uuid, forKey: Self.lastHostUUIDKey)
        if let summary = hosts.first(where: { $0.id == uuid }) {
            rebuildApps(for: summary)
            if summary.status == .onlinePaired {
                autoFetchedHostUUIDs.insert(summary.id)
                isRefreshingApps = true
                mainFrame?.lumaRefreshApps(for: summary.host)
            }
        }
        configureGamepad()
    }

    func selectApp(id: String) {
        selectedAppID = id
        if let hostID = activeHost?.id {
            UserDefaults.standard.set(id, forKey: Self.lastAppIDPrefix + hostID)
        }
    }

    func launchSelectedApp() {
        guard let app = selectedApp else { return }
        launch(app)
    }

    func launch(_ item: LumaAppItem) {
        selectApp(id: item.id)
        mainFrame?.lumaLaunchOrSelect(item.app)
    }

    func quitRunningApp() {
        guard let host = activeHost?.host else { return }
        mainFrame?.lumaQuitRunningApp(for: host)
    }

    func pairActiveHost() {
        guard let host = activeHost?.host else { return }
        mainFrame?.lumaPairHost(host)
    }

    func wakeActiveHost() {
        guard let host = activeHost?.host else { return }
        mainFrame?.lumaWake(host)
    }

    func refreshActiveHostApps() {
        guard let summary = activeHost, summary.status == .onlinePaired else { return }
        isRefreshingApps = true
        // Clear cached box art dictionary so newly fetched assets show up cleanly
        for item in apps {
            boxArtImages.removeValue(forKey: item.id)
        }
        mainFrame?.lumaRefreshApps(for: summary.host)
    }

    func openHostSettings() {
        guard let host = activeHost?.host else { return }
        mainFrame?.lumaOpenHostSettings(host)
    }

    func openHostOptions() {
        guard let host = activeHost?.host else { return }
        mainFrame?.lumaShowHostContextMenu(host)
    }

    func openAppContextMenu(_ item: LumaAppItem) {
        mainFrame?.lumaShowAppContextMenu(item.app)
    }

    func addHost() {
        mainFrame?.lumaAddHost()
    }

    func openUSB() {
        mainFrame?.lumaShowUSBHosts()
    }

    func openHelp() {
        mainFrame?.lumaShowHelp()
    }

    func openSettings() {
        mainFrame?.openLumaSettings()
    }

    // MARK: - Gamepad

    func configureGamepad() {
        guard let host = activeHost else {
            gamepadRouter.updateItems([])
            gamepadRouter.onActivate = nil
            gamepadRouter.onStep = nil
            gamepadRouter.onSwitchTab = nil
            gamepadRouter.onCancel = nil
            return
        }

        gamepadRouter.onSwitchTab = { [weak self] delta in
            guard let self else { return }
            if self.hosts.count > 1,
               let idx = self.hosts.firstIndex(where: { $0.id == host.id }) {
                let next = (idx + delta + self.hosts.count) % self.hosts.count
                self.selectHost(uuid: self.hosts[next].id)
            } else if delta > 0 {
                self.openSettings()
            }
        }
        gamepadRouter.onCancel = nil

        switch host.status {
        case .onlinePaired:
            let ids = apps.map { "app.\($0.id)" }
            gamepadRouter.updateItems(ids, preserveFocus: true)
            if let selectedAppID {
                let candidate = "app.\(selectedAppID)"
                if ids.contains(candidate), gamepadRouter.focusedID != candidate {
                    gamepadRouter.focusedID = candidate
                }
            }
            gamepadRouter.onActivate = { [weak self] id in
                guard let self else { return }
                let prefix = "app."
                guard id.hasPrefix(prefix) else { return }
                let appItemID = String(id.dropFirst(prefix.count))
                if let item = self.apps.first(where: { $0.id == appItemID }) {
                    self.launch(item)
                }
            }
            gamepadRouter.onStep = { [weak self] _, delta in
                guard let self, !self.apps.isEmpty else { return }
                let currentIdx = self.apps.firstIndex(where: { $0.id == self.selectedAppID }) ?? 0
                let nextIdx = (currentIdx + delta + self.apps.count) % self.apps.count
                let nextItem = self.apps[nextIdx]
                self.selectApp(id: nextItem.id)
                self.gamepadRouter.focusedID = "app.\(nextItem.id)"
                LumaHaptics.selection()
            }

        case .onlineUnpaired:
            gamepadRouter.updateItems(["host.pair"])
            gamepadRouter.onActivate = { [weak self] _ in self?.pairActiveHost() }
            gamepadRouter.onStep = nil

        case .offline:
            gamepadRouter.updateItems(["host.wake"])
            gamepadRouter.onActivate = { [weak self] _ in self?.wakeActiveHost() }
            gamepadRouter.onStep = nil

        case .discovering:
            gamepadRouter.updateItems([])
            gamepadRouter.onActivate = nil
            gamepadRouter.onStep = nil
        }
    }

    // MARK: - Observers

    private func registerObservers() {
        let center = NotificationCenter.default
        notificationTokens.append(
            center.addObserver(forName: Self.stateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.reloadFromMainFrame()
            }
        )
        notificationTokens.append(
            center.addObserver(forName: Notification.Name("SettingsViewClosedNotification"), object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.refreshStreamSpec()
                if self.isVisible {
                    self.configureGamepad()
                    self.gamepadRouter.start()
                }
            }
        )
        notificationTokens.append(
            center.addObserver(forName: Self.settingsDrawerDidOpenNotification, object: nil, queue: .main) { [weak self] _ in
                self?.gamepadRouter.stop()
            }
        )
        #if os(macOS)
        let activeNotification = NSApplication.didBecomeActiveNotification
        #else
        let activeNotification = UIApplication.didBecomeActiveNotification
        #endif
        notificationTokens.append(
            center.addObserver(forName: activeNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.autoFetchedHostUUIDs.removeAll()
                self.refreshStreamSpec()
                self.updateConnectedController()
                self.reloadFromMainFrame()
            }
        )
        notificationTokens.append(
            center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
                self?.updateConnectedController()
            }
        )
        notificationTokens.append(
            center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
                self?.updateConnectedController()
            }
        )
    }

    private func updateConnectedController() {
        let controller = ControllerUtil.primaryGCController ?? GCController.controllers().first
        if let controller, controller.extendedGamepad != nil {
            connectedControllerName = controller.vendorName?.isEmpty == false ? controller.vendorName : "Controller"
        } else {
            connectedControllerName = nil
        }
    }
}
#endif
