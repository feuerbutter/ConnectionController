# Changelog

## 2.1.3 (16) — 28 November 2026

- Removed the per-app proxy’s catch-all on-demand start rule, including from
  existing ConnectionManager profiles at startup.
- Added Stop ConnectionManager to the app window, menu bar and Command-Q, plus
  a standalone Terminal recovery command. Stop releases the app's network
  configurations and preserves the system VPN and saved app rules.
- Made an intentional stop persist across login and updated the removal helper
  for the signed app in Applications.

## Source update — 14 November 2026

- Renamed the GitHub repository to ConnectionController while retaining its public history.
- Imported the current ConnectionManager app, per-app router/filter, tests, resources,
  signing and installation scripts, and App Store Xcode variant.
- Documented native IPSec discovery, local preview, signing requirements, friend-to-maintainer
  contribution workflow, and diagnostics for VPN unknown.
- Updated macOS CI for the imported Swift package and existing core checks.


## 0.1.0

- Initial reusable macOS menu-bar controller.
- Persistent selection among enabled native VPN profiles using service IDs.
- Manual pause, bounded reconnect backoff, wake recovery, and command deadlines.
- Generic per-user installer and recoverable uninstall.
- Local-only settings, macOS CI with checkout v7, issue templates, and contribution guide.
