import Foundation

/// Discovery information only. No profile identifiers or command output enter the menu.
public enum VPNProfileProblem: Equatable {
    case unreadableLocation
    case missing(in: String)
    case multiple(in: String)
    case unreadableProfile(in: String)

    public var message: String {
        switch self {
        case .unreadableLocation:
            return "Could not read the current macOS network location."
        case .missing(let location):
            return "No enabled native IPSec VPN profile in \(location). Check macOS Network settings."
        case .multiple(let location):
            return "Multiple enabled native IPSec VPN profiles in \(location). Leave one enabled to use automatic reconnect."
        case .unreadableProfile(let location):
            return "Could not read the native IPSec VPN profile in \(location)."
        }
    }

    var explanation: String {
        switch self {
        case .unreadableLocation: return "Couldn’t read the network location."
        case .missing(let location): return "No enabled IPSec profile in \(location)."
        case .multiple(let location): return "Multiple IPSec profiles enabled in \(location)."
        case .unreadableProfile(let location): return "Couldn’t read the IPSec profile in \(location)."
        }
    }
}

public struct ConnectionChange: Equatable {
    public let observedAt: Date
    public let isFirstCheck: Bool
    public let transition: String
    public let reason: String?

    public var heading: String {
        let label = isFirstCheck ? "First check" : "Last change"
        return "\(label) · \(observedAt.formatted(date: .abbreviated, time: .standard))"
    }
}

/// A session-local record of what the controller actually observed. Never drives reconnect.
public struct ConnectionHistory {
    private struct Observation: Equatable {
        let vpn: VPNConnectionState
        let problem: VPNProfileProblem?
        let mode: ControlMode

        var label: String { problem == nil ? vpn.rawValue.capitalized : "Unavailable" }

        func transition(from old: Observation) -> String {
            if old.label != label { return "\(old.label) → \(label)" }
            if old.mode != mode {
                return mode == .paused ? "Automatic reconnect paused" : "Automatic reconnect resumed"
            }
            return "VPN still unavailable"
        }

        func reason(from old: Observation, action: ControllerAction, stopPending: Bool, wasReconnecting: Bool) -> String {
            if let problem, problem != old.problem { return problem.explanation }
            if action == .rearm { return "VPN connected. Automatic reconnect resumed." }
            if stopPending || action == .completePause || (old.mode != mode && mode == .paused) {
                return "You asked to turn off the VPN."
            }
            if old.mode != mode { return "You turned automatic reconnect back on." }
            if old.problem != nil { return "The IPSec profile is available again." }
            if vpn == .unknown { return "Couldn’t read the VPN status." }
            if old.vpn == .connecting && vpn == .disconnected {
                return wasReconnecting ? "Reconnect failed. Cause unknown." : "Connection attempt ended. Cause unknown."
            }
            if wasReconnecting && (vpn == .connecting || vpn == .connected) {
                return "The app requested a reconnect."
            }
            return "Reason unknown."
        }
    }

    private enum Reconnect { case idle, requested, accepted }
    private var reconnect = Reconnect.idle
    private var previous: Observation?
    private var latest: ConnectionChange?

    public init() {}

    public mutating func observe(
        vpn: VPNConnectionState, problem: VPNProfileProblem?, control: PersistentControlState,
        action: ControllerAction = .none, at date: Date = Date()
    ) -> ConnectionChange {
        let current = Observation(vpn: vpn, problem: problem, mode: control.mode)
        let old = previous
        let wasReconnecting = reconnect == .accepted
        previous = current
        if control.mode == .paused || problem != nil || vpn == .unknown || vpn == .connected
            || vpn == .disconnecting || (old?.vpn == .connecting && vpn == .disconnected) {
            reconnect = .idle
        }
        if action == .connect { reconnect = .requested }

        // Polls, retry backoff and updates to the saved timestamp are not transitions.
        if current == old, let latest { return latest }
        let change: ConnectionChange
        if let old {
            change = ConnectionChange(
                observedAt: date, isFirstCheck: false, transition: current.transition(from: old),
                reason: current.reason(from: old, action: action, stopPending: control.manualStopPending,
                                       wasReconnecting: wasReconnecting)
            )
        } else if action == .rearm {
            change = ConnectionChange(
                observedAt: date, isFirstCheck: false, transition: "Automatic reconnect resumed",
                reason: "The VPN was connected at first check."
            )
        } else {
            let pause = current.mode == .paused ? "Saved manual pause is active." : nil
            let unknown = vpn == .unknown ? "Couldn’t read the VPN status." : nil
            change = ConnectionChange(
                observedAt: date, isFirstCheck: true, transition: "No changes observed yet",
                reason: problem?.explanation ?? pause ?? unknown
            )
        }
        latest = change
        return change
    }

    /// Acceptance only confirms that a request was sent. Wait for an observed VPN state.
    @discardableResult
    public mutating func reconnectResult(exitCode: Int32, at date: Date = Date()) -> Bool {
        guard reconnect == .requested else { return false }
        if exitCode == 0 {
            reconnect = .accepted
            return false
        }
        reconnect = .idle
        latest = ConnectionChange(
            observedAt: date, isFirstCheck: false, transition: "Reconnect failed",
            reason: exitCode == 124 ? "The start request timed out." : "The start request returned an error."
        )
        return true
    }
}
