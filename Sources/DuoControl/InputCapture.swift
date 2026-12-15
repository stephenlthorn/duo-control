import AppKit
import CoreGraphics
import DuoControlCore

// Private WindowServer calls that let a background app hide the pointer.
@_silgen_name("_CGSDefaultConnection") private func CGSDefaultConnection() -> Int32
@_silgen_name("CGSSetConnectionProperty")
private func CGSSetConnectionProperty(_ connection: Int32, _ target: Int32, _ key: CFString, _ value: CFTypeRef) -> Int32

/// Watches the Mac's mouse and keyboard, and redirects them to the phone after the pointer crosses the chosen edge.
final class InputCapture {
    var send: ([UInt8]) -> Void = { _ in }
    var canCross: () -> Bool = { false }
    var onModeChange: ((EdgeTracker.Mode) -> Void)?
    var sensitivity: Double = 1.0

    private(set) var tracker: EdgeTracker
    private var tap: CFMachPort?
    private var keyboard = KeyboardState()
    private var buttons: UInt8 = 0
    private var savedPointer = CGPoint.zero
    private var scrollRemainder = 0.0
    private var moveRemainder = (x: 0.0, y: 0.0)

    private static let toggleKeyCode = 2 // D, with control + option + command
    private static let toggleFlags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]

    init(edge: Edge) {
        tracker = EdgeTracker(edge: edge)
    }

    var isRemote: Bool { tracker.mode == .remote }

    func setEdge(_ edge: Edge) {
        if isRemote { leaveRemote() }
        tracker = EdgeTracker(edge: edge)
    }

    /// Returns false when macOS has not granted Accessibility permission yet.
    func start() -> Bool {
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
            .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged, .scrollWheel,
            .keyDown, .keyUp, .flagsChanged,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let capture = Unmanaged<InputCapture>.fromOpaque(refcon).takeUnretainedValue()
            return capture.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func toggle() {
        if isRemote { leaveRemote() } else if canCross() { enterRemote(from: CGEvent(source: nil)?.location ?? .zero) }
    }

    /// Call when the Bluetooth link drops so the Mac gets its pointer back.
    func linkDropped() {
        if isRemote { leaveRemote() }
    }

    // MARK: Event handling

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        if isToggleHotkey(type: type, event: event) {
            if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { toggle() }
            return nil
        }
        return isRemote ? handleRemote(type: type, event: event) : handleLocal(type: type, event: event)
    }

    private func isToggleHotkey(type: CGEventType, event: CGEvent) -> Bool {
        guard type == .keyDown || type == .keyUp else { return false }
        return Int(event.getIntegerValueField(.keyboardEventKeycode)) == Self.toggleKeyCode
            && event.flags.intersection([.maskControl, .maskAlternate, .maskCommand, .maskShift]) == Self.toggleFlags
    }

    private func handleLocal(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard type == .mouseMoved, canCross() else { return Unmanaged.passUnretained(event) }
        let delta = movement(of: event)
        tracker = tracker.localMove(atEdge: Self.isAtEdge(event.location, edge: tracker.edge), dx: delta.dx, dy: delta.dy)
        if isRemote { enterRemote(from: event.location) }
        return Unmanaged.passUnretained(event)
    }

    private func handleRemote(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let delta = movement(of: event)
            tracker = tracker.remoteMove(dx: delta.dx, dy: delta.dy)
            if isRemote { sendMovement(dx: delta.dx, dy: delta.dy) } else { leaveRemote() }
        case .leftMouseDown: setButton(0x01, down: true)
        case .leftMouseUp: setButton(0x01, down: false)
        case .rightMouseDown: setButton(0x02, down: true)
        case .rightMouseUp: setButton(0x02, down: false)
        case .otherMouseDown: setButton(0x04, down: true)
        case .otherMouseUp: setButton(0x04, down: false)
        case .scrollWheel: sendScroll(event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1))
        case .keyDown, .keyUp: sendKey(event, down: type == .keyDown)
        case .flagsChanged: sendModifiers(event)
        default: return Unmanaged.passUnretained(event)
        }
        return nil
    }

    private func movement(of event: CGEvent) -> (dx: Double, dy: Double) {
        (Double(event.getIntegerValueField(.mouseEventDeltaX)), Double(event.getIntegerValueField(.mouseEventDeltaY)))
    }

    private func sendMovement(dx: Double, dy: Double) {
        let scaled = (x: dx * sensitivity + moveRemainder.x, y: dy * sensitivity + moveRemainder.y)
        let whole = (x: scaled.x.rounded(.towardZero), y: scaled.y.rounded(.towardZero))
        moveRemainder = (scaled.x - whole.x, scaled.y - whole.y)
        guard whole.x != 0 || whole.y != 0 else { return }
        HIDReports.mouse(buttons: buttons, dx: Int(whole.x), dy: Int(whole.y)).forEach(send)
    }

    private func setButton(_ bit: UInt8, down: Bool) {
        buttons = down ? buttons | bit : buttons & ~bit
        HIDReports.mouse(buttons: buttons, dx: 0, dy: 0).forEach(send)
    }

    private func sendScroll(_ lines: Double) {
        let total = scrollRemainder + lines
        let whole = total.rounded(.towardZero)
        scrollRemainder = total - whole
        guard whole != 0 else { return }
        HIDReports.mouse(buttons: buttons, dx: 0, dy: 0, wheel: Int(whole)).forEach(send)
    }

    private func sendKey(_ event: CGEvent, down: Bool) {
        if down, event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
        guard let usage = KeyMap.usage(forKeyCode: Int(event.getIntegerValueField(.keyboardEventKeycode))) else { return }
        keyboard = down ? keyboard.pressing(usage) : keyboard.releasing(usage)
        send(HIDReports.keyboard(keyboard))
    }

    private func sendModifiers(_ event: CGEvent) {
        if Int(event.getIntegerValueField(.keyboardEventKeycode)) == KeyMap.capsLockKeyCode {
            send(HIDReports.keyboard(keyboard.pressing(KeyMap.capsLockUsage)))
            send(HIDReports.keyboard(keyboard))
            return
        }
        keyboard = keyboard.withModifiers(KeyMap.modifiers(fromFlags: event.flags.rawValue))
        send(HIDReports.keyboard(keyboard))
    }

    // MARK: Crossing over and back

    private func enterRemote(from point: CGPoint) {
        tracker = tracker.enteringRemote()
        savedPointer = point
        keyboard = KeyboardState()
        buttons = 0
        scrollRemainder = 0
        moveRemainder = (0, 0)
        CGAssociateMouseAndMouseCursorPosition(0)
        let connection = CGSDefaultConnection()
        _ = CGSSetConnectionProperty(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        CGDisplayHideCursor(CGMainDisplayID())
        Log.write("pointer crossed to the phone")
        onModeChange?(.remote)
    }

    private func leaveRemote() {
        tracker = tracker.returningLocal()
        keyboard = KeyboardState()
        buttons = 0
        send(HIDReports.keyboard(keyboard))
        HIDReports.mouse(buttons: 0, dx: 0, dy: 0).forEach(send)
        CGAssociateMouseAndMouseCursorPosition(1)
        CGWarpMouseCursorPosition(Self.nudgedInward(savedPointer, edge: tracker.edge))
        CGDisplayShowCursor(CGMainDisplayID())
        Log.write("pointer returned to the Mac")
        onModeChange?(.local)
    }

    // MARK: Screen geometry

    private static func desktopBounds() -> CGRect {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &displays, &count)
        return displays.reduce(CGRect.null) { $0.union(CGDisplayBounds($1)) }
    }

    private static func isAtEdge(_ point: CGPoint, edge: Edge) -> Bool {
        let bounds = desktopBounds()
        switch edge {
        case .left: return point.x <= bounds.minX + 1
        case .right: return point.x >= bounds.maxX - 2
        case .top: return point.y <= bounds.minY + 1
        case .bottom: return point.y >= bounds.maxY - 2
        }
    }

    private static func nudgedInward(_ point: CGPoint, edge: Edge) -> CGPoint {
        switch edge {
        case .left: return CGPoint(x: point.x + 8, y: point.y)
        case .right: return CGPoint(x: point.x - 8, y: point.y)
        case .top: return CGPoint(x: point.x, y: point.y + 8)
        case .bottom: return CGPoint(x: point.x, y: point.y - 8)
        }
    }
}
