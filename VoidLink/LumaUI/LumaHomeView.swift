//
//  LumaHomeView.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

#if os(iOS)
@objcMembers
final class LumaHomeHostFactory: NSObject {
    @objc static func makeViewController(withMainFrame mainFrame: MainFrameViewController) -> UIViewController {
        LumaHomeContainerViewController(mainFrame: mainFrame)
    }
}

private final class LumaHomeContainerViewController: UIViewController {
    private let viewModel: LumaHomeViewModel
    private var hostingController: UIHostingController<LumaHomeView>?

    init(mainFrame: MainFrameViewController) {
        self.viewModel = LumaHomeViewModel(mainFrame: mainFrame)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .default
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .light
                ? UIColor(red: 0.906, green: 0.910, blue: 0.929, alpha: 1.0)
                : UIColor(red: 0.075, green: 0.075, blue: 0.086, alpha: 1.0)
        }

        let host = UIHostingController(rootView: LumaHomeView(viewModel: viewModel))
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        hostingController = host
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.refreshStreamSpec()
        viewModel.reloadFromMainFrame()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        viewModel.setVisible(true)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewModel.setVisible(false)
    }
}
#endif

struct LumaHomeView: View {
    @ObservedObject var viewModel: LumaHomeViewModel
    @ObservedObject private var gamepadRouter: LumaGamepadRouter
    @Environment(\.colorScheme) private var colorScheme
#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif

    private var isLightMode: Bool {
        colorScheme == .light
    }

    init(viewModel: LumaHomeViewModel) {
        self.viewModel = viewModel
        self.gamepadRouter = viewModel.gamepadRouter
    }

    private var heroArtwork: LumaPlatformImage? {
        guard let selected = viewModel.selectedApp else { return nil }
        return viewModel.boxArtImages[selected.id]
    }

    var body: some View {
        LumaFullScreenContainer { fullSize, insets in
#if os(iOS)
            let isCompact = fullSize.width < 600 || horizontalSizeClass == .compact
#else
            let isCompact = fullSize.width < 600
#endif
            let isShortHeight = fullSize.height < 500
            let symmetricSide = max(max(insets.leading, insets.trailing), isCompact ? 16 : 24)
            let safeBottom = max(insets.bottom, 12)

            ZStack {
                ambientBackdrop(size: fullSize)

                VStack(spacing: 0) {
                    topBar(isCompact: isCompact)
                        .padding(.horizontal, symmetricSide)
                        .padding(.top, max(insets.top, 12))
                        .padding(.bottom, isShortHeight ? 8 : 12)

                    stageBody(
                        isCompact: isCompact,
                        isShortHeight: isShortHeight,
                        symmetricSide: symmetricSide,
                        safeBottom: safeBottom
                    )
                }
            }
        }
        .onChange(of: gamepadRouter.focusedID) { newID in
            guard let newID, newID.hasPrefix("app.") else { return }
            let appItemID = String(newID.dropFirst(4))
            if viewModel.selectedAppID != appItemID,
               viewModel.apps.contains(where: { $0.id == appItemID }) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    viewModel.selectApp(id: appItemID)
                }
            }
        }
    }

    // MARK: - Ambient Backdrop

    private func ambientBackdrop(size: CGSize) -> some View {
        ZStack {
            if isLightMode {
                LinearGradient(
                    colors: [
                        Color(red: 236.0 / 255.0, green: 238.0 / 255.0, blue: 242.0 / 255.0),
                        Color(red: 231.0 / 255.0, green: 232.0 / 255.0, blue: 237.0 / 255.0),
                        Color(red: 226.0 / 255.0, green: 228.0 / 255.0, blue: 235.0 / 255.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                if let art = heroArtwork {
                    Image(lumaPlatformImage: art)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .blur(radius: 75)
                        .opacity(0.12)
                        .saturation(1.1)
                        .clipped()
                        .id(viewModel.selectedAppID ?? "art")
                        .transition(.opacity)
                } else {
                    RadialGradient(
                        gradient: Gradient(colors: [
                            Color(red: 43.0 / 255.0, green: 94.0 / 255.0, blue: 168.0 / 255.0).opacity(0.06),
                            Color.clear
                        ]),
                        center: .topLeading,
                        startRadius: 20,
                        endRadius: max(size.width, size.height) * 0.65
                    )
                }

                LinearGradient(
                    colors: [
                        Color(red: 235.0 / 255.0, green: 237.0 / 255.0, blue: 242.0 / 255.0).opacity(0.65),
                        Color(red: 231.0 / 255.0, green: 232.0 / 255.0, blue: 237.0 / 255.0).opacity(0.88),
                        Color(red: 226.0 / 255.0, green: 228.0 / 255.0, blue: 235.0 / 255.0).opacity(0.97)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.094, green: 0.094, blue: 0.110),
                        Color(red: 0.075, green: 0.075, blue: 0.086),
                        Color(red: 0.075, green: 0.075, blue: 0.086)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                if let art = heroArtwork {
                    Image(lumaPlatformImage: art)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .blur(radius: 75)
                        .opacity(0.26)
                        .saturation(1.18)
                        .clipped()
                        .id(viewModel.selectedAppID ?? "art")
                        .transition(.opacity)
                } else {
                    RadialGradient(
                        gradient: Gradient(colors: [
                            Color(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0).opacity(0.10),
                            Color.clear
                        ]),
                        center: .topLeading,
                        startRadius: 20,
                        endRadius: max(size.width, size.height) * 0.65
                    )
                }

                LinearGradient(
                    colors: [
                        Color(red: 0.075, green: 0.075, blue: 0.086).opacity(0.22),
                        Color(red: 0.075, green: 0.075, blue: 0.086).opacity(0.72),
                        Color(red: 0.075, green: 0.075, blue: 0.086).opacity(0.94)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: viewModel.selectedAppID)
    }

    // MARK: - Top Bar

    private func topBar(isCompact: Bool) -> some View {
        let pillFill = isLightMode ? Color.white.opacity(0.78) : Color.white.opacity(0.08)
        let pillBorder = isLightMode ? Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 36.0 / 255.0).opacity(0.11) : Color.white.opacity(0.12)

        return HStack(spacing: 12) {
            Button {
                LumaHaptics.light()
                viewModel.openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(LumaPalette.textPrimary.opacity(0.86))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(pillFill))
                    .overlay(Circle().strokeBorder(pillBorder, lineWidth: 0.5))
                    .shadow(color: isLightMode ? Color.black.opacity(0.04) : .clear, radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")

            Text("Luma")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(LumaPalette.textPrimary)

            hostSwitcherPill

            Spacer(minLength: 8)

            if let controllerName = viewModel.connectedControllerName, !isCompact {
                HStack(spacing: 6) {
                    Image(systemName: "gamecontroller")
                        .font(.system(size: 12, weight: .medium))
                    Text(controllerName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundColor(LumaPalette.textSecondary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(isLightMode ? Color.white.opacity(0.64) : Color.white.opacity(0.07)))
                .overlay(Capsule().strokeBorder(pillBorder, lineWidth: 0.5))
                .shadow(color: isLightMode ? Color.black.opacity(0.04) : .clear, radius: 2, y: 1)
            }
        }
    }

    private func statusColor(for status: LumaHostStatus) -> Color {
        switch status {
        case .onlinePaired, .onlineUnpaired: return LumaPalette.liveGreen
        case .offline, .discovering: return LumaPalette.textTertiary
        }
    }

    private var hostSwitcherPill: some View {
        let host = viewModel.activeHost
        let dotColor = statusColor(for: host?.status ?? .discovering)
        let title = host?.name ?? "Searching…"

        return Menu {
            if !viewModel.hosts.isEmpty {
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

            if let host {
                Section {
                    if host.status == .onlinePaired {
                        Button {
                            viewModel.refreshActiveHostApps()
                        } label: {
                            Label("Refresh Apps", systemImage: "arrow.clockwise")
                        }
                    } else if host.status == .onlineUnpaired {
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
                    let usbLabel = viewModel.detectedUSBCount > 0 ? "USB Tunnel (\(viewModel.detectedUSBCount))" : "USB Tunnel"
                    Label(usbLabel, systemImage: "cable.connector")
                }
#endif
                Button {
                    viewModel.openHelp()
                } label: {
                    Label("Help & About", systemImage: "questionmark.circle")
                }
            }
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(LumaPalette.textPrimary.opacity(0.92))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(LumaPalette.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(isLightMode ? Color.white.opacity(0.78) : Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(isLightMode ? Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 36.0 / 255.0).opacity(0.11) : Color.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: isLightMode ? Color.black.opacity(0.04) : .clear, radius: 2, y: 1)
        }
#if os(macOS)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
#endif
    }

    // MARK: - Stage Body

    @ViewBuilder
    private func stageBody(isCompact: Bool, isShortHeight: Bool, symmetricSide: CGFloat, safeBottom: CGFloat) -> some View {
        if let host = viewModel.activeHost {
            switch host.status {
            case .onlinePaired:
                pairedStage(host: host, isCompact: isCompact, symmetricSide: symmetricSide, safeBottom: safeBottom)
            case .onlineUnpaired:
                unpairedStage(host: host, isShortHeight: isShortHeight, symmetricSide: symmetricSide, safeBottom: safeBottom)
            case .offline:
                offlineStage(host: host, isCompact: isCompact, symmetricSide: symmetricSide, safeBottom: safeBottom)
            case .discovering:
                discoveringStage(isShortHeight: isShortHeight, symmetricSide: symmetricSide, safeBottom: safeBottom)
            }
        } else {
            discoveringStage(isShortHeight: isShortHeight, symmetricSide: symmetricSide, safeBottom: safeBottom)
        }
    }

    // MARK: - Case 1: Paired & Online

    private func pairedStage(host: LumaHostSummary, isCompact: Bool, symmetricSide: CGFloat, safeBottom: CGFloat) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                if let selected = viewModel.selectedApp {
                    heroCard(host: host, app: selected, isCompact: isCompact)
                } else if viewModel.isRefreshingApps {
                    HStack(spacing: 12) {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: isLightMode ? LumaPalette.slateTint : LumaPalette.activeText))
                        Text("Loading library from \(host.name)…")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(LumaPalette.textSecondary)
                        Spacer()
                    }
                    .padding(20)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(isLightMode ? LumaPalette.groupSurface : Color.white.opacity(0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(isLightMode ? LumaPalette.groupBorder : Color.white.opacity(0.10), lineWidth: 0.5)
                    )
                }

                if !viewModel.apps.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Text("Library")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(LumaPalette.textPrimary.opacity(0.78))
                            Text("\(viewModel.apps.count)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(LumaPalette.textTertiary)
                                .lumaTabularDigits()
                            Spacer()
                            Button {
                                LumaHaptics.light()
                                viewModel.refreshActiveHostApps()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(LumaPalette.textSecondary)
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(isLightMode ? Color.white.opacity(0.78) : Color.white.opacity(0.06)))
                                    .overlay(Circle().strokeBorder(isLightMode ? LumaPalette.inactiveBorder : Color.clear, lineWidth: 0.5))
                                    .shadow(color: isLightMode ? Color.black.opacity(0.04) : .clear, radius: 2, y: 1)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Refresh Library")
                        }

                        let columns = [GridItem(.adaptive(minimum: isCompact ? 112 : 148, maximum: 185), spacing: 12)]
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(viewModel.apps) { item in
                                posterTile(item: item, isSelected: item.id == viewModel.selectedApp?.id)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, symmetricSide)
            .padding(.top, 4)
            .padding(.bottom, safeBottom + 16)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func heroCard(host: LumaHostSummary, app: LumaAppItem, isCompact: Bool) -> some View {
        let art = viewModel.boxArtImages[app.id]
        let isRunning = app.isRunning

        return ZStack(alignment: .leading) {
            // Right-feathered box art preview or subtle geometric contour
            HStack {
                Spacer(minLength: 0)
                if let art {
                    Image(lumaPlatformImage: art)
                        .resizable()
                        .scaledToFill()
                        .frame(width: isCompact ? 190 : 300, height: isCompact ? 190 : 220)
                        .clipped()
                        .mask(
                            LinearGradient(
                                colors: [Color.clear, Color.black.opacity(0.75), Color.black],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .opacity(0.72)
                } else {
                    ZStack {
                        Circle()
                            .stroke(
                                isLightMode
                                    ? Color(red: 43.0 / 255.0, green: 94.0 / 255.0, blue: 168.0 / 255.0).opacity(0.22)
                                    : Color(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0).opacity(0.24),
                                lineWidth: 1.2
                            )
                            .frame(width: 136, height: 136)
                        Circle()
                            .stroke(
                                isLightMode
                                    ? Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 36.0 / 255.0).opacity(0.10)
                                    : Color.white.opacity(0.12),
                                lineWidth: 1
                            )
                            .frame(width: 92, height: 92)
                    }
                    .padding(.trailing, isCompact ? 14 : 36)
                    .opacity(isCompact ? 0.55 : 0.85)
                }
            }

            // Left legibility scrim
            LinearGradient(
                colors: isLightMode
                    ? [
                        Color(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0),
                        Color(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0).opacity(0.72),
                        Color(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0).opacity(0.06)
                    ]
                    : [
                        Color(red: 0.118, green: 0.118, blue: 0.133).opacity(0.92),
                        Color(red: 0.118, green: 0.118, blue: 0.133).opacity(0.52),
                        Color.clear
                    ],
                startPoint: .leading,
                endPoint: .trailing
            )

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(LumaPalette.liveGreen)
                        .frame(width: 6, height: 6)
                    Text(isRunning ? "RUNNING ON \(host.name.uppercased())" : "READY ON \(host.name.uppercased())")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundColor(isLightMode ? LumaPalette.textSecondary : LumaPalette.activeText.opacity(0.64))
                        .lineLimit(1)
                }
                .padding(.bottom, 8)

                Text(app.name)
                    .font(.system(size: isCompact ? 22 : 28, weight: .bold))
                    .foregroundColor(LumaPalette.textPrimary)
                    .lineLimit(2)
                    .padding(.bottom, 5)

                if !viewModel.streamSpecLine.isEmpty {
                    Text(viewModel.streamSpecLine)
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundColor(LumaPalette.textSecondary)
                        .lumaTabularDigits()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.bottom, 16)
                }

                HStack(spacing: 9) {
                    Button {
                        LumaHaptics.medium()
                        viewModel.launch(app)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text(isRunning ? "Resume Stream" : "Stream Now")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(LumaPalette.activeText)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(LumaPalette.activeFill))
                        .overlay(Capsule().strokeBorder(LumaPalette.activeBorder, lineWidth: isLightMode ? 0.5 : 1))
                        .shadow(
                            color: isLightMode ? Color(red: 43.0 / 255.0, green: 94.0 / 255.0, blue: 168.0 / 255.0).opacity(0.28) : .clear,
                            radius: 8,
                            y: 2
                        )
                    }
                    .buttonStyle(.plain)

                    if viewModel.runningApp != nil {
                        Button {
                            LumaHaptics.light()
                            viewModel.quitRunningApp()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                Text("Quit")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundColor(LumaPalette.quitIcon)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(isLightMode ? LumaPalette.inactiveFill : Color.white.opacity(0.07)))
                            .overlay(Capsule().strokeBorder(isLightMode ? LumaPalette.inactiveBorder : Color.white.opacity(0.13), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                    }

                    if !isCompact, let desktop = viewModel.desktopShortcutApp {
                        ghostLaunchButton(title: "Desktop") {
                            viewModel.launch(desktop)
                        }
                    }

                    if !isCompact, let steam = viewModel.steamShortcutApp {
                        ghostLaunchButton(title: "Steam") {
                            viewModel.launch(steam)
                        }
                    }
                }
            }
            .padding(isCompact ? 16 : 22)
        }
        .frame(maxWidth: .infinity, minHeight: isCompact ? 156 : 196, alignment: .leading)
        .background(LumaPalette.groupSurface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(LumaPalette.groupBorder, lineWidth: 0.5)
        )
        .shadow(color: isLightMode ? Color.black.opacity(0.06) : .clear, radius: 14, y: 4)
    }

    private func ghostLaunchButton(title: String, action: @escaping () -> Void) -> some View {
        Button {
            LumaHaptics.light()
            action()
        } label: {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(LumaPalette.textPrimary.opacity(0.84))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Capsule().fill(isLightMode ? LumaPalette.inactiveFill : Color.white.opacity(0.07)))
                .overlay(Capsule().strokeBorder(isLightMode ? LumaPalette.inactiveBorder : Color.white.opacity(0.13), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private func posterTile(item: LumaAppItem, isSelected: Bool) -> some View {
        let art = viewModel.boxArtImages[item.id]
        let isFocused = gamepadRouter.isFocused("app.\(item.id)")
        let hasArt = art != nil
        let usesLightFallback = !hasArt && isLightMode
        let slateAccent = Color(red: 43.0 / 255.0, green: 94.0 / 255.0, blue: 168.0 / 255.0)
        let inkBorder = Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 36.0 / 255.0).opacity(0.11)

        return Button {
            if isSelected {
                LumaHaptics.medium()
                viewModel.launch(item)
            } else {
                LumaHaptics.selection()
                withAnimation(.easeInOut(duration: 0.22)) {
                    viewModel.selectApp(id: item.id)
                }
            }
        } label: {
            ZStack(alignment: .bottomLeading) {
                if let art {
                    Image(lumaPlatformImage: art)
                        .resizable()
                        .scaledToFill()
                } else {
                    posterFallbackArt(for: item.name)
                }

                if !usesLightFallback {
                    LinearGradient(
                        colors: [
                            Color.clear,
                            Color.black.opacity(0.32),
                            Color.black.opacity(0.86)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(
                            usesLightFallback
                                ? LumaPalette.textPrimary
                                : Color(red: 247.0 / 255.0, green: 248.0 / 255.0, blue: 250.0 / 255.0)
                        )
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if item.isRunning {
                        Text("Running")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(
                                usesLightFallback
                                    ? LumaPalette.liveGreen
                                    : Color(red: 74.0 / 255.0, green: 222.0 / 255.0, blue: 128.0 / 255.0)
                            )
                    } else if item.hdrSupported {
                        Text("HDR")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(
                                usesLightFallback
                                    ? LumaPalette.textSecondary
                                    : Color.white.opacity(0.72)
                            )
                    }
                }
                .padding(10)

                if isSelected {
                    VStack {
                        HStack {
                            Spacer()
                            Image(systemName: "play.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 24, height: 24)
                                .background(
                                    Circle().fill(
                                        isLightMode
                                            ? slateAccent.opacity(0.94)
                                            : Color(red: 22.0 / 255.0, green: 24.0 / 255.0, blue: 30.0 / 255.0).opacity(0.78)
                                    )
                                )
                                .overlay(
                                    Circle().strokeBorder(
                                        isLightMode ? Color.clear : LumaPalette.activeBorder,
                                        lineWidth: 0.9
                                    )
                                )
                                .shadow(color: isLightMode ? Color.black.opacity(0.24) : .clear, radius: 5, y: 2)
                                .padding(8)
                        }
                        Spacer()
                    }
                }
            }
            .aspectRatio(0.75, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        (isSelected || isFocused)
                            ? (isLightMode ? slateAccent : LumaPalette.activeBorder)
                            : (isLightMode ? inkBorder : Color.white.opacity(0.11)),
                        lineWidth: (isSelected || isFocused) ? (isLightMode ? 2 : 1.5) : 0.5
                    )
            )
            .shadow(
                color: isLightMode
                    ? (isSelected ? slateAccent.opacity(0.26) : Color.black.opacity(0.08))
                    : (isSelected ? Color.black.opacity(0.45) : Color.clear),
                radius: isSelected ? (isLightMode ? 16 : 14) : (isLightMode ? 6 : 0),
                y: isSelected ? 6 : (isLightMode ? 2 : 0)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                viewModel.launch(item)
            } label: {
                Label(item.isRunning ? "Resume Stream" : "Launch", systemImage: "play.fill")
            }
            if item.isRunning {
                Button {
                    viewModel.quitRunningApp()
                } label: {
                    Label("Quit App", systemImage: "stop.fill")
                }
            }
            Button {
                viewModel.openAppContextMenu(item)
            } label: {
                Label("More Options…", systemImage: "ellipsis.circle")
            }
        }
    }

    @ViewBuilder
    private func posterFallbackArt(for name: String) -> some View {
        let isDesktop = name.localizedCaseInsensitiveContains("desktop")
        if isLightMode {
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [
                        Color(red: 249.0 / 255.0, green: 249.0 / 255.0, blue: 251.0 / 255.0),
                        Color(red: 236.0 / 255.0, green: 239.0 / 255.0, blue: 246.0 / 255.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: isDesktop ? "desktopcomputer" : "gamecontroller")
                    .font(.system(size: 26, weight: .light))
                    .foregroundColor(Color(red: 43.0 / 255.0, green: 94.0 / 255.0, blue: 168.0 / 255.0).opacity(0.42))
                    .padding(14)
            }
        } else {
            let palettes: [(Color, Color)] = [
                (Color(red: 0.135, green: 0.140, blue: 0.165), Color(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0).opacity(0.28)),
                (Color(red: 26.0 / 255.0, green: 35.0 / 255.0, blue: 50.0 / 255.0), Color(red: 126.0 / 255.0, green: 156.0 / 255.0, blue: 196.0 / 255.0).opacity(0.32)),
                (Color(red: 42.0 / 255.0, green: 28.0 / 255.0, blue: 32.0 / 255.0), Color(red: 196.0 / 255.0, green: 96.0 / 255.0, blue: 88.0 / 255.0).opacity(0.28)),
                (Color(red: 26.0 / 255.0, green: 38.0 / 255.0, blue: 40.0 / 255.0), Color(red: 88.0 / 255.0, green: 156.0 / 255.0, blue: 152.0 / 255.0).opacity(0.28)),
                (Color(red: 34.0 / 255.0, green: 36.0 / 255.0, blue: 44.0 / 255.0), Color(red: 156.0 / 255.0, green: 170.0 / 255.0, blue: 194.0 / 255.0).opacity(0.26))
            ]
            let hash = abs(name.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) })
            let choice = palettes[hash % palettes.count]

            ZStack {
                LinearGradient(
                    colors: [choice.0, Color(red: 0.098, green: 0.098, blue: 0.114)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    gradient: Gradient(colors: [choice.1, Color.clear]),
                    center: .topTrailing,
                    startRadius: 8,
                    endRadius: 150
                )
                Image(systemName: isDesktop ? "desktopcomputer" : "gamecontroller")
                    .font(.system(size: 30, weight: .light))
                    .foregroundColor(Color.white.opacity(0.22))
                    .offset(y: -14)
            }
        }
    }

    // MARK: - Case 2: Online, Unpaired

    private func unpairedStage(host: LumaHostSummary, isShortHeight: Bool, symmetricSide: CGFloat, safeBottom: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            VStack(spacing: isShortHeight ? 12 : 18) {
                VStack(spacing: isShortHeight ? 8 : 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: isShortHeight ? 15 : 18, style: .continuous)
                            .fill(LumaPalette.activeFill)
                            .frame(width: isShortHeight ? 52 : 68, height: isShortHeight ? 52 : 68)
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: isShortHeight ? 22 : 28, weight: .regular))
                            .foregroundColor(LumaPalette.activeText)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: isShortHeight ? 15 : 18, style: .continuous)
                            .strokeBorder(LumaPalette.activeBorder, lineWidth: 1)
                    )

                    HStack(spacing: 6) {
                        Circle()
                            .fill(LumaPalette.liveGreen)
                            .frame(width: 6, height: 6)
                        Text(host.isUSB ? "Online · USB" : "Online · LAN")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(LumaPalette.liveGreen)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(LumaPalette.liveGreen.opacity(0.12)))
                }

                VStack(spacing: 4) {
                    Text(host.name)
                        .font(.system(size: isShortHeight ? 20 : 24, weight: .bold))
                        .foregroundColor(LumaPalette.textPrimary)
                    if !host.address.isEmpty {
                        Text(host.address)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundColor(LumaPalette.textSecondary)
                            .lumaTabularDigits()
                    }
                }

                Text("Enter the 4-digit PIN on your PC once to unlock your game library.")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundColor(LumaPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)

                Button {
                    LumaHaptics.medium()
                    viewModel.pairActiveHost()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.open.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Pair with PIN")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(LumaPalette.activeText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, isShortHeight ? 11 : 13)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LumaPalette.activeFill))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(LumaPalette.activeBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)

                HStack(spacing: 16) {
                    Button {
                        LumaHaptics.light()
                        viewModel.openHostSettings()
                    } label: {
                        Text("Host Settings")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(LumaPalette.textSecondary)
                    }
                    .buttonStyle(.plain)

                    Text("·")
                        .foregroundColor(LumaPalette.textTertiary)

                    Button {
                        LumaHaptics.light()
                        viewModel.openHostOptions()
                    } label: {
                        Text("More Options")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(LumaPalette.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(isShortHeight ? 18 : 24)
            .frame(maxWidth: 440)
            .modifier(LumaSmokedGlassModifier(cornerRadius: 24))
            Spacer(minLength: 8)
        }
        .padding(.horizontal, symmetricSide)
        .padding(.bottom, safeBottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Case 3: Offline / Asleep

    private func offlineStage(host: LumaHostSummary, isCompact: Bool, symmetricSide: CGFloat, safeBottom: CGFloat) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 26) {
                VStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LumaPalette.inactiveFill)
                            .frame(width: 64, height: 64)
                        Image(systemName: "moon.zzz")
                            .font(.system(size: 26, weight: .regular))
                            .foregroundColor(LumaPalette.textSecondary)
                    }

                    VStack(spacing: 4) {
                        Text(host.name)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(LumaPalette.textPrimary)
                        Text(host.address.isEmpty ? "Offline" : "Offline · \(host.address)")
                            .font(.system(size: 13))
                            .foregroundColor(LumaPalette.textSecondary)
                            .lumaTabularDigits()
                    }

                    Button {
                        LumaHaptics.medium()
                        viewModel.wakeActiveHost()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Wake PC")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundColor(LumaPalette.activeText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LumaPalette.activeFill))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(LumaPalette.activeBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Button {
                        LumaHaptics.light()
                        viewModel.openHostSettings()
                    } label: {
                        Text("Host Settings")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(LumaPalette.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(24)
                .frame(maxWidth: 440)
                .modifier(LumaSmokedGlassModifier(cornerRadius: 24))

                if !viewModel.apps.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Cached Library")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(LumaPalette.textTertiary)
                        let columns = [GridItem(.adaptive(minimum: isCompact ? 112 : 148, maximum: 185), spacing: 12)]
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(viewModel.apps) { item in
                                posterTile(item: item, isSelected: false)
                                    .opacity(0.42)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                    .frame(maxWidth: 1180, alignment: .leading)
                }
            }
            .padding(.horizontal, symmetricSide)
            .padding(.top, 36)
            .padding(.bottom, safeBottom + 16)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Case 4: Discovering

    private func discoveringStage(isShortHeight: Bool, symmetricSide: CGFloat, safeBottom: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            VStack(spacing: isShortHeight ? 12 : 16) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: isLightMode ? LumaPalette.slateTint : LumaPalette.activeText))
                    .scaleEffect(1.1)

                Text("Looking for PCs on your network…")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(LumaPalette.textPrimary)
                    .multilineTextAlignment(.center)

                Text("Make sure Sunshine or Apollo is running on the same network, or add your PC by IP.")
                    .font(.system(size: 13))
                    .foregroundColor(LumaPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button {
                        LumaHaptics.light()
                        viewModel.addHost()
                    } label: {
                        Text("Add Host Manually")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(LumaPalette.activeText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LumaPalette.activeFill))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(LumaPalette.activeBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)

#if !os(macOS)
                    Button {
                        LumaHaptics.light()
                        viewModel.openUSB()
                    } label: {
                        Text("USB Tunnel")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(LumaPalette.textSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LumaPalette.inactiveFill))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(LumaPalette.inactiveBorder, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
#endif
                }
            }
            .padding(isShortHeight ? 18 : 24)
            .frame(maxWidth: 420)
            .modifier(LumaSmokedGlassModifier(cornerRadius: 24))
            Spacer(minLength: 8)
        }
        .padding(.horizontal, symmetricSide)
        .padding(.bottom, safeBottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
