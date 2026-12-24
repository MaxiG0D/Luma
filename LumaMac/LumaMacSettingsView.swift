//
//  LumaMacSettingsView.swift
//  Luma macOS
//

import AppKit
import SwiftUI
import VideoToolbox

private enum LumaMacSettingsTab: String, CaseIterable, Identifiable {
    case appearance = "Appearance"
    case video = "Video"
    case audio = "Audio"
    case input = "Input"
    case overlay = "Overlay"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .appearance: return "circle.lefthalf.filled"
        case .video: return "display"
        case .audio: return "speaker.wave.2"
        case .input: return "keyboard"
        case .overlay: return "chart.bar"
        }
    }
}

struct LumaMacSettingsView: View {
    @ObservedObject var store: LumaMacSettingsStore
    @State private var selectedTab: LumaMacSettingsTab = .video
    @State private var isAccessibilityTrusted = LumaMacKeyboard.isAccessibilityTrusted(prompt: false)

    private var bitrateMbpsBinding: Binding<Double> {
        Binding(
            get: { Double(store.bitrateKbps) / 1000.0 },
            set: { store.bitrateKbps = Int(($0 * 1000.0).rounded()) }
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle()
                .fill(LumaPalette.hairline)
                .frame(width: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(selectedTab.rawValue)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(LumaPalette.textPrimary)

                    switch selectedTab {
                    case .appearance: appearanceSection
                    case .video: videoSection
                    case .audio: audioSection
                    case .input: inputSection
                    case .overlay: overlaySection
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(LumaPalette.sheetBackground)
        }
        .frame(width: 680, height: 500)
        .tint(LumaPalette.slateTint)
        .onAppear {
            isAccessibilityTrusted = LumaMacKeyboard.isAccessibilityTrusted(prompt: false)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Luma")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(LumaPalette.textPrimary)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)

            ForEach(LumaMacSettingsTab.allCases) { tab in
                let active = selectedTab == tab
                Button {
                    selectedTab = tab
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 18)
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: active ? .semibold : .medium))
                        Spacer()
                    }
                    .foregroundColor(active ? LumaPalette.activeText : LumaPalette.textSecondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(active ? LumaPalette.activeFill : Color.clear)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(14)
        .frame(width: 170)
        .background(LumaPalette.sidebarBackground)
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        VStack(spacing: 14) {
            settingsGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Theme")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                    LumaSegmentedBar(
                        options: LumaMacAppearance.allCases.map {
                            SettingsPickerOption(value: $0.rawValue, title: $0.title)
                        },
                        selection: $store.appearance
                    )
                    Text("Follows macOS appearance by default. Light mode uses Cool Mist; Dark mode uses Charcoal.")
                        .font(.system(size: 11.5))
                        .foregroundColor(LumaPalette.textTertiary)
                }
            }
        }
    }

    // MARK: - Video

    private var videoSection: some View {
        let native = LumaMacSettingsStore.nativeDisplayResolution()
        let maxFPS = LumaMacSettingsStore.maxDisplayRefreshRate()
        let currentResKey = store.useNativeDisplayResolution ? "native" : "\(store.width)x\(store.height)"
        let hdrSubtitle: String? = !Utils.hdrSupported()
            ? "HDR display not detected"
            : (store.preferredCodec == TemporarySettingsCodecPreference.h264.rawValue ? "Requires HEVC or AV1" : nil)

        return VStack(spacing: 14) {
            settingsGroup {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Resolution")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(LumaPalette.textSecondary)
                        Spacer()
                        Text("\(store.width) × \(store.height)")
                            .font(.system(size: 11))
                            .foregroundColor(LumaPalette.textTertiary)
                    }
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: "native", title: "Native"),
                            SettingsPickerOption(value: "3840x2160", title: "4K"),
                            SettingsPickerOption(value: "2560x1440", title: "1440p"),
                            SettingsPickerOption(value: "1920x1080", title: "1080p"),
                            SettingsPickerOption(value: "1280x720", title: "720p")
                        ],
                        selection: Binding(
                            get: { currentResKey },
                            set: { val in
                                switch val {
                                case "native":
                                    store.applyResolutionPreset(width: Int(native.width), height: Int(native.height), useNative: true)
                                case "3840x2160":
                                    store.applyResolutionPreset(width: 3840, height: 2160, useNative: false)
                                case "2560x1440":
                                    store.applyResolutionPreset(width: 2560, height: 1440, useNative: false)
                                case "1280x720":
                                    store.applyResolutionPreset(width: 1280, height: 720, useNative: false)
                                default:
                                    store.applyResolutionPreset(width: 1920, height: 1080, useNative: false)
                                }
                            }
                        )
                    )
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Frame Rate")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(LumaPalette.textSecondary)
                        Spacer()
                        Text("Display max: \(maxFPS) Hz")
                            .font(.system(size: 11))
                            .foregroundColor(LumaPalette.textTertiary)
                    }
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: 30, title: "30 FPS"),
                            SettingsPickerOption(value: 60, title: "60 FPS"),
                            SettingsPickerOption(value: 90, title: "90 FPS", isEnabled: maxFPS >= 90),
                            SettingsPickerOption(value: 120, title: "120 FPS", isEnabled: maxFPS >= 110)
                        ],
                        selection: $store.framerate
                    )
                }

                LumaCapsuleSlider(
                    title: "Bitrate",
                    systemImage: "speedometer",
                    value: bitrateMbpsBinding,
                    range: 5...240,
                    step: 1,
                    valueText: "\(store.bitrateKbps / 1000) Mbps"
                )
            }

            settingsGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Codec")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: TemporarySettingsCodecPreference.auto.rawValue, title: "Auto"),
                            SettingsPickerOption(value: TemporarySettingsCodecPreference.hevc.rawValue, title: "HEVC"),
                            SettingsPickerOption(value: TemporarySettingsCodecPreference.av1.rawValue, title: "AV1", isEnabled: store.supportsAV1),
                            SettingsPickerOption(value: TemporarySettingsCodecPreference.h264.rawValue, title: "H.264")
                        ],
                        selection: $store.preferredCodec
                    )
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Renderer")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: Int(RENDER_AVSB.rawValue), title: "Standard"),
                            SettingsPickerOption(value: Int(RENDER_METAL.rawValue), title: "Metal")
                        ],
                        selection: $store.renderingBackend
                    )
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Frame Pacing")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: FramePacingMode.queue.rawValue, title: "Queue"),
                            SettingsPickerOption(value: FramePacingMode.off.rawValue, title: "Off", isEnabled: !store.usesMetalRenderer),
                            SettingsPickerOption(value: FramePacingMode.legacy.rawValue, title: "Legacy", isEnabled: !store.usesMetalRenderer),
                            SettingsPickerOption(value: FramePacingMode.interpolation.rawValue, title: "Interp", isEnabled: !store.usesMetalRenderer && FrameInterpolator.deviceSupportsInterpolation)
                        ],
                        selection: $store.framePacingMode
                    )
                }
            }

            settingsGroup {
                settingsToggleRow(
                    "Enable HDR (10-bit EDR)",
                    subtitle: hdrSubtitle,
                    isOn: $store.enableHdr,
                    isDisabled: !store.supportsHDR
                )
                settingsToggleRow(
                    "YUV 4:4:4 Chroma",
                    subtitle: store.supportsYUV444 ? nil : "Not supported with AV1",
                    isOn: $store.enableYUV444,
                    isDisabled: !store.supportsYUV444
                )
                settingsToggleRow(
                    "Full Color Range",
                    subtitle: store.supportsFullColorRange ? nil : "Not supported with AV1",
                    isOn: $store.fullColorRange,
                    isDisabled: !store.supportsFullColorRange
                )
                settingsToggleRow("Optimize Game Settings on Host", isOn: $store.optimizeGames)
                settingsToggleRow("Enter Fullscreen on Stream Start", isOn: $store.fullscreenOnStreamStart)
            }
        }
    }

    // MARK: - Audio

    private var audioSection: some View {
        VStack(spacing: 14) {
            settingsGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Channels")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: AudioConfig.stereo.rawValue, title: "Stereo"),
                            SettingsPickerOption(value: AudioConfig.SDL51.rawValue, title: "5.1 Surround"),
                            SettingsPickerOption(value: AudioConfig.SDL71.rawValue, title: "7.1 Surround")
                        ],
                        selection: $store.audioConfig
                    )
                }

                LumaCapsuleSlider(
                    title: "Volume",
                    systemImage: "speaker.wave.2",
                    value: $store.localVolume,
                    range: 0...1,
                    valueText: "\(Int((store.localVolume * 100).rounded()))%"
                )

                settingsToggleRow("Play Audio on Host PC", isOn: $store.playAudioOnPC)
            }
        }
    }

    // MARK: - Input

    private var inputSection: some View {
        VStack(spacing: 14) {
            settingsGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Local Mouse Cursor")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: MousePointerMode.captured.rawValue, title: "Captured"),
                            SettingsPickerOption(value: MousePointerMode.hidden.rawValue, title: "Hidden"),
                            SettingsPickerOption(value: MousePointerMode.visible.rawValue, title: "Visible")
                        ],
                        selection: $store.localMousePointerMode
                    )
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Mouse Mode")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: true, title: "Desktop (1:1 macOS)"),
                            SettingsPickerOption(value: false, title: "Game (Captured 3D)")
                        ],
                        selection: $store.optimizeMouseForRemoteDesktop
                    )
                    Text(
                        store.optimizeMouseForRemoteDesktop
                            ? "Moves the Windows cursor 1:1 with your Mac cursor (no double acceleration)."
                            : "Locks the cursor for 360° 3D cameras and raw mouse input."
                    )
                    .font(.system(size: 11.5))
                    .foregroundColor(LumaPalette.textTertiary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    LumaCapsuleSlider(
                        title: "Game Mouse Sensitivity",
                        systemImage: "cursorarrow.motionlines",
                        value: $store.gameMouseSensitivity,
                        range: 0.25...2.0,
                        step: 0.05,
                        valueText: String(format: "%.2f×", store.gameMouseSensitivity)
                    )
                    .disabled(store.optimizeMouseForRemoteDesktop)
                    .opacity(store.optimizeMouseForRemoteDesktop ? 0.55 : 1.0)
                    if store.optimizeMouseForRemoteDesktop {
                        Text("Applies to Game mode only")
                            .font(.system(size: 11.5))
                            .foregroundColor(LumaPalette.textTertiary)
                    }
                }

                settingsToggleRow("Auto-Capture Mouse on Click", isOn: $store.autoCaptureMouseOnClick)
                settingsToggleRow(
                    "Reverse Scroll Direction",
                    subtitle: "Follows macOS System Settings when off",
                    isOn: $store.reverseMouseWheelDirection
                )
                settingsToggleRow("Swap Command & Control", isOn: $store.swapCommandAndControl)
                settingsToggleRow("Multiple Controllers", isOn: $store.multiController)
                settingsToggleRow("Swap A/B & X/Y Buttons", isOn: $store.swapABXYButtons)
            }

            settingsGroup {
                settingsToggleRow("Capture System Shortcuts (Cmd+Tab, Esc, F1–F12)", isOn: $store.captureSystemShortcuts)
                HStack {
                    Circle()
                        .fill(isAccessibilityTrusted ? LumaPalette.liveGreen : Color(red: 200.0 / 255.0, green: 125.0 / 255.0, blue: 20.0 / 255.0))
                        .frame(width: 7, height: 7)
                    Text(isAccessibilityTrusted ? "Accessibility permission granted" : "Accessibility permission required for Cmd+Tab capture")
                        .font(.system(size: 12))
                        .foregroundColor(LumaPalette.textSecondary)
                    Spacer()
                    if !isAccessibilityTrusted {
                        Button("Open System Settings") {
                            _ = LumaMacKeyboard.isAccessibilityTrusted(prompt: true)
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .font(.system(size: 12, weight: .medium))
                    }
                }
            }
        }
    }

    // MARK: - Overlay

    private var overlaySection: some View {
        VStack(spacing: 14) {
            settingsGroup {
                settingsToggleRow("Show Performance Stats Overlay", isOn: $store.statsOverlayEnabled)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Stats Detail Level")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(LumaPalette.textSecondary)
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: StatsOverlayLevel.simplified.rawValue, title: "Simplified"),
                            SettingsPickerOption(value: StatsOverlayLevel.detailed.rawValue, title: "Detailed")
                        ],
                        selection: $store.statsOverlayLevel
                    )
                }
            }
        }
    }

    private func settingsToggleRow(
        _ title: String,
        subtitle: String? = nil,
        isOn: Binding<Bool>,
        isDisabled: Bool = false
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(isDisabled ? LumaPalette.textTertiary : LumaPalette.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(LumaPalette.textTertiary)
                }
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(isDisabled)
        }
        .opacity(isDisabled ? 0.65 : 1.0)
    }

    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumaPalette.groupSurface))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(LumaPalette.groupBorder, lineWidth: 0.5))
    }
}
