import Foundation

public enum ControlMode: String, Codable, Equatable {
    case armed
    case paused
}

public struct PersistentControlState: Codable, Equatable {
    public var schemaVersion: Int
    public var mode: ControlMode
    public var manualStopPending: Bool
    public var updatedAt: Date

    public init(
        schemaVersion: Int = 1,
        mode: ControlMode,
        manualStopPending: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.schemaVersion = schemaVersion
        self.mode = mode
        self.manualStopPending = manualStopPending
        self.updatedAt = updatedAt
    }

    public static func armed(at date: Date = Date()) -> PersistentControlState {
        PersistentControlState(mode: .armed, updatedAt: date)
    }
}

public enum VPNConnectionState: String, Codable, Equatable {
    case connected
    case connecting
    case disconnecting
    case disconnected
    case unknown
}

public enum ControllerAction: Equatable {
    case none
    case connect
    case disconnect
    case completePause
    case rearm
}


/// A local companion can defer automatic starts while the Mac is idle.
/// A missing or stale request restores ordinary standalone recovery.
public struct CompanionDemand: Decodable {
    public let pid: Int32
    public let published: TimeInterval
    public let groupVPN: Bool
    public let deferVPN: Bool

    public func current(at now: TimeInterval, runningPID: Int32?) -> Bool {
        pid > 0 && pid == runningPID && (0...50).contains(now - published)
    }
}

public enum DecisionEngine {
    public static func action(
        controlState: PersistentControlState,
        vpnState: VPNConnectionState,
        internetAvailable: Bool,
        retryReady: Bool,
        deferAutomaticStart: Bool = false
    ) -> ControllerAction {
        switch controlState.mode {
        case .paused:
            if controlState.manualStopPending {
                switch vpnState {
                case .disconnected:
                    return .completePause
                case .connected, .connecting:
                    return .disconnect
                case .disconnecting, .unknown:
                    return .none
                }
            }

            // A successful connection initiated outside this controller
            // re-arms automatic recovery. A failed handshake leaves it paused.
            return vpnState == .connected ? .rearm : .none

        case .armed:
            guard !deferAutomaticStart, internetAvailable, retryReady else {
                return .none
            }
            return vpnState == .disconnected ? .connect : .none
        }
    }
}

public enum RetryPolicy {
    private static let delays: [TimeInterval] = [5, 15, 30, 60, 120, 300]

    public static func delay(afterAttempt attempt: Int) -> TimeInterval {
        delays[min(max(attempt, 0), delays.count - 1)]
    }
}
