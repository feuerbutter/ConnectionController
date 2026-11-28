import AppKit
import Foundation
import CambridgeVPNAutoCore

MainActor.assumeIsolated {
    let arguments = Array(CommandLine.arguments.dropFirst())
    let previewMode = Bundle.main.object(forInfoDictionaryKey: "CambridgeUIPreview") as? Bool == true || arguments == ["--preview-ui"]
    let showSettings = arguments == ["--settings"]
    let safariTestMode = arguments == ["--safari-test-mode"]
    let interactiveLaunch = arguments.isEmpty || showSettings
    #if !APP_STORE
    if arguments == ["--stop-manager"] || arguments == ["--stop-manager-ui"] {
        ManagerLifecycle.runStop(showErrors: arguments == ["--stop-manager-ui"])
    }
    if !previewMode {
        let store = ControlStateStore()
        if arguments == ["--agent"] && store.managerIsStopped { exit(0) }
        if interactiveLaunch || safariTestMode {
            do { try store.resumeManager() }
            catch { NSAlert(error: error).runModal(); exit(1) }
        }
    }
    #endif
    if interactiveLaunch && !previewMode && NSRunningApplication.runningApplications(withBundleIdentifier: "com.wjli.cambridge-vpn-auto")
        .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
        DistributedNotificationCenter.default().postNotificationName(.init("com.wjli.cambridge-vpn-auto.show-settings"), object: nil, deliverImmediately: true)
        exit(0)
    }
    if arguments.isEmpty || arguments == ["--agent"] || arguments == ["--preview-ui"] || showSettings || safariTestMode {
        let application = NSApplication.shared
        let delegate = AppDelegate(preview: previewMode, safariTestMode: safariTestMode,
                                   openSettings: showSettings || arguments.isEmpty || safariTestMode)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    } else {
        exit(CLI.run(arguments: arguments))
    }
}
