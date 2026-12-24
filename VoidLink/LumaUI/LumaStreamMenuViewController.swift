//
//  LumaStreamMenuViewController.swift
//  Luma
//

#if !os(tvOS)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

@objcMembers
final class LumaBottomCornerPullGestureRecognizer: UIGestureRecognizer {
    @objc var excludePencilEvent: Bool = false

    private weak var trackedTouch: UITouch?
    private var startPoint: CGPoint = .zero
    private var startedOnLeftCorner: Bool = true

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard trackedTouch == nil,
              touches.count == 1,
              (event.allTouches?.count ?? 1) == 1,
              let touch = touches.first,
              let view = self.view else {
            state = .failed
            return
        }

        if excludePencilEvent && touch.type != .direct {
            state = .failed
            return
        }

        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else {
            state = .failed
            return
        }

        let point = touch.location(in: view)
        let cornerWidth = min(max(68.0, view.safeAreaInsets.left + 28.0, view.safeAreaInsets.right + 28.0), bounds.width * 0.24)
        let cornerHeight = min(max(64.0, view.safeAreaInsets.bottom + 40.0), bounds.height * 0.24)

        let inBottomBand = point.y >= bounds.height - cornerHeight
        let inLeftCorner = point.x <= cornerWidth
        let inRightCorner = point.x >= bounds.width - cornerWidth

        guard inBottomBand && (inLeftCorner || inRightCorner) else {
            state = .failed
            return
        }

        trackedTouch = touch
        startPoint = point
        startedOnLeftCorner = inLeftCorner
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch else { return }
        if (event.allTouches?.count ?? 1) > 1 {
            self.trackedTouch = nil
            state = .failed
            return
        }
        guard touches.contains(trackedTouch), let view = self.view else { return }

        let current = trackedTouch.location(in: view)
        let rise = startPoint.y - current.y
        let inward = startedOnLeftCorner ? (current.x - startPoint.x) : (startPoint.x - current.x)

        if rise < -16.0 || inward < -24.0 {
            self.trackedTouch = nil
            state = .failed
            return
        }

        let distanceThreshold = min(max(min(view.bounds.width, view.bounds.height) * 0.10, 44.0), 68.0)
        if !OnScreenWidgetView.deferSlideGestureDueToAutoDockRestore &&
            rise >= 30.0 &&
            inward >= -12.0 &&
            hypot(max(0.0, inward), rise) >= distanceThreshold {
            LumaHaptics.light()
            self.trackedTouch = nil
            state = .ended
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible {
            state = .failed
        }
        trackedTouch = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible {
            state = .failed
        }
        trackedTouch = nil
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
        startPoint = .zero
    }
}

final class LumaStreamMenuHostBridge: ObservableObject {
    @Published var hostDismissCount = 0
}

@objcMembers
final class LumaStreamMenuViewController: UIViewController {
    private weak var streamVC: StreamFrameViewController?
    private lazy var session: SettingsSession = SettingsSession(presentingController: self)
    private let gamepadRouter = LumaGamepadRouter()
    private let hostBridge = LumaStreamMenuHostBridge()
    private var initialOnScreenControlsValue: Int = 0
    private var didFinishDismiss = false

    init(streamFrameViewController: StreamFrameViewController) {
        self.streamVC = streamFrameViewController
        super.init(nibName: nil, bundle: nil)
        self.session.lumaMainFrameController = streamFrameViewController.mainFrameViewcontroller
        self.session.updateStreamingState(true, menuIsOpening: true)
        self.initialOnScreenControlsValue = self.session.itemRegistry.onScreenWidget.value
        modalPresentationStyle = .overFullScreen
        overrideUserInterfaceStyle = .dark
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        let config = streamVC?.streamConfig
        let initialAppName = config?.appName?.isEmpty == false ? (config?.appName ?? "Streaming") : "Streaming"
        let initialWidth = Int(config?.width ?? 0)
        let initialHeight = Int(config?.height ?? 0)
        let initialFPS = Int(config?.frameRate ?? 0)
        let initialHDR = config?.enableHdr ?? false

        let rootView = LumaStreamMenuView(
            session: session,
            gamepadRouter: gamepadRouter,
            hostBridge: hostBridge,
            appName: initialAppName,
            streamWidth: initialWidth,
            streamHeight: initialHeight,
            streamFPS: initialFPS,
            isHDR: initialHDR,
            onResume: { [weak self] in
                self?.dismissMenu(applyChanges: true, postAction: nil)
            },
            onDisconnect: { [weak self] in
                self?.dismissMenu(applyChanges: false, resumeController: false) { stream in
                    stream.disconnectRemoteSession()
                }
            },
            onQuitApp: { [weak self] in
                self?.dismissMenu(applyChanges: false, resumeController: false) { stream in
                    stream.disconnectAndQuitApp()
                }
            },
            onOpenKeyboard: { [weak self] in
                self?.dismissMenu(applyChanges: true, resumeController: true) { stream in
                    stream.bringUpSoftKeyboard()
                }
            },
            onOpenProfiles: { [weak self] in
                self?.dismissMenu(applyChanges: true, resumeController: false) { stream in
                    stream.openWidgetProfileTable(withPickProfile: false)
                }
            },
            onEditLayout: { [weak self] in
                self?.dismissMenu(applyChanges: true, resumeController: false) { stream in
                    stream.openWidgetLayoutTool()
                }
            },
            onEnterPip: { [weak self] in
                self?.dismissMenu(applyChanges: true, resumeController: true) { stream in
                    stream.enterPip()
                }
            },
            onToggleControllerMouse: { [weak self] in
                let enabled = ControllerNavigator.toggleControllerMouseFromLuma()
                self?.dismissMenu(applyChanges: true, resumeController: true) { stream in
                    stream.updateTransientHUDText(
                        enabled ? "Controller Mouse Enabled" : "Controller Mouse Disabled",
                        position: .center,
                        duration: 1.5
                    )
                }
            },
            onSendKeyCombo: { combo in
                CommandManager.shared.sendAutoReleaseComboCommand(cmdStrings: combo, delay: 0.08)
            }
        )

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
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        didFinishDismiss = false
        streamVC?.mainFrameViewcontroller?.settingsExpandedInStreamView = true
        streamVC?.setUserInteractionEnabledForStreamView(false)
        ControllerUtil.stopListeningPrimaryController(stopListenToRadialMenuButton: true)
        gamepadRouter.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        gamepadRouter.stop()
    }

    func dismissFromHost() {
        guard !didFinishDismiss else { return }
        if isViewLoaded {
            hostBridge.hostDismissCount += 1
        } else {
            dismissMenu(applyChanges: true, postAction: nil)
        }
    }

    private func dismissMenu(
        applyChanges: Bool,
        resumeController: Bool = true,
        postAction: ((StreamFrameViewController) -> Void)?
    ) {
        guard !didFinishDismiss else { return }
        didFinishDismiss = true
        gamepadRouter.stop()

        let oscToggled = session.itemRegistry.onScreenWidget.value != initialOnScreenControlsValue
        let oscEnabledNow = session.itemRegistry.onScreenWidget.value == OnScreenControlsLevel.custom.rawValue
        if applyChanges {
            session.persistSettings()
            session.applyClosingRuntimeEffects()
        }

        let stream = streamVC
        stream?.mainFrameViewcontroller?.settingsExpandedInStreamView = false
        stream?.setUserInteractionEnabledForStreamView(true)

        dismiss(animated: false) {
            if let stream {
                if applyChanges {
                    stream.reConfigStreamViewRealtimeAndReloadSettings(true, reloadOnscreenWidgets: oscToggled && oscEnabledNow)
                }
                if resumeController {
                    stream.reinitiatePrimaryControllerForLuma()
                }
                postAction?(stream)
            }
        }
    }
}
#endif
