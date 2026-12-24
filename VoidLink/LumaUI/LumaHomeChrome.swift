//
//  LumaHomeChrome.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI

/// The PC menu and settings button: window toolbar items on Mac, a floating bar elsewhere.
struct LumaHomeChrome: ViewModifier {
    @ObservedObject var viewModel: LumaHomeViewModel
    #if os(macOS)
    @ObservedObject private var transition = LumaLaunchTransition.shared
    #endif
    let sideInsets: EdgeInsets

    func body(content: Content) -> some View {
        #if os(macOS)
        content
            .toolbar {
                if transition.stage != .launching {
                    ToolbarItem(placement: .navigation) {
                        LumaHostMenu(viewModel: viewModel)
                    }
                    ToolbarSpacer(.flexible)
                    ToolbarItem(placement: .primaryAction) {
                        Button("Settings", systemImage: "gearshape", action: viewModel.openSettings)
                    }
                }
            }
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #else
        if #available(iOS 26.0, *) {
            content.safeAreaBar(edge: .top, spacing: 0) { bar }
        } else if #available(iOS 15.0, *) {
            content.safeAreaInset(edge: .top, spacing: 0) { bar }
        } else {
            VStack(spacing: 0) {
                bar
                content
            }
        }
        #endif
    }

    #if !os(macOS)
    private var bar: some View {
        HStack {
            LumaHostMenu(viewModel: viewModel)
            Spacer(minLength: 12)
            Button {
                LumaHaptics.light()
                viewModel.openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .modifier(LumaGlassModifier(shape: Circle()))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
        .padding(sideInsets)
        .padding(.vertical, 6)
    }
    #endif
}

/// Current PC with its status; holds PC switching, PC actions and host tools.
struct LumaHostMenu: View {
    @ObservedObject var viewModel: LumaHomeViewModel

    private var host: LumaHostSummary? { viewModel.activeHost }

    private var isOnline: Bool {
        host?.status == .onlinePaired || host?.status == .onlineUnpaired
    }

    var body: some View {
        Menu {
            if !viewModel.hosts.isEmpty { computers }
            if host?.status == .onlinePaired { library }
            if let host { actions(for: host) }
            general
        } label: {
            label
        }
        #if os(macOS)
        .menuIndicator(.hidden)
        #endif
        .accessibilityLabel(host?.name ?? "Searching for PCs")
        .accessibilityValue(isOnline ? "Online" : "Offline")
    }

    private var label: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isOnline ? LumaSpotlightStyle.liveDot : Color.white.opacity(0.4))
                .frame(width: 8, height: 8)
            Text(host?.name ?? "Searching…")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
        }
        #if os(macOS)
        .padding(.horizontal, 6)
        #else
        .padding(.horizontal, 16)
        .frame(height: 44)
        .modifier(LumaGlassModifier(shape: Capsule()))
        .contentShape(Capsule())
        #endif
    }

    private var computers: some View {
        Section(header: Text("Computers")) {
            ForEach(viewModel.hosts) { item in
                Button {
                    LumaHaptics.selection()
                    viewModel.selectHost(uuid: item.id)
                } label: {
                    HStack {
                        Text(item.isUSB ? "\(item.name) (USB)" : item.name)
                        if item.id == host?.id {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        }
    }

    private var library: some View {
        Section {
            if let running = viewModel.runningApp {
                Button {
                    viewModel.quitRunningApp()
                } label: {
                    Label("Quit \(running.name)", systemImage: "stop.fill")
                }
            }
            ForEach(viewModel.utilityApps) { tool in
                Button(tool.name) { viewModel.launch(tool) }
            }
            #if !os(macOS)
            // Hiding and sharing an app live in its options sheet.
            if !viewModel.utilityApps.isEmpty {
                Menu("App Options") {
                    ForEach(viewModel.utilityApps) { tool in
                        Button(tool.name) { viewModel.openAppContextMenu(tool) }
                    }
                }
            }
            #endif
            Button {
                viewModel.refreshActiveHostApps()
            } label: {
                Label("Refresh Library", systemImage: "arrow.clockwise")
            }
        }
    }

    private func actions(for host: LumaHostSummary) -> some View {
        Section {
            if host.status == .onlineUnpaired {
                Button {
                    viewModel.pairActiveHost()
                } label: {
                    Label("Pair with PIN", systemImage: "lock.open")
                }
            }
            Button {
                viewModel.wakeActiveHost()
            } label: {
                Label("Wake PC (WoL)", systemImage: "bolt")
            }
            Button {
                viewModel.openHostSettings()
            } label: {
                Label("Host Settings…", systemImage: "slider.horizontal.3")
            }
            Button {
                viewModel.openHostOptions()
            } label: {
                Label("More Host Options…", systemImage: "ellipsis.circle")
            }
        }
    }

    private var general: some View {
        Section {
            Button {
                viewModel.addHost()
            } label: {
                Label("Add Host Manually…", systemImage: "plus")
            }
            #if !os(macOS)
            Button {
                viewModel.openUSB()
            } label: {
                Label(
                    viewModel.detectedUSBCount > 0 ? "USB Tunnel (\(viewModel.detectedUSBCount))" : "USB Tunnel",
                    systemImage: "cable.connector"
                )
            }
            #endif
            Button {
                viewModel.openHelp()
            } label: {
                Label("Help & About", systemImage: "questionmark.circle")
            }
            if let controller = viewModel.connectedControllerName {
                Label(controller, systemImage: "gamecontroller")
            }
        }
    }
}

// MARK: - Shared controls

/// The one white capsule used for a screen's main action.
struct LumaPrimaryButtonStyle: ButtonStyle {
    var size: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size, weight: .semibold))
            .foregroundColor(.black)
            .padding(.horizontal, size * 1.9)
            .frame(minHeight: size * 2.8)
            .background(Capsule().fill(Color.white))
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct LumaGlassModifier<GlassShape: Shape>: ViewModifier {
    let shape: GlassShape

    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(VisualEffectBlur(style: .systemUltraThinMaterialDark).clipShape(shape))
        }
    }
}
#endif
