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
        #if DEBUG
        if let fixture = LumaHomeFixture.active {
            fixture.onLaunch = { [weak mainFrame] in mainFrame?.lumaLaunchOrSelect($0) }
            return LumaHomeContainerViewController(host: fixture)
        }
        #endif
        return LumaHomeContainerViewController(host: mainFrame)
    }
}

private final class LumaHomeContainerViewController: UIViewController {
    private let viewModel: LumaHomeViewModel
    private var hostingController: UIHostingController<LumaHomeView>?

    init(host: LumaHostControlling) {
        self.viewModel = LumaHomeViewModel(mainFrame: host)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        viewModel.gamepadRouter.isBlocked = { [weak self] in self?.presentedViewController != nil }
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillResignActive),
            name: UIApplication.willResignActiveNotification, object: nil
        )
        // The library is lit by cover art, so it stays dark whatever the app theme is.
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = UIColor(LumaSpotlightStyle.base)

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
        if !LumaLaunchSplashHostController.isReturning { LumaLaunchTransition.shared.reset() }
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

    @objc private func appWillResignActive() {
        guard viewIfLoaded?.window != nil else { return }
        ControllerNavigator.closeRadialMenu()
    }
}
#endif

struct LumaHomeView: View {
    @ObservedObject var viewModel: LumaHomeViewModel
    #if os(macOS)
    // The Mac library is rebuilt after each stream; its art must be there from the first frame.
    @ObservedObject private var artLoader = LumaSpotlightArtLoader.shared
    #else
    @StateObject private var artLoader = LumaSpotlightArtLoader()
    #endif
    @ObservedObject private var transition = LumaLaunchTransition.shared
    #if os(macOS)
    @State private var libraryTop: CGFloat = 0
    #endif

    private var selectedArt: LumaPlatformImage? {
        viewModel.selectedApp.flatMap { viewModel.boxArtImages[$0.id] }
    }

    private var selectedHeroBackdrop: LumaPlatformImage? {
        guard let selected = viewModel.selectedApp,
              let hero = viewModel.selectedHeroBackdrop,
              hero.itemID == selected.id else {
            return nil
        }
        return hero.image
    }

    private var isSelectedArtMissing: Bool {
        viewModel.selectedApp.map { viewModel.missingArtIDs.contains($0.id) } ?? false
    }

    var body: some View {
        GeometryReader { window in
            GeometryReader { geometry in
                stage(
                    metrics: LumaLibraryMetrics(size: geometry.size, safeArea: window.safeAreaInsets),
                    isShortHeight: geometry.size.height < 500
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            #if os(macOS)
            // The toolbar leaves during a launch; the page must not move up into its place.
            .padding(.top, transition.stage == .library ? 0 : max(0, libraryTop - window.safeAreaInsets.top))
            .onAppear { libraryTop = window.safeAreaInsets.top }
            .onChange(of: window.safeAreaInsets.top) { top in
                if transition.stage == .library { libraryTop = top }
            }
            #endif
            .modifier(LumaHomeChrome(
                viewModel: viewModel,
                sideInsets: LumaLibraryMetrics(size: window.size, safeArea: window.safeAreaInsets).sideInsets
            ))
        }
        .lumaClearsForLaunch(.page)
        .background(LumaSpotlightBackdrop(
            backdrop: artLoader.backdrop,
            isConnecting: transition.stage == .launching,
            scrimAnimation: transition.stage == .launching ? LumaLaunchMotion.scrim : LumaLaunchMotion.returnBackdrop
        ))
        .environment(\.colorScheme, .dark)
        .onAppear {
            updateSpotlight()
            registerHero()
        }
        .onChange(of: viewModel.selectedApp?.id) { _ in updateSpotlight() }
        .onChange(of: selectedArt.map(ObjectIdentifier.init)) { _ in updateSpotlight() }
        .onChange(of: viewModel.selectedHeroBackdrop) { _ in updateSpotlight() }
        .onChange(of: isSelectedArtMissing) { _ in updateSpotlight() }
    }

    /// Lets a launch pick up the cover, title and backdrop exactly as they are on screen.
    private func registerHero() {
        transition.heroContent = { [weak viewModel, weak artLoader] in
            guard let viewModel, let artLoader, let app = viewModel.selectedApp,
                  viewModel.activeHost?.status == .onlinePaired else { return nil }
            return LumaLaunchHero(
                item: app,
                image: viewModel.boxArtImages[app.id],
                sharpImage: artLoader.heroCover.flatMap { $0.itemID == app.id ? $0.image : nil },
                isMissingArt: viewModel.missingArtIDs.contains(app.id),
                coverFrame: .zero,
                titleFrame: nil,
                titleSize: 0
            )
        }
        transition.currentBackdrop = { [weak artLoader] in artLoader?.backdrop }
    }

    private func updateSpotlight() {
        artLoader.show(
            viewModel.selectedApp,
            thumbnail: selectedArt,
            isMissingArt: isSelectedArtMissing,
            heroBackdrop: selectedHeroBackdrop
        )
    }

    @ViewBuilder
    private func stage(metrics: LumaLibraryMetrics, isShortHeight: Bool) -> some View {
        if let host = viewModel.activeHost {
            switch host.status {
            case .onlinePaired:
                if viewModel.apps.isEmpty && viewModel.runningApp == nil {
                    emptyStage
                        .padding(metrics.sideInsets)
                } else {
                    LumaLibraryView(viewModel: viewModel, artLoader: artLoader, metrics: metrics)
                }
            case .onlineUnpaired:
                unpairedStage(host: host, isShortHeight: isShortHeight, metrics: metrics)
            case .offline:
                offlineStage(host: host, metrics: metrics)
            case .discovering:
                discoveringStage(isShortHeight: isShortHeight, metrics: metrics)
            }
        } else {
            discoveringStage(isShortHeight: isShortHeight, metrics: metrics)
        }
    }

    // MARK: - Case 1: Paired, no apps yet

    @ViewBuilder
    private var emptyStage: some View {
        if viewModel.isRefreshingApps {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                .scaleEffect(1.2)
                .accessibilityLabel("Loading library")
        } else {
            VStack(spacing: 20) {
                Text("No apps")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(.white)
                Button {
                    LumaHaptics.light()
                    viewModel.refreshActiveHostApps()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(LumaPrimaryButtonStyle())
            }
        }
    }

    // MARK: - Case 2: Online, Unpaired

    private func unpairedStage(host: LumaHostSummary, isShortHeight: Bool, metrics: LumaLibraryMetrics) -> some View {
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
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(LumaPrimaryButtonStyle(size: 15))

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
        .padding(metrics.sideInsets)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Case 3: Offline / Asleep

    private func offlineStage(host: LumaHostSummary, metrics: LumaLibraryMetrics) -> some View {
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
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LumaPrimaryButtonStyle(size: 15))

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
                        LazyVGrid(columns: metrics.gridItems, spacing: metrics.gridSpacing) {
                            ForEach(viewModel.apps) { item in
                                LumaCoverTile(
                                    item: item,
                                    image: viewModel.boxArtImages[item.id],
                                    isMissingArt: viewModel.missingArtIDs.contains(item.id),
                                    isSelected: false
                                )
                            }
                        }
                        .opacity(0.42)
                    }
                }
            }
            .padding(metrics.sideInsets)
            .padding(.top, 36)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Case 4: Discovering

    private func discoveringStage(isShortHeight: Bool, metrics: LumaLibraryMetrics) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            VStack(spacing: isShortHeight ? 12 : 16) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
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
                    }
                    .buttonStyle(LumaPrimaryButtonStyle(size: 14))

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
                            .background(Capsule().fill(LumaPalette.inactiveFill))
                            .overlay(Capsule().strokeBorder(LumaPalette.inactiveBorder, lineWidth: 0.5))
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
        .padding(metrics.sideInsets)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
