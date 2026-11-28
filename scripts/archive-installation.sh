#!/bin/zsh
set -euo pipefail

agent="$HOME/Library/LaunchAgents/com.wjli.cambridge-vpn-auto.plist"
app="/Applications/ConnectionManager.app"
[[ -d "$app" ]] || app="$HOME/Applications/ConnectionManager.app"
binary="$app/Contents/MacOS/CambridgeVPNAuto"
if [[ -e "$agent" ]]; then
    entry=$(/usr/bin/plutil -extract ProgramArguments.0 raw -o - "$agent")
    if [[ "$entry" != "$binary" ]]; then
        print -u2 "The login item points to a different executable. Its registration was retained."
        exit 1
    fi
fi

# First stop the controller and remove only its own network configurations.
# Finder handles the system-extension uninstall when the user removes the app.
"$binary" --stop-manager
if [[ -e "$agent" ]]; then
    root="$HOME/Workspace/discarded/ConnectionController"
    /bin/mkdir -p "$root"
    if [[ "$(/usr/bin/stat -f %d "$agent")" != "$(/usr/bin/stat -f %d "$root")" ]]; then
        print -u2 "The discard location is on a different filesystem. The login item was retained."
        exit 1
    fi
    archive=$(/usr/bin/mktemp -d "$root/uninstall-XXXXXXXX")
    destination="$archive${agent}"
    /bin/mkdir -p "${destination:h}"
    print -r -- "Original login item: $agent" "Archived login item: $destination" > "$archive/README.md"
    print -r -- "To restore login startup, move the plist back after reinstalling the app, then reopen ConnectionManager." >> "$archive/README.md"
    /bin/mv "$agent" "$destination"
    print "Login item archived in $archive"
fi
print "To finish removal, select $app in Finder and choose Move to Trash. Approve macOS's extension removal if prompted."
print "Your saved app choices and controller log are retained."
