//
//  LumaSettingsViewController.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI
import UIKit

@objcMembers
final class LumaSettingsViewController: UIViewController {
    private weak var mainFrameVC: MainFrameViewController?
    private lazy var session: SettingsSession = SettingsSession(presentingController: self)
    private let gamepadRouter = LumaGamepadRouter()
    private var hostingController: UIHostingController<LumaSettingsRootView>?
    private var didPersistOnDismiss = false

    init(mainFrameViewController: MainFrameViewController) {
        self.mainFrameVC = mainFrameViewController
        super.init(nibName: nil, bundle: nil)
        self.session.lumaMainFrameController = mainFrameViewController
        self.session.updateStreamingState(false, menuIsOpening: true)
        configurePresentationStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configurePresentationStyle() {
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let rootView = LumaSettingsRootView(
            session: session,
            gamepadRouter: gamepadRouter,
            isInStream: false,
            onDismiss: { [weak self] in
                self?.closeSettings()
            },
            onManageProfiles: { [weak self] in
                guard let self else { return }
                self.dismissAndRun { mainFrame in
                    mainFrame.openGameProfileSelector(animated: true)
                }
            },
            onEditLayout: { [weak self] in
                guard let self else { return }
                self.dismissAndRun { mainFrame in
                    LumaSettingsViewController.presentOscLayoutEditor(from: mainFrame)
                }
            }
        )

        let host = UIHostingController(rootView: rootView)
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
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        didPersistOnDismiss = false
        NotificationCenter.default.post(name: Notification.Name("LumaSettingsDrawerDidOpenNotification"), object: self)
        ControllerNavigator.closeRadialMenu()
        ControllerUtil.stopListeningPrimaryController(stopListenToRadialMenuButton: true)
        gamepadRouter.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        gamepadRouter.stop()
        if isBeingDismissed || isMovingFromParent {
            persistAndNotifyIfNeeded()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            restoreControllerDelegate()
        }
    }

    private func closeSettings() {
        persistAndNotifyIfNeeded()
        dismiss(animated: true) { [weak self] in
            self?.restoreControllerDelegate()
        }
    }

    private func dismissAndRun(_ action: @escaping (MainFrameViewController) -> Void) {
        persistAndNotifyIfNeeded()
        let mainFrame = mainFrameVC
        dismiss(animated: true) { [weak self] in
            self?.restoreControllerDelegate()
            if let mainFrame {
                action(mainFrame)
            }
        }
    }

    private func persistAndNotifyIfNeeded() {
        guard !didPersistOnDismiss else { return }
        didPersistOnDismiss = true
        session.persistSettings()
        session.applyClosingRuntimeEffects()
        NotificationCenter.default.post(name: Notification.Name("SettingsViewClosedNotification"), object: self)
    }

    private func restoreControllerDelegate() {
        guard let mainFrameVC else { return }
        if #available(iOS 13.0, *) {
            if let navTarget: ControllerUINavigationDelegate = mainFrameVC.isInAppView()
                ? mainFrameVC
                : mainFrameVC.hostCollectionVC {
                ControllerNavigator.setUINavigationDelegate(navTarget)
            }
        }
    }

    private static func presentOscLayoutEditor(from mainFrame: MainFrameViewController) {
        let storyboardName = UIDevice.current.userInterfaceIdiom == .phone ? "iPhone" : "iPad"
        let vc = UIStoryboard(name: storyboardName, bundle: nil)
            .instantiateViewController(withIdentifier: "LayoutOnScreenControlsViewController")
        guard let layoutVC = vc as? LayoutOnScreenControlsViewController else { return }
        layoutVC.loadViewIfNeeded()
        layoutVC.toolbarStackView?.isHidden = false
        layoutVC.toolbarRootView?.isHidden = false
        layoutVC.view.backgroundColor = UIColor(white: 0.55, alpha: 1.0)
        layoutVC.modalPresentationStyle = .fullScreen
        mainFrame.present(layoutVC, animated: true)
    }
}
#endif
