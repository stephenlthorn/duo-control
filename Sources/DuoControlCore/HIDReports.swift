import Foundation

/// Builds the byte packets sent to the phone over the Bluetooth HID interrupt channel.
public enum HIDReports {
    /// Bluetooth HID header: DATA message carrying an input report.
    public static let inputHeader: UInt8 = 0xA1

    public static func keyboard(_ state: KeyboardState) -> [UInt8] {
        let slots = Array((state.keys + Array(repeating: 0, count: KeyboardState.maxKeys)).prefix(KeyboardState.maxKeys))
        return [inputHeader, HIDDescriptor.keyboardReportID, state.modifiers, 0] + slots
    }

    /// Splits a movement into as many reports as needed, since each carries at most ±127 per axis.
    public static func mouse(buttons: UInt8, dx: Int, dy: Int, wheel: Int = 0) -> [[UInt8]] {
        var reports: [[UInt8]] = []
        var remaining = (dx: dx, dy: dy, wheel: wheel)
        repeat {
            let step = (dx: clamp(remaining.dx), dy: clamp(remaining.dy), wheel: clamp(remaining.wheel))
            reports.append([
                inputHeader, HIDDescriptor.mouseReportID, buttons & 0x07,
                UInt8(bitPattern: Int8(step.dx)), UInt8(bitPattern: Int8(step.dy)), UInt8(bitPattern: Int8(step.wheel)),
            ])
            remaining = (remaining.dx - step.dx, remaining.dy - step.dy, remaining.wheel - step.wheel)
        } while remaining.dx != 0 || remaining.dy != 0 || remaining.wheel != 0
        return reports
    }

    private static func clamp(_ value: Int) -> Int { max(-127, min(127, value)) }
}

/// Which keys are held right now. Value type: every change returns a new state.
public struct KeyboardState: Equatable, Sendable {
    public static let maxKeys = 6
    public let modifiers: UInt8
    public let keys: [UInt8]

    public init(modifiers: UInt8 = 0, keys: [UInt8] = []) {
        self.modifiers = modifiers
        self.keys = keys
    }

    public func pressing(_ usage: UInt8) -> KeyboardState {
        guard !keys.contains(usage), keys.count < Self.maxKeys else { return self }
        return KeyboardState(modifiers: modifiers, keys: keys + [usage])
    }

    public func releasing(_ usage: UInt8) -> KeyboardState {
        KeyboardState(modifiers: modifiers, keys: keys.filter { $0 != usage })
    }

    public func withModifiers(_ modifiers: UInt8) -> KeyboardState {
        KeyboardState(modifiers: modifiers, keys: keys)
    }
}

/// Replies to requests the phone sends on the HID control channel.
public enum HIDControl {
    public static let handshakeOK: UInt8 = 0x00
    public static let handshakeUnsupported: UInt8 = 0x03

    public enum Action: Equatable, Sendable {
        case reply([UInt8])
        case disconnect
        case ignore
    }

    public static func action(for message: [UInt8]) -> Action {
        guard let first = message.first else { return .ignore }
        switch first >> 4 {
        case 0x1: return (first & 0x0F) == 0x05 ? .disconnect : .ignore // virtual cable unplug
        case 0x4: return .reply([handshakeUnsupported])                   // GET_REPORT
        case 0x5, 0x7, 0x9: return .reply([handshakeOK])                  // SET_REPORT, SET_PROTOCOL, SET_IDLE
        case 0x6: return .reply([0xA0, 0x01])                             // GET_PROTOCOL -> report protocol
        case 0xA: return .ignore                                          // output report (keyboard LEDs)
        default: return .ignore
        }
    }
}
