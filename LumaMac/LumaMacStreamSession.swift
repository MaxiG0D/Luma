//
//  LumaMacStreamSession.swift
//  Luma macOS
//

import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

@MainActor
final class LumaMacStreamSession: NSObject, ObservableObject, ConnectionCallbacks {
    let config: StreamConfiguration
    let settingsStore: LumaMacSettingsStore
    let gamepad = LumaMacGamepad()
    let splashState: LumaLaunchSplashState

    @Published var stageText: String = "Connecting…"
    @Published var isConnected = false
    @Published var isSplashVisible = true
    @Published var showMenu = false {
        didSet {
            gamepad.isMenuVisible = showMenu
        }
    }
    @Published var showStats = false
    @Published var statsText: String = ""
    @Published var isMouseCaptured = false
    @Published var toastText: String?
    @Published var errorMessage: String?

    var onTerminate: ((Bool) -> Void)?

    private var streamManager: StreamManager?
    private var statsTimer: Timer?
    private var toastWorkItem: DispatchWorkItem?
    private var splashEscapeMonitor: Any?
    private let opQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.max.luma.mac.stream"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()
    private var didStart = false
    private var didTerminate = false
    private var quitOnTerminate = false

    init(config: StreamConfiguration, settingsStore: LumaMacSettingsStore, launchInfo: LumaLaunchAppInfo) {
        self.config = config
        self.settingsStore = settingsStore
        self.splashState = LumaLaunchSplashState(appInfo: launchInfo)
        self.showStats = settingsStore.statsOverlayEnabled
        super.init()

        self.gamepad.isSplashVisible = true
        self.gamepad.onSplashDismiss = { [weak self] in
            Task { @MainActor in
                self?.dismissSplashManually()
            }
        }

        self.splashState.onDidBeginDismiss = { [weak self] reason in
            guard let self else { return }
            self.streamManager?.videoRenderer?.disarmNonBlackFrameProbe()
            self.removeSplashEscapeMonitor()
            self.isSplashVisible = false
            self.gamepad.isSplashVisible = false
            if reason != .blocker && self.isConnected && self.errorMessage == nil {
                self.showToast("Click video to capture mouse · Ctrl+Opt+Shift+F Fullscreen · Ctrl+Opt+Shift+S Menu", duration: 2.6)
            }
        }
        self.splashState.onHostReadyNeedNonBlackFrame = { [weak self] in
            guard let self else { return }
            if let renderer = self.streamManager?.videoRenderer {
                renderer.armNonBlackFrameProbe()
            } else {
                self.splashState.markNonBlackFrameRendered()
            }
        }
        self.splashState.onBlockerDetected = { [weak self] message in
            self?.showToast(message, duration: 4.5)
        }
        installSplashEscapeMonitor()
    }

    private func installSplashEscapeMonitor() {
        removeSplashEscapeMonitor()
        splashEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.isSplashVisible && !self.showMenu && event.keyCode == UInt16(kVK_Escape) {
                self.dismissSplashManually()
                return nil
            }
            return event
        }
    }

    private func removeSplashEscapeMonitor() {
        if let monitor = splashEscapeMonitor {
            NSEvent.removeMonitor(monitor)
            splashEscapeMonitor = nil
        }
    }

    func dismissSplashManually() {
        splashState.dismissManually()
    }

    func start(renderView: NSView) {
        guard !didStart else { return }
        didStart = true
        gamepad.multiController = settingsStore.multiController
        gamepad.swapABXY = settingsStore.swapABXYButtons
        gamepad.start()

        let manager = StreamManager(config: config, renderView: renderView, connectionCallbacks: self)
        streamManager = manager
        opQueue.addOperation(manager!)
    }

    func disconnect(quitApp: Bool = false) {
        guard !didTerminate else { return }
        didTerminate = true
        quitOnTerminate = quitApp
        removeSplashEscapeMonitor()
        streamManager?.videoRenderer?.disarmNonBlackFrameProbe()
        splashState.invalidate()
        isSplashVisible = false
        gamepad.isSplashVisible = false
        statsTimer?.invalidate()
        statsTimer = nil
        gamepad.stop()
        streamManager?.stopStream()
        streamManager = nil
        onTerminate?(quitApp)
    }

    func toggleMenu() {
        showMenu.toggle()
    }

    func toggleStatsOverlay() {
        showStats.toggle()
        settingsStore.statsOverlayEnabled = showStats
        if showStats {
            startStatsPolling()
        } else {
            statsTimer?.invalidate()
            statsTimer = nil
            statsText = ""
        }
        showToast(showStats ? "Stats Overlay On" : "Stats Overlay Off")
    }

    func applyLiveVolume(_ volume: Double) {
        settingsStore.localVolume = volume
        Connection.setVolume(Float(volume))
    }

    func showToast(_ text: String, duration: TimeInterval = 1.6) {
        toastWorkItem?.cancel()
        toastText = text
        let work = DispatchWorkItem { [weak self] in
            self?.toastText = nil
        }
        toastWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func startStatsPolling() {
        statsTimer?.invalidate()
        statsTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.showStats, let manager = self.streamManager else { return }
                let level = UInt16(max(1, min(2, self.settingsStore.statsOverlayLevel)))
                self.statsText = manager.getStatsOverlayText(level) ?? ""
            }
        }
    }

    // MARK: - ConnectionCallbacks

    nonisolated func connectionStarted() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isConnected = true
            self.stageText = "Connected"
            LumaMacKeyboard.releaseAllPressedKeys()
            if self.showStats {
                self.startStatsPolling()
            }
            if self.settingsStore.fullscreenOnStreamStart, let window = NSApp.keyWindow, !window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
            }
            self.splashState.markConnectionStarted()
            if !self.isSplashVisible {
                self.showToast("Click video to capture mouse · Ctrl+Opt+Shift+F Fullscreen · Ctrl+Opt+Shift+S Menu", duration: 2.6)
            }
        }
    }

    nonisolated func connectionTerminated(_ errorCode: Int32) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.didTerminate else { return }
            if errorCode != 0 {
                self.removeSplashEscapeMonitor()
                self.splashState.invalidate()
                self.isSplashVisible = false
                self.gamepad.isSplashVisible = false
                self.statsTimer?.invalidate()
                self.statsTimer = nil
                self.gamepad.stop()
                self.streamManager?.stopStream()
                self.streamManager = nil
                self.errorMessage = "Connection terminated (code \(errorCode))."
            } else {
                self.disconnect(quitApp: false)
            }
        }
    }

    nonisolated func stageStarting(_ stageName: UnsafePointer<CChar>!) {
        let name = stageName.map { String(cString: $0) } ?? "Connecting"
        DispatchQueue.main.async { [weak self] in
            self?.stageText = "Starting \(name)…"
            self?.splashState.updateConnectionStage(name)
        }
    }

    nonisolated func stageComplete(_ stageName: UnsafePointer<CChar>!) {}

    nonisolated func stageFailed(_ stageName: UnsafePointer<CChar>!, withError errorCode: Int32, portTestFlags: Int32) {
        let name = stageName.map { String(cString: $0) } ?? "connection"
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.removeSplashEscapeMonitor()
            self.splashState.invalidate()
            self.isSplashVisible = false
            self.gamepad.isSplashVisible = false
            self.errorMessage = "Stage '\(name)' failed (error \(errorCode))."
        }
    }

    nonisolated func launchFailed(_ message: String!) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.removeSplashEscapeMonitor()
            self.splashState.invalidate()
            self.isSplashVisible = false
            self.gamepad.isSplashVisible = false
            self.errorMessage = message ?? "Failed to launch app on host."
        }
    }

    nonisolated func rumble(_ controllerNumber: UInt16, lowFreqMotor: UInt16, highFreqMotor: UInt16) {
        gamepad.rumble(controllerNumber: controllerNumber, lowFreq: lowFreqMotor, highFreq: highFreqMotor)
    }

    nonisolated func connectionStatusUpdate(_ status: Int32) {
        if status == CONN_STATUS_POOR {
            DispatchQueue.main.async { [weak self] in
                self?.showToast("Poor Connection", duration: 2.0)
            }
        }
    }

    nonisolated func setHdrMode(_ enabled: Bool) {}

    nonisolated func rumbleTriggers(_ controllerNumber: UInt16, leftTrigger: UInt16, rightTrigger: UInt16) {
        gamepad.rumbleTriggers(controllerNumber: controllerNumber, leftTrigger: leftTrigger, rightTrigger: rightTrigger)
    }

    nonisolated func setMotionEventState(_ controllerNumber: UInt16, motionType: UInt8, reportRateHz: UInt16) {
        gamepad.setMotionEventState(controllerNumber: controllerNumber, motionType: motionType, reportRateHz: reportRateHz)
    }

    nonisolated func setControllerLed(_ controllerNumber: UInt16, r: UInt8, g: UInt8, b: UInt8) {}

    nonisolated func setAdaptiveTriggers(_ controllerNumber: UInt16, eventFlags: UInt8, typeLeft: UInt8, typeRight: UInt8, left: UnsafePointer<UInt8>!, right: UnsafePointer<UInt8>!) {}

    nonisolated func videoContentShown() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isConnected = true
            self.splashState.markFirstFrameRendered()
        }
    }

    nonisolated func videoNonBlackContentShown() {
        DispatchQueue.main.async { [weak self] in
            self?.splashState.markNonBlackFrameRendered()
        }
    }
}
