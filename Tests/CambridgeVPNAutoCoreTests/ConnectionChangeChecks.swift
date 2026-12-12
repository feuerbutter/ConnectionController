import Foundation
import CambridgeVPNAutoCore

func runConnectionChangeChecks(_ runner: inout CheckRunner) {
    // Replay local observations only. The fictional locations and times need no VPN or preferences.
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let armed = PersistentControlState.armed(at: start)
    let pausing = PersistentControlState(mode: .paused, manualStopPending: true)
    let paused = PersistentControlState(mode: .paused)
    var history = ConnectionHistory()
    func check(_ seconds: Double, _ vpn: VPNConnectionState, _ state: PersistentControlState = .armed(),
               problem: VPNProfileProblem? = nil, action: ControllerAction = .none) -> ConnectionChange {
        history.observe(vpn: vpn, problem: problem, control: state, action: action, at: start.addingTimeInterval(seconds))
    }

    let initial = check(0, .connected, armed)
    runner.expect(initial.isFirstCheck && initial.observedAt == start && initial.heading.hasPrefix("First check"),
                  "launch records a first check without inventing a connect time")
    runner.expect(check(3, .connected) == initial, "a fresh control-state timestamp cannot create a change")
    let pause = check(6, .connected, pausing)
    runner.expect(pause.transition == "Automatic reconnect paused" && pause.observedAt == start.addingTimeInterval(6),
                  "manual pause appears immediately without claiming the VPN has already disconnected")
    _ = check(9, .disconnecting, pausing)
    let stopped = check(12, .disconnected, paused, action: .completePause)
    runner.expect(stopped.transition == "Disconnecting → Disconnected" && stopped.reason == pause.reason
                  && check(15, .disconnected, paused) == stopped, "a completed manual stop retains its reason and time")
    _ = check(18, .connecting, paused)
    let externalFailure = check(21, .disconnected, paused)
    runner.expect(externalFailure.reason == "Connection attempt ended. Cause unknown.",
                  "a failed external connection during a pause is not an automatic retry")
    let resumed = check(24, .connected, armed, action: .rearm)
    runner.expect(resumed.reason?.contains("Automatic reconnect resumed") == true,
                  "a successful external connection explains automatic rearming")

    let absent = check(27, .unknown, problem: .missing(in: "Studio"))
    runner.expect(absent.transition == "Connected → Unavailable" && absent.reason == "No enabled IPSec profile in Studio."
                  && check(30, .unknown, problem: .missing(in: "Studio")) == absent,
                  "a profile unavailable in this location is distinct from a disconnect")
    let multiple = check(33, .unknown, problem: .multiple(in: "Library"))
    runner.expect(multiple.reason == "Multiple IPSec profiles enabled in Library." && multiple.observedAt != absent.observedAt,
                  "a different discovery issue updates the reason even with the same raw VPN status")
    let unreadable = check(36, .unknown, problem: .unreadableLocation)
    runner.expect(unreadable.reason == "Couldn’t read the network location.", "unreadable location does not imply a missing profile")
    let restored = check(39, .connected)
    runner.expect(restored.transition == "Unavailable → Connected" && restored.reason?.contains("available again") == true,
                  "recovering discovery replaces the profile warning")

    let dropped = check(42, .disconnected, action: .connect)
    runner.expect(dropped.reason == "Reason unknown.", "a drop alone does not establish a network cause")
    history.reconnectResult(exitCode: 0)
    runner.expect(check(43, .disconnected) == dropped, "request acceptance does not imply VPN success or failure")
    _ = check(45, .connecting)
    let failed = check(48, .disconnected, action: .connect)
    runner.expect(failed.transition == "Connecting → Disconnected" && failed.reason == "Reconnect failed. Cause unknown.",
                  "a reconnect that returns to disconnected has no inferred hotspot or server diagnosis")
    history.reconnectResult(exitCode: 124, at: start.addingTimeInterval(58))
    let timeout = check(60, .disconnected)
    runner.expect(timeout.transition == "Reconnect failed" && timeout.reason == "The start request timed out."
                  && timeout.observedAt == start.addingTimeInterval(58), "command timeout uses the result time, not the next poll")
    _ = check(63, .disconnected, action: .connect)
    history.reconnectResult(exitCode: 1, at: start.addingTimeInterval(64))
    runner.expect(check(66, .disconnected).reason == "The start request returned an error.", "a rejected start does not need a state change")
    _ = check(69, .disconnected, action: .connect)
    let superseded = check(70, .disconnected, pausing)
    history.reconnectResult(exitCode: 1, at: start.addingTimeInterval(71))
    runner.expect(check(72, .disconnected, paused, action: .completePause) == superseded,
                  "a late start failure cannot overwrite a newer manual pause")
    history = ConnectionHistory()
    let reopened = check(75, .disconnected, paused)
    runner.expect(reopened.isFirstCheck && reopened.reason == "Saved manual pause is active.",
                  "a new session explains a saved pause without dating the original action")
    history = ConnectionHistory()
    let firstRearm = check(78, .connected, armed, action: .rearm)
    runner.expect(!firstRearm.isFirstCheck && firstRearm.transition == "Automatic reconnect resumed",
                  "a genuine change to a saved pause on the first poll is still reported")
    history = ConnectionHistory()
    let initialUnknown = check(81, .unknown)
    runner.expect(initialUnknown.isFirstCheck && initialUnknown.reason == "Couldn’t read the VPN status.",
                  "an unreadable VPN status is distinct from failed profile discovery")
    _ = check(84, .disconnected, action: .connect)
    history.reconnectResult(exitCode: 0)
    let success = check(87, .connected)
    runner.expect(success.transition == "Disconnected → Connected" && success.reason == "The app requested a reconnect.",
                  "a confirmed connection replaces an earlier warning")
}
