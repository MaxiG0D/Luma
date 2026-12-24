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

    /// Host tools that live in the PC menu. Exact names only, so an unknown app is never hidden.
    static let utilityNames: Set<String> = [
        "steam", "steam big picture",
        "playnite", "playnite (fullscreen)",
        "remote input", "remote monitor", "restart vibepollo"
    ]

    static func normalizedAppName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isDesktopName(_ name: String) -> Bool {
        normalizedAppName(name) == "desktop"
    }

    static func isUtilityName(_ name: String) -> Bool {
        utilityNames.contains(normalizedAppName(name))
    }

    static func isUtilityOrDesktopName(_ name: String) -> Bool {
        let normalized = normalizedAppName(name)
        return normalized == "desktop" || utilityNames.contains(normalized)
    }

    private var normalizedName: String {
        Self.normalizedAppName(name)
    }

    var isDesktop: Bool { normalizedName == "desktop" }
    var isUtility: Bool { Self.utilityNames.contains(normalizedName) }

    static func == (lhs: LumaAppItem, rhs: LumaAppItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.name == rhs.name &&
        lhs.isRunning == rhs.isRunning
    }
}

struct LumaHeroBackdrop: Equatable {
    let itemID: String
    let image: LumaPlatformImage

    static func == (lhs: LumaHeroBackdrop, rhs: LumaHeroBackdrop) -> Bool {
        lhs.itemID == rhs.itemID && lhs.image === rhs.image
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
    /// The grid: Desktop first, then games by name.
    @Published private(set) var apps: [LumaAppItem] = []
    /// Host tools offered in the PC menu instead of the grid.
    @Published private(set) var utilityApps: [LumaAppItem] = []
    @Published var selectedAppID: String?
    @Published private(set) var boxArtImages: [String: LumaPlatformImage] = [:]
    @Published private(set) var selectedHeroBackdrop: LumaHeroBackdrop?
    /// Items whose art was looked up and isn't there; they get a typeset title tile.
    @Published private(set) var missingArtIDs = Set<String>()
    @Published private(set) var connectedControllerName: String?
    @Published private(set) var detectedUSBCount: Int = 0
    @Published private(set) var isRefreshingApps: Bool = false

    private var autoFetchedHostUUIDs = Set<String>()
    private var loadingArtIDs = Set<String>()
    private var staleArtIDs = Set<String>()
    private var lastRunningItemID: String?
    private var heroBackdropClient: LumaLaunchStatusClient?
    private var heroBackdropClientSignature: String?
    private var heroBackdropDebounceWorkItem: DispatchWorkItem?
    private var currentHeroBackdropKey: String?
    /// Set by the view, so up and down move by a row.
    var gridColumns = 1
    /// Sent when a controller or keyboard moves the selection, so the view can bring it on screen.
    let selectionMoved = PassthroughSubject<String, Never>()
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
        updateConnectedController()
        reloadFromMainFrame()
    }

    deinit {
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        heroBackdropDebounceWorkItem?.cancel()
        heroBackdropClient?.invalidate()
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
        (apps + utilityApps).first(where: { $0.isRunning })
    }

    var selectedApp: LumaAppItem? {
        if let selectedAppID, let match = (apps + utilityApps).first(where: { $0.id == selectedAppID }) {
            return match
        }
        return runningApp ?? apps.first
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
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
            utilityApps = []
            selectedAppID = nil
            isRefreshingApps = false
            updateHeroBackdropForSelection()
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
                isRunning: isRunning
            )
        }

        let library = items.filter(\.isDesktop) + items.filter { !$0.isDesktop && !$0.isUtility }
        let utilities = items.filter(\.isUtility)
        // Status polls arrive every few seconds; only publish real changes, including replaced app objects.
        let isSame: (LumaAppItem, LumaAppItem) -> Bool = { $0 == $1 && $0.app === $1.app }
        if !apps.elementsEqual(library, by: isSame) { apps = library }
        if !utilityApps.elementsEqual(utilities, by: isSame) { utilityApps = utilities }

        let savedKey = Self.lastAppIDPrefix + summary.id
        let savedID = UserDefaults.standard.string(forKey: savedKey)

        // Jump to a running app once, when it starts; after that the player's own choice stands.
        let running = items.first(where: { $0.isRunning })
        let isNewlyRunning = running != nil && running?.id != lastRunningItemID
        lastRunningItemID = running?.id

        if let running, isNewlyRunning {
            selectedAppID = running.id
        } else if let selectedAppID, selectedAppID == running?.id || library.contains(where: { $0.id == selectedAppID }) {
            // keep current selection
        } else if let savedID, library.contains(where: { $0.id == savedID }) {
            selectedAppID = savedID
        } else {
            selectedAppID = library.first?.id
        }

        loadMissingBoxArt(for: library + items.filter { $0.isUtility && $0.isRunning })
        updateHeroBackdropForSelection()
    }

    private func heroBackdropClient(for host: TemporaryHost) -> LumaLaunchStatusClient? {
        let address = host.activeAddress ?? host.localAddress ?? host.address ?? ""
        guard !address.isEmpty else { return nil }
        let signature = "\(host.uuid)|\(address)|\(host.httpsPort)|\(host.usesUSBStreamTunnel)"
        if signature == heroBackdropClientSignature, let existing = heroBackdropClient {
            return existing
        }
        heroBackdropClient?.invalidate()
        heroBackdropClient = nil
        heroBackdropClientSignature = nil
        guard let client = LumaLaunchStatusClient(host: host) else { return nil }
        heroBackdropClient = client
        heroBackdropClientSignature = signature
        return client
    }

    /// Loads cached or remote 16:9 Playnite hero art for the currently selected game without stalling rapid browsing.
    private func updateHeroBackdropForSelection() {
        guard let summary = activeHost,
              let item = selectedApp,
              !item.isDesktop,
              !item.appID.isEmpty else {
            heroBackdropDebounceWorkItem?.cancel()
            heroBackdropDebounceWorkItem = nil
            currentHeroBackdropKey = nil
            if selectedHeroBackdrop != nil {
                selectedHeroBackdrop = nil
            }
            return
        }

        let isOnlinePaired = (summary.status == .onlinePaired)
        let key = "\(summary.id):\(item.appID):\(isOnlinePaired ? 1 : 0)"
        guard key != currentHeroBackdropKey else { return }
        currentHeroBackdropKey = key

        heroBackdropDebounceWorkItem?.cancel()
        heroBackdropDebounceWorkItem = nil

        // Instant 0ms path when already hot in memory cache.
        if let cached = LumaLaunchStatusClient.memoryCachedBackdrop(hostUUID: summary.id, appID: item.appID) {
            selectedHeroBackdrop = LumaHeroBackdrop(itemID: item.id, image: cached)
            return
        }

        if selectedHeroBackdrop != nil {
            selectedHeroBackdrop = nil
        }

        // Brief debounce prevents redundant disk/HTTPS work during rapid D-pad or keyboard scrolling.
        let host = summary.host
        let hostID = summary.id
        let itemID = item.id
        let appID = item.appID
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.currentHeroBackdropKey == key else { return }
            self.heroBackdropDebounceWorkItem = nil

            if isOnlinePaired, let client = self.heroBackdropClient(for: host) {
                client.fetchBackdrop(appID: appID) { [weak self] image in
                    guard let self, self.currentHeroBackdropKey == key, let image else { return }
                    self.selectedHeroBackdrop = LumaHeroBackdrop(itemID: itemID, image: image)
                }
            } else {
                // Host offline/unpaired: still honor previously cached disk hero art without network traffic.
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    let cached = LumaLaunchStatusClient.cachedBackdrop(hostUUID: hostID, appID: appID)
                    guard let cached else { return }
                    DispatchQueue.main.async {
                        guard let self, self.currentHeroBackdropKey == key else { return }
                        self.selectedHeroBackdrop = LumaHeroBackdrop(itemID: itemID, image: cached)
                    }
                }
            }
        }
        heroBackdropDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func loadMissingBoxArt(for items: [LumaAppItem]) {
        guard let mainFrame else { return }
        for item in items where !item.isDesktop {
            if loadingArtIDs.contains(item.id) { continue }
            // Always allow checking for freshly downloaded artwork if not yet cached in dictionary
            if boxArtImages[item.id] != nil && !staleArtIDs.contains(item.id) { continue }
            loadingArtIDs.insert(item.id)
            let app = item.app
            let key = item.id
            artQueue.addOperation { [weak self, weak mainFrame] in
                let image = mainFrame?.lumaBoxArt(for: app)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.loadingArtIDs.remove(key)
                    self.staleArtIDs.remove(key)
                    if let image {
                        self.boxArtImages[key] = image
                        self.missingArtIDs.remove(key)
                    } else if self.boxArtImages[key] == nil, !self.missingArtIDs.contains(key) {
                        self.missingArtIDs.insert(key)
                    }
                }
            }
        }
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
        updateHeroBackdropForSelection()
    }

    func launchSelectedApp() {
        guard let app = selectedApp else { return }
        launch(app)
    }

    /// Moves the selection through the grid; rows clamp, columns wrap.
    func moveSelection(columns: Int = 0, rows: Int = 0) {
        guard !apps.isEmpty else { return }
        let target: Int
        if let current = apps.firstIndex(where: { $0.id == selectedAppID }) {
            if rows != 0 {
                let candidate = current + rows * gridColumns
                let isOnLastRow = current / gridColumns == (apps.count - 1) / gridColumns
                guard candidate >= 0, !(rows > 0 && isOnLastRow) else { return }
                target = min(candidate, apps.count - 1)
            } else {
                target = (current + columns + apps.count) % apps.count
            }
        } else {
            target = 0
        }
        selectApp(id: apps[target].id)
        selectionMoved.send(apps[target].id)
        LumaHaptics.selection()
    }

    func launch(_ item: LumaAppItem) {
        guard MainActor.assumeIsolated({ LumaLaunchTransition.shared.stage == .library }) else { return }
        // Tools launch from the PC menu and don't take over the spotlight.
        if !item.isUtility { selectApp(id: item.id) }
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
        // Reload art in place, keeping the current covers up until the new ones are ready.
        staleArtIDs.formUnion(boxArtImages.keys)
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
            gamepadRouter.onVerticalStep = nil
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
        gamepadRouter.onVerticalStep = nil

        switch host.status {
        case .onlinePaired:
            // The grid tracks its own selection; the router only needs something to act on.
            gamepadRouter.updateItems(apps.isEmpty ? [] : ["library"])
            gamepadRouter.onActivate = { [weak self] _ in self?.launchSelectedApp() }
            gamepadRouter.onStep = { [weak self] _, delta in self?.moveSelection(columns: delta) }
            gamepadRouter.onVerticalStep = { [weak self] delta in self?.moveSelection(rows: delta) }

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
