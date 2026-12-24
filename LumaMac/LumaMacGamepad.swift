//
//  LumaMacGamepad.swift
//  Luma macOS
//

import CoreHaptics
import Foundation
import GameController

final class LumaMacGamepad {
    var multiController: Bool = true
    var swapABXY: Bool = false
    var isSplashVisible: Bool = false {
        didSet {
            if oldValue && !isSplashVisible {
                suppressBSlots = Set(lastSplashB.filter { $0.value }.keys)
                lastSplashB.removeAll()
            }
        }
    }
    var isMenuVisible: Bool = false
    var onSplashDismiss: (() -> Void)?

    private var assignedControllers: [ObjectIdentifier: UInt8] = [:]
    private var controllerBySlot: [UInt8: GCController] = [:]
    private var hapticEngines: [UInt8: [CHHapticEngine]] = [:]
    private var observers: [NSObjectProtocol] = []
    private var lastSplashB: [UInt8: Bool] = [:]
    private var suppressBSlots = Set<UInt8>()
    private var isStarted = false

    deinit {
        stop()
    }

    static func connectedGamepadMask(multiController: Bool) -> Int32 {
        let count = GCController.controllers().filter { $0.extendedGamepad != nil }.count
        if count == 0 { return 0 }
        if !multiController { return 1 }
        return Int32((1 << min(count, 4)) - 1)
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        for controller in GCController.controllers() {
            attach(controller)
        }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            if let controller = note.object as? GCController {
                self?.attach(controller)
            }
        })
        observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
            if let controller = note.object as? GCController {
                self?.detach(controller)
            }
        })
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        for controller in Array(controllerBySlot.values) {
            controller.extendedGamepad?.valueChangedHandler = nil
            controller.motion?.valueChangedHandler = nil
        }
        for engines in hapticEngines.values {
            for engine in engines {
                engine.stop()
            }
        }
        hapticEngines.removeAll()
        assignedControllers.removeAll()
        controllerBySlot.removeAll()
        lastSplashB.removeAll()
        suppressBSlots.removeAll()
    }

    func rumble(controllerNumber: UInt16, lowFreq: UInt16, highFreq: UInt16) {
        let slot = UInt8(controllerNumber)
        guard let controller = controllerBySlot[slot], let haptics = controller.haptics else { return }
        let intensity = max(Float(lowFreq), Float(highFreq)) / 65535.0
        guard intensity > 0.01 else { return }
        playPulse(on: controller, slot: slot, locality: .default, intensity: intensity, duration: 0.12)
        _ = haptics
    }

    func rumbleTriggers(controllerNumber: UInt16, leftTrigger: UInt16, rightTrigger: UInt16) {
        let slot = UInt8(controllerNumber)
        guard let controller = controllerBySlot[slot] else { return }
        if leftTrigger > 0 {
            playPulse(on: controller, slot: slot, locality: .leftTrigger, intensity: Float(leftTrigger) / 65535.0, duration: 0.10)
        }
        if rightTrigger > 0 {
            playPulse(on: controller, slot: slot, locality: .rightTrigger, intensity: Float(rightTrigger) / 65535.0, duration: 0.10)
        }
    }

    func setMotionEventState(controllerNumber: UInt16, motionType: UInt8, reportRateHz: UInt16) {
        let slot = UInt8(controllerNumber)
        guard let motion = controllerBySlot[slot]?.motion else { return }
        if reportRateHz == 0 {
            motion.valueChangedHandler = nil
            return
        }
        motion.sensorsActive = true
        motion.valueChangedHandler = { [weak self] m in
            guard let self, !self.isSplashVisible, !self.isMenuVisible else { return }
            if motionType == UInt8(LI_MOTION_TYPE_GYRO) {
                LiSendControllerMotionEvent(slot, UInt8(LI_MOTION_TYPE_GYRO), Float(m.rotationRate.x), Float(m.rotationRate.y), Float(m.rotationRate.z))
            } else if motionType == UInt8(LI_MOTION_TYPE_ACCEL) {
                LiSendControllerMotionEvent(slot, UInt8(LI_MOTION_TYPE_ACCEL), Float(m.gravity.x + m.userAcceleration.x) * 9.81, Float(m.gravity.y + m.userAcceleration.y) * 9.81, Float(m.gravity.z + m.userAcceleration.z) * 9.81)
            }
        }
    }

    private func activeMask() -> Int16 {
        if controllerBySlot.isEmpty { return 0 }
        if !multiController { return 1 }
        var mask: Int16 = 0
        for slot in controllerBySlot.keys {
            mask |= Int16(1 << slot)
        }
        return mask
    }

    private func attach(_ controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        let id = ObjectIdentifier(controller)
        guard assignedControllers[id] == nil else { return }

        let slot: UInt8
        if let free = (0..<4).map({ UInt8($0) }).first(where: { controllerBySlot[$0] == nil }) {
            slot = free
        } else {
            return
        }
        assignedControllers[id] = slot
        controllerBySlot[slot] = controller

        let type: UInt8 = controller.productCategory.lowercased().contains("dualsense") || controller.productCategory.lowercased().contains("dualshock")
            ? UInt8(LI_CTYPE_PS)
            : UInt8(LI_CTYPE_XBOX)
        var capabilities: UInt16 = 0
        if controller.haptics != nil { capabilities |= UInt16(LI_CCAP_RUMBLE) }
        if controller.motion != nil { capabilities |= UInt16(LI_CCAP_GYRO | LI_CCAP_ACCEL) }
        LiSendControllerArrivalEvent(slot, UInt16(bitPattern: activeMask()), type, 0xFFFFFFFF, capabilities)

        if let battery = controller.battery {
            let state: UInt8
            switch battery.batteryState {
            case .discharging: state = UInt8(LI_BATTERY_STATE_DISCHARGING)
            case .charging: state = UInt8(LI_BATTERY_STATE_CHARGING)
            case .full: state = UInt8(LI_BATTERY_STATE_FULL)
            default: state = UInt8(LI_BATTERY_STATE_UNKNOWN)
            }
            LiSendControllerBatteryEvent(slot, state, UInt8(max(0, min(100, Int(battery.batteryLevel * 100)))))
        }

        pad.valueChangedHandler = { [weak self] gamepad, _ in
            self?.sendState(slot: slot, gamepad: gamepad)
        }
    }

    private func detach(_ controller: GCController) {
        let id = ObjectIdentifier(controller)
        guard let slot = assignedControllers.removeValue(forKey: id) else { return }
        controller.extendedGamepad?.valueChangedHandler = nil
        controller.motion?.valueChangedHandler = nil
        controllerBySlot.removeValue(forKey: slot)
        hapticEngines.removeValue(forKey: slot)?.forEach { $0.stop() }
        lastSplashB.removeValue(forKey: slot)
        suppressBSlots.remove(slot)
        LiSendMultiControllerEvent(Int16(slot), activeMask(), 0, 0, 0, 0, 0, 0, 0)
    }

    private func sendState(slot: UInt8, gamepad: GCExtendedGamepad) {
        if isSplashVisible {
            let bPressed = gamepad.buttonB.isPressed
            let wasPressed = lastSplashB[slot] ?? false
            lastSplashB[slot] = bPressed
            if bPressed && !wasPressed {
                DispatchQueue.main.async { [weak self] in
                    self?.onSplashDismiss?()
                }
            }
            return
        }

        if isMenuVisible {
            return
        }

        let bSuppressed: Bool
        if suppressBSlots.contains(slot) {
            if !gamepad.buttonB.isPressed {
                suppressBSlots.remove(slot)
                bSuppressed = false
            } else {
                bSuppressed = true
            }
        } else {
            bSuppressed = false
        }

        var flags: Int32 = 0
        if gamepad.dpad.up.isPressed { flags |= UP_FLAG }
        if gamepad.dpad.down.isPressed { flags |= DOWN_FLAG }
        if gamepad.dpad.left.isPressed { flags |= LEFT_FLAG }
        if gamepad.dpad.right.isPressed { flags |= RIGHT_FLAG }
        if gamepad.leftShoulder.isPressed { flags |= LB_FLAG }
        if gamepad.rightShoulder.isPressed { flags |= RB_FLAG }
        if gamepad.leftThumbstickButton?.isPressed == true { flags |= LS_CLK_FLAG }
        if gamepad.rightThumbstickButton?.isPressed == true { flags |= RS_CLK_FLAG }
        if gamepad.buttonMenu.isPressed { flags |= PLAY_FLAG }
        if gamepad.buttonOptions?.isPressed == true { flags |= BACK_FLAG }
        if gamepad.buttonHome?.isPressed == true { flags |= SPECIAL_FLAG }

        if swapABXY {
            if gamepad.buttonA.isPressed { flags |= B_FLAG }
            if gamepad.buttonB.isPressed && !bSuppressed { flags |= A_FLAG }
            if gamepad.buttonX.isPressed { flags |= Y_FLAG }
            if gamepad.buttonY.isPressed { flags |= X_FLAG }
        } else {
            if gamepad.buttonA.isPressed { flags |= A_FLAG }
            if gamepad.buttonB.isPressed && !bSuppressed { flags |= B_FLAG }
            if gamepad.buttonX.isPressed { flags |= X_FLAG }
            if gamepad.buttonY.isPressed { flags |= Y_FLAG }
        }

        let leftTrigger = UInt8(max(0, min(255, Int(gamepad.leftTrigger.value * 255))))
        let rightTrigger = UInt8(max(0, min(255, Int(gamepad.rightTrigger.value * 255))))
        let lx = Int16(max(-32767, min(32767, Int(gamepad.leftThumbstick.xAxis.value * 32767))))
        let ly = Int16(max(-32767, min(32767, Int(gamepad.leftThumbstick.yAxis.value * 32767))))
        let rx = Int16(max(-32767, min(32767, Int(gamepad.rightThumbstick.xAxis.value * 32767))))
        let ry = Int16(max(-32767, min(32767, Int(gamepad.rightThumbstick.yAxis.value * 32767))))

        LiSendMultiControllerEvent(
            Int16(multiController ? slot : 0),
            activeMask(),
            flags,
            leftTrigger,
            rightTrigger,
            lx, ly, rx, ry
        )
    }

    private func playPulse(on controller: GCController, slot: UInt8, locality: GCHapticsLocality, intensity: Float, duration: TimeInterval) {
        guard let engine = controller.haptics?.createEngine(withLocality: locality) else { return }
        do {
            try engine.start()
            let event = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: max(0.05, min(1.0, intensity))),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.4)
                ],
                relativeTime: 0,
                duration: duration
            )
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            hapticEngines[slot, default: []].append(engine)
            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) { [weak self, weak engine] in
                engine?.stop()
                if let engine {
                    self?.hapticEngines[slot]?.removeAll { $0 === engine }
                }
            }
        } catch {
            engine.stop()
        }
    }
}
