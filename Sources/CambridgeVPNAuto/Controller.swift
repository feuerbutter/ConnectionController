import AppKit
import Foundation
import CambridgeVPNAutoCore

struct ControllerSnapshot {
    let controlState: PersistentControlState
    let vpnState: VPNConnectionState
    let vpnProfileProblem: String?
    let change: ConnectionChange
    let internetAvailable: Bool
    let deferred: Bool
    let reconnectAttempt: Int
}

final class Controller: NSObject {
    var onSnapshot: ((ControllerSnapshot) -> Void)?

    private let store: ControlStateStore
    private let worker = DispatchQueue(label: "com.wjli.cambridge-vpn-auto.worker")
    private var timer: Timer?
    private var sleeping = false
    private var deferred = false
    private var manualRetry = false
    private var pollInFlight = false
    private var startInFlight = false
    private var stopInFlight = false
    private var reconnectAttempt = 0
    private var nextConnectAttempt = Date.distantPast
    private var nextStopAttempt = Date.distantPast
    private var controlState: PersistentControlState
    private var vpnState: VPNConnectionState = .unknown
    private var vpnProfileProblem: VPNProfileProblem?
    private var history = ConnectionHistory()
    private var internetAvailable = false

    init(store: ControlStateStore = ControlStateStore()) {
        self.store = store
        do {
            self.controlState = try store.load()
        } catch {
            self.controlState = .armed()
            AgentLog.write("state load failed at startup; defaulting to armed: \(error.localizedDescription)")
        }
        super.init()
    }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemWillSleep),
            name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemDidWake),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.pollNow()
        }
        AgentLog.write("controller started mode=\(controlState.mode.rawValue)")
        pollNow()
    }

    func arm() {
        manualRetry = true
        controlState.mode = .armed
        controlState.manualStopPending = false
        persistControlState(reason: "manual turn-on")
        reconnectAttempt = 0
        nextConnectAttempt = .distantPast
        publishSnapshot()
        pollNow()
    }

    func pause() {
        manualRetry = false
        controlState.mode = .paused
        controlState.manualStopPending = true
        persistControlState(reason: "manual turn-off")
        publishSnapshot()
        attemptDisconnection(force: true)
    }

    func retryNow() {
        guard controlState.mode == .armed else {
            return
        }
        manualRetry = true
        nextConnectAttempt = .distantPast
        pollNow()
    }

    func pollNow() {
        guard !sleeping, !pollInFlight, !store.managerIsStopped else {
            return
        }
        reloadExternalControlState()
        pollInFlight = true
        worker.async { [weak self] in
            let profile = VPNService.findProfile()
            let observedVPNState = VPNService.connectionState(for: profile.id)
            let observedInternet = VPNService.internetAvailable()
            DispatchQueue.main.async {
                guard let self else { return }
                self.pollInFlight = false
                self.processObservation(
                    vpnState: observedVPNState,
                    vpnProfileProblem: profile.problem,
                    internetAvailable: observedInternet
                )
            }
        }
    }

    @objc private func systemWillSleep() { sleeping = true }

    @objc private func systemDidWake() {
        sleeping = false
        AgentLog.write("system wake observed; checking VPN")
        nextConnectAttempt = .distantPast
        pollNow()
    }

    private func processObservation(
        vpnState observedVPNState: VPNConnectionState,
        vpnProfileProblem observedProfileProblem: VPNProfileProblem?,
        internetAvailable observedInternet: Bool
    ) {
        guard !sleeping, !store.managerIsStopped else { return }
        reloadExternalControlState()
        #if !APP_STORE
        let wait = !manualRetry && LionConnection.demand()?.deferVPN == true
        if deferred && !wait { nextConnectAttempt = .distantPast }
        deferred = wait
        #endif
        if observedVPNState == .connected || controlState.mode != .armed { manualRetry = false }
        if vpnState != observedVPNState {
            AgentLog.write("VPN observation changed \(vpnState.rawValue) -> \(observedVPNState.rawValue)")
        }
        if let observedProfileProblem, vpnProfileProblem != observedProfileProblem {
            AgentLog.write(observedProfileProblem.message)
        }
        vpnState = observedVPNState
        vpnProfileProblem = observedProfileProblem
        internetAvailable = observedInternet

        if controlState.mode == .armed && vpnState == .connected {
            reconnectAttempt = 0
            nextConnectAttempt = .distantPast
        }

        let action = DecisionEngine.action(
            controlState: controlState,
            vpnState: vpnState,
            internetAvailable: internetAvailable,
            retryReady: Date() >= nextConnectAttempt,
            deferAutomaticStart: deferred
        )

        switch action {
        case .none:
            break
        case .connect:
            manualRetry = false
            attemptConnection()
        case .disconnect:
            attemptDisconnection(force: false)
        case .completePause:
            controlState.manualStopPending = false
            persistControlState(reason: "manual turn-off completed")
        case .rearm:
            controlState.mode = .armed
            controlState.manualStopPending = false
            reconnectAttempt = 0
            nextConnectAttempt = .distantPast
            persistControlState(reason: "external VPN connection established")
        }

        publishSnapshot(action: action)
    }

    private func attemptConnection() {
        guard !startInFlight else {
            return
        }
        startInFlight = true
        let attemptNumber = reconnectAttempt + 1
        let delay = RetryPolicy.delay(afterAttempt: reconnectAttempt)
        reconnectAttempt += 1
        nextConnectAttempt = Date().addingTimeInterval(delay)
        AgentLog.write("requesting VPN start attempt=\(attemptNumber) next_retry_seconds=\(Int(delay))")

        worker.async { [weak self] in
            let result = VPNService.start()
            DispatchQueue.main.async {
                guard let self else { return }
                self.startInFlight = false
                if result.exitCode == 0 {
                    AgentLog.write("VPN start request accepted attempt=\(attemptNumber)")
                } else {
                    AgentLog.write(
                        "VPN start request failed attempt=\(attemptNumber) exit=\(result.exitCode) error=\(result.standardError.trimmingCharacters(in: .whitespacesAndNewlines))"
                    )
                }
                if self.history.reconnectResult(exitCode: result.exitCode) {
                    self.publishSnapshot()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    self.pollNow()
                }
            }
        }
    }

    private func attemptDisconnection(force: Bool) {
        guard !stopInFlight else {
            return
        }
        if !force && Date() < nextStopAttempt {
            return
        }
        stopInFlight = true
        nextStopAttempt = Date().addingTimeInterval(5)
        AgentLog.write("requesting VPN stop for persistent manual pause")

        worker.async { [weak self] in
            let result = VPNService.stop()
            DispatchQueue.main.async {
                guard let self else { return }
                self.stopInFlight = false
                if result.exitCode == 0 {
                    AgentLog.write("VPN stop request accepted")
                } else {
                    AgentLog.write(
                        "VPN stop request failed exit=\(result.exitCode) error=\(result.standardError.trimmingCharacters(in: .whitespacesAndNewlines))"
                    )
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    self.pollNow()
                }
            }
        }
    }

    private func reloadExternalControlState() {
        do {
            let loaded = try store.load()
            guard loaded != controlState else {
                return
            }
            controlState = loaded
            if controlState.mode == .armed {
                nextConnectAttempt = .distantPast
            }
            AgentLog.write(
                "external control-state update mode=\(controlState.mode.rawValue) stop_pending=\(controlState.manualStopPending)"
            )
        } catch {
            AgentLog.write("state reload failed; retaining last valid state: \(error.localizedDescription)")
        }
    }

    private func persistControlState(reason: String) {
        controlState.updatedAt = Date()
        do {
            try store.save(controlState)
            AgentLog.write(
                "control state saved mode=\(controlState.mode.rawValue) stop_pending=\(controlState.manualStopPending) reason=\(reason)"
            )
        } catch {
            AgentLog.write("control-state save failed: \(error.localizedDescription)")
        }
    }

    private func publishSnapshot(action: ControllerAction = .none) {
        let change = history.observe(vpn: vpnState, problem: vpnProfileProblem, control: controlState, action: action)
        onSnapshot?(
            ControllerSnapshot(
                controlState: controlState,
                vpnState: vpnState,
                vpnProfileProblem: vpnProfileProblem?.message,
                change: change,
                internetAvailable: internetAvailable,
                deferred: deferred,
                reconnectAttempt: reconnectAttempt
            )
        )
    }
}
