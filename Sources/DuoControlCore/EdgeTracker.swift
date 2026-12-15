import Foundation

/// Which side of the Mac's screens the phone sits on.
public enum Edge: String, CaseIterable, Sendable {
    case left, right, top, bottom

    /// How far a mouse movement travels toward the phone (negative = back toward the Mac).
    /// Screen coordinates: x grows right, y grows down.
    public func outward(dx: Double, dy: Double) -> Double {
        switch self {
        case .left: return -dx
        case .right: return dx
        case .top: return -dy
        case .bottom: return dy
        }
    }
}

/// Decides when the pointer leaves the Mac for the phone and when it comes back.
/// Value type: each movement returns a new tracker.
public struct EdgeTracker: Equatable, Sendable {
    public enum Mode: Sendable { case local, remote }

    public struct Settings: Equatable, Sendable {
        /// Push this far against the Mac's edge to cross over.
        public var enterPush: Double
        /// Push this far back past the phone's near edge to return.
        public var exitPush: Double
        /// Assumed pointer travel across the phone, in mouse points.
        public var phoneSpan: Double

        public init(enterPush: Double = 40, exitPush: Double = 60, phoneSpan: Double = 1200) {
            self.enterPush = enterPush
            self.exitPush = exitPush
            self.phoneSpan = phoneSpan
        }
    }

    public let edge: Edge
    public let settings: Settings
    public let mode: Mode
    /// Local mode: how hard the pointer has pushed against the edge so far.
    public let pressure: Double
    /// Remote mode: estimated pointer distance into the phone; negative means pushing back out.
    public let depth: Double

    public init(edge: Edge, settings: Settings = Settings(), mode: Mode = .local, pressure: Double = 0, depth: Double = 0) {
        self.edge = edge
        self.settings = settings
        self.mode = mode
        self.pressure = pressure
        self.depth = depth
    }

    private func with(mode: Mode, pressure: Double = 0, depth: Double = 0) -> EdgeTracker {
        EdgeTracker(edge: edge, settings: settings, mode: mode, pressure: pressure, depth: depth)
    }

    /// A pointer movement while the Mac has the pointer.
    public func localMove(atEdge: Bool, dx: Double, dy: Double) -> EdgeTracker {
        guard mode == .local else { return self }
        let push = edge.outward(dx: dx, dy: dy)
        guard atEdge, push > 0 else { return with(mode: .local) }
        let total = pressure + push
        return total >= settings.enterPush ? enteringRemote() : with(mode: .local, pressure: total)
    }

    /// A pointer movement while the phone has the pointer.
    public func remoteMove(dx: Double, dy: Double) -> EdgeTracker {
        guard mode == .remote else { return self }
        let moved = depth + edge.outward(dx: dx, dy: dy)
        if moved <= -settings.exitPush { return with(mode: .local) }
        return with(mode: .remote, depth: min(settings.phoneSpan, moved))
    }

    public func enteringRemote() -> EdgeTracker { with(mode: .remote) }
    public func returningLocal() -> EdgeTracker { with(mode: .local) }
}
