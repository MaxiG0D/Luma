//
//  LumaMacHostCoordinator.swift
//  Luma macOS
//

import AppKit
import Combine
import Foundation
import Network
import VideoToolbox

struct LumaMacPairingPrompt: Identifiable {
    let id = UUID()
    let hostName: String
    let pin: String
}

struct LumaMacAlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

@MainActor
final class LumaMacHostCoordinator: NSObject, ObservableObject, LumaHostControlling, DiscoveryCallback, PairCallback, AppAssetCallback {
    let settingsStore: LumaMacSettingsStore

    @Published var activeStreamConfig: StreamConfiguration?
    @Published var activeStreamAppName: String = ""
    @Published var activeStreamLaunchInfo: LumaLaunchAppInfo?
    @Published var showingAddHost = false
    @Published var pairingPrompt: LumaMacPairingPrompt?
    @Published var hostSettingsTarget: TemporaryHost?
    @Published var hostOptionsTarget: TemporaryHost?
    @Published var alertItem: LumaMacAlertItem?
    @Published var isAddingHost = false
    @Published var isLocalNetworkDenied = false

    private var hosts: [TemporaryHost] = []
    private var discoveryManager: DiscoveryManager?
    private var assetManager: AppAssetManager?
    private var localNetProbe: NWConnection?
    private var lastLocalNetProbeTime: Date = .distantPast
    private let opQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.max.luma.mac.hostOps"
        queue.maxConcurrentOperationCount = 4
        return queue
    }()
    private var pairingHost: TemporaryHost?
    private var openSettingsHandler: (() -> Void)?

    init(settingsStore: LumaMacSettingsStore) {
        self.settingsStore = settingsStore
        super.init()
        loadPersistedHosts()
        assetManager = AppAssetManager(callback: self)
    }

    deinit {
        localNetProbe?.cancel()
    }

    func setOpenSettingsHandler(_ handler: @escaping () -> Void) {
        openSettingsHandler = handler
    }

    func startDiscoveryIfIdle() {
        guard activeStreamConfig == nil else { return }
        if discoveryManager == nil {
            discoveryManager = DiscoveryManager(hosts: hosts, andCallback: self)
        }
        discoveryManager?.startDiscovery()
    }

    func stopDiscovery() {
        discoveryManager?.stopDiscovery()
        localNetProbe?.cancel()
        localNetProbe = nil
    }

    private func checkLocalNetworkPermissionIfNeeded() {
        if hosts.contains(where: { $0.state == .online }) {
            isLocalNetworkDenied = false
            localNetProbe?.cancel()
            localNetProbe = nil
            return
        }

        guard let targetHost = hosts.first(where: { ($0.activeAddress ?? $0.localAddress ?? $0.address)?.isEmpty == false }),
              let rawAddress = targetHost.activeAddress ?? targetHost.localAddress ?? targetHost.address,
              !rawAddress.isEmpty else {
            return
        }

        let now = Date()
        guard now.timeIntervalSince(lastLocalNetProbeTime) >= 4.0 else { return }
        lastLocalNetProbeTime = now

        let parsedPort = Utils.addressPortString(toPort: rawAddress)
        let portNumber: UInt16 = parsedPort > 0 ? parsedPort : 47989
        guard let ip = Utils.addressWithoutPort(rawAddress), !ip.isEmpty,
              let port = NWEndpoint.Port(rawValue: portNumber) else {
            return
        }

        localNetProbe?.cancel()
        let connection = NWConnection(host: NWEndpoint.Host(ip), port: port, using: .tcp)
        localNetProbe = connection

        connection.pathUpdateHandler = { [weak self, weak connection] path in
            DispatchQueue.main.async {
                guard let self, let connection, self.localNetProbe === connection else { return }
                if path.status == .unsatisfied, path.unsatisfiedReason == .localNetworkDenied {
                    self.isLocalNetworkDenied = true
                    connection.cancel()
                    self.localNetProbe = nil
                } else if path.status == .satisfied {
                    self.isLocalNetworkDenied = false
                }
            }
        }

        connection.stateUpdateHandler = { [weak self, weak connection] state in
            DispatchQueue.main.async {
                guard let self, let connection, self.localNetProbe === connection else { return }
                switch state {
                case .ready:
                    self.isLocalNetworkDenied = false
                    connection.cancel()
                    self.localNetProbe = nil
                case .failed:
                    connection.cancel()
                    self.localNetProbe = nil
                default:
                    break
                }
            }
        }

        connection.start(queue: DispatchQueue.global(qos: .utility))

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak connection] in
            guard let self, let connection, self.localNetProbe === connection else { return }
            connection.cancel()
            self.localNetProbe = nil
        }
    }

    private func loadPersistedHosts() {
        hosts = DataManager().getHosts()
        notifyHomeStateChanged()
    }

    private func notifyHomeStateChanged() {
        NotificationCenter.default.post(name: LumaHomeViewModel.stateDidChangeNotification, object: self)
    }

    // MARK: - LumaHostControlling

    func lumaHostsSnapshot() -> [TemporaryHost]! {
        hosts
    }

    nonisolated func lumaDetectedUSBHostCount() -> Int {
        0
    }

    func lumaRefreshApps(for host: TemporaryHost) {
        guard host.pairState == .paired else { return }
        opQueue.addOperation { [weak self] in
            guard let appListResp = ConnectionHelper.getAppList(for: host) else { return }
            if appListResp.isStatusOk(), let list = appListResp.getAppList() as? Set<TemporaryApp> {
                var existingByID: [String: TemporaryApp] = [:]
                if let existing = host.appList as? Set<TemporaryApp> {
                    for saved in existing {
                        saved.host = host
                        if let appID = saved.id {
                            existingByID[appID] = saved
                        }
                    }
                }
                var merged = Set<TemporaryApp>()
                for incoming in list {
                    if let appID = incoming.id, let saved = existingByID[appID] {
                        saved.name = incoming.name
                        saved.hdrSupported = incoming.hdrSupported
                        saved.installPath = incoming.installPath
                        saved.host = host
                        merged.insert(saved)
                    } else {
                        incoming.host = host
                        merged.insert(incoming)
                    }
                }
                host.appList = merged
                DataManager().updateAppsForExistingHost(host)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.assetManager?.retrieveAssets(from: host)
                    self.notifyHomeStateChanged()
                }
            } else {
                DispatchQueue.main.async {
                    self?.notifyHomeStateChanged()
                }
            }
        }
    }

    nonisolated func lumaBoxArt(for app: TemporaryApp) -> LumaPlatformImage? {
        AppAssetManager.loadBoxArt(for: app)
    }

    private func resolveHost(for app: TemporaryApp) -> TemporaryHost? {
        if let host = app.host {
            return host
        }
        for host in hosts {
            if let appList = host.appList as? Set<TemporaryApp>,
               appList.contains(where: { $0.id == app.id }) {
                app.host = host
                return host
            }
        }
        return nil
    }

    #if DEBUG
    /// Goes through the real launch path with the fixture's unreachable stand-in host.
    func launchFixture(_ app: TemporaryApp) {
        guard activeStreamConfig == nil, let host = app.host else { return }
        let config = buildStreamConfig(for: app, host: host)
        activeStreamAppName = app.name ?? "Stream"
        activeStreamLaunchInfo = LumaLaunchAppInfo(streamConfig: config, host: host, app: app)
        activeStreamConfig = config
    }
    #endif

    func lumaLaunchOrSelect(_ app: TemporaryApp) {
        // A quick second press lands before the launch screen is up.
        guard activeStreamConfig == nil, let host = resolveHost(for: app) else { return }
        if host.pairState != .paired {
            lumaPairHost(host)
            return
        }
        let config = buildStreamConfig(for: app, host: host)
        stopDiscovery()
        activeStreamAppName = app.name ?? "Stream"
        activeStreamLaunchInfo = LumaLaunchAppInfo(streamConfig: config, host: host, app: app)
        activeStreamConfig = config
    }

    func lumaQuitRunningApp(for host: TemporaryHost) {
        opQueue.addOperation { [weak self] in
            let hMan = HttpManager(host: host)!
            let resp = HttpResponse()
            hMan.executeRequestSynchronously(HttpRequest.make(response: resp, request: hMan.newQuitAppRequest()))
            DispatchQueue.main.async {
                guard let self else { return }
                if resp.isStatusOk() {
                    host.currentGame = "0"
                    DataManager().update(host)
                    self.notifyHomeStateChanged()
                } else {
                    self.alertItem = LumaMacAlertItem(
                        title: "Failed to Quit App",
                        message: resp.statusMessage ?? "The host declined the quit request."
                    )
                }
            }
        }
    }

    func lumaPairHost(_ host: TemporaryHost) {
        pairingHost = host
        CryptoManager.generateKeyPairUsingSSL()
        let hMan = HttpManager(host: host)!
        let clientCert = CryptoManager.readCertFromFile()!
        let op = PairManager(manager: hMan, clientCert: clientCert, callback: self)!
        op.expectedHostUUID = host.uuid
        opQueue.addOperation(op)
    }

    func lumaWake(_ host: TemporaryHost) {
        WakeOnLanManager.wake(host)
        alertItem = LumaMacAlertItem(title: "Wake-on-LAN Sent", message: "Sent magic packet to \(host.name).")
    }

    func lumaOpenHostSettings(_ host: TemporaryHost) {
        hostSettingsTarget = host
    }

    func lumaShowHostContextMenu(_ host: TemporaryHost) {
        hostOptionsTarget = host
    }

    func lumaShowAppContextMenu(_ app: TemporaryApp) {
        if let host = resolveHost(for: app) {
            hostOptionsTarget = host
        }
    }

    func lumaAddHost() {
        showingAddHost = true
    }

    func lumaShowUSBHosts() {}

    func lumaShowHelp() {
        if let url = URL(string: "https://github.com/moonlight-stream/moonlight-docs/wiki/Setup-Guide") {
            NSWorkspace.shared.open(url)
        }
    }

    func openLumaSettings() {
        openSettingsHandler?()
    }

    // MARK: - Host Management

    func addHostManually(address: String) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isAddingHost = true
        if discoveryManager == nil {
            discoveryManager = DiscoveryManager(hosts: hosts, andCallback: self)
        }
        discoveryManager?.discoverHost(trimmed) { [weak self] host, errorMessage in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isAddingHost = false
                if let host {
                    self.showingAddHost = false
                    if !self.hosts.contains(where: { $0.uuid == host.uuid }) {
                        self.hosts.append(host)
                    }
                    DataManager().update(host)
                    self.discoveryManager?.addHost(toDiscovery: host)
                    self.notifyHomeStateChanged()
                } else {
                    self.alertItem = LumaMacAlertItem(
                        title: "Unable to Connect to Host",
                        message: errorMessage ?? "Could not reach \(trimmed). Check that Sunshine or Apollo is running."
                    )
                }
            }
        }
    }

    func removeHost(_ host: TemporaryHost) {
        discoveryManager?.removeHost(fromDiscovery: host)
        DataManager().removeHost(host)
        hosts.removeAll { $0.uuid == host.uuid }
        hostOptionsTarget = nil
        notifyHomeStateChanged()
    }

    func streamDidEnd(quitApp: Bool) {
        let lastHost = hosts.first { $0.uuid == activeStreamConfig?.hostUUID }
        activeStreamConfig = nil
        activeStreamAppName = ""
        activeStreamLaunchInfo = nil
        if quitApp, let lastHost {
            lastHost.currentGame = "0"
            lumaQuitRunningApp(for: lastHost)
        }
        startDiscoveryIfIdle()
        notifyHomeStateChanged()
    }

    // MARK: - StreamConfiguration

    private func buildStreamConfig(for app: TemporaryApp, host: TemporaryHost) -> StreamConfiguration {
        let config = StreamConfiguration()
        config.host = host.activeAddress ?? host.localAddress ?? host.address
        config.httpsPort = host.httpsPort
        config.serverCert = host.serverCert
        config.serverCodecModeSupport = host.serverCodecModeSupport
        config.hostUUID = host.uuid
        config.appID = app.id
        config.appName = app.name

        VideoDecoderRenderer.setFrameInterpolationEnabled(
            settingsStore.framePacingMode == FramePacingMode.interpolation.rawValue
        )

        let dataMan = DataManager()
        dataMan.applyHostDisplaySettings(to: config, host: host)

        let res = settingsStore.useNativeDisplayResolution
            ? LumaMacSettingsStore.nativeDisplayResolution()
            : CMVideoDimensions(width: Int32(settingsStore.width), height: Int32(settingsStore.height))
        config.width = res.width
        config.height = res.height

        let prefs = dataMan.hostDisplayPreferences(for: host)
        if prefs.customResolutions.indices.contains(prefs.selectedResolutionIndex) {
            let overrideRes = prefs.customResolutions[prefs.selectedResolutionIndex].dimensions
            if overrideRes.width > 0 && overrideRes.height > 0 {
                config.width = overrideRes.width
                config.height = overrideRes.height
            }
        }

        let maxFPS = LumaMacSettingsStore.maxDisplayRefreshRate()
        config.frameRate = Int32(min(settingsStore.framerate, maxFPS))
        config.bitRate = Int32(settingsStore.bitrateKbps)
        config.optimizeGameSettings = settingsStore.optimizeGames
        config.playAudioOnPC = settingsStore.playAudioOnPC
        config.redirectMic = false
        config.localVolume = CGFloat(settingsStore.localVolume)
        config.swapABXYButtons = settingsStore.swapABXYButtons
        let codec = TemporarySettingsCodecPreference(rawValue: settingsStore.preferredCodec) ?? .auto
        let effectiveYUV444 = settingsStore.enableYUV444 && codec != .av1
        let effectiveFullColorRange = settingsStore.fullColorRange && codec != .av1
        let effectiveHdr = settingsStore.enableHdr && codec != .h264 && Utils.hdrSupported()

        config.enableYUV444 = effectiveYUV444
        config.fullColorRange = effectiveFullColorRange
        config.enableHdr = effectiveHdr
        config.multiController = settingsStore.multiController
        config.gamepadMask = LumaMacGamepad.connectedGamepadMask(multiController: settingsStore.multiController)
        config.localMousePointerMode = Int32(settingsStore.localMousePointerMode)

        switch settingsStore.audioConfig {
        case AudioConfig.SDL71.rawValue:
            config.audioConfiguration = VL_AUDIO_CONFIG_71_SURROUND
        case AudioConfig.SDL51.rawValue:
            config.audioConfiguration = VL_AUDIO_CONFIG_51_SURROUND
        default:
            config.audioConfiguration = VL_AUDIO_CONFIG_STEREO
        }
        Connection.useSystemAudioEngine = true

        var formats: Int32 = 0
        switch codec {
        case .av1:
            if VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) {
                formats |= effectiveHdr ? VIDEO_FORMAT_AV1_MAIN10 : VIDEO_FORMAT_AV1_MAIN8
            }
            fallthrough
        case .auto, .hevc:
            if VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) {
                if effectiveYUV444 {
                    formats |= effectiveHdr ? VIDEO_FORMAT_H265_REXT10_444 : VIDEO_FORMAT_H265_REXT8_444
                } else {
                    formats |= effectiveHdr ? VIDEO_FORMAT_H265_MAIN10 : VIDEO_FORMAT_H265
                }
            }
            fallthrough
        case .h264:
            formats |= effectiveYUV444 ? VIDEO_FORMAT_H264_HIGH8_444 : VIDEO_FORMAT_H264
        }
        config.supportedVideoFormats = formats
        return config
    }

    // MARK: - DiscoveryCallback

    nonisolated func updateAllHosts(_ hosts: [Any]!) {
        let typed = (hosts as? [TemporaryHost]) ?? []
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.hosts = typed
            self.checkLocalNetworkPermissionIfNeeded()
            self.notifyHomeStateChanged()
        }
    }

    nonisolated func hostCardContentsDidChange(_ host: TemporaryHost!) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.checkLocalNetworkPermissionIfNeeded()
            self.notifyHomeStateChanged()
        }
    }

    // MARK: - PairCallback

    nonisolated func startPairing(_ PIN: String!) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pairingPrompt = LumaMacPairingPrompt(
                hostName: self.pairingHost?.name ?? "PC",
                pin: PIN ?? "0000"
            )
        }
    }

    nonisolated func pairSuccessful(_ serverCert: Data!) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let host = self.pairingHost else { return }
            host.serverCert = serverCert
            host.pairState = .paired
            DataManager().update(host)
            self.pairingPrompt = nil
            self.pairingHost = nil
            self.notifyHomeStateChanged()
            self.lumaRefreshApps(for: host)
        }
    }

    nonisolated func pairFailed(_ message: String!) {
        DispatchQueue.main.async { [weak self] in
            self?.pairingPrompt = nil
            self?.pairingHost = nil
            self?.alertItem = LumaMacAlertItem(
                title: "Pairing Failed",
                message: message ?? "Could not pair with the host."
            )
        }
    }

    nonisolated func alreadyPaired() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let host = self.pairingHost else { return }
            host.pairState = .paired
            DataManager().update(host)
            self.pairingPrompt = nil
            self.pairingHost = nil
            self.notifyHomeStateChanged()
            self.lumaRefreshApps(for: host)
        }
    }

    // MARK: - AppAssetCallback

    nonisolated func receivedAsset(for app: TemporaryApp!) {
        DispatchQueue.main.async { [weak self] in
            self?.notifyHomeStateChanged()
        }
    }
}
