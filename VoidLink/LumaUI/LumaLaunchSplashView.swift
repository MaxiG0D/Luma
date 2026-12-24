//
//  LumaLaunchSplashView.swift
//  Luma
//

#if !os(tvOS)
import CoreGraphics
import CoreImage
import ImageIO
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - App Metadata

struct LumaLaunchAppInfo {
    let appID: String
    let appName: String
    let hostUUID: String
    let hostAddress: String
    let httpsPort: UInt16
    let serverCert: Data?
    let requiresPinnedServer: Bool
    let isDesktop: Bool
    let isUtility: Bool
    let boxArtPath: String?

    var skipsGameWindowWait: Bool {
        isDesktop || isUtility
    }

    init(
        appID: String,
        appName: String,
        hostUUID: String,
        hostAddress: String,
        httpsPort: UInt16,
        serverCert: Data?,
        requiresPinnedServer: Bool = false,
        isDesktop: Bool? = nil,
        isUtility: Bool? = nil,
        boxArtPath: String? = nil
    ) {
        self.appID = appID
        self.appName = appName.isEmpty ? "Stream" : appName
        self.hostUUID = hostUUID
        self.hostAddress = hostAddress
        self.httpsPort = httpsPort
        self.serverCert = serverCert
        self.requiresPinnedServer = requiresPinnedServer
        self.isDesktop = isDesktop ?? LumaAppItem.isDesktopName(self.appName)
        self.isUtility = isUtility ?? LumaAppItem.isUtilityName(self.appName)
        self.boxArtPath = boxArtPath ?? Self.defaultBoxArtPath(hostUUID: hostUUID, appID: appID)
    }

    init(streamConfig config: StreamConfiguration, host: TemporaryHost? = nil, app: TemporaryApp? = nil) {
        let resolvedAppID = app?.id ?? config.appID ?? ""
        let resolvedName = app?.name ?? config.appName ?? "Stream"
        let resolvedHostUUID = host?.uuid ?? config.hostUUID ?? ""
        let resolvedAddress = config.host ?? host?.activeAddress ?? host?.localAddress ?? host?.address ?? ""
        let resolvedPort = config.httpsPort != 0 ? config.httpsPort : (host?.httpsPort ?? 0)
        let resolvedCert = config.serverCert ?? host?.serverCert
        let pinned = config.usesUSBStreamTunnel || !(config.easyTierEndpoint?.isEmpty ?? true) || (host?.usesUSBStreamTunnel ?? false)
        let artPath: String? = app.flatMap { AppAssetManager.boxArtPath(for: $0) }
            ?? Self.defaultBoxArtPath(hostUUID: resolvedHostUUID, appID: resolvedAppID)

        self.init(
            appID: resolvedAppID,
            appName: resolvedName,
            hostUUID: resolvedHostUUID,
            hostAddress: resolvedAddress,
            httpsPort: resolvedPort,
            serverCert: resolvedCert,
            requiresPinnedServer: pinned,
            boxArtPath: artPath
        )
    }

    static func defaultBoxArtPath(hostUUID: String, appID: String) -> String? {
        guard !hostUUID.isEmpty, !appID.isEmpty,
              let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return cachesDir
            .appendingPathComponent(hostUUID, isDirectory: true)
            .appendingPathComponent("\(appID).png", isDirectory: false)
            .path
    }
}

// MARK: - Dismissal State Machine

@MainActor
final class LumaLaunchSplashState: ObservableObject {
    enum DismissReason {
        case ready
        case blocker
        case unsupportedFallback
        case safetyTimeout
        case manual
        case error
    }

    let appInfo: LumaLaunchAppInfo

    @Published private(set) var isVisible: Bool = true
    @Published private(set) var isRemoved: Bool = false
    @Published private(set) var isStreamConnected: Bool = false
    @Published private(set) var hasRenderedFirstFrame: Bool = false
    @Published private(set) var phaseText: String = "Connecting to PC…"
    @Published private(set) var backdropImage: LumaPlatformImage?
    @Published private(set) var coverImage: LumaPlatformImage?
    @Published private(set) var blurredFallbackBackdrop: CGImage?
    @Published private(set) var errorMessage: String?
    /// Nothing is loading any more; the progress row makes no sense.
    @Published private(set) var isHalted = false

    // The scene carried over from the library.
    enum Phase {
        /// Standing exactly where the library left things.
        case departing
        case landed
        case returning
    }

    /// The library's cover and title, which travel here instead of being drawn twice.
    @Published private(set) var hero: LumaLaunchHero?
    @Published private(set) var backdrop: LumaSpotlightArtLoader.Backdrop?
    @Published private(set) var phase: Phase = .departing
    /// Until this is set, the library's own identical backdrop shows through.
    @Published private(set) var showsBackdrop = false
    @Published private(set) var isConnectingLook = false
    private var hasArrived = false

    var onDidBeginDismiss: ((DismissReason) -> Void)?
    var onDidFinishDismiss: (() -> Void)?
    var onHostReadyNeedNonBlackFrame: (() -> Void)?
    var onBlockerDetected: ((String) -> Void)?
    var onRetryRequested: (() -> Void)?
    var onCloseRequested: (() -> Void)?

    private static let utilitySafetyTimeout: TimeInterval = 4.0
    private static let gameSafetyTimeout: TimeInterval = 25.0
    private static let readyFrameFallbackTimeout: TimeInterval = 1.5
    private static let nonBlackFrameWaitCap: TimeInterval = 7.0
    private static let unsupportedFrameFallbackTimeout: TimeInterval = 1.5
    private static let idleGracePeriodAfterConnect: TimeInterval = 3.0
    private static let dismissAnimationDuration = LumaLaunchMotion.videoDissolveDuration

    private static let artQueue = DispatchQueue(label: "com.max.luma.launchSplashArt", qos: .userInitiated)
    private static let ambientCIContext = CIContext(options: [.cacheIntermediates: false])

    private var client: LumaLaunchStatusClient?
    private var didHandleConnectionStarted = false
    private var didStartStatusPolling = false
    private var hasReceivedServerPhase = false
    private var connectedAt: Date?
    private var hostIsReady = false
    private var waitingForNonBlackGameFrame = false
    private var launchStatusUnsupported = false
    private var isInvalidated = false

    private var safetyTimeoutWorkItem: DispatchWorkItem?
    private var readyFallbackWorkItem: DispatchWorkItem?
    private var removalWorkItem: DispatchWorkItem?

    init(appInfo: LumaLaunchAppInfo) {
        self.appInfo = appInfo
        self.hero = LumaLaunchTransition.shared.visibleHero(appID: appInfo.appID, hostUUID: appInfo.hostUUID)
        self.backdrop = LumaLaunchTransition.shared.backdrop(appID: appInfo.appID, hostUUID: appInfo.hostUUID)

        // 0ms memory cache check for widescreen hero backdrop (instant on repeat launches).
        if !appInfo.isDesktop {
            self.backdropImage = LumaLaunchStatusClient.memoryCachedBackdrop(
                hostUUID: appInfo.hostUUID,
                appID: appInfo.appID
            )
        }

        // 0ms immediate fallback art preparation so there is never a blank black frame.
        prepareImmediateArt()

        self.client = LumaLaunchStatusClient(
            hostAddress: appInfo.hostAddress,
            httpsPort: appInfo.httpsPort,
            serverCert: appInfo.serverCert,
            hostUUID: appInfo.hostUUID,
            requiresPinnedServer: appInfo.requiresPinnedServer
        )

        if let ready = self.backdropImage {
            upgradeBackdrop(to: ready)
        } else if !appInfo.isDesktop && !appInfo.appID.isEmpty && backdrop?.isWide != true {
            fetchWidescreenBackdrop()
        }
    }

    // MARK: - Moving in and out

    /// Starts the move out of the library. The connection is already under way.
    func arrive() {
        guard !hasArrived else { return }
        hasArrived = true
        let transition = LumaLaunchTransition.shared
        transition.beginLaunch(heroTravels: hero != nil)
        isConnectingLook = true
        withAnimation(hero == nil ? nil : LumaLaunchMotion.travel) { phase = .landed }
        #if DEBUG
        // Stand-in for a stream going live, to check the way out without a PC.
        if LumaHomeFixture.active != nil,
           let delay = ProcessInfo.processInfo.environment["LUMA_FIXTURE_LIVE"].flatMap(Double.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.dismiss(reason: .ready) }
        }
        #endif

        if backdrop == nil {
            withAnimation(LumaLaunchMotion.newArtFade) { showsBackdrop = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + LumaLaunchMotion.coverDelayNewArt) { [weak self] in
                self?.finishCovering()
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + LumaLaunchMotion.coverDelay) { [weak self] in
                self?.finishCovering()
            }
        }
    }

    private func finishCovering() {
        guard phase == .landed else { return }
        showsBackdrop = true
        LumaLaunchTransition.shared.launchScreenDidCover()
    }

    /// Plays the move backwards into the library, which must already be on screen underneath.
    func returnToLibrary(completion: @escaping () -> Void) {
        guard phase != .returning else { return }
        let transition = LumaLaunchTransition.shared
        let target = transition.visibleHero(appID: appInfo.appID, hostUUID: appInfo.hostUUID)
        // Only a cover that has somewhere to land travels; otherwise it fades where it is.
        if let target, hero != nil { hero = target }
        let travels = target != nil && hero != nil
        showsBackdrop = true
        isReturnTravelling = travels
        transition.beginReturn(heroTravels: travels)
        isConnectingLook = false
        withAnimation(LumaLaunchMotion.travel) { phase = .returning }

        DispatchQueue.main.asyncAfter(deadline: .now() + LumaLaunchMotion.returnReveal) { [weak self] in
            withAnimation(.easeOut(duration: 0.12)) { self?.showsBackdrop = false }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + LumaLaunchMotion.returnDuration) {
            // A new launch may already own the scene.
            if transition.stage == .returning { transition.reset() }
            // The library draws its own cover first, so the two never leave a gap.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: completion)
        }
    }

    private(set) var isReturnTravelling = false

    /// Widescreen art that turns up later fades in over the backdrop already on screen.
    private func upgradeBackdrop(to image: LumaPlatformImage) {
        guard let current = backdrop, !current.isWide, let art = image.lumaCGImage else { return }
        Self.artQueue.async { [weak self] in
            guard let blurred = LumaSpotlightArtLoader.blurredHeroBackdrop(from: art) else { return }
            DispatchQueue.main.async {
                guard let self, !self.isInvalidated else { return }
                self.backdrop = LumaSpotlightArtLoader.Backdrop(
                    id: current.id + 1, image: blurred, anchor: LumaSpotlightArtLoader.wideAnchor, isWide: true
                )
            }
        }
    }

    deinit {
        safetyTimeoutWorkItem?.cancel()
        readyFallbackWorkItem?.cancel()
        removalWorkItem?.cancel()
        client?.invalidate()
    }

    // MARK: - Lifecycle Signals

    private var defaultConnectedPhaseText: String {
        if appInfo.isDesktop {
            return "Opening Desktop…"
        } else if appInfo.isUtility {
            return "Opening \(appInfo.appName)…"
        } else {
            return "Starting game…"
        }
    }

    private func advancePhaseOutOfConnectingIfNeeded() {
        if !hasReceivedServerPhase || phaseText == "Connecting to PC…" {
            phaseText = defaultConnectedPhaseText
        }
    }

    func updateConnectionStage(_ rawStage: String) {
        guard isVisible, !isStreamConnected, !hasRenderedFirstFrame, errorMessage == nil else { return }
        let lower = rawStage.lowercased()
        if lower.contains("display") || lower.contains("video") {
            phaseText = "Connecting to PC…"
        } else if lower.contains("launch") || lower.contains("start") {
            phaseText = defaultConnectedPhaseText
        } else {
            phaseText = "Connecting to PC…"
        }
    }

    func markConnectionStarted() {
        guard !isInvalidated, isVisible, !didHandleConnectionStarted else { return }
        didHandleConnectionStarted = true
        isStreamConnected = true
        if connectedAt == nil {
            connectedAt = Date()
        }
        advancePhaseOutOfConnectingIfNeeded()

        if appInfo.skipsGameWindowWait {
            if hasRenderedFirstFrame {
                dismiss(reason: .ready)
            } else {
                scheduleSafetyTimeout(after: Self.utilitySafetyTimeout)
            }
            return
        }

        if safetyTimeoutWorkItem == nil {
            scheduleSafetyTimeout(after: Self.gameSafetyTimeout)
        }
        startStatusPollingIfNeeded()
    }

    func markFirstFrameRendered() {
        guard !isInvalidated else { return }
        if !isStreamConnected {
            isStreamConnected = true
        }
        hasRenderedFirstFrame = true
        if connectedAt == nil {
            connectedAt = Date()
        }
        guard isVisible else { return }

        advancePhaseOutOfConnectingIfNeeded()

        if appInfo.skipsGameWindowWait {
            if didHandleConnectionStarted {
                dismiss(reason: .ready)
            } else if safetyTimeoutWorkItem == nil {
                scheduleSafetyTimeout(after: Self.utilitySafetyTimeout)
            }
        } else if hostIsReady {
            if !waitingForNonBlackGameFrame {
                dismiss(reason: .ready)
            }
        } else if launchStatusUnsupported {
            dismiss(reason: .unsupportedFallback)
        } else {
            if safetyTimeoutWorkItem == nil {
                scheduleSafetyTimeout(after: Self.gameSafetyTimeout)
            }
            startStatusPollingIfNeeded()
        }
    }

    func markNonBlackFrameRendered() {
        guard !isInvalidated, isVisible else { return }
        // Only honor non-black frames after Vibepollo reports ready so Windows desktop frames
        // rendered before the game window opens never trigger premature dismissal.
        guard hostIsReady, waitingForNonBlackGameFrame else { return }
        waitingForNonBlackGameFrame = false
        if !isStreamConnected {
            isStreamConnected = true
        }
        if !hasRenderedFirstFrame {
            hasRenderedFirstFrame = true
        }
        phaseText = "Entering game…"
        dismiss(reason: .ready)
    }

    func dismissManually() {
        dismiss(reason: .manual)
    }

    func showError(_ message: String) {
        guard !isInvalidated else { return }
        stopPollingAndTimers()
        errorMessage = message
    }

    func invalidate() {
        guard !isInvalidated else { return }
        isInvalidated = true
        isHalted = true
        stopPollingAndTimers()
        removalWorkItem?.cancel()
        removalWorkItem = nil
        client?.invalidate()
        client = nil
    }

    // MARK: - Art Preparation

    private func prepareImmediateArt() {
        if appInfo.isDesktop {
            if let horizon = LumaHorizonArt.image {
                // Prepare smooth dusk ridgeline backdrop off-main (titleTile gradient covers frame 0).
                Self.artQueue.async { [weak self] in
                    let blurred = LumaSpotlightArtLoader.blurredBackdrop(from: horizon, blurShare: 0.012)
                    DispatchQueue.main.async {
                        guard let self, !self.isInvalidated else { return }
                        self.blurredFallbackBackdrop = blurred ?? horizon
                    }
                }
            }
            return
        }

        // Fast local boxart load for sharp cover poster + atmospheric ambient fallback wash.
        let artPath = appInfo.boxArtPath
        if let artPath, let cover = Self.loadCoverThumbnail(path: artPath, maxPixelSize: 800) {
            self.coverImage = cover
            if let cgImage = cover.lumaCGImage {
                Self.artQueue.async { [weak self] in
                    let blurred = Self.makeAmbientFallbackBackdrop(from: cgImage)
                    DispatchQueue.main.async {
                        guard let self, !self.isInvalidated else { return }
                        self.blurredFallbackBackdrop = blurred
                    }
                }
            }
        }
    }

    /// Atmospheric ambient blur for portrait boxart fallbacks when a game has no widescreen hero art.
    private static func makeAmbientFallbackBackdrop(from art: CGImage) -> CGImage? {
        let workingWidth: CGFloat = 540
        let scale = workingWidth / CGFloat(max(art.width, 1))
        let input = CIImage(cgImage: art)
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        let output = input
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 20.0])
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.24,
                kCIInputBrightnessKey: -0.06,
                kCIInputContrastKey: 1.04
            ])
        return ambientCIContext.createCGImage(output, from: input.extent.integral.insetBy(dx: 1, dy: 1))
    }

    private func fetchWidescreenBackdrop() {
        client?.fetchBackdrop(appID: appInfo.appID) { [weak self] image in
            guard let self, !self.isInvalidated, let image else { return }
            withAnimation(.easeInOut(duration: 0.55)) {
                self.backdropImage = image
            }
            self.upgradeBackdrop(to: image)
        }
    }

    private static func loadCoverThumbnail(path: String, maxPixelSize: Int) -> LumaPlatformImage? {
        guard FileManager.default.fileExists(atPath: path),
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              cgImage.width > 0, cgImage.height > 0 else {
            return nil
        }
        // Reject GFE placeholder art dimensions, matching AppAssetManager.
        if (cgImage.width == 130 && cgImage.height == 180) || (cgImage.width == 628 && cgImage.height == 888) {
            return nil
        }
        #if canImport(UIKit)
        return UIImage(cgImage: cgImage)
        #elseif canImport(AppKit)
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #endif
    }

    // MARK: - Polling & Transitions

    private func startStatusPollingIfNeeded() {
        guard !didStartStatusPolling, !launchStatusUnsupported, !hostIsReady else { return }
        didStartStatusPolling = true
        guard let client else {
            handleUnsupportedLaunchStatus()
            return
        }

        client.startPolling(appID: appInfo.appID, interval: 0.3, requestTimeout: 1.5) { [weak self] result in
            Task { @MainActor in
                self?.handlePollResult(result)
            }
        }
    }

    private func handlePollResult(_ result: LumaLaunchPollResult) {
        guard !isInvalidated, isVisible else { return }

        switch result {
        case .unsupported:
            handleUnsupportedLaunchStatus()

        case .transientError:
            break

        case .status(let status):
            updatePhaseText(for: status)

            let normalizedState = status.state.lowercased()
            switch normalizedState {
            case "ready":
                guard !hostIsReady else { return }
                hostIsReady = true
                client?.stopPolling()
                if appInfo.skipsGameWindowWait {
                    phaseText = "Entering game…"
                    if hasRenderedFirstFrame {
                        dismiss(reason: .ready)
                    } else {
                        scheduleReadyFallback(after: Self.readyFrameFallbackTimeout, reason: .ready)
                    }
                } else {
                    beginWaitingForNonBlackGameFrame()
                }

            case "blocker":
                client?.stopPolling()
                let title = status.blocker?.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let toastMessage = title.isEmpty ? "Attention needed on PC" : "Popup on PC: \(title)"
                dismiss(reason: .blocker)
                onBlockerDetected?(toastMessage)

            case "idle":
                // Ignore early "idle" right after connectionStarted before host marks the launch active.
                let elapsed = connectedAt.map { Date().timeIntervalSince($0) } ?? 0
                guard elapsed >= Self.idleGracePeriodAfterConnect else { return }
                hostIsReady = true
                client?.stopPolling()
                phaseText = "Entering game…"
                if hasRenderedFirstFrame {
                    dismiss(reason: .ready)
                } else {
                    scheduleReadyFallback(after: Self.readyFrameFallbackTimeout, reason: .ready)
                }

            default:
                // "launching" or unknown active state — keep polling.
                break
            }
        }
    }

    private func beginWaitingForNonBlackGameFrame() {
        guard !isInvalidated, isVisible else { return }
        waitingForNonBlackGameFrame = true
        hasReceivedServerPhase = true
        phaseText = "Loading game…"
        // Replace the outer launch timeout with a strict 7.0s post-ready cap so legitimately
        // dark games/menus never stall while slow-launching games still get the full window.
        safetyTimeoutWorkItem?.cancel()
        safetyTimeoutWorkItem = nil
        scheduleReadyFallback(after: Self.nonBlackFrameWaitCap, reason: .ready)

        if let onHostReadyNeedNonBlackFrame {
            onHostReadyNeedNonBlackFrame()
        } else {
            waitingForNonBlackGameFrame = false
            phaseText = "Entering game…"
            if hasRenderedFirstFrame {
                dismiss(reason: .ready)
            } else {
                scheduleReadyFallback(after: Self.readyFrameFallbackTimeout, reason: .ready)
            }
        }
    }

    private func handleUnsupportedLaunchStatus() {
        guard !launchStatusUnsupported else { return }
        launchStatusUnsupported = true
        client?.stopPolling()
        phaseText = "Entering game…"

        if hasRenderedFirstFrame {
            dismiss(reason: .unsupportedFallback)
            return
        }

        let elapsed = connectedAt.map { Date().timeIntervalSince($0) } ?? 0
        let remaining = max(0, Self.unsupportedFrameFallbackTimeout - elapsed)
        if remaining <= 0.01 {
            dismiss(reason: .unsupportedFallback)
        } else {
            scheduleReadyFallback(after: remaining, reason: .unsupportedFallback)
        }
    }

    private func updatePhaseText(for status: LumaLaunchStatus) {
        let stage = (status.stage ?? status.state).lowercased()
        switch stage {
        case "preparing_display":
            hasReceivedServerPhase = true
            phaseText = "Preparing display…"
        case "starting_game", "launching":
            hasReceivedServerPhase = true
            phaseText = "Starting game…"
        case "loading_game":
            hasReceivedServerPhase = true
            phaseText = "Loading game…"
        case "ready":
            hasReceivedServerPhase = true
            phaseText = "Entering game…"
        default:
            advancePhaseOutOfConnectingIfNeeded()
        }
    }

    private func scheduleSafetyTimeout(after delay: TimeInterval) {
        safetyTimeoutWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.dismiss(reason: .safetyTimeout)
        }
        safetyTimeoutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleReadyFallback(after delay: TimeInterval, reason: DismissReason) {
        readyFallbackWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.dismiss(reason: reason)
        }
        readyFallbackWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func stopPollingAndTimers() {
        client?.stopPolling()
        safetyTimeoutWorkItem?.cancel()
        safetyTimeoutWorkItem = nil
        readyFallbackWorkItem?.cancel()
        readyFallbackWorkItem = nil
    }

    private func dismiss(reason: DismissReason) {
        guard !isInvalidated, isVisible else { return }
        stopPollingAndTimers()
        waitingForNonBlackGameFrame = false
        #if os(iOS)
        if reason != .manual && reason != .error {
            let generator = UIImpactFeedbackGenerator(style: .soft)
            generator.prepare()
            generator.impactOccurred()
        }
        #endif
        isVisible = false
        onDidBeginDismiss?(reason)

        removalWorkItem?.cancel()
        let removal = DispatchWorkItem { [weak self] in
            guard let self, !self.isInvalidated else { return }
            self.isRemoved = true
            self.onDidFinishDismiss?()
        }
        removalWorkItem = removal
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dismissAnimationDuration, execute: removal)
    }
}

// MARK: - PS5-Style SwiftUI Launch Splash View

struct LumaLaunchSplashView: View {
    @ObservedObject var state: LumaLaunchSplashState
    let platformHint: String

    @State private var isPushedIn = false
    @State private var showsDetails = false

    var body: some View {
        // Read outside `ignoresSafeArea`, which reports no insets of its own.
        GeometryReader { window in
            scene(safeArea: window.safeAreaInsets)
        }
    }

    private func scene(safeArea: EdgeInsets) -> some View {
        GeometryReader { geometry in
            let size = geometry.size
            let layout = LumaLaunchLayout(size: size, safeArea: safeArea)
            let origin = geometry.frame(in: .global).origin

            ZStack(alignment: .topLeading) {
                // Last to leave: the art dissolves straight into live video.
                backdrop(size: size)
                    .opacity(state.showsBackdrop ? 1 : 0)
                    .opacity(state.isVisible ? 1 : 0)
                    .animation(LumaLaunchMotion.videoDissolve, value: state.isVisible)

                // First to leave, together and without moving.
                ZStack(alignment: .topLeading) {
                    if let errorMessage = state.errorMessage {
                        errorCard(message: errorMessage)
                            .padding(.horizontal, 24)
                            .frame(width: size.width, height: size.height)
                            .transition(.opacity)
                    } else {
                        foreground(layout: layout, origin: origin)
                    }
                }
                .opacity(state.isVisible ? 1 : 0)
                .animation(LumaLaunchMotion.foregroundOut, value: state.isVisible)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(state.isVisible && state.phase == .landed)
        .preferredColorScheme(.dark)
        .onAppear {
            state.arrive()
            withAnimation(state.hero == nil ? LumaLaunchMotion.dissolveIn : LumaLaunchMotion.details) {
                showsDetails = true
            }
            if !LumaLaunchMotion.reducesMotion {
                withAnimation(LumaLaunchMotion.pushIn) { isPushedIn = true }
            }
        }
        .onChange(of: state.phase) { phase in
            guard phase == .returning else { return }
            withAnimation(LumaLaunchMotion.returnDetails) { showsDetails = false }
            withAnimation(LumaLaunchMotion.returnBackdrop) { isPushedIn = false }
        }
    }

    // MARK: - Scene

    /// The library's own backdrop when it shows this game, so the art never reloads or jumps.
    @ViewBuilder
    private func backdrop(size: CGSize) -> some View {
        let scale = isPushedIn ? LumaLaunchMotion.pushInScale : 1
        if state.backdrop != nil {
            LumaSpotlightBackdrop(
                backdrop: state.backdrop,
                isConnecting: state.isConnectingLook,
                scrimAnimation: state.phase == .returning ? LumaLaunchMotion.returnBackdrop : LumaLaunchMotion.scrim,
                artScale: scale
            )
            .frame(width: size.width, height: size.height)
        } else {
            ZStack {
                backgroundArtwork(size: size).scaleEffect(scale)
                LumaConnectingVignette(isWide: state.backdropImage != nil)
            }
        }
    }

    @ViewBuilder
    private func foreground(layout: LumaLaunchLayout, origin: CGPoint) -> some View {
        if let hero = state.hero {
            // A cover with nowhere to land on return fades with the details.
            let staysVisible = state.phase != .returning || state.isReturnTravelling
            LumaLaunchTravellingHero(
                hero: hero,
                isAway: state.phase == .landed || !staysVisible,
                layout: layout,
                origin: origin
            )
            .opacity(staysVisible || showsDetails ? 1 : 0)
        } else {
            coverBadge(layout: layout)
                .offset(x: layout.cover.minX, y: layout.cover.minY)
                .opacity(showsDetails ? 1 : 0)
        }

        if state.hero?.titleFrame == nil {
            title(layout: layout)
                .opacity(showsDetails ? 1 : 0)
        }

        details(layout: layout)
            .opacity(showsDetails && !state.isHalted ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: state.isHalted)
    }

    // MARK: - Layered Artwork

    @ViewBuilder
    private func backgroundArtwork(size: CGSize) -> some View {
        ZStack {
            LumaSpotlightStyle.base

            // Immediate 0ms fallback: atmospheric ambient boxart wash, Horizon art, or title-tile gradient.
            if let blurred = state.blurredFallbackBackdrop {
                Image(decorative: blurred, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else if state.appInfo.isDesktop, let horizon = LumaHorizonArt.image {
                Image(decorative: horizon, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 10, opaque: true)
                    .scaleEffect(1.03)
                    .saturation(1.14)
                    .clipped()
            } else if let cover = state.coverImage {
                Image(lumaPlatformImage: cover)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 24, opaque: true)
                    .scaleEffect(1.04)
                    .saturation(1.22)
                    .brightness(-0.08)
                    .clipped()
            } else {
                LumaSpotlightStyle.titleTile
            }

            // Ambient darkening wash when showing portrait cover fallback (no widescreen hero art).
            if state.backdropImage == nil && !state.appInfo.isDesktop {
                LumaSpotlightStyle.base.opacity(0.24)
            }

            // Crisp, subtle photographic soft-focus on widescreen hero art from /api/app-backdrop.
            if let heroBackdrop = state.backdropImage {
                Image(lumaPlatformImage: heroBackdrop)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .blur(radius: 3.0, opaque: true)
                    .scaleEffect(1.02)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.50), value: state.backdropImage != nil)
    }

    // MARK: - Details

    private func title(layout: LumaLaunchLayout) -> some View {
        Text(state.appInfo.appName)
            .font(.system(size: layout.titleSize, weight: .bold))
            .tracking(layout.titleSize * -0.03)
            .foregroundColor(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .shadow(color: .black.opacity(0.35), radius: 12, y: 2)
            .frame(width: layout.titleWidth, height: layout.titleSize * 2.6, alignment: .bottomLeading)
            .offset(x: layout.titleOrigin.x, y: layout.titleOrigin.y - layout.titleSize * 2.6)
    }

    @ViewBuilder
    private func details(layout: LumaLaunchLayout) -> some View {
        let isCompact = layout.isCompact
        HStack(spacing: 9) {
            LumaLaunchSpinner()
                .frame(width: isCompact ? 14 : 16, height: isCompact ? 14 : 16)

            Text(state.phaseText)
                .font(.system(size: isCompact ? 14 : 16, weight: .medium))
                .foregroundColor(Color.white.opacity(0.82))
                .lineLimit(1)
                .id(state.phaseText)
                .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.22), value: state.phaseText)
        .frame(width: layout.titleWidth, height: layout.statusHeight, alignment: .leading)
        .offset(x: layout.titleOrigin.x, y: layout.statusTop)

        Group {
            if layout.stacksPills {
                VStack(alignment: .trailing, spacing: 8) { pills(isCompact: isCompact) }
            } else {
                HStack(spacing: isCompact ? 8 : 10) { pills(isCompact: isCompact) }
            }
        }
        .fixedSize()
        .frame(width: layout.size.width - layout.inset, height: layout.pillsBottom, alignment: .bottomTrailing)
    }

    @ViewBuilder
    private func pills(isCompact: Bool) -> some View {
        LumaStreamStatusPill(
            isStreamConnected: state.isStreamConnected,
            hasRenderedFirstFrame: state.hasRenderedFirstFrame,
            isCompact: isCompact
        )
        escapeHatchPill(isCompact: isCompact)
    }

    /// Used when the library's cover is not on screen to travel from.
    private func coverBadge(layout: LumaLaunchLayout) -> some View {
        let width = layout.cover.width
        let height = layout.cover.height
        let radius = layout.coverRadius

        return ZStack {
            if state.appInfo.isDesktop {
                LumaDesktopCover()
            } else if let cover = state.coverImage {
                Image(lumaPlatformImage: cover)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                LumaSpotlightStyle.titleTile
                    .overlay(
                        Text(state.appInfo.appName)
                            .font(.system(size: width * 0.145, weight: .bold))
                            .foregroundColor(.white.opacity(0.92))
                            .lineLimit(3)
                            .minimumScaleFactor(0.6)
                            .padding(12),
                        alignment: .topLeading
                    )
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(0.6), radius: 26, y: 14)
    }

    private func escapeHatchPill(isCompact: Bool) -> some View {
        Button {
            LumaHaptics.light()
            state.dismissManually()
        } label: {
            HStack(spacing: isCompact ? 7 : 9) {
                Text("Show Desktop")
                    .font(.system(size: isCompact ? 12 : 13, weight: .semibold))
                    .foregroundColor(Color.white.opacity(0.88))

                Text(platformHint)
                    .font(.system(size: isCompact ? 10.5 : 11, weight: .semibold))
                    .foregroundColor(Color.white.opacity(0.62))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.11))
                    )
            }
            .padding(.horizontal, isCompact ? 12 : 15)
            .frame(minHeight: isCompact ? 34 : 38)
            .modifier(LumaSmokedCapsuleModifier())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show Desktop")
    }

    private func errorCard(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 28))
                .foregroundColor(LumaPalette.quitIcon)
            Text("Unable to Launch \(state.appInfo.appName)")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(LumaPalette.textPrimary)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 13))
                .foregroundColor(LumaPalette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 10) {
                if let onRetry = state.onRetryRequested {
                    Button {
                        LumaHaptics.light()
                        onRetry()
                    } label: {
                        Text("Retry")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(LumaPalette.activeText)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(LumaPalette.activeFill))
                            .overlay(Capsule().strokeBorder(LumaPalette.activeBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                if let onClose = state.onCloseRequested {
                    Button {
                        LumaHaptics.light()
                        onClose()
                    } label: {
                        Text("Close")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(LumaPalette.textPrimary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(LumaPalette.inactiveFill))
                            .overlay(Capsule().strokeBorder(LumaPalette.inactiveBorder, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 4)
        }
        .padding(26)
        .modifier(LumaSmokedGlassModifier(cornerRadius: 22))
    }
}

// MARK: - Launch Layout

/// Where everything rests on the launch screen.
struct LumaLaunchLayout: Equatable {
    let size: CGSize
    let isCompact: Bool
    let inset: CGFloat
    let cover: CGRect
    let coverRadius: CGFloat
    let titleSize: CGFloat
    /// Bottom-left corner of the title.
    let titleOrigin: CGPoint
    let titleWidth: CGFloat
    let statusTop: CGFloat
    let statusHeight: CGFloat
    let stacksPills: Bool
    let pillsBottom: CGFloat

    init(size: CGSize, safeArea: EdgeInsets) {
        self.size = size
        isCompact = size.width < 680 || size.height < 480
        let isNarrow = size.width < 560
        // The library's own margins, so the cover drops straight down.
        let inside = CGSize(
            width: size.width - safeArea.leading - safeArea.trailing,
            height: size.height - safeArea.top - safeArea.bottom
        )
        inset = safeArea.leading + LumaLibraryMetrics(size: inside, safeArea: safeArea).sideInsets.leading
        let bottom = size.height - max(isCompact ? 24 : 44, safeArea.bottom + 6)

        // Narrow windows put the pills on a row of their own.
        let pillRow: CGFloat = isNarrow ? 34 + 18 : 0
        let coverHeight: CGFloat = isCompact ? 140 : 200
        let coverWidth = coverHeight * LumaLibraryMetrics.coverAspect
        cover = CGRect(x: inset, y: bottom - pillRow - coverHeight, width: coverWidth, height: coverHeight)
        coverRadius = isCompact ? 13 : 16

        statusHeight = 20
        statusTop = cover.maxY - (isCompact ? 8 : 16) - statusHeight
        titleSize = isCompact ? 25 : 40
        let textLeft = cover.maxX + (isCompact ? 18 : 28)
        titleOrigin = CGPoint(x: textLeft, y: statusTop - (isCompact ? 6 : 8))

        stacksPills = !isNarrow && size.width < 1100
        let pillsWidth: CGFloat = isNarrow ? 0 : (stacksPills ? 200 : 360)
        titleWidth = max(80, size.width - inset - pillsWidth - textLeft)
        pillsBottom = isNarrow ? bottom : bottom - (isCompact ? 8 : 14)
    }
}

/// The library's cover and title, drawn once at library size and only transformed,
/// so nothing reflows or crossfades on the way.
private struct LumaLaunchTravellingHero: View {
    let hero: LumaLaunchHero
    /// On the launch screen rather than in the library.
    let isAway: Bool
    let layout: LumaLaunchLayout
    let origin: CGPoint

    var body: some View {
        ZStack(alignment: .topLeading) {
            cover
            if let frame = hero.titleFrame { title(from: frame) }
        }
        .accessibilityElement(children: .combine)
    }

    private var cover: some View {
        let start = hero.coverFrame
        let scale = isAway ? layout.cover.width / max(start.width, 1) : 1
        let radius = isAway ? layout.coverRadius / scale : LumaLibraryMetrics.heroRadius
        return LumaCoverArt(
            item: hero.item,
            image: hero.image,
            sharpImage: hero.sharpImage,
            isMissingArt: hero.isMissingArt
        )
        .frame(width: start.width, height: start.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .shadow(color: .black.opacity(isAway ? 0.6 : 0.45), radius: 30, y: 16)
        .scaleEffect(scale, anchor: .topLeading)
        .offset(
            x: isAway ? layout.cover.minX : start.minX - origin.x,
            y: isAway ? layout.cover.minY : start.minY - origin.y
        )
        .accessibilityLabel(hero.item.name)
    }

    private func title(from start: CGRect) -> some View {
        // Extra room below the measured width would let the lines break differently.
        let box = CGSize(width: start.width + 1, height: start.height)
        let scale = isAway
            ? min(layout.titleSize / max(hero.titleSize, 1), layout.titleWidth / box.width)
            : 1
        return Text(hero.item.name)
            .font(.system(size: hero.titleSize, weight: .bold))
            .tracking(hero.titleSize * -0.03)
            .foregroundColor(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.5)
            .shadow(color: .black.opacity(0.35), radius: 12, y: 2)
            .frame(width: box.width, height: box.height, alignment: .bottomLeading)
            .scaleEffect(scale, anchor: .bottomLeading)
            .offset(
                x: isAway ? layout.titleOrigin.x : start.minX - origin.x,
                y: (isAway ? layout.titleOrigin.y : start.maxY - origin.y) - box.height
            )
            .accessibilityHidden(true)
    }
}

/// Keeps the art recognisable while the cover, title and status stay readable.
struct LumaConnectingVignette: View {
    let isWide: Bool

    var body: some View {
        GeometryReader { geometry in
            let maxDim = max(geometry.size.width, geometry.size.height)
            ZStack {
                RadialGradient(
                    gradient: Gradient(stops: [
                        .init(color: Color.black.opacity(isWide ? 0.0 : 0.08), location: 0.34),
                        .init(color: LumaSpotlightStyle.base.opacity(isWide ? 0.22 : 0.42), location: 0.80),
                        .init(color: LumaSpotlightStyle.base.opacity(isWide ? 0.54 : 0.72), location: 1.0)
                    ]),
                    center: .center,
                    startRadius: maxDim * 0.16,
                    endRadius: maxDim * 0.80
                )
                LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: LumaSpotlightStyle.base.opacity(isWide ? 0.08 : 0.18), location: 0.0),
                        .init(color: Color.clear, location: 0.24),
                        .init(color: Color.clear, location: isWide ? 0.46 : 0.38),
                        .init(color: LumaSpotlightStyle.base.opacity(isWide ? 0.30 : 0.42), location: 0.66),
                        .init(color: LumaSpotlightStyle.base.opacity(isWide ? 0.78 : 0.84), location: 0.86),
                        .init(color: LumaSpotlightStyle.base.opacity(0.92), location: 1.0)
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                RadialGradient(
                    gradient: Gradient(stops: [
                        .init(color: LumaSpotlightStyle.base.opacity(isWide ? 0.48 : 0.52), location: 0.0),
                        .init(color: Color.clear, location: 1.0)
                    ]),
                    center: .bottomLeading,
                    startRadius: 28,
                    endRadius: maxDim * 0.54
                )
            }
        }
        .allowsHitTesting(false)
    }
}

private struct LumaStreamStatusPill: View {
    let isStreamConnected: Bool
    let hasRenderedFirstFrame: Bool
    let isCompact: Bool

    @State private var isPulsing = false

    private enum StatusMode: Equatable {
        case connecting
        case connected
        case live
    }

    private var mode: StatusMode {
        if hasRenderedFirstFrame {
            return .live
        } else if isStreamConnected {
            return .connected
        } else {
            return .connecting
        }
    }

    private var dotColor: Color {
        switch mode {
        case .connecting:
            return Color(red: 0.96, green: 0.72, blue: 0.28)
        case .connected:
            return Color(red: 0.22, green: 0.88, blue: 0.82)
        case .live:
            return Color(red: 0.20, green: 0.90, blue: 0.56)
        }
    }

    private var label: String {
        switch mode {
        case .connecting:
            return "Connecting"
        case .connected:
            return "Stream Connected"
        case .live:
            return "Stream Live"
        }
    }

    var body: some View {
        HStack(spacing: isCompact ? 7 : 8) {
            ZStack {
                if mode == .connecting {
                    Circle()
                        .fill(dotColor.opacity(isPulsing ? 0.12 : 0.42))
                        .frame(width: isCompact ? 12 : 13, height: isCompact ? 12 : 13)
                        .scaleEffect(isPulsing ? 1.35 : 0.85)
                        .animation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true), value: isPulsing)
                } else {
                    Circle()
                        .fill(dotColor.opacity(mode == .live ? 0.34 : 0.24))
                        .frame(width: isCompact ? 12 : 13, height: isCompact ? 12 : 13)
                }

                Circle()
                    .fill(dotColor)
                    .frame(width: isCompact ? 6.5 : 7, height: isCompact ? 6.5 : 7)
                    .shadow(
                        color: dotColor.opacity(mode == .live ? 0.90 : (mode == .connected ? 0.65 : 0.35)),
                        radius: mode == .live ? 6 : 4,
                        x: 0,
                        y: 0
                    )
            }
            .frame(width: isCompact ? 12 : 13, height: isCompact ? 12 : 13)

            Text(label)
                .font(.system(size: isCompact ? 12 : 13, weight: .semibold))
                .foregroundColor(Color.white.opacity(mode == .connecting ? 0.76 : 0.92))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, isCompact ? 11 : 14)
        .frame(minHeight: isCompact ? 34 : 38)
        .modifier(LumaSmokedCapsuleModifier())
        .animation(.easeInOut(duration: 0.25), value: mode)
        .onAppear {
            isPulsing = true
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
    }
}

private struct LumaLaunchSpinner: View {
    @State private var isSpinning = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: 2)
            Circle()
                .trim(from: 0, to: 0.30)
                .stroke(
                    Color.white.opacity(0.92),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round)
                )
                .rotationEffect(.degrees(isSpinning ? 360 : 0))
                .animation(.linear(duration: 0.95).repeatForever(autoreverses: false), value: isSpinning)
        }
        .onAppear {
            isSpinning = true
        }
    }
}

// MARK: - iOS Hosting Controller Bridge

#if os(iOS)
@objcMembers
final class LumaLaunchSplashHostController: UIViewController {
    private let splashState: LumaLaunchSplashState
    private let gamepadRouter = LumaGamepadRouter()
    private var hostingController: UIHostingController<LumaLaunchSplashView>?

    private let onDismissBegin: () -> Void
    private let onDismissComplete: () -> Void
    private let onBlockerToast: (String) -> Void
    @objc var onHostReadyNeedNonBlackFrame: (() -> Void)?
    private var didTearDown = false

    @objc var isSplashVisible: Bool {
        splashState.isVisible
    }

    init(
        streamConfig: StreamConfiguration,
        onDismissBegin: @escaping () -> Void,
        onDismissComplete: @escaping () -> Void,
        onBlockerToast: @escaping (String) -> Void
    ) {
        self.splashState = LumaLaunchSplashState(appInfo: LumaLaunchAppInfo(streamConfig: streamConfig))
        self.onDismissBegin = onDismissBegin
        self.onDismissComplete = onDismissComplete
        self.onBlockerToast = onBlockerToast
        super.init(nibName: nil, bundle: nil)
        self.overrideUserInterfaceStyle = .dark
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        splashState.onDidBeginDismiss = { [weak self] _ in
            guard let self, !self.didTearDown else { return }
            self.gamepadRouter.stop()
            self.view.isUserInteractionEnabled = false
            self.onDismissBegin()
        }
        splashState.onDidFinishDismiss = { [weak self] in
            guard let self, !self.didTearDown else { return }
            self.onDismissComplete()
        }
        splashState.onHostReadyNeedNonBlackFrame = { [weak self] in
            guard let self, !self.didTearDown else { return }
            self.onHostReadyNeedNonBlackFrame?()
        }
        splashState.onBlockerDetected = { [weak self] message in
            guard let self, !self.didTearDown else { return }
            self.onBlockerToast(message)
        }

        let rootView = LumaLaunchSplashView(state: splashState, platformHint: "Tap or B")
        let host = UIHostingController(rootView: rootView)
        host.overrideUserInterfaceStyle = .dark
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        hostingController = host

        gamepadRouter.onCancel = { [weak self] in
            self?.splashState.dismissManually()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didTearDown, splashState.isVisible else { return }
        ControllerUtil.stopListeningPrimaryController(stopListenToRadialMenuButton: true)
        gamepadRouter.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        gamepadRouter.stop()
    }

    @objc func markConnectionStarted() {
        splashState.markConnectionStarted()
    }

    @objc func markFirstFrameRendered() {
        splashState.markFirstFrameRendered()
    }

    @objc func markNonBlackFrameRendered() {
        splashState.markNonBlackFrameRendered()
    }

    @objc func updateConnectionStage(_ stageName: String) {
        splashState.updateConnectionStage(stageName)
    }

    @objc func dismissForError() {
        guard !didTearDown else { return }
        gamepadRouter.stop()
        view.isUserInteractionEnabled = false
        splashState.invalidate()
    }

    // MARK: Returning to the library

    private static var returningRetained: LumaLaunchSplashHostController?

    static var isReturning: Bool { returningRetained != nil }

    /// Keeps this screen on top of `container` while the stream screen underneath goes away.
    @objc(prepareToReturnIn:)
    func prepareToReturn(in container: UIView) {
        gamepadRouter.stop()
        Self.returningRetained = self
        splashState.invalidate()
        view.isUserInteractionEnabled = false
        view.translatesAutoresizingMaskIntoConstraints = true
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.frame = container.bounds
        container.addSubview(view)
    }

    /// Call once the library is back on screen underneath.
    @objc func returnToLibrary() {
        // Let the library lay itself out first, so the cover knows where to land.
        DispatchQueue.main.async { [self] in
            view.superview?.layoutIfNeeded()
            DispatchQueue.main.async { [self] in
                splashState.returnToLibrary { [weak self] in self?.finishReturn() }
            }
        }
    }

    private func finishReturn() {
        view.removeFromSuperview()
        tearDown()
        if Self.returningRetained === self { Self.returningRetained = nil }
    }

    /// A new launch takes over straight away.
    static func finishReturnImmediately() {
        guard let returning = returningRetained else { return }
        returning.finishReturn()
        LumaLaunchTransition.shared.reset()
    }

    @objc func tearDown() {
        guard !didTearDown else { return }
        didTearDown = true
        gamepadRouter.stop()
        splashState.invalidate()
    }
}
#endif
#endif
