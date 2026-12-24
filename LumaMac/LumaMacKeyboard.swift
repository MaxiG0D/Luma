//
//  LumaMacKeyboard.swift
//  Luma macOS
//

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

enum LumaMacReservedChord {
    case disconnect
    case quitApp
    case toggleMenu
    case toggleStats
    case toggleMouseCapture
    case toggleFullscreen
}

enum LumaMacKeyboard {
    private static let stateLock = NSLock()
    private static var pressedVirtualKeys = Set<Int16>()
    private static let allModifierVirtualKeys: [Int16] = [
        0xA0, 0xA1, // Left/Right Shift
        0xA2, 0xA3, // Left/Right Ctrl
        0xA4, 0xA5, // Left/Right Alt
        0x5B, 0x5C  // Left/Right Win
    ]

    // Full macOS virtual keyCode -> Win32 VK_* map. Never asserts on unknown keys.
    private static let keyCodeMap: [UInt16: Int16] = [
        // Letters
        UInt16(kVK_ANSI_A): 0x41, UInt16(kVK_ANSI_B): 0x42, UInt16(kVK_ANSI_C): 0x43, UInt16(kVK_ANSI_D): 0x44,
        UInt16(kVK_ANSI_E): 0x45, UInt16(kVK_ANSI_F): 0x46, UInt16(kVK_ANSI_G): 0x47, UInt16(kVK_ANSI_H): 0x48,
        UInt16(kVK_ANSI_I): 0x49, UInt16(kVK_ANSI_J): 0x4A, UInt16(kVK_ANSI_K): 0x4B, UInt16(kVK_ANSI_L): 0x4C,
        UInt16(kVK_ANSI_M): 0x4D, UInt16(kVK_ANSI_N): 0x4E, UInt16(kVK_ANSI_O): 0x4F, UInt16(kVK_ANSI_P): 0x50,
        UInt16(kVK_ANSI_Q): 0x51, UInt16(kVK_ANSI_R): 0x52, UInt16(kVK_ANSI_S): 0x53, UInt16(kVK_ANSI_T): 0x54,
        UInt16(kVK_ANSI_U): 0x55, UInt16(kVK_ANSI_V): 0x56, UInt16(kVK_ANSI_W): 0x57, UInt16(kVK_ANSI_X): 0x58,
        UInt16(kVK_ANSI_Y): 0x59, UInt16(kVK_ANSI_Z): 0x5A,
        // Digits
        UInt16(kVK_ANSI_0): 0x30, UInt16(kVK_ANSI_1): 0x31, UInt16(kVK_ANSI_2): 0x32, UInt16(kVK_ANSI_3): 0x33,
        UInt16(kVK_ANSI_4): 0x34, UInt16(kVK_ANSI_5): 0x35, UInt16(kVK_ANSI_6): 0x36, UInt16(kVK_ANSI_7): 0x37,
        UInt16(kVK_ANSI_8): 0x38, UInt16(kVK_ANSI_9): 0x39,
        // Symbols & Punctuation
        UInt16(kVK_ANSI_Minus): 0xBD, UInt16(kVK_ANSI_Equal): 0xBB,
        UInt16(kVK_ANSI_LeftBracket): 0xDB, UInt16(kVK_ANSI_RightBracket): 0xDD,
        UInt16(kVK_ANSI_Backslash): 0xDC, UInt16(kVK_ANSI_Semicolon): 0xBA,
        UInt16(kVK_ANSI_Quote): 0xDE, UInt16(kVK_ANSI_Grave): 0xC0,
        UInt16(kVK_ANSI_Comma): 0xBC, UInt16(kVK_ANSI_Period): 0xBE,
        UInt16(kVK_ANSI_Slash): 0xBF,
        UInt16(kVK_ISO_Section): 0xE2,
        // Control keys
        UInt16(kVK_Return): 0x0D, UInt16(kVK_Tab): 0x09, UInt16(kVK_Space): 0x20,
        UInt16(kVK_Delete): 0x08, UInt16(kVK_ForwardDelete): 0x2E,
        UInt16(kVK_Escape): 0x1B, UInt16(kVK_CapsLock): 0x14,
        // Navigation
        UInt16(kVK_LeftArrow): 0x25, UInt16(kVK_UpArrow): 0x26,
        UInt16(kVK_RightArrow): 0x27, UInt16(kVK_DownArrow): 0x28,
        UInt16(kVK_Home): 0x24, UInt16(kVK_End): 0x23,
        UInt16(kVK_PageUp): 0x21, UInt16(kVK_PageDown): 0x22,
        UInt16(kVK_Help): 0x2D,
        // Function keys
        UInt16(kVK_F1): 0x70, UInt16(kVK_F2): 0x71, UInt16(kVK_F3): 0x72, UInt16(kVK_F4): 0x73,
        UInt16(kVK_F5): 0x74, UInt16(kVK_F6): 0x75, UInt16(kVK_F7): 0x76, UInt16(kVK_F8): 0x77,
        UInt16(kVK_F9): 0x78, UInt16(kVK_F10): 0x79, UInt16(kVK_F11): 0x7A, UInt16(kVK_F12): 0x7B,
        UInt16(kVK_F13): 0x7C, UInt16(kVK_F14): 0x7D, UInt16(kVK_F15): 0x7E, UInt16(kVK_F16): 0x7F,
        UInt16(kVK_F17): 0x80, UInt16(kVK_F18): 0x81, UInt16(kVK_F19): 0x82, UInt16(kVK_F20): 0x83,
        // Keypad
        UInt16(kVK_ANSI_Keypad0): 0x60, UInt16(kVK_ANSI_Keypad1): 0x61, UInt16(kVK_ANSI_Keypad2): 0x62,
        UInt16(kVK_ANSI_Keypad3): 0x63, UInt16(kVK_ANSI_Keypad4): 0x64, UInt16(kVK_ANSI_Keypad5): 0x65,
        UInt16(kVK_ANSI_Keypad6): 0x66, UInt16(kVK_ANSI_Keypad7): 0x67, UInt16(kVK_ANSI_Keypad8): 0x68,
        UInt16(kVK_ANSI_Keypad9): 0x69,
        UInt16(kVK_ANSI_KeypadDecimal): 0x6E, UInt16(kVK_ANSI_KeypadMultiply): 0x6A,
        UInt16(kVK_ANSI_KeypadPlus): 0x6B, UInt16(kVK_ANSI_KeypadClear): 0x90,
        UInt16(kVK_ANSI_KeypadDivide): 0x6F, UInt16(kVK_ANSI_KeypadEnter): 0x0D,
        UInt16(kVK_ANSI_KeypadMinus): 0x6D,
        // Modifiers
        UInt16(kVK_Shift): 0xA0, UInt16(kVK_RightShift): 0xA1,
        UInt16(kVK_Control): 0xA2, UInt16(kVK_RightControl): 0xA3,
        UInt16(kVK_Option): 0xA4, UInt16(kVK_RightOption): 0xA5,
        UInt16(kVK_Command): 0x5B, UInt16(kVK_RightCommand): 0x5C
    ]

    static func virtualKey(for keyCode: UInt16, swapCommandAndControl: Bool) -> Int16? {
        guard var vk = keyCodeMap[keyCode] else { return nil }
        if swapCommandAndControl {
            switch vk {
            case 0xA2: vk = 0x5B
            case 0xA3: vk = 0x5C
            case 0x5B: vk = 0xA2
            case 0x5C: vk = 0xA3
            default: break
            }
        }
        return vk
    }

    static func moonlightModifiers(from flags: CGEventFlags, swapCommandAndControl: Bool) -> Int8 {
        var mod: Int8 = 0
        if flags.contains(.maskShift) { mod |= Int8(MODIFIER_SHIFT) }
        if flags.contains(.maskAlternate) { mod |= Int8(MODIFIER_ALT) }
        let hasCtrl = flags.contains(.maskControl)
        let hasCmd = flags.contains(.maskCommand)
        if swapCommandAndControl {
            if hasCmd { mod |= Int8(MODIFIER_CTRL) }
            if hasCtrl { mod |= Int8(MODIFIER_META) }
        } else {
            if hasCtrl { mod |= Int8(MODIFIER_CTRL) }
            if hasCmd { mod |= Int8(MODIFIER_META) }
        }
        return mod
    }

    static func reservedChord(keyCode: UInt16, flags: CGEventFlags) -> LumaMacReservedChord? {
        let hasChordMods = flags.contains(.maskControl) && flags.contains(.maskAlternate) && flags.contains(.maskShift) && !flags.contains(.maskCommand)
        guard hasChordMods else { return nil }
        switch keyCode {
        case UInt16(kVK_ANSI_D): return .disconnect
        case UInt16(kVK_ANSI_Q): return .quitApp
        case UInt16(kVK_ANSI_S): return .toggleMenu
        case UInt16(kVK_ANSI_O): return .toggleStats
        case UInt16(kVK_ANSI_M): return .toggleMouseCapture
        case UInt16(kVK_ANSI_F): return .toggleFullscreen
        default: return nil
        }
    }

    static func sendKey(keyCode: UInt16, down: Bool, flags: CGEventFlags, swapCommandAndControl: Bool) {
        guard let vk = virtualKey(for: keyCode, swapCommandAndControl: swapCommandAndControl) else { return }
        let mods = moonlightModifiers(from: flags, swapCommandAndControl: swapCommandAndControl)
        stateLock.lock()
        if down {
            pressedVirtualKeys.insert(vk)
        } else {
            pressedVirtualKeys.remove(vk)
        }
        stateLock.unlock()
        LiSendKeyboardEvent(Int16(bitPattern: UInt16(0x8000) | UInt16(bitPattern: vk)), Int8(down ? KEY_ACTION_DOWN : KEY_ACTION_UP), mods)
    }

    static func releaseAllPressedKeys(includeAllModifiers: Bool = true) {
        stateLock.lock()
        var toRelease = pressedVirtualKeys
        pressedVirtualKeys.removeAll()
        stateLock.unlock()

        if includeAllModifiers {
            for vk in allModifierVirtualKeys {
                toRelease.insert(vk)
            }
        }
        for vk in toRelease {
            LiSendKeyboardEvent(Int16(bitPattern: UInt16(0x8000) | UInt16(bitPattern: vk)), Int8(KEY_ACTION_UP), 0)
        }
    }

    static func syncModifiers(with flags: CGEventFlags, swapCommandAndControl: Bool) {
        let mods = moonlightModifiers(from: flags, swapCommandAndControl: swapCommandAndControl)
        var stale: [Int16] = []

        stateLock.lock()
        if (mods & Int8(MODIFIER_SHIFT)) == 0 {
            for vk: Int16 in [0xA0, 0xA1] where pressedVirtualKeys.remove(vk) != nil { stale.append(vk) }
        }
        if (mods & Int8(MODIFIER_CTRL)) == 0 {
            for vk: Int16 in [0xA2, 0xA3] where pressedVirtualKeys.remove(vk) != nil { stale.append(vk) }
        }
        if (mods & Int8(MODIFIER_ALT)) == 0 {
            for vk: Int16 in [0xA4, 0xA5] where pressedVirtualKeys.remove(vk) != nil { stale.append(vk) }
        }
        if (mods & Int8(MODIFIER_META)) == 0 {
            for vk: Int16 in [0x5B, 0x5C] where pressedVirtualKeys.remove(vk) != nil { stale.append(vk) }
        }
        stateLock.unlock()

        for vk in stale {
            LiSendKeyboardEvent(Int16(bitPattern: UInt16(0x8000) | UInt16(bitPattern: vk)), Int8(KEY_ACTION_UP), mods)
        }
    }

    static func modifierDownState(keyCode: UInt16, flags: CGEventFlags) -> Bool? {
        let raw = flags.rawValue
        let leftShiftMask: UInt64 = 0x0002
        let rightShiftMask: UInt64 = 0x0004
        let leftCtrlMask: UInt64 = 0x0001
        let rightCtrlMask: UInt64 = 0x2000
        let leftAltMask: UInt64 = 0x0020
        let rightAltMask: UInt64 = 0x0040
        let leftCmdMask: UInt64 = 0x0008
        let rightCmdMask: UInt64 = 0x0010

        func sideState(generic: Bool, sideMask: UInt64, pairMask: UInt64) -> Bool {
            guard generic else { return false }
            if (raw & pairMask) != 0 {
                return (raw & sideMask) != 0
            }
            return true
        }

        switch keyCode {
        case UInt16(kVK_Shift):
            return sideState(generic: flags.contains(.maskShift), sideMask: leftShiftMask, pairMask: leftShiftMask | rightShiftMask)
        case UInt16(kVK_RightShift):
            return sideState(generic: flags.contains(.maskShift), sideMask: rightShiftMask, pairMask: leftShiftMask | rightShiftMask)
        case UInt16(kVK_Control):
            return sideState(generic: flags.contains(.maskControl), sideMask: leftCtrlMask, pairMask: leftCtrlMask | rightCtrlMask)
        case UInt16(kVK_RightControl):
            return sideState(generic: flags.contains(.maskControl), sideMask: rightCtrlMask, pairMask: leftCtrlMask | rightCtrlMask)
        case UInt16(kVK_Option):
            return sideState(generic: flags.contains(.maskAlternate), sideMask: leftAltMask, pairMask: leftAltMask | rightAltMask)
        case UInt16(kVK_RightOption):
            return sideState(generic: flags.contains(.maskAlternate), sideMask: rightAltMask, pairMask: leftAltMask | rightAltMask)
        case UInt16(kVK_Command):
            return sideState(generic: flags.contains(.maskCommand), sideMask: leftCmdMask, pairMask: leftCmdMask | rightCmdMask)
        case UInt16(kVK_RightCommand):
            return sideState(generic: flags.contains(.maskCommand), sideMask: rightCmdMask, pairMask: leftCmdMask | rightCmdMask)
        case UInt16(kVK_CapsLock):
            return flags.contains(.maskAlphaShift)
        default:
            return nil
        }
    }

    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }
}

/// Optional session-level CGEventTap that captures system shortcuts (Cmd+Tab, Cmd+Q, Esc, F1–F12)
/// only while the stream window is active and input capture is enabled. Requires Accessibility permission.
final class LumaMacGlobalEventTap {
    var shouldCapture: (() -> Bool)?
    var swapCommandAndControl: (() -> Bool)?
    var onReservedChord: ((LumaMacReservedChord) -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var isEnabled = false

    deinit {
        stop()
    }

    func start() {
        guard eventTap == nil, LumaMacKeyboard.isAccessibilityTrusted(prompt: false) else { return }
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let owner = Unmanaged<LumaMacGlobalEventTap>.fromOpaque(userInfo).takeUnretainedValue()
                return owner.handle(type: type, event: event)
            },
            userInfo: refcon
        ) else {
            return
        }
        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isEnabled = true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        eventTap = nil
        isEnabled = false
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if isEnabled, let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        guard shouldCapture?() == true else {
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        let swap = swapCommandAndControl?() ?? false

        if type == .keyDown, let chord = LumaMacKeyboard.reservedChord(keyCode: keyCode, flags: flags) {
            LumaMacKeyboard.releaseAllPressedKeys()
            DispatchQueue.main.async { [weak self] in
                self?.onReservedChord?(chord)
            }
            return nil
        }

        if type == .keyDown || type == .keyUp {
            LumaMacKeyboard.sendKey(keyCode: keyCode, down: type == .keyDown, flags: flags, swapCommandAndControl: swap)
            return nil
        } else if type == .flagsChanged, let isDown = LumaMacKeyboard.modifierDownState(keyCode: keyCode, flags: flags) {
            LumaMacKeyboard.sendKey(keyCode: keyCode, down: isDown, flags: flags, swapCommandAndControl: swap)
            return nil
        }

        return Unmanaged.passUnretained(event)
    }
}
