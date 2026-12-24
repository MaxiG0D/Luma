//
//  LumaMacShims.swift
//  Luma macOS
//
//  Minimal macOS-only stubs so shared VoidLink ObjC/Swift engine files and
//  LumaUI components compile cleanly without pulling in EasyTier, USB tunnels,
//  or iOS UIKit view controllers.
//

import Foundation
import GameController

@objc(VLDiscoveryProbeResult)
@objcMembers
final class VLDiscoveryProbeResult: NSObject {
    let response: AnyObject
    let address: String
    let physical: Bool

    init(response: AnyObject, address: String, physical: Bool) {
        self.response = response
        self.address = address
        self.physical = physical
    }
}

@objc(VLDiscoveryProbeRace)
@objcMembers
final class VLDiscoveryProbeRace: NSObject {
    private struct Request {
        let physical: Bool
        let cancel: () -> Void
    }

    private let condition = NSCondition()
    private var requests: [UUID: Request] = [:]
    private var physicalResult: VLDiscoveryProbeResult?
    private var overlayResult: VLDiscoveryProbeResult?
    private var physicalFinished = false
    private var overlayFinished = false
    private var physicalDelivered = false
    private var overlayDelivered = false
    private var cancelled = false

    @objc(canProbePhysical:)
    func canProbe(physical: Bool) -> Bool {
        condition.lock(); defer { condition.unlock() }
        return !cancelled && (physical || physicalResult == nil)
    }

    @objc(addCancellation:physical:)
    func addCancellation(_ cancel: @escaping () -> Void, physical: Bool) -> UUID? {
        condition.lock()
        let token: UUID?
        if !cancelled && (physical || physicalResult == nil) {
            token = UUID()
            requests[token!] = Request(physical: physical, cancel: cancel)
        } else {
            token = nil
        }
        condition.unlock()
        if token == nil { cancel() }
        return token
    }

    func removeCancellation(_ token: UUID) {
        condition.lock()
        requests.removeValue(forKey: token)
        condition.unlock()
    }

    @objc(submitResponse:address:physical:)
    func submit(response: AnyObject, address: String, physical: Bool) {
        var toCancel: [() -> Void] = []
        condition.lock()
        if !cancelled && physicalResult == nil && (physical || overlayResult == nil) {
            let result = VLDiscoveryProbeResult(response: response, address: address, physical: physical)
            if physical {
                physicalResult = result
                let tokens = requests.filter { !$0.value.physical }.map(\.key)
                for token in tokens {
                    if let request = requests.removeValue(forKey: token) {
                        toCancel.append(request.cancel)
                    }
                }
            } else {
                overlayResult = result
            }
            condition.broadcast()
        }
        condition.unlock()
        toCancel.forEach { $0() }
    }

    @objc(finishPhysical:)
    func finish(physical: Bool) {
        condition.lock()
        if physical { physicalFinished = true } else { overlayFinished = true }
        condition.broadcast()
        condition.unlock()
    }

    func nextResult() -> VLDiscoveryProbeResult? {
        condition.lock(); defer { condition.unlock() }
        while !cancelled {
            if let result = physicalResult, !physicalDelivered {
                physicalDelivered = true
                return result
            }
            if let result = overlayResult, !overlayDelivered, physicalResult == nil {
                overlayDelivered = true
                return result
            }
            if physicalFinished && overlayFinished { return nil }
            condition.wait()
        }
        return nil
    }

    func cancel() {
        condition.lock()
        cancelled = true
        let pending = Array(requests.values)
        requests.removeAll()
        condition.broadcast()
        condition.unlock()
        pending.forEach { $0.cancel() }
    }
}

@objc(VLDiscoveryProbeGate)
final class VLDiscoveryProbeGate: NSObject {
    @objc func shouldProbeHostUUID(_ uuid: String?) -> Bool {
        false
    }

    @objc func isPhysicalOnlineForHostUUID(_ uuid: String?) -> Bool {
        false
    }

    @objc(beginProbeForHostUUID:cancellation:)
    func beginProbe(hostUUID: String?, cancellation: @escaping () -> Void) -> UUID? {
        cancellation()
        return nil
    }

    @discardableResult
    @objc func finishProbe(_ token: UUID) -> Bool {
        false
    }
}

@objc(EasyTierNetworkManager)
@objcMembers
final class EasyTierNetworkManager: NSObject {
    static let shared = EasyTierNetworkManager()

    let discoveryProbeGate = VLDiscoveryProbeGate()

    func isEasyTierAddress(_ address: String?) -> Bool { false }
    func httpsPortForAddress(_ address: String?) -> UInt16 { 0 }
    func virtualIPForAddress(_ address: String?) -> String? { nil }
    @objc(addressesForHostUUID:)
    func addresses(forHostUUID uuid: String?) -> [String] { [] }
    func beginCriticalActivity(_ name: String) -> UUID { UUID() }
    func endCriticalActivity(_ token: UUID?) {}
    func setDiscoveryActive(_ active: Bool) {}
    func setPhysicalOnline(_ online: Bool, forHostUUID uuid: String?) {}
    func setDiscoveryPaused(_ paused: Bool, forHostUUID uuid: String?) {}
    @objc(reportDiscoveryProbeForAddress:success:status:scheme:elapsedMS:)
    func reportDiscoveryProbeForAddress(_ address: String?, success: Bool, status: Int, scheme: String?, elapsedMS: Int) {}
    func prepareRTSPForAddress(_ address: String?, sessionURL: String?) -> String? { sessionURL }
    func mapPortForAddress(_ address: String?, remotePort: UInt16, tcp: Bool) -> UInt16 { remotePort }
}

@objc(USBStreamVideoChannel)
@objcMembers
final class USBStreamVideoChannel: NSObject {
    func close() {}

    @objc(requestWithLaunchToken:)
    func requestWithLaunchToken(_ request: URLRequest?) -> URLRequest? {
        nil
    }

    @objc func videoTransport() -> LI_VIDEO_TRANSPORT {
        LI_VIDEO_TRANSPORT(read: nil, context: nil)
    }
}

@objcMembers
final class HostCustomResolution: NSObject, Codable {
    let width: Int32
    let height: Int32

    var dimensions: CMVideoDimensions { CMVideoDimensions(width: width, height: height) }
    var title: String { "\(width) × \(height)" }

    init(width: Int32, height: Int32) {
        self.width = width
        self.height = height
        super.init()
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? HostCustomResolution else { return false }
        return width == other.width && height == other.height
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(width)
        hasher.combine(height)
        return hasher.finalize()
    }
}

@objc(PublicUtils)
@objcMembers
final class PublicUtils: NSObject {
    static var appDidEnterBackground: Bool = false
    static var onScreenRuntimeStats: String = ""
    static var isRunningOnMacAsiPadApp: Bool = false

    static func videoDimensions(width: Int, height: Int, alignment: Int = 1) -> CMVideoDimensions {
        guard width > 0, height > 0,
              width <= Int(Int32.max), height <= Int(Int32.max), alignment > 0 else {
            return CMVideoDimensions(width: 0, height: 0)
        }
        let alignedWidth = width / alignment * alignment
        let alignedHeight = height / alignment * alignment
        guard alignedWidth > 0, alignedHeight > 0 else {
            return CMVideoDimensions(width: 0, height: 0)
        }
        return CMVideoDimensions(width: Int32(alignedWidth), height: Int32(alignedHeight))
    }

    @objc(customResolutionsFromData:)
    static func customResolutions(from data: Data?) -> [HostCustomResolution] {
        guard let data,
              let values = try? JSONDecoder().decode([HostCustomResolution].self, from: data),
              values.allSatisfy({ $0.width > 0 && $0.height > 0 }) else {
            return []
        }
        return values
    }
}

@objc(ControllerUtil)
@objcMembers
final class ControllerUtil: NSObject {
    static var primaryGCController: GCController? {
        GCController.current ?? GCController.controllers().first
    }

    static var hasDualSenseController: Bool { false }

    static func enqueueDualSenseHapticsPCM(
        controllerNumber: UInt16,
        flags: UInt8,
        sequenceNumber: UInt32,
        presentationTimeUs: UInt64,
        frameCount: UInt16,
        pcmData: Data
    ) {}

    static func enqueueDualSenseHapticsIRV2(
        controllerNumber: UInt16,
        flags: UInt8,
        sourceSequenceNumber: UInt32,
        timestampUs: UInt64,
        sourceFrameCount: UInt16,
        leftRms: Float,
        leftPeak: Float,
        leftTransient: Float,
        leftLowRatio: Float,
        leftZeroCrossHz: Float,
        rightRms: Float,
        rightPeak: Float,
        rightTransient: Float,
        rightLowRatio: Float,
        rightZeroCrossHz: Float,
        laneCorrelation: Float
    ) {}

    static func stopAllDualSenseHaptics() {}
}

@objc(OnScreenControlsLevel)
enum OnScreenControlsLevel: Int {
    case off = 0
    case auto = 1
    case simple = 2
    case full = 3
    case custom = 4
}

@objc enum ControllerEmulation: UInt8 {
    case xbox = 0x01 // LI_CTYPE_XBOX
    case ps = 0x02 // LI_CTYPE_PS
    case psEnhancedHaptic = 0xFE
    case xboxAndPs = 0x00 // LI_CTYPE_UNKNOWN
}

struct SettingsPickerOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var isEnabled: Bool = true

    var id: Value { value }
}

enum CommandManager {
    static let keyboardButtonMappings: [String: Int16] = [
        "CTRL": 0xA2,
        "ALT": 0xA4,
        "SHIFT": 0xA0,
        "WIN": 0x5B,
        "ESC": 0x1B,
        "TAB": 0x09,
        "ENTER": 0x0D,
        "SPACE": 0x20,
        "DEL": 0x2E,
        "F1": 0x70, "F2": 0x71, "F3": 0x72, "F4": 0x73,
        "F5": 0x74, "F6": 0x75, "F7": 0x76, "F8": 0x77,
        "F9": 0x78, "F10": 0x79, "F11": 0x7A, "F12": 0x7B,
        "A": 0x41, "B": 0x42, "C": 0x43, "D": 0x44, "E": 0x45,
        "F": 0x46, "G": 0x47, "H": 0x48, "I": 0x49, "J": 0x4A,
        "K": 0x4B, "L": 0x4C, "M": 0x4D, "N": 0x4E, "O": 0x4F,
        "P": 0x50, "Q": 0x51, "R": 0x52, "S": 0x53, "T": 0x54,
        "U": 0x55, "V": 0x56, "W": 0x57, "X": 0x58, "Y": 0x59,
        "Z": 0x5A,
        "0": 0x30, "1": 0x31, "2": 0x32, "3": 0x33, "4": 0x34,
        "5": 0x35, "6": 0x36, "7": 0x37, "8": 0x38, "9": 0x39
    ]

    static func sendAutoReleaseComboCommand(cmdStrings: [String], delay: TimeInterval = 0.08) {
        var keyCodes: [Int16] = []
        var modifiers: Int8 = 0
        for raw in cmdStrings {
            let key = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard let vk = keyboardButtonMappings[key] else { continue }
            keyCodes.append(vk)
            switch key {
            case "CTRL": modifiers |= Int8(MODIFIER_CTRL)
            case "ALT": modifiers |= Int8(MODIFIER_ALT)
            case "SHIFT": modifiers |= Int8(MODIFIER_SHIFT)
            case "WIN": modifiers |= Int8(MODIFIER_META)
            default: break
            }
        }
        guard !keyCodes.isEmpty else { return }

        for vk in keyCodes {
            LiSendKeyboardEvent(Int16(bitPattern: UInt16(0x8000) | UInt16(bitPattern: vk)), Int8(KEY_ACTION_DOWN), modifiers)
        }
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + max(0.02, delay)) {
            for vk in keyCodes.reversed() {
                LiSendKeyboardEvent(Int16(bitPattern: UInt16(0x8000) | UInt16(bitPattern: vk)), Int8(KEY_ACTION_UP), 0)
            }
        }
    }
}

extension TemporaryHost: Identifiable {
    public var id: String { uuid }
}

extension String {
    var localized: String {
        NSLocalizedString(self, tableName: "Localizable", bundle: .main, value: self, comment: "")
    }
}
