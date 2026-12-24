//
//  LumaLaunchTransition.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Every timing of the move between the library, the launch screen and live video.
enum LumaLaunchMotion {
    /// The cover and title travel without bounce.
    static let travel = Animation.spring(response: 0.5, dampingFraction: 1)
    /// The library's controls leave before the cover crosses the grid.
    static let clear = Animation.easeOut(duration: 0.18)
    static let gridDrift: CGFloat = 14
    static let scrim = Animation.easeInOut(duration: 0.6)
    /// Status, spinner and pills arrive as the cover lands.
    static let details = Animation.easeOut(duration: 0.25).delay(0.3)
    /// Without a travelling cover everything arrives together, once the library is clear.
    static let dissolveIn = Animation.easeOut(duration: 0.28).delay(0.18)
    static let pushIn = Animation.easeInOut(duration: 18)
    static let pushInScale: CGFloat = 1.03

    /// When the launch screen has fully replaced the library underneath it.
    static let coverDelay: TimeInterval = 0.24
    static let coverDelayNewArt: TimeInterval = 0.42
    static let newArtFade = Animation.easeInOut(duration: 0.36)

    static let foregroundOut = Animation.easeOut(duration: 0.24)
    static let videoDissolve = Animation.easeInOut(duration: 0.48).delay(0.08)
    static let videoDissolveDuration: TimeInterval = 0.62

    static let returnDetails = Animation.easeOut(duration: 0.14)
    static let returnBackdrop = Animation.easeInOut(duration: 0.3)
    static let returnReveal: TimeInterval = 0.3
    static let returnChrome = Animation.easeOut(duration: 0.24).delay(0.3)
    static let returnDuration: TimeInterval = 0.62

    static var reducesMotion: Bool {
        #if canImport(UIKit)
        return UIAccessibility.isReduceMotionEnabled
        #else
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }
}

/// The library's hero as it stands on screen when a launch begins.
struct LumaLaunchHero {
    var item: LumaAppItem
    var image: LumaPlatformImage?
    var sharpImage: CGImage?
    var isMissingArt: Bool
    var coverFrame: CGRect
    /// `nil` where the library shows no title.
    var titleFrame: CGRect?
    var titleSize: CGFloat
}

/// Shared by the library and the launch screen so both draw one continuous scene.
@MainActor
final class LumaLaunchTransition: ObservableObject {
    static let shared = LumaLaunchTransition()

    enum Stage {
        case library
        case launching
        case returning
    }

    @Published private(set) var stage: Stage = .library
    /// The launch screen draws the cover and title, so the library must not.
    @Published private(set) var hidesHero = false
    /// The launch screen is opaque; whatever sits behind it may show again.
    @Published private(set) var coversLibrary = false

    // Kept up to date by the library, and read only when a launch begins or returns.
    var heroCoverFrame: CGRect?
    var heroTitleFrame: CGRect?
    var heroTitleSize: CGFloat = 0
    var heroContent: (() -> LumaLaunchHero?)?
    var currentBackdrop: (() -> LumaSpotlightArtLoader.Backdrop?)?

    private init() {}

    /// The on-screen hero, if it shows this app and is mostly in view.
    func visibleHero(appID: String, hostUUID: String) -> LumaLaunchHero? {
        guard !LumaLaunchMotion.reducesMotion,
              let hero = matchingContent(appID: appID, hostUUID: hostUUID),
              hero.coverFrame.width > 0,
              hero.coverFrame.maxY > hero.coverFrame.height * 0.5 else { return nil }
        return hero
    }

    /// The backdrop already on screen, if it belongs to this app.
    func backdrop(appID: String, hostUUID: String) -> LumaSpotlightArtLoader.Backdrop? {
        guard matchingContent(appID: appID, hostUUID: hostUUID) != nil else { return nil }
        return currentBackdrop?()
    }

    private func matchingContent(appID: String, hostUUID: String) -> LumaLaunchHero? {
        guard var hero = heroContent?(),
              hero.item.appID == appID,
              hero.item.app.host?.uuid == hostUUID else { return nil }
        hero.coverFrame = heroCoverFrame ?? .zero
        hero.titleFrame = heroTitleFrame
        hero.titleSize = heroTitleSize
        return hero
    }

    func beginLaunch(heroTravels: Bool) {
        coversLibrary = false
        hidesHero = heroTravels
        stage = .launching
    }

    func launchScreenDidCover() {
        guard stage == .launching else { return }
        coversLibrary = true
    }

    func beginReturn(heroTravels: Bool) {
        coversLibrary = false
        hidesHero = heroTravels
        stage = .returning
    }

    /// Puts the library back as it was, without animating.
    func reset() {
        guard stage != .library || hidesHero || coversLibrary else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            stage = .library
            hidesHero = false
            coversLibrary = false
        }
    }
}

// MARK: - Library side

/// The library's part in a launch. The whole page fades as one, so nothing is left behind,
/// while the hero steps aside at once for the travelling copy and the grid drifts down.
struct LumaClearsForLaunch: ViewModifier {
    enum Part {
        case page
        case hero
        case grid
    }

    @ObservedObject private var transition = LumaLaunchTransition.shared
    let part: Part

    func body(content: Content) -> some View {
        let isLaunching = transition.stage == .launching
        let animation = isLaunching ? LumaLaunchMotion.clear : LumaLaunchMotion.returnChrome
        switch part {
        case .page:
            content
                .opacity(isLaunching ? 0 : 1)
                .animation(animation, value: isLaunching)
                .allowsHitTesting(transition.stage == .library)
        case .hero:
            // Instant: the page's fade around it must not animate this too.
            content
                .opacity(transition.hidesHero ? 0 : 1)
                .animation(nil, value: transition.hidesHero)
        case .grid:
            content
                .offset(y: isLaunching && !LumaLaunchMotion.reducesMotion ? LumaLaunchMotion.gridDrift : 0)
                .animation(animation, value: isLaunching)
        }
    }
}

extension View {
    func lumaClearsForLaunch(_ part: LumaClearsForLaunch.Part) -> some View {
        modifier(LumaClearsForLaunch(part: part))
    }

    /// Reports this view's frame on screen, now and whenever it moves.
    func lumaOnGlobalFrame(_ action: @escaping (CGRect) -> Void) -> some View {
        background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { action(geometry.frame(in: .global)) }
                    .onChange(of: geometry.frame(in: .global)) { action($0) }
            }
            .accessibilityHidden(true)
        )
    }
}

// MARK: - iOS navigation

#if os(iOS)
/// Pushes the stream over the library while the library is still visible, so it can clear itself.
@objcMembers
final class LumaLaunchNavigator: NSObject, UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning {
    private static var active: LumaLaunchNavigator?

    private weak var previousDelegate: UINavigationControllerDelegate?
    private let setSeeThrough: (Bool) -> Void

    private init(previousDelegate: UINavigationControllerDelegate?, setSeeThrough: @escaping (Bool) -> Void) {
        self.previousDelegate = previousDelegate
        self.setSeeThrough = setSeeThrough
    }

    /// `setSeeThrough` hides everything in the pushed screen except the launch screen, then shows it again.
    @objc(pushViewController:on:setSeeThrough:)
    static func push(
        _ viewController: UIViewController,
        on navigation: UINavigationController,
        setSeeThrough: @escaping (Bool) -> Void
    ) {
        LumaLaunchSplashHostController.finishReturnImmediately()
        let navigator = LumaLaunchNavigator(previousDelegate: navigation.delegate, setSeeThrough: setSeeThrough)
        active = navigator
        navigation.delegate = navigator
        navigation.pushViewController(viewController, animated: true)
    }

    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from fromVC: UIViewController,
        to toVC: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        operation == .push ? self : nil
    }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        // Slightly longer than the launch screen needs to become opaque.
        LumaLaunchMotion.coverDelayNewArt + 0.06
    }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let toView = context.view(forKey: .to), let toVC = context.viewController(forKey: .to) else {
            context.completeTransition(false)
            return
        }
        toView.frame = context.finalFrame(for: toVC)
        setSeeThrough(true)
        context.containerView.addSubview(toView)
        toView.layoutIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + transitionDuration(using: context)) {
            self.setSeeThrough(false)
            context.completeTransition(!context.transitionWasCancelled)
        }
    }

    func animationEnded(_ transitionCompleted: Bool) {
        guard Self.active === self else { return }
        Self.active = nil
    }

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        if navigationController.delegate === self {
            navigationController.delegate = previousDelegate
        }
    }
}
#endif
#endif
