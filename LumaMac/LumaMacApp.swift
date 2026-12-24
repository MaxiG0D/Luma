//
//  LumaMacApp.swift
//  Luma macOS
//

import AppKit
import SwiftUI

@main
struct LumaMacApp: SwiftUI.App {
    @StateObject private var settingsStore: LumaMacSettingsStore
    @StateObject private var coordinator: LumaMacHostCoordinator
    @StateObject private var homeViewModel: LumaHomeViewModel
    @StateObject private var shortcutStore = LumaShortcutStore.shared

    init() {
        let store = LumaMacSettingsStore.shared
        let coord = LumaMacHostCoordinator(settingsStore: store)
        #if DEBUG
        let vm = LumaHomeViewModel(mainFrame: LumaHomeFixture.active ?? coord)
        #else
        let vm = LumaHomeViewModel(mainFrame: coord)
        #endif
        _settingsStore = StateObject(wrappedValue: store)
        _coordinator = StateObject(wrappedValue: coord)
        _homeViewModel = StateObject(wrappedValue: vm)
    }

    var body: some Scene {
        WindowGroup {
            LumaMacRootView(
                settingsStore: settingsStore,
                coordinator: coordinator,
                homeViewModel: homeViewModel
            )
        }
        .defaultSize(width: 1200, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Host Manually…") {
                    coordinator.lumaAddHost()
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Refresh Apps") {
                    homeViewModel.refreshActiveHostApps()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(homeViewModel.activeHost?.status != .onlinePaired)
            }

            CommandMenu("Stream") {
                Button("Toggle Stream Menu") {
                    NotificationCenter.default.post(name: Notification.Name("LumaMacToggleStreamMenu"), object: nil)
                }
                .keyboardShortcut("s", modifiers: [.control, .option, .shift])
                .disabled(coordinator.activeStreamConfig == nil)

                Button("Toggle Mouse Capture") {
                    NotificationCenter.default.post(name: Notification.Name("LumaMacToggleMouseCapture"), object: nil)
                }
                .keyboardShortcut("m", modifiers: [.control, .option, .shift])
                .disabled(coordinator.activeStreamConfig == nil)

                Button("Toggle Stats Overlay") {
                    NotificationCenter.default.post(name: Notification.Name("LumaMacToggleStats"), object: nil)
                }
                .keyboardShortcut("o", modifiers: [.control, .option, .shift])
                .disabled(coordinator.activeStreamConfig == nil)

                Button("Toggle Fullscreen") {
                    NotificationCenter.default.post(name: Notification.Name("LumaMacToggleFullscreen"), object: nil)
                }
                .keyboardShortcut("f", modifiers: [.control, .option, .shift])
                .disabled(coordinator.activeStreamConfig == nil)

                Divider()

                Button("Disconnect") {
                    NotificationCenter.default.post(name: Notification.Name("LumaMacDisconnect"), object: nil)
                }
                .keyboardShortcut("d", modifiers: [.control, .option, .shift])
                .disabled(coordinator.activeStreamConfig == nil)

                Button("Quit Remote App") {
                    NotificationCenter.default.post(name: Notification.Name("LumaMacQuitRemoteApp"), object: nil)
                }
                .keyboardShortcut("q", modifiers: [.control, .option, .shift])
                .disabled(coordinator.activeStreamConfig == nil)

                Divider()

                Menu("Send Key Combo") {
                    ForEach(shortcutStore.shortcuts) { shortcut in
                        Button("\(shortcut.name) (\(shortcut.legend))") {
                            CommandManager.sendAutoReleaseComboCommand(cmdStrings: shortcut.keys, delay: 0.08)
                        }
                    }
                }
                .disabled(coordinator.activeStreamConfig == nil)
            }
        }

        Settings {
            LumaMacSettingsView(store: settingsStore)
                .preferredColorScheme(settingsStore.preferredColorScheme)
        }
    }
}

private struct LumaMacRootView: View {
    @ObservedObject var settingsStore: LumaMacSettingsStore
    @ObservedObject var coordinator: LumaMacHostCoordinator
    @ObservedObject var homeViewModel: LumaHomeViewModel

    @Environment(\.openSettings) private var openSettings
    @State private var streamSession: LumaMacStreamSession?

    var body: some View {
        ZStack {
            if let session = streamSession {
                LumaMacStreamContainerView(
                    session: session,
                    settingsStore: settingsStore,
                    appName: coordinator.activeStreamAppName
                )
                .transition(.opacity)
                .zIndex(1)
            } else {
                LumaHomeView(viewModel: homeViewModel)
                    .overlay(alignment: .top) {
                        if coordinator.isLocalNetworkDenied {
                            localNetworkDeniedBanner
                                .padding(.top, 12)
                                .padding(.horizontal, 20)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.easeOut(duration: 0.2), value: coordinator.isLocalNetworkDenied)
                    .onAppear {
                        homeViewModel.setVisible(true)
                        #if DEBUG
                        guard LumaHomeFixture.active == nil else { return }
                        #endif
                        coordinator.startDiscoveryIfIdle()
                    }
                    .onDisappear {
                        homeViewModel.setVisible(false)
                    }
                    .transition(.opacity)
                    .zIndex(0)
            }
        }
        .animation(.easeInOut(duration: 0.28), value: streamSession != nil)
        .navigationTitle(streamSession != nil ? coordinator.activeStreamAppName : "Luma")
        .preferredColorScheme(.dark)
        .onAppear {
            coordinator.setOpenSettingsHandler {
                openSettings()
            }
        }
        .onChange(of: coordinator.activeStreamConfig) { newConfig in
            if let newConfig {
                let launchInfo = coordinator.activeStreamLaunchInfo ?? LumaLaunchAppInfo(streamConfig: newConfig)
                let session = LumaMacStreamSession(
                    config: newConfig,
                    settingsStore: settingsStore,
                    launchInfo: launchInfo
                )
                session.onTerminate = { quitApp in
                    withAnimation(.easeInOut(duration: 0.28)) {
                        streamSession = nil
                    }
                    coordinator.streamDidEnd(quitApp: quitApp)
                }
                withAnimation(.easeInOut(duration: 0.28)) {
                    streamSession = session
                }
            } else {
                withAnimation(.easeInOut(duration: 0.28)) {
                    streamSession = nil
                }
            }
        }
        .sheet(isPresented: $coordinator.showingAddHost) {
            LumaMacAddHostSheet(coordinator: coordinator)
        }
        .sheet(item: $coordinator.pairingPrompt) { prompt in
            LumaMacPairingSheet(prompt: prompt) {
                coordinator.pairingPrompt = nil
            }
        }
        .sheet(item: $coordinator.hostSettingsTarget) { host in
            LumaMacHostSettingsSheet(host: host)
        }
        .sheet(item: $coordinator.hostOptionsTarget) { host in
            LumaMacHostOptionsSheet(host: host, coordinator: coordinator)
        }
        .alert(item: $coordinator.alertItem) { item in
            Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text("OK")))
        }
    }

    private var localNetworkDeniedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "network.slash")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(LumaPalette.quitIcon)
            Text("macOS is blocking Local Network access for Luma. Toggle Luma off and on in Privacy & Security → Local Network.")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(LumaPalette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(LumaPalette.activeText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(LumaPalette.activeFill))
            .overlay(Capsule().strokeBorder(LumaPalette.activeBorder, lineWidth: 0.75))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .modifier(LumaSmokedGlassModifier(cornerRadius: 14))
        .frame(maxWidth: 720)
    }
}
