//
//  LumaMacStreamContainerView.swift
//  Luma macOS
//

import AppKit
import SwiftUI

struct LumaMacStreamContainerView: View {
    @ObservedObject var session: LumaMacStreamSession
    @ObservedObject var settingsStore: LumaMacSettingsStore
    @ObservedObject private var shortcutStore = LumaShortcutStore.shared

    let appName: String

    @State private var isHoveringTopEdge = false
    @State private var localVolume: Double

    init(session: LumaMacStreamSession, settingsStore: LumaMacSettingsStore, appName: String) {
        self.session = session
        self.settingsStore = settingsStore
        self.appName = appName
        self._localVolume = State(initialValue: settingsStore.localVolume)
    }

    var body: some View {
        ZStack {
            Color.black

            LumaMacStreamView(session: session, settingsStore: settingsStore)

            if !session.isConnected && session.errorMessage == nil {
                connectingOverlay
            }

            if session.showStats && !session.statsText.isEmpty {
                VStack {
                    HStack {
                        Text(session.statsText)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.92))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.62)))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                        Spacer()
                    }
                    Spacer()
                }
                .padding(14)
                .allowsHitTesting(false)
            }

            if let toast = session.toastText, !session.showMenu {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(LumaPalette.activeText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .modifier(LumaSmokedCapsuleModifier())
                        .padding(.bottom, 22)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }

            if !session.isMouseCaptured && !session.showMenu && session.isConnected {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            session.toggleMenu()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Menu")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .foregroundColor(LumaPalette.activeText.opacity(0.9))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .modifier(LumaSmokedCapsuleModifier())
                        }
                        .buttonStyle(.plain)
                        .opacity(isHoveringTopEdge ? 1 : 0.45)
                        Spacer()
                    }
                    .padding(.top, 10)
                    Spacer()
                }
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.16)) {
                        isHoveringTopEdge = hovering
                    }
                }
            }

            if session.showMenu {
                streamMenuOverlay
                    .transition(.opacity)
            }

            if let error = session.errorMessage {
                errorOverlay(message: error)
            }
        }
        .preferredColorScheme(.dark)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("LumaMacToggleStreamMenu"))) { _ in
            session.toggleMenu()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("LumaMacToggleStats"))) { _ in
            session.toggleStatsOverlay()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("LumaMacToggleFullscreen"))) { _ in
            NSApp.keyWindow?.toggleFullScreen(nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("LumaMacDisconnect"))) { _ in
            session.disconnect(quitApp: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("LumaMacQuitRemoteApp"))) { _ in
            session.disconnect(quitApp: true)
        }
    }

    private var connectingOverlay: some View {
        VStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: LumaPalette.activeText))
                .scaleEffect(1.1)
            Text(appName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(LumaPalette.textPrimary)
            Text(session.stageText)
                .font(.system(size: 13))
                .foregroundColor(LumaPalette.textSecondary)
            Button("Cancel") {
                session.disconnect(quitApp: false)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundColor(LumaPalette.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .padding(.top, 4)
        }
        .padding(28)
        .modifier(LumaSmokedGlassModifier(cornerRadius: 22))
    }

    private func errorOverlay(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 28))
                .foregroundColor(LumaPalette.quitIcon)
            Text("Stream Error")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(LumaPalette.textPrimary)
            Text(message)
                .font(.system(size: 13))
                .foregroundColor(LumaPalette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Button("Back to Library") {
                session.disconnect(quitApp: false)
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(LumaPalette.activeText)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(Capsule().fill(LumaPalette.activeFill))
            .overlay(Capsule().strokeBorder(LumaPalette.activeBorder, lineWidth: 1))
        }
        .padding(26)
        .modifier(LumaSmokedGlassModifier(cornerRadius: 22))
    }

    private var streamMenuOverlay: some View {
        ZStack {
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .onTapGesture {
                    session.showMenu = false
                }

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(appName)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(LumaPalette.textPrimary)
                        Text("\(session.config.width) × \(session.config.height) · \(session.config.frameRate) FPS · \(session.config.bitRate / 1000) Mbps")
                            .font(.system(size: 12))
                            .foregroundColor(LumaPalette.textSecondary)
                            .lumaTabularDigits()
                    }
                    Spacer()
                    Button {
                        session.showMenu = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(LumaPalette.textSecondary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }

                // Quick actions
                HStack(spacing: 8) {
                    menuActionButton(title: "Resume", icon: "play.fill", isPrimary: true) {
                        session.showMenu = false
                    }
                    menuActionButton(title: "Fullscreen", icon: "arrow.up.left.and.arrow.down.right") {
                        NSApp.keyWindow?.toggleFullScreen(nil)
                    }
                    menuActionButton(title: session.showStats ? "Hide Stats" : "Show Stats", icon: "chart.bar") {
                        session.toggleStatsOverlay()
                    }
                }

                HStack(spacing: 8) {
                    menuActionButton(title: "Disconnect", icon: "xmark.circle") {
                        session.disconnect(quitApp: false)
                    }
                    menuActionButton(title: "Quit App", icon: "stop.fill", isDestructive: true) {
                        session.disconnect(quitApp: true)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("MOUSE MODE")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundColor(LumaPalette.textTertiary)
                    LumaSegmentedBar(
                        options: [
                            SettingsPickerOption(value: true, title: "Desktop (1:1 macOS)"),
                            SettingsPickerOption(value: false, title: "Game (Captured 3D)")
                        ],
                        selection: $settingsStore.optimizeMouseForRemoteDesktop
                    )
                    Text(
                        settingsStore.optimizeMouseForRemoteDesktop
                            ? "Moves the Windows cursor 1:1 with your Mac cursor (no double acceleration)."
                            : "Locks the cursor for 360° 3D cameras and raw mouse input."
                    )
                    .font(.system(size: 11))
                    .foregroundColor(LumaPalette.textTertiary)
                }

                LumaCapsuleSlider(
                    title: "Volume",
                    systemImage: "speaker.wave.2",
                    value: $localVolume,
                    range: 0...1,
                    valueText: "\(Int((localVolume * 100).rounded()))%",
                    onChange: { newVal in
                        session.applyLiveVolume(newVal)
                    }
                )

                // Shortcuts grid
                VStack(alignment: .leading, spacing: 8) {
                    Text("SEND KEY COMBO")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundColor(LumaPalette.textTertiary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                        ForEach(shortcutStore.shortcuts) { shortcut in
                            Button {
                                session.showMenu = false
                                CommandManager.sendAutoReleaseComboCommand(cmdStrings: shortcut.keys, delay: 0.08)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(shortcut.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(LumaPalette.textPrimary)
                                        .lineLimit(1)
                                    Text(shortcut.legend)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(LumaPalette.textTertiary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LumaPalette.inactiveFill))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(LumaPalette.inactiveBorder, lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Text("Ctrl+Opt+Shift+S Menu · Ctrl+Opt+Shift+F Fullscreen · Ctrl+Opt+Shift+M Release Mouse · Ctrl+Opt+Shift+D Disconnect")
                    .font(.system(size: 10.5))
                    .foregroundColor(LumaPalette.textTertiary)
            }
            .padding(22)
            .frame(width: 470)
            .modifier(LumaSmokedGlassModifier(cornerRadius: 24))
        }
    }

    private func menuActionButton(
        title: String,
        icon: String,
        isPrimary: Bool = false,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundColor(
                isDestructive ? LumaPalette.quitConfirmText :
                    (isPrimary ? LumaPalette.activeText : LumaPalette.textPrimary.opacity(0.9))
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isDestructive ? LumaPalette.quitConfirmFill :
                            (isPrimary ? LumaPalette.activeFill : LumaPalette.inactiveFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isDestructive ? LumaPalette.quitConfirmBorder :
                            (isPrimary ? LumaPalette.activeBorder : LumaPalette.inactiveBorder),
                        lineWidth: (isPrimary || isDestructive) ? 1 : 0.5
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
