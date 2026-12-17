# ConnectionController

A native macOS app for per-app Direct, VPN-only and Block rules, with automatic recovery
of one existing native IPSec VPN connection. The direct-distribution app is named
**ConnectionManager**. This repository was previously named **StayConnected**.

The current application code, routing extension and tests are published together.
[Source provenance](docs/source-provenance.md) records the imported revision and compatibility names.

## Requirements

- macOS 13 or later, Xcode with its macOS SDK, and Swift 5.9 or newer.
- Python 3 for the packaging and installation scripts.
- One enabled native **IPSec** VPN profile in the current macOS network location for
  VPN discovery, reconnect and the current Apply workflow.

VPN discovery requires exactly one enabled native IPSec profile in the active macOS
network location. With zero or multiple matches, the app names the location and explains
why automatic reconnect is unavailable. Profiles can be available in one location only.
To diagnose a switch, check **System Settings → Network → Locations** and **VPN**.
Compatibility with other VPN types needs implementation and live testing. The older
StayConnected multi-provider selector remains in Git history.

## Build and inspect

```sh
git clone https://github.com/feuerbutter/ConnectionController.git
cd ConnectionController
swift run CambridgeVPNAutoCoreChecks
swift build -c release
python3 scripts/build-connection-manager.py --preview
```

The preview builder prints `BUILD=` with the generated application path. Open that app
to inspect the UI. It is isolated from saved rules and the VPN controller. Routing
activation requires the signed distribution workflow below. SwiftPM builds for the
local Mac's architecture by default. The previously shared 2.1.2 app was arm64-only.

Read-only command-line diagnostics are available after building.

```sh
swift run CambridgeVPNAuto --help
swift run CambridgeVPNAuto --vpn-service
swift run CambridgeVPNAuto --status
```

The service command exits with code 3 when discovery finds no unique supported profile.
It can print a private local service ID. Redact that ID before posting diagnostics.

## Signing and installation

An end user can install a Developer ID–signed, notarized release without an Apple
Developer membership. That release has no weekly reinstall requirement. The developer's
embedded provisioning profiles must remain valid.

Local core checks and UI preview work without paid signing. Per-app routing uses restricted
Network Extension and system-extension entitlements, so full activation requires matching
signatures and provisioning for the host and router. The current Python packager accepts
Developer ID signing. A free Xcode Personal Team does not provide this deployment path.

[Build, signing, notarization and installation instructions](docs/build-and-signing.md)
describe both maintainer-signed releases and contribution from another Mac.

## Behavior and coverage

Choose an app in Application Connections, select its route, and apply the saved policy
after macOS approves the signed extension and network configurations. New installations
start with no app rules. Explicit rules apply to their selected identities, while unlisted
apps follow existing macOS routing. Shared configured DNS follows macOS, including during Block.

The reconnect controller persists manual pause and retries unexpected drops with backoff.
Use **Disconnect VPN** when you intend to disconnect the tunnel. A successful manual connection
in macOS re-arms recovery. A failed connection attempt leaves the pause in effect.
An ordinary controller launch can reconnect an existing supported VPN when armed.

### Optional Lion integration on macOS

The direct-distribution controller can share its shield menu with a running Lion app.
Lion can defer automatic VPN starts between work sessions. A manual retry, pause
or controller stop still works. Deferral leaves an existing tunnel and all app rules alone.
The system handles the network interfaces during sleep.

The controller checks the local Lion process and its request in
`~/Library/Application Support/Lion/network-demand.json` on each observation.
An absent process, invalid request or an update older than 50 seconds restores the
standalone menu and reconnect policy. `CambridgeVPNAuto/lion-status.json` in the
same Application Support directory reports route availability, mode, tunnel and menu
state without network identifiers. The menu stays accessible if saving fails.
Preview and App Store builds do not use this integration.

### Read the last connection change

Open the shield menu to see the current VPN state and automatic reconnect setting.
**Last change** shows the latest transition or failed reconnect request and the local
time the running controller observed it. A manual pause, a missing or ambiguous IPSec
profile in the current network location, and a failed reconnect have distinct explanations.
If the controller cannot tell why the VPN disconnected, it says the reason is unknown.

The menu starts with **First check** when no change has been observed in this session.
Unchanged checks preserve the time. An accepted start request alone cannot confirm a
connection. The controller keeps only the latest explanation in memory and clears it
on exit. Saved pause preferences and app rules are independent of this display.

### Stop ConnectionManager and keep the VPN connected

Choose **Stop ConnectionManager…** in the shield menu or Application Connections.
Command-Q in the app window opens the same control. Stop releases the app’s router
and socket filter, quits the controller, and persists across login. macOS takes
over routing, including for apps with saved Block or VPN-only rules. ConnectionManager
can resume automatic reconnect when you open it again. Choose **Apply app rules**
to re-enable your saved rules.

The login agent can restart a controller that crashes. A clean exit leaves it stopped.

If the window or menu is unresponsive, run the recovery command in Terminal.
It works independently of the running app and its network extension.

```sh
/Applications/ConnectionManager.app/Contents/MacOS/CambridgeVPNAuto --stop-manager
```

For permanent removal, run `scripts/archive-installation.sh` from this checkout,
then use Finder to move the app to the Trash and approve macOS’s extension-removal
prompt if shown. The script stops the manager and archives its login registration.
Saved rules and logs remain available for a later reinstall.

The per-app proxy starts when you apply its rules. Opening a network connection
from another app cannot trigger an on-demand restart. If the router stops, check
Application Connections before relying on a saved route and use **Apply app rules**
to restart it.

The current code has been exercised on the maintainer's Mac with Safari Direct, VPN-only,
Block and recovery. Other VPNs and machines need independent validation. Provider-crash
containment, every helper attribution case, IPv6-only networks and all sleep/network-change
cases have incomplete coverage. Use this implementation experimentally.

## Contribute

Fork the repository and send a focused pull request with the exact macOS version,
processor, observed error, VPN type and the checks performed. For VPN unknown, start with
`Sources/CambridgeVPNAuto/VPNService.swift` and `Sources/ConnectionRouter/NetworkState.swift`.
Keep VPN server details, credentials, profiles and local state out of the report.

The maintainer can review your source changes, build the host and extension, sign both
with their Developer ID, notarize the result and return the distribution ZIP. A binary
signed with a different development identity needs the corresponding signing/provisioning
work before it can become a maintainer-signed release.

See [CONTRIBUTING.md](CONTRIBUTING.md), [CHANGELOG.md](CHANGELOG.md) and [LICENSE](LICENSE).
