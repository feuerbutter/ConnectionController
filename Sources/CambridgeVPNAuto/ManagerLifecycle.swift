#if !APP_STORE
import AppKit
import CambridgeVPNAutoCore

@MainActor
enum ManagerLifecycle {
    private static let label = "com.wjli.cambridge-vpn-auto"
    private static let pidKey = "managerControllerPID"

    static func recordController() {
        UserDefaults.standard.set(Int(getpid()), forKey: pidKey)
    }

    static func requestStop() {
        let alert = NSAlert()
        alert.messageText = "Stop ConnectionManager and keep the VPN connected?"
        alert.informativeText = "App routing, blocking, and automatic reconnect will stop. macOS will manage connections. Open ConnectionManager to resume and choose Apply app rules to restore your saved rules."
        alert.addButton(withTitle: "Stop ConnectionManager")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // LaunchServices gives recovery its own process, outside the login job
        // it is about to unload. Terminal uses the same recovery entry point.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.arguments = ["--stop-manager-ui"]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            if let error { Task { @MainActor in NSAlert(error: error).runModal() } }
        }
    }

    static func runStop(showErrors: Bool) -> Never {
        let bundle = Bundle.main.bundleURL.standardizedFileURL
        let userApps = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        guard Bundle.main.bundleIdentifier == label,
              [URL(fileURLWithPath: "/Applications"), userApps].contains(where: {
                  $0.appendingPathComponent("ConnectionManager.app").standardizedFileURL.path == bundle.path
              }) else {
            finish(["Run Stop from the installed ConnectionManager app."], showErrors: showErrors)
        }

        // Preferences APIs may stall when macOS networking is unhealthy.
        // The persistent stop and process shutdown precede profile cleanup.
        let timeout = Task { @MainActor in
            try await Task.sleep(nanoseconds: 30_000_000_000)
            finish(["macOS did not finish recovery in 30 seconds. Check ConnectionManager in System Settings → Network → VPN & Filters, then retry Stop."], showErrors: showErrors)
        }
        Task { @MainActor in
            var errors: [String] = []
            do { try ControlStateStore().stopManager() }
            catch { errors.append("Saving the stop for future logins: " + error.localizedDescription) }
            errors += await stopController()
            if FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/Library/SystemExtensions").path) {
                do { try await RoutingController.removeOwnedConfigurations() }
                catch { errors.append(error.localizedDescription) }
            }
            timeout.cancel()
            finish(errors, showErrors: showErrors)
        }
        RunLoop.main.run()
        exit(1)
    }

    private static func stopController() async -> [String] {
        let service = "gui/\(getuid())/\(label)"
        var errors: [String] = []
        let unload = BoundedCommand.run(executable: "/bin/launchctl", arguments: ["bootout", service], timeout: 5)
        if unload.exitCode != 0 {
            let check = BoundedCommand.run(executable: "/bin/launchctl", arguments: ["print", service], timeout: 3)
            if check.exitCode != 113 && !check.standardError.contains("Could not find service") {
                errors.append("Unloading the login agent: " + unload.standardError)
            }
        }
        // An explicit Finder launch can run independently of the login job.
        // Only its recorded UI process belongs to this stop. A parallel
        // diagnostic or recovery command uses the same binary and must finish.
        let pid = pid_t(UserDefaults.standard.integer(forKey: pidKey))
        if pid > 0, pid != getpid(), let app = NSRunningApplication(processIdentifier: pid),
           app.bundleIdentifier == label, app.bundleURL?.standardizedFileURL.path == Bundle.main.bundleURL.standardizedFileURL.path {
            _ = app.terminate()
            for _ in 0..<10 where !app.isTerminated { try? await Task.sleep(nanoseconds: 100_000_000) }
            if !app.isTerminated { _ = app.forceTerminate() }
            for _ in 0..<10 where !app.isTerminated { try? await Task.sleep(nanoseconds: 100_000_000) }
            if !app.isTerminated { errors.append("The ConnectionManager process is still running.") }
        }
        return errors
    }

    private static func finish(_ errors: [String], showErrors: Bool) -> Never {
        guard !errors.isEmpty else {
            print("ConnectionManager stopped. App rules are off. The system VPN is under macOS control.")
            exit(0)
        }
        let message = errors.joined(separator: "\n")
        fputs(message + "\n", stderr)
        if showErrors {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            app.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "ConnectionManager needs attention"
            alert.informativeText = message
            alert.runModal()
        }
        exit(1)
    }
}
#endif
