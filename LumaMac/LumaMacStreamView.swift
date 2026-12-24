//
//  LumaMacStreamView.swift
//  Luma macOS
//

import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import GameController
import QuartzCore
import SwiftUI

struct LumaMacStreamView: NSViewRepresentable {
    @ObservedObject var session: LumaMacStreamSession
    @ObservedObject var settingsStore: LumaMacSettingsStore

    func makeNSView(context: Context) -> LumaMacStreamNSView {
        let view = LumaMacStreamNSView(session: session, settingsStore: settingsStore)
        return view
    }

    func updateNSView(_ nsView: LumaMacStreamNSView, context: Context) {
        nsView.syncMenuAndSettingsState()
    }

    static func dismantleNSView(_ nsView: LumaMacStreamNSView, coordinator: ()) {
        nsView.teardown()
    }
}

final class LumaMacStreamNSView: NSView {
    private let session: LumaMacStreamSession
    private let settingsStore: LumaMacSettingsStore
    private var metalView: LumaMacMetalView?
    private let eventTap = LumaMacGlobalEventTap()
    private var trackingArea: NSTrackingArea?
    private var windowObservers: [NSObjectProtocol] = []
    private var isCursorCaptured = false
    private var isCursorHidden = false
    private var userReleasedCapture = false
    private var wasCapturedBeforeMenu = false
    private var wasSplashVisible = true
    private var didStartStream = false

    private var isInputGated: Bool {
        session.showMenu || session.isSplashVisible
    }
    private var isTornDown = false
    private var lastScrollX: CGFloat = 0
    private var lastScrollY: CGFloat = 0
    private var relativeRemainderX: CGFloat = 0
    private var relativeRemainderY: CGFloat = 0
    private var desktopRemainderX: CGFloat = 0
    private var desktopRemainderY: CGFloat = 0
    private var lastRawMouseEventTime: CFTimeInterval = 0
    private var mouseObservers: [NSObjectProtocol] = []
    private var attachedGCMice: [GCMouse] = []

    init(session: LumaMacStreamSession, settingsStore: LumaMacSettingsStore) {
        self.session = session
        self.settingsStore = settingsStore
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        configureEventTap()
        registerGCMouseObservers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        teardown()
    }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeWindowObservers()

        guard let window else {
            LumaMacKeyboard.releaseAllPressedKeys()
            releasePointerCapture()
            setMouseCoalescingDisabled(false)
            eventTap.stop()
            return
        }

        registerWindowObservers(for: window)
        window.acceptsMouseMovedEvents = true
        window.makeFirstResponder(self)

        if !didStartStream {
            didStartStream = true
            let useMetal = settingsStore.renderingBackend == Int(RENDER_METAL.rawValue)
            if useMetal {
                let settings = DataManager().getSettings()!
                let mv = LumaMacMetalView(frame: bounds, framerate: Float(session.config.frameRate), settings: settings)
                mv.onFirstFrameRendered = { [weak session] in
                    session?.videoContentShown()
                }
                mv.autoresizingMask = [.width, .height]
                addSubview(mv)
                metalView = mv
                session.start(renderView: mv)
            } else {
                session.start(renderView: self)
            }
        }

        syncMenuAndSettingsState()
    }

    override func layout() {
        super.layout()
        metalView?.frame = bounds
        NotificationCenter.default.post(name: NSNotification.Name("ScreenChanged"), object: nil)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        metalView?.frame = bounds
        NotificationCenter.default.post(name: NSNotification.Name("ScreenChanged"), object: nil)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    func syncMenuAndSettingsState() {
        guard !isTornDown else { return }
        if isInputGated {
            if session.showMenu && isCursorCaptured {
                wasCapturedBeforeMenu = true
            }
            wasSplashVisible = session.isSplashVisible
            LumaMacKeyboard.releaseAllPressedKeys()
            releasePointerCapture()
            setMouseCoalescingDisabled(false)
            eventTap.stop()
            return
        }

        if wasSplashVisible {
            wasSplashVisible = false
            window?.makeFirstResponder(self)
        }

        if let window, window.isKeyWindow {
            setMouseCoalescingDisabled(true)
        } else {
            setMouseCoalescingDisabled(false)
        }

        if settingsStore.optimizeMouseForRemoteDesktop {
            wasCapturedBeforeMenu = false
            eventTap.stop()
            if isCursorCaptured {
                isCursorCaptured = false
                session.isMouseCaptured = false
                CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
            }
            resetMouseRemainders()
            if let window, window.isKeyWindow, settingsStore.localMousePointerMode != MousePointerMode.visible.rawValue {
                let pt = convert(window.mouseLocationOutsideOfEventStream, from: nil)
                setLocalCursorHidden(videoRect().contains(pt))
            } else {
                setLocalCursorHidden(false)
            }
            return
        }

        if settingsStore.captureSystemShortcuts,
           let window, window.isKeyWindow,
           LumaMacKeyboard.isAccessibilityTrusted(prompt: false),
           isCursorCaptured {
            eventTap.start()
        } else {
            eventTap.stop()
        }

        if settingsStore.localMousePointerMode == MousePointerMode.captured.rawValue {
            if wasCapturedBeforeMenu {
                wasCapturedBeforeMenu = false
                if !userReleasedCapture, let window, window.isKeyWindow, !isCursorCaptured {
                    engagePointerCapture()
                }
            } else if let window, window.isKeyWindow,
                      window.styleMask.contains(.fullScreen),
                      !userReleasedCapture,
                      !isCursorCaptured,
                      session.isConnected {
                engagePointerCapture()
            }
        } else if settingsStore.localMousePointerMode == MousePointerMode.hidden.rawValue {
            releasePointerCapture(keepHidden: true)
        } else {
            releasePointerCapture()
        }
    }

    func teardown() {
        guard !isTornDown else { return }
        isTornDown = true
        LumaMacKeyboard.releaseAllPressedKeys()
        eventTap.stop()
        releasePointerCapture()
        setMouseCoalescingDisabled(false)
        removeGCMouseObservers()
        removeWindowObservers()
        metalView?.shutdown()
        metalView?.removeFromSuperview()
        metalView = nil
    }

    // MARK: - Mouse Coalescing & Raw GCMouse

    private func setMouseCoalescingDisabled(_ disabled: Bool) {
        NSEvent.isMouseCoalescingEnabled = !disabled
    }

    private func resetMouseRemainders() {
        relativeRemainderX = 0
        relativeRemainderY = 0
        desktopRemainderX = 0
        desktopRemainderY = 0
    }

    private func registerGCMouseObservers() {
        for mouse in GCMouse.mice() {
            attachGCMouse(mouse)
        }
        let center = NotificationCenter.default
        mouseObservers.append(center.addObserver(forName: .GCMouseDidConnect, object: nil, queue: .main) { [weak self] notification in
            guard let self, !self.isTornDown, let mouse = notification.object as? GCMouse else { return }
            self.attachGCMouse(mouse)
        })
        mouseObservers.append(center.addObserver(forName: .GCMouseDidDisconnect, object: nil, queue: .main) { [weak self] notification in
            guard let self, let mouse = notification.object as? GCMouse else { return }
            self.detachGCMouse(mouse)
        })
    }

    private func attachGCMouse(_ mouse: GCMouse) {
        guard !attachedGCMice.contains(where: { $0 === mouse }) else { return }
        mouse.handlerQueue = .main
        mouse.mouseInput?.mouseMovedHandler = { [weak self] _, deltaX, deltaY in
            guard let self,
                  !self.isTornDown,
                  self.isCursorCaptured,
                  !self.isInputGated,
                  !self.settingsStore.optimizeMouseForRemoteDesktop else { return }
            self.lastRawMouseEventTime = CACurrentMediaTime()
            let scale = CGFloat(self.settingsStore.gameMouseSensitivity)
            // GCMouse reports Cartesian Y (up positive); Windows expects screen Y (down positive).
            self.relativeRemainderX += CGFloat(deltaX) * scale
            self.relativeRemainderY += CGFloat(-deltaY) * scale
            let sendX = Int(self.relativeRemainderX)
            let sendY = Int(self.relativeRemainderY)
            if sendX != 0 || sendY != 0 {
                self.relativeRemainderX -= CGFloat(sendX)
                self.relativeRemainderY -= CGFloat(sendY)
                LiSendMouseMoveEvent(Int16(clamping: sendX), Int16(clamping: sendY))
            }
        }
        attachedGCMice.append(mouse)
    }

    private func detachGCMouse(_ mouse: GCMouse) {
        mouse.mouseInput?.mouseMovedHandler = nil
        attachedGCMice.removeAll { $0 === mouse }
    }

    private func removeGCMouseObservers() {
        for observer in mouseObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        mouseObservers.removeAll()
        for mouse in attachedGCMice {
            mouse.mouseInput?.mouseMovedHandler = nil
        }
        attachedGCMice.removeAll()
    }

    // MARK: - Event Tap

    private func configureEventTap() {
        eventTap.shouldCapture = { [weak self] in
            guard let self, !self.isTornDown else { return false }
            return self.settingsStore.captureSystemShortcuts &&
                   !self.isInputGated &&
                   (self.window?.isKeyWindow == true) &&
                   self.isCursorCaptured
        }
        eventTap.swapCommandAndControl = { [weak self] in
            self?.settingsStore.swapCommandAndControl ?? false
        }
        eventTap.onReservedChord = { [weak self] chord in
            self?.handleReservedChord(chord)
        }
    }

    // MARK: - Window Observers

    private func registerWindowObservers(for window: NSWindow) {
        let center = NotificationCenter.default
        windowObservers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            LumaMacKeyboard.releaseAllPressedKeys()
            self?.releasePointerCapture()
            self?.setMouseCoalescingDisabled(false)
            self?.eventTap.stop()
        })
        windowObservers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            guard let self, !self.isTornDown else { return }
            window.makeFirstResponder(self)
            LumaMacKeyboard.syncModifiers(
                with: CGEventFlags(rawValue: UInt64(NSEvent.modifierFlags.rawValue)),
                swapCommandAndControl: self.settingsStore.swapCommandAndControl
            )
            self.syncMenuAndSettingsState()
        })
        windowObservers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            LumaMacKeyboard.releaseAllPressedKeys()
            self?.releasePointerCapture()
            self?.setMouseCoalescingDisabled(false)
            self?.eventTap.stop()
        })
        windowObservers.append(center.addObserver(forName: Notification.Name("LumaMacToggleMouseCapture"), object: nil, queue: .main) { [weak self] _ in
            self?.toggleMouseCapture()
        })
        windowObservers.append(center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { _ in
            LumaMacKeyboard.releaseAllPressedKeys()
        })
        windowObservers.append(center.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { _ in
            LumaMacKeyboard.releaseAllPressedKeys()
        })
        windowObservers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            guard let self, !self.isTornDown else { return }
            LumaMacKeyboard.releaseAllPressedKeys()
            self.userReleasedCapture = true
            self.releasePointerCapture()
            self.eventTap.stop()
        })
        windowObservers.append(center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            guard let self, !self.isTornDown else { return }
            if !self.settingsStore.optimizeMouseForRemoteDesktop &&
                self.settingsStore.localMousePointerMode == MousePointerMode.captured.rawValue &&
                !self.isInputGated &&
                !self.userReleasedCapture &&
                self.session.isConnected {
                self.engagePointerCapture()
            }
        })
    }

    private func removeWindowObservers() {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservers.removeAll()
    }

    // MARK: - Pointer Capture

    private func setLocalCursorHidden(_ hidden: Bool) {
        if hidden {
            if !isCursorHidden {
                NSCursor.hide()
                isCursorHidden = true
            }
        } else if isCursorHidden {
            NSCursor.unhide()
            isCursorHidden = false
        }
    }

    private func engagePointerCapture() {
        guard !settingsStore.optimizeMouseForRemoteDesktop, !isCursorCaptured, let window, window.isKeyWindow else { return }
        isCursorCaptured = true
        session.isMouseCaptured = true
        warpCursorToWindowCenter()
        CGAssociateMouseAndMouseCursorPosition(boolean_t(0))
        _ = CGGetLastMouseDelta()
        resetMouseRemainders()
        setMouseCoalescingDisabled(true)
        setLocalCursorHidden(true)
        if settingsStore.captureSystemShortcuts && LumaMacKeyboard.isAccessibilityTrusted(prompt: false) {
            eventTap.start()
        }
    }

    private func releasePointerCapture(keepHidden: Bool = false) {
        if isCursorCaptured {
            isCursorCaptured = false
            session.isMouseCaptured = false
            CGAssociateMouseAndMouseCursorPosition(boolean_t(1))
        }
        resetMouseRemainders()
        if isInputGated || window?.isKeyWindow != true || !NSApp.isActive {
            setMouseCoalescingDisabled(false)
        }
        setLocalCursorHidden(keepHidden)
    }

    private func toggleMouseCapture() {
        if settingsStore.optimizeMouseForRemoteDesktop {
            session.showToast("Desktop Mouse Mode · Switch to Game Mode in Menu to Capture")
            return
        }
        if isCursorCaptured {
            userReleasedCapture = true
            releasePointerCapture()
            eventTap.stop()
            session.showToast("Mouse Released")
        } else {
            userReleasedCapture = false
            engagePointerCapture()
            if isCursorCaptured {
                session.showToast("Mouse Captured · Ctrl+Opt+Shift+M to Release")
            }
        }
    }

    private func warpCursorToWindowCenter() {
        guard let window, let screen = window.screen ?? NSScreen.main else { return }
        let viewCenterInWindow = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
        let screenPoint = window.convertPoint(toScreen: viewCenterInWindow)
        // CGDisplay coordinates have origin at top-left of the primary display.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let cgPoint = CGPoint(x: screenPoint.x, y: primaryHeight - screenPoint.y)
        CGWarpMouseCursorPosition(cgPoint)
    }

    private func videoRect() -> CGRect {
        let aspect = CGFloat(max(session.config.width, 1)) / CGFloat(max(session.config.height, 1))
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        if bounds.width > bounds.height * aspect {
            let w = bounds.height * aspect
            return CGRect(x: (bounds.width - w) * 0.5, y: 0, width: w, height: bounds.height)
        } else {
            let h = bounds.width / aspect
            return CGRect(x: 0, y: (bounds.height - h) * 0.5, width: bounds.width, height: h)
        }
    }

    private func sendAbsoluteMousePosition(from event: NSEvent) {
        let rect = videoRect()
        guard rect.width > 0, rect.height > 0 else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let topLeftY = bounds.height - pt.y
        let clampedX = min(max(pt.x - rect.minX, 0), rect.width)
        let clampedY = min(max(topLeftY - rect.minY, 0), rect.height)
        let referenceScale = 32766.0 / max(rect.width, rect.height)
        let refW = Int16(clamping: Int((rect.width * referenceScale).rounded()))
        let refH = Int16(clamping: Int((rect.height * referenceScale).rounded()))
        let x = Int16(clamping: Int((clampedX * referenceScale).rounded()))
        let y = Int16(clamping: Int((clampedY * referenceScale).rounded()))
        LiSendMousePositionEvent(x, y, refW, refH)
    }

    // MARK: - Reserved Chords

    private func handleReservedChord(_ chord: LumaMacReservedChord) {
        LumaMacKeyboard.releaseAllPressedKeys()
        switch chord {
        case .disconnect:
            releasePointerCapture()
            eventTap.stop()
            session.disconnect(quitApp: false)
        case .quitApp:
            releasePointerCapture()
            eventTap.stop()
            session.disconnect(quitApp: true)
        case .toggleMenu:
            session.toggleMenu()
            syncMenuAndSettingsState()
        case .toggleStats:
            session.toggleStatsOverlay()
        case .toggleMouseCapture:
            toggleMouseCapture()
        case .toggleFullscreen:
            window?.toggleFullScreen(nil)
        }
    }

    // MARK: - Mouse Input

    override func mouseEntered(with event: NSEvent) {
        guard !isCursorCaptured,
              settingsStore.optimizeMouseForRemoteDesktop,
              !isInputGated,
              window?.isKeyWindow == true,
              settingsStore.localMousePointerMode != MousePointerMode.visible.rawValue else { return }
        let pt = convert(event.locationInWindow, from: nil)
        setLocalCursorHidden(videoRect().contains(pt))
    }

    override func mouseExited(with event: NSEvent) {
        if !isCursorCaptured {
            setLocalCursorHidden(false)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard !isInputGated else { return }
        if settingsStore.optimizeMouseForRemoteDesktop {
            let pt = convert(event.locationInWindow, from: nil)
            if settingsStore.localMousePointerMode != MousePointerMode.visible.rawValue &&
                window?.isKeyWindow == true {
                setLocalCursorHidden(videoRect().contains(pt))
            } else {
                setLocalCursorHidden(false)
            }
            sendAbsoluteMousePosition(from: event)
        } else if isCursorCaptured {
            // External physical mice send raw unaccelerated deltas via GCMouse.
            if CACurrentMediaTime() - lastRawMouseEventTime < 0.1 {
                return
            }
            let scale = CGFloat(settingsStore.gameMouseSensitivity)
            relativeRemainderX += event.deltaX * scale
            relativeRemainderY += event.deltaY * scale
            let sendX = Int(relativeRemainderX)
            let sendY = Int(relativeRemainderY)
            if sendX != 0 || sendY != 0 {
                relativeRemainderX -= CGFloat(sendX)
                relativeRemainderY -= CGFloat(sendY)
                LiSendMouseMoveEvent(Int16(clamping: sendX), Int16(clamping: sendY))
            }
        } else {
            sendAbsoluteMousePosition(from: event)
        }
    }

    override func mouseDragged(with event: NSEvent) { mouseMoved(with: event) }
    override func rightMouseDragged(with event: NSEvent) { mouseMoved(with: event) }
    override func otherMouseDragged(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard !isInputGated else { return }
        LumaMacKeyboard.syncModifiers(
            with: CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)),
            swapCommandAndControl: settingsStore.swapCommandAndControl
        )
        if !settingsStore.optimizeMouseForRemoteDesktop &&
            settingsStore.autoCaptureMouseOnClick &&
            settingsStore.localMousePointerMode == MousePointerMode.captured.rawValue &&
            !isCursorCaptured {
            sendAbsoluteMousePosition(from: event)
            userReleasedCapture = false
            engagePointerCapture()
            return
        }
        if !isCursorCaptured {
            sendAbsoluteMousePosition(from: event)
        }
        LiSendMouseButtonEvent(CChar(BUTTON_ACTION_PRESS), BUTTON_LEFT)
    }

    override func mouseUp(with event: NSEvent) {
        guard !isInputGated else { return }
        LiSendMouseButtonEvent(CChar(BUTTON_ACTION_RELEASE), BUTTON_LEFT)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard !isInputGated else { return }
        if !isCursorCaptured {
            sendAbsoluteMousePosition(from: event)
        }
        LiSendMouseButtonEvent(CChar(BUTTON_ACTION_PRESS), BUTTON_RIGHT)
    }

    override func rightMouseUp(with event: NSEvent) {
        guard !isInputGated else { return }
        LiSendMouseButtonEvent(CChar(BUTTON_ACTION_RELEASE), BUTTON_RIGHT)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard !isInputGated else { return }
        if let button = moonlightMouseButton(for: event.buttonNumber) {
            LiSendMouseButtonEvent(CChar(BUTTON_ACTION_PRESS), button)
        }
    }

    override func otherMouseUp(with event: NSEvent) {
        guard !isInputGated else { return }
        if let button = moonlightMouseButton(for: event.buttonNumber) {
            LiSendMouseButtonEvent(CChar(BUTTON_ACTION_RELEASE), button)
        }
    }

    private func moonlightMouseButton(for buttonNumber: Int) -> Int32? {
        switch buttonNumber {
        case 2: return BUTTON_MIDDLE
        case 3: return BUTTON_X1
        case 4: return BUTTON_X2
        default: return nil
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard !isInputGated else { return }
        LumaMacKeyboard.syncModifiers(
            with: CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue)),
            swapCommandAndControl: settingsStore.swapCommandAndControl
        )
        let invert: CGFloat = settingsStore.reverseMouseWheelDirection ? -1 : 1
        if event.hasPreciseScrollingDeltas {
            let dy = Int16(max(-32767, min(32767, Int((event.scrollingDeltaY * 4.0 * invert).rounded()))))
            let dx = Int16(max(-32767, min(32767, Int((event.scrollingDeltaX * 4.0 * invert).rounded()))))
            if dy != 0 { LiSendHighResScrollEvent(dy) }
            if dx != 0 { LiSendHighResHScrollEvent(-dx) }
        } else {
            lastScrollY += event.scrollingDeltaY * invert
            lastScrollX += event.scrollingDeltaX * invert
            let sy = Int8(max(-127, min(127, Int(lastScrollY))))
            let sx = Int8(max(-127, min(127, Int(lastScrollX))))
            if sy != 0 {
                LiSendScrollEvent(sy)
                lastScrollY -= CGFloat(sy)
            }
            if sx != 0 {
                LiSendHScrollEvent(-sx)
                lastScrollX -= CGFloat(sx)
            }
        }
    }

    // MARK: - Keyboard Input

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !session.showMenu, window?.isKeyWindow == true else {
            return super.performKeyEquivalent(with: event)
        }
        let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
        if let chord = LumaMacKeyboard.reservedChord(keyCode: event.keyCode, flags: flags) {
            handleReservedChord(chord)
            return true
        }
        if session.isSplashVisible {
            if event.keyCode == UInt16(kVK_Escape) {
                session.dismissSplashManually()
                return true
            }
            return super.performKeyEquivalent(with: event)
        }
        let isMacFullscreenShortcut = flags.contains(.maskControl) && flags.contains(.maskCommand) &&
            !flags.contains(.maskAlternate) && !flags.contains(.maskShift) && event.keyCode == UInt16(kVK_ANSI_F)
        if !isCursorCaptured || (isMacFullscreenShortcut && !settingsStore.captureSystemShortcuts) {
            LumaMacKeyboard.releaseAllPressedKeys()
            return super.performKeyEquivalent(with: event)
        }
        LumaMacKeyboard.sendKey(
            keyCode: event.keyCode,
            down: true,
            flags: flags,
            swapCommandAndControl: settingsStore.swapCommandAndControl
        )
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard !session.showMenu else { return }
        let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
        if let chord = LumaMacKeyboard.reservedChord(keyCode: event.keyCode, flags: flags) {
            handleReservedChord(chord)
            return
        }
        if session.isSplashVisible {
            if event.keyCode == UInt16(kVK_Escape) {
                session.dismissSplashManually()
            }
            return
        }
        LumaMacKeyboard.syncModifiers(
            with: flags,
            swapCommandAndControl: settingsStore.swapCommandAndControl
        )
        LumaMacKeyboard.sendKey(
            keyCode: event.keyCode,
            down: true,
            flags: flags,
            swapCommandAndControl: settingsStore.swapCommandAndControl
        )
    }

    override func keyUp(with event: NSEvent) {
        guard !isInputGated else { return }
        let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
        LumaMacKeyboard.sendKey(
            keyCode: event.keyCode,
            down: false,
            flags: flags,
            swapCommandAndControl: settingsStore.swapCommandAndControl
        )
    }

    override func flagsChanged(with event: NSEvent) {
        guard !isInputGated else { return }
        let flags = CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
        if let isDown = LumaMacKeyboard.modifierDownState(keyCode: event.keyCode, flags: flags) {
            LumaMacKeyboard.sendKey(
                keyCode: event.keyCode,
                down: isDown,
                flags: flags,
                swapCommandAndControl: settingsStore.swapCommandAndControl
            )
        }
    }
}
