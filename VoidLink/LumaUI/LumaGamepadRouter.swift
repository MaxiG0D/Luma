//
//  LumaGamepadRouter.swift
//  Luma
//

#if !os(tvOS)
import Foundation
import GameController
import Combine

final class LumaGamepadRouter: ObservableObject {
    @Published private(set) var isControllerConnected: Bool = false
    @Published var focusedID: String?

    var onActivate: ((String) -> Void)?
    var onStep: ((String, Int) -> Void)?
    /// Takes over up/down when the items are laid out in a grid.
    var onVerticalStep: ((Int) -> Void)?
    var onSwitchTab: ((Int) -> Void)?
    var onCancel: (() -> Void)?
    /// True while something in front of this screen should get the controller instead.
    var isBlocked: (() -> Bool)?

    /// The screen that owns the gamepad's single change handler.
    private static weak var current: LumaGamepadRouter?

    private var itemIDs: [String] = []
    private var activeController: GCController?
    private var notificationTokens: [NSObjectProtocol] = []
    private var isActive = false

    private var lastA = false
    private var lastB = false
    private var lastLB = false
    private var lastRB = false
    private var currentDirX = 0
    private var currentDirY = 0
    private var repeatTimer: Timer?
    private var repeatDirectionX = 0
    private var repeatDirectionY = 0
    private var repeatTickCount = 0

    private let stickDeadzone: Float = 0.55

    deinit {
        stop()
    }

    func updateItems(_ ids: [String], preserveFocus: Bool = true) {
        itemIDs = ids
        if preserveFocus, let focusedID, ids.contains(focusedID) {
            return
        }
        focusedID = isControllerConnected ? ids.first : nil
    }

    func start() {
        guard !isActive else { return }
        isActive = true
        registerNotifications()
        attachController(ControllerUtil.primaryGCController ?? GCController.controllers().first)
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        stopRepeatTimer()
        detachCurrentController()
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens.removeAll()
        isControllerConnected = false
    }

    func isFocused(_ id: String) -> Bool {
        isControllerConnected && focusedID == id
    }

    private func registerNotifications() {
        let center = NotificationCenter.default
        notificationTokens.append(
            center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                let controller = (note.object as? GCController) ?? ControllerUtil.primaryGCController ?? GCController.controllers().first
                self.attachController(controller)
            }
        )
        notificationTokens.append(
            center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                if let disconnected = note.object as? GCController, disconnected === self.activeController {
                    self.detachCurrentController()
                    self.attachController(ControllerUtil.primaryGCController ?? GCController.controllers().first)
                }
            }
        )
    }

    /// ControllerNavigator clears the gamepad's handlers whenever it opens, closes or resets.
    static func restoreCurrentHandler() {
        guard let current, current.isActive else { return }
        current.installHandler()
    }

    private func attachController(_ controller: GCController?) {
        detachCurrentController()
        Self.current = self
        activeController = controller
        isControllerConnected = (controller?.extendedGamepad != nil)
        if isControllerConnected && focusedID == nil {
            focusedID = itemIDs.first
        } else if !isControllerConnected {
            focusedID = nil
        }

        guard let gamepad = controller?.extendedGamepad else { return }
        lastA = gamepad.buttonA.isPressed
        lastB = gamepad.buttonB.isPressed
        lastLB = gamepad.leftShoulder.isPressed
        lastRB = gamepad.rightShoulder.isPressed
        (currentDirX, currentDirY) = direction(of: gamepad)
        installHandler()
    }

    private func installHandler() {
        activeController?.extendedGamepad?.valueChangedHandler = { [weak self] pad, _ in
            DispatchQueue.main.async {
                self?.handleGamepadUpdate(pad)
            }
        }
    }

    private func detachCurrentController() {
        // Another screen may already have taken over.
        if Self.current === self {
            activeController?.extendedGamepad?.valueChangedHandler = nil
            Self.current = nil
        }
        activeController = nil
        lastA = false
        lastB = false
        lastLB = false
        lastRB = false
        currentDirX = 0
        currentDirY = 0
        stopRepeatTimer()
    }

    private var isInputBlocked: Bool {
        #if os(iOS)
        if ControllerNavigator.radialMenuView != nil { return true }
        #endif
        return isBlocked?() ?? false
    }

    private func direction(of pad: GCExtendedGamepad) -> (x: Int, y: Int) {
        let rawX = max(-1, min(1, pad.dpad.xAxis.value + pad.leftThumbstick.xAxis.value))
        let rawY = max(-1, min(1, pad.dpad.yAxis.value + pad.leftThumbstick.yAxis.value))
        return (
            rawX > stickDeadzone ? 1 : (rawX < -stickDeadzone ? -1 : 0),
            // GCExtendedGamepad yAxis is positive UP, negative DOWN.
            rawY > stickDeadzone ? -1 : (rawY < -stickDeadzone ? 1 : 0)
        )
    }

    private func handleGamepadUpdate(_ pad: GCExtendedGamepad) {
        guard isActive else { return }
        guard !isInputBlocked else {
            // Keep track, so a button held through the change doesn't act afterwards.
            lastA = pad.buttonA.isPressed
            lastB = pad.buttonB.isPressed
            lastLB = pad.leftShoulder.isPressed
            lastRB = pad.rightShoulder.isPressed
            (currentDirX, currentDirY) = direction(of: pad)
            stopRepeatTimer()
            return
        }

        let aPressed = pad.buttonA.isPressed
        let bPressed = pad.buttonB.isPressed
        let lbPressed = pad.leftShoulder.isPressed
        let rbPressed = pad.rightShoulder.isPressed

        if aPressed && !lastA {
            if let focusedID {
                LumaHaptics.light()
                onActivate?(focusedID)
            }
        }
        if bPressed && !lastB {
            LumaHaptics.light()
            onCancel?()
        }
        if lbPressed && !lastLB {
            LumaHaptics.selection()
            onSwitchTab?(-1)
        }
        if rbPressed && !lastRB {
            LumaHaptics.selection()
            onSwitchTab?(1)
        }

        lastA = aPressed
        lastB = bPressed
        lastLB = lbPressed
        lastRB = rbPressed

        let (dirX, dirY) = direction(of: pad)
        if dirX != currentDirX || dirY != currentDirY {
            currentDirX = dirX
            currentDirY = dirY
            stopRepeatTimer()
            if dirY != 0 {
                moveFocus(by: dirY)
                startRepeatTimer(dirX: 0, dirY: dirY)
            } else if dirX != 0 {
                stepFocused(by: dirX)
                startRepeatTimer(dirX: dirX, dirY: 0)
            }
        }
    }

    private func startRepeatTimer(dirX: Int, dirY: Int) {
        repeatDirectionX = dirX
        repeatDirectionY = dirY
        repeatTickCount = 0
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.28, repeats: false) { [weak self] _ in
            guard let self, self.isActive else { return }
            self.fireRepeat()
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                self?.fireRepeat()
            }
        }
    }

    private func fireRepeat() {
        guard isActive, !isInputBlocked else {
            stopRepeatTimer()
            return
        }
        repeatTickCount += 1
        if repeatDirectionY != 0 {
            moveFocus(by: repeatDirectionY)
        } else if repeatDirectionX != 0 {
            stepFocused(by: repeatDirectionX)
        }
    }

    private func stopRepeatTimer() {
        repeatTimer?.invalidate()
        repeatTimer = nil
        repeatDirectionX = 0
        repeatDirectionY = 0
        repeatTickCount = 0
    }

    private func moveFocus(by delta: Int) {
        guard !itemIDs.isEmpty else { return }
        if let onVerticalStep {
            onVerticalStep(delta)
            return
        }
        guard let focusedID, let idx = itemIDs.firstIndex(of: focusedID) else {
            self.focusedID = itemIDs.first
            return
        }
        let next = (idx + delta + itemIDs.count) % itemIDs.count
        if next != idx {
            self.focusedID = itemIDs[next]
            LumaHaptics.selection()
        }
    }

    private func stepFocused(by delta: Int) {
        guard let focusedID else { return }
        onStep?(focusedID, delta)
    }
}
#endif
