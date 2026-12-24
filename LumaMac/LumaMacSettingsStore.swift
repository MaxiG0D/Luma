//
//  LumaMacSettingsStore.swift
//  Luma macOS
//

import AppKit
import Combine
import CoreVideo
import Foundation
import SwiftUI
import VideoToolbox

enum LumaMacAppearance: Int, CaseIterable {
    case system = 0
    case light = 1
    case dark = 2

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
final class LumaMacSettingsStore: ObservableObject {
    static let shared = LumaMacSettingsStore()

    private enum DefaultsKey {
        static let captureSystemShortcuts = "LumaMac.captureSystemShortcuts"
        static let swapCommandAndControl = "LumaMac.swapCommandAndControl"
        static let autoCaptureMouseOnClick = "LumaMac.autoCaptureMouseOnClick"
        static let optimizeMouseForRemoteDesktop = "LumaMac.optimizeMouseForRemoteDesktop"
        static let gameMouseSensitivity = "LumaMac.gameMouseSensitivity"
        static let useNativeDisplayResolution = "LumaMac.useNativeDisplayResolution"
        static let fullscreenOnStreamStart = "LumaMac.fullscreenOnStreamStart"
        static let appearance = "LumaMac.appearance"
        static let reverseScrollDirection = "LumaMac.reverseScrollDirection"
        static let migratedFromLegacyBundleID = "LumaMac.migratedFromLegacyBundleID"
    }

    // Video (persisted in Core Data Settings)
    @Published var width: Int { didSet { persist() } }
    @Published var height: Int { didSet { persist() } }
    @Published var framerate: Int {
        didSet {
            guard !isLoading, framerate != oldValue else { return }
            isLoading = true
            updateDefaultBitrate()
            isLoading = false
            persist()
        }
    }
    @Published var bitrateKbps: Int { didSet { persist() } }
    @Published var preferredCodec: Int {
        didSet {
            guard !isLoading else { return }
            _ = sanitizeSettings()
            persist()
        }
    } // TemporarySettingsCodecPreference rawValue
    @Published var enableHdr: Bool { didSet { persist() } }
    @Published var enableYUV444: Bool { didSet { persist() } }
    @Published var fullColorRange: Bool { didSet { persist() } }
    @Published var renderingBackend: Int {
        didSet {
            guard !isLoading else { return }
            _ = sanitizeSettings()
            persist()
        }
    } // RENDER_AVSB = 0, RENDER_METAL = 1
    @Published var framePacingMode: Int { didSet { persist() } } // FramePacingMode rawValue
    @Published var optimizeGames: Bool { didSet { persist() } }

    // Audio (persisted in Core Data Settings)
    @Published var audioConfig: Int { didSet { persist() } } // AudioConfig rawValue
    @Published var localVolume: Double { didSet { persist() } }
    @Published var playAudioOnPC: Bool { didSet { persist() } }

    // Input (persisted in Core Data Settings)
    @Published var localMousePointerMode: Int { didSet { persist() } } // MousePointerMode rawValue
    @Published var reverseMouseWheelDirection: Bool {
        didSet {
            UserDefaults.standard.set(reverseMouseWheelDirection, forKey: DefaultsKey.reverseScrollDirection)
            persist()
        }
    }
    @Published var multiController: Bool { didSet { persist() } }
    @Published var swapABXYButtons: Bool { didSet { persist() } }

    // Overlay (persisted in Core Data Settings)
    @Published var statsOverlayEnabled: Bool { didSet { persist() } }
    @Published var statsOverlayLevel: Int { didSet { persist() } } // StatsOverlayLevel rawValue

    // macOS-specific preferences (UserDefaults)
    @Published var captureSystemShortcuts: Bool {
        didSet { UserDefaults.standard.set(captureSystemShortcuts, forKey: DefaultsKey.captureSystemShortcuts) }
    }
    @Published var swapCommandAndControl: Bool {
        didSet { UserDefaults.standard.set(swapCommandAndControl, forKey: DefaultsKey.swapCommandAndControl) }
    }
    @Published var autoCaptureMouseOnClick: Bool {
        didSet { UserDefaults.standard.set(autoCaptureMouseOnClick, forKey: DefaultsKey.autoCaptureMouseOnClick) }
    }
    @Published var optimizeMouseForRemoteDesktop: Bool {
        didSet { UserDefaults.standard.set(optimizeMouseForRemoteDesktop, forKey: DefaultsKey.optimizeMouseForRemoteDesktop) }
    }
    @Published var gameMouseSensitivity: Double {
        didSet {
            let clamped = min(max(gameMouseSensitivity, 0.25), 2.0)
            if clamped != gameMouseSensitivity {
                gameMouseSensitivity = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: DefaultsKey.gameMouseSensitivity)
        }
    }
    @Published var useNativeDisplayResolution: Bool {
        didSet {
            UserDefaults.standard.set(useNativeDisplayResolution, forKey: DefaultsKey.useNativeDisplayResolution)
            let wasLoading = isLoading
            if useNativeDisplayResolution {
                let native = Self.nativeDisplayResolution()
                isLoading = true
                width = Int(native.width)
                height = Int(native.height)
                isLoading = wasLoading
            }
            persist()
        }
    }
    @Published var fullscreenOnStreamStart: Bool {
        didSet { UserDefaults.standard.set(fullscreenOnStreamStart, forKey: DefaultsKey.fullscreenOnStreamStart) }
    }
    @Published var appearance: Int {
        didSet { UserDefaults.standard.set(appearance, forKey: DefaultsKey.appearance) }
    }

    var preferredColorScheme: ColorScheme? {
        (LumaMacAppearance(rawValue: appearance) ?? .system).colorScheme
    }

    var supportsAV1: Bool {
        VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)
    }

    var supportsYUV444: Bool {
        preferredCodec != TemporarySettingsCodecPreference.av1.rawValue
    }

    var supportsFullColorRange: Bool {
        preferredCodec != TemporarySettingsCodecPreference.av1.rawValue
    }

    var supportsHDR: Bool {
        preferredCodec != TemporarySettingsCodecPreference.h264.rawValue && Utils.hdrSupported()
    }

    var usesMetalRenderer: Bool {
        renderingBackend == Int(RENDER_METAL.rawValue)
    }

    private var isLoading = true

    init() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: DefaultsKey.migratedFromLegacyBundleID) {
            let legacy = UserDefaults(suiteName: "com.max.luma")
            let keysToMigrate = [
                DefaultsKey.captureSystemShortcuts,
                DefaultsKey.swapCommandAndControl,
                DefaultsKey.autoCaptureMouseOnClick,
                DefaultsKey.useNativeDisplayResolution,
                DefaultsKey.fullscreenOnStreamStart,
                DefaultsKey.appearance,
                "LumaLastHostUUID"
            ]
            for key in keysToMigrate where defaults.object(forKey: key) == nil {
                if let value = legacy?.object(forKey: key) {
                    defaults.set(value, forKey: key)
                }
            }
            defaults.set(true, forKey: DefaultsKey.migratedFromLegacyBundleID)
        }
        let dataMan = DataManager()
        let settings = dataMan.getSettings()!

        let native = Self.nativeDisplayResolution()
        let savedWidth = settings.width?.intValue ?? Int(native.width)
        let savedHeight = settings.height?.intValue ?? Int(native.height)
        let savedUseNative = defaults.object(forKey: DefaultsKey.useNativeDisplayResolution) as? Bool ?? false

        self.width = savedUseNative ? Int(native.width) : max(640, savedWidth)
        self.height = savedUseNative ? Int(native.height) : max(480, savedHeight)
        self.framerate = max(30, settings.framerate?.intValue ?? Self.maxDisplayRefreshRate())
        self.bitrateKbps = max(5000, settings.bitrate?.intValue ?? 50000)
        self.preferredCodec = Int(settings.preferredCodec)
        self.enableHdr = settings.enableHdr
        self.enableYUV444 = settings.enableYUV444
        self.fullColorRange = settings.fullColorRange
        self.renderingBackend = settings.renderingBackend?.intValue ?? Int(RENDER_AVSB.rawValue)
        self.framePacingMode = settings.framePacingMode?.intValue ?? FramePacingMode.queue.rawValue
        self.optimizeGames = settings.optimizeGames

        self.audioConfig = settings.audioConfig?.intValue ?? AudioConfig.stereo.rawValue
        self.localVolume = Double(settings.localVolume?.floatValue ?? 1.0)
        self.playAudioOnPC = settings.playAudioOnPC

        self.localMousePointerMode = settings.localMousePointerMode?.intValue ?? MousePointerMode.captured.rawValue
        self.reverseMouseWheelDirection = defaults.object(forKey: DefaultsKey.reverseScrollDirection) as? Bool ?? false
        self.multiController = settings.multiController
        self.swapABXYButtons = settings.swapABXYButtons

        self.statsOverlayEnabled = settings.statsOverlayEnabled
        self.statsOverlayLevel = max(1, settings.statsOverlayLevel?.intValue ?? StatsOverlayLevel.simplified.rawValue)

        self.captureSystemShortcuts = defaults.object(forKey: DefaultsKey.captureSystemShortcuts) as? Bool ?? false
        self.swapCommandAndControl = defaults.object(forKey: DefaultsKey.swapCommandAndControl) as? Bool ?? false
        self.autoCaptureMouseOnClick = defaults.object(forKey: DefaultsKey.autoCaptureMouseOnClick) as? Bool ?? true
        self.optimizeMouseForRemoteDesktop = defaults.object(forKey: DefaultsKey.optimizeMouseForRemoteDesktop) as? Bool ?? false
        let savedSensitivity = defaults.object(forKey: DefaultsKey.gameMouseSensitivity) as? Double ?? 1.0
        self.gameMouseSensitivity = min(max(savedSensitivity, 0.25), 2.0)
        self.useNativeDisplayResolution = savedUseNative
        self.fullscreenOnStreamStart = defaults.object(forKey: DefaultsKey.fullscreenOnStreamStart) as? Bool ?? false
        self.appearance = defaults.object(forKey: DefaultsKey.appearance) as? Int ?? LumaMacAppearance.system.rawValue

        self.isLoading = false
        let needsSanitizePersist = sanitizeSettings()
        if needsSanitizePersist || settings.reverseMouseWheelDirection != self.reverseMouseWheelDirection {
            persist()
        }
    }

    func applyResolutionPreset(width: Int, height: Int, useNative: Bool) {
        let changed = (self.width != width) || (self.height != height) || (self.useNativeDisplayResolution != useNative)
        isLoading = true
        self.useNativeDisplayResolution = useNative
        self.width = width
        self.height = height
        if changed {
            self.bitrateKbps = Self.defaultBitrateKbps(width: width, height: height, framerate: framerate)
        }
        isLoading = false
        persist()
    }

    func updateDefaultBitrate() {
        let effectiveRes = useNativeDisplayResolution
            ? Self.nativeDisplayResolution()
            : CMVideoDimensions(width: Int32(width), height: Int32(height))
        bitrateKbps = Self.defaultBitrateKbps(
            width: Int(effectiveRes.width),
            height: Int(effectiveRes.height),
            framerate: framerate
        )
    }

    @discardableResult
    private func sanitizeSettings() -> Bool {
        guard !isLoading else { return false }
        let wasLoading = isLoading
        isLoading = true
        defer { isLoading = wasLoading }

        var changed = false
        if preferredCodec == TemporarySettingsCodecPreference.av1.rawValue && !supportsAV1 {
            preferredCodec = TemporarySettingsCodecPreference.auto.rawValue
            changed = true
        }
        if preferredCodec == TemporarySettingsCodecPreference.av1.rawValue {
            if enableYUV444 {
                enableYUV444 = false
                changed = true
            }
            if fullColorRange {
                fullColorRange = false
                changed = true
            }
        }
        if preferredCodec == TemporarySettingsCodecPreference.h264.rawValue || !Utils.hdrSupported() {
            if enableHdr {
                enableHdr = false
                changed = true
            }
        }
        if usesMetalRenderer && framePacingMode != FramePacingMode.queue.rawValue {
            framePacingMode = FramePacingMode.queue.rawValue
            changed = true
        }
        return changed
    }

    static func defaultBitrateKbps(width: Int, height: Int, framerate: Int) -> Int {
        let fps = Double(max(1, framerate))
        let frameRateFactor = (fps <= 60 ? fps : sqrt(fps / 60.0) * 60.0) / 30.0
        let resolutionFactor = defaultBitrateResolutionFactor(pixels: max(1, width * height))
        let defaultBitrate = (resolutionFactor * frameRateFactor).rounded() * 1000.0
        return Int(min(max(defaultBitrate, 5_000.0), 100_000.0))
    }

    private static func defaultBitrateResolutionFactor(pixels: Int) -> Double {
        let table: [(pixels: Int, factor: Double)] = [
            (640 * 360, 1),
            (854 * 480, 2),
            (1280 * 720, 5),
            (1920 * 1080, 10),
            (2560 * 1440, 20),
            (3840 * 2160, 40)
        ]

        for index in table.indices {
            let entry = table[index]
            if pixels == entry.pixels {
                return entry.factor
            }
            if pixels < entry.pixels {
                guard index > table.startIndex else { return entry.factor }
                let lower = table[table.index(before: index)]
                let pixelRatio = Double(pixels - lower.pixels) / Double(entry.pixels - lower.pixels)
                return pixelRatio * (entry.factor - lower.factor) + lower.factor
            }
        }
        return table.last?.factor ?? 1
    }

    func persist() {
        guard !isLoading else { return }
        let dataMan = DataManager()
        guard let settings = dataMan.retrieveSettings() else { return }
        let effectiveRes = useNativeDisplayResolution
            ? Self.nativeDisplayResolution()
            : CMVideoDimensions(width: Int32(width), height: Int32(height))
        settings.width = NSNumber(value: effectiveRes.width)
        settings.height = NSNumber(value: effectiveRes.height)
        settings.framerate = NSNumber(value: framerate)
        settings.bitrate = NSNumber(value: bitrateKbps)
        settings.preferredCodec = Int32(preferredCodec)
        settings.enableHdr = enableHdr
        settings.enableYUV444 = enableYUV444
        settings.fullColorRange = fullColorRange
        settings.renderingBackend = NSNumber(value: renderingBackend)
        settings.framePacingMode = NSNumber(value: framePacingMode)
        settings.optimizeGames = optimizeGames
        settings.audioConfig = NSNumber(value: audioConfig)
        settings.localVolume = NSNumber(value: Float(localVolume))
        settings.playAudioOnPC = playAudioOnPC
        settings.localMousePointerMode = NSNumber(value: localMousePointerMode)
        settings.reverseMouseWheelDirection = reverseMouseWheelDirection
        settings.multiController = multiController
        settings.swapABXYButtons = swapABXYButtons
        settings.statsOverlayEnabled = statsOverlayEnabled
        settings.statsOverlayLevel = NSNumber(value: statsOverlayLevel)
        dataMan.saveData()
        NotificationCenter.default.post(name: Notification.Name("SettingsViewClosedNotification"), object: nil)
    }

    static func nativeDisplayResolution(for screen: NSScreen? = nil) -> CMVideoDimensions {
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let targetScreen else {
            return CMVideoDimensions(width: 1920, height: 1080)
        }
        let backing = targetScreen.convertRectToBacking(targetScreen.frame).size
        let aligned = PublicUtils.videoDimensions(
            width: Int(backing.width.rounded()),
            height: Int(backing.height.rounded()),
            alignment: 4
        )
        return (aligned.width > 0 && aligned.height > 0)
            ? aligned
            : CMVideoDimensions(width: 1920, height: 1080)
    }

    static func maxDisplayRefreshRate(for screen: NSScreen? = nil) -> Int {
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        let maxFPS = targetScreen?.maximumFramesPerSecond ?? 60
        return max(60, maxFPS)
    }
}
