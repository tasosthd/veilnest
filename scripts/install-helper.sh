#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
[[ $EUID -eq 0 ]] || { echo 'Run with sudo'; exit 1; }
if [[ $# -eq 2 ]]; then
  HELPER=$1; USER_NAME=$2; SHIELD_ONLY=1
elif [[ $# -eq 5 ]]; then
  HELPER=$1; WG=$2; QUICK=$3; GO=$4; USER_NAME=$5; SHIELD_ONLY=0
else
  echo 'Usage: sudo install-helper.sh HELPER_BINARY CLIENT_USER (Shield only) or HELPER_BINARY WG WG_QUICK WIREGUARD_GO CLIENT_USER'
  exit 1
fi
[[ "$USER_NAME" =~ ^[a-zA-Z0-9._-]+$ && "$USER_NAME" != root ]] || exit 1
HOME_DIR=$(dscl . -read "/Users/$USER_NAME" NFSHomeDirectory | sed 's/^NFSHomeDirectory: //'); [[ "$HOME_DIR" == /Users/* ]] || exit 1
ROOT=/Library/PrivilegedHelperTools/com.veilnest.app; [[ ! -e "$ROOT" ]] || { echo 'Helper already exists; recover and uninstall first'; exit 1; }
umask 077; install -d -o root -g wheel -m 700 "$ROOT" "$ROOT/tools"
install -o root -g wheel -m 700 "$HELPER" "$ROOT/veilnest-helper"
if [[ "$SHIELD_ONLY" -eq 0 ]]; then
  install -o root -g wheel -m 700 "$WG" "$ROOT/tools/wg"
  install -o root -g wheel -m 700 "$QUICK" "$ROOT/tools/wg-quick"
  install -o root -g wheel -m 700 "$GO" "$ROOT/tools/wireguard-go"
fi
# Packaged apps keep the Shield database in Resources, two levels above the helper.
LIST="$(dirname "$HELPER")/../../shield/blocklist.bin"
[[ ! -f "$LIST" ]] || install -o root -g wheel -m 600 "$LIST" "$ROOT/shield.bin"
"$ROOT/veilnest-helper" init "$ROOT"
CLIENT="$HOME_DIR/Library/Application Support/Veilnest"; sudo -u "$USER_NAME" mkdir -p "$CLIENT"
# Stream to user-owned destination without following user symlinks as root.
sudo -u "$USER_NAME" /bin/sh -c 'umask 077; cat > "$1/helper-token"' _ "$CLIENT" < "$ROOT/token"
sudo -u "$USER_NAME" /bin/sh -c 'umask 077; cat > "$1/helper-cert.pem"' _ "$CLIENT" < "$ROOT/cert.pem"
PLIST=/Library/LaunchDaemons/com.veilnest.app.helper.plist
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>Label</key><string>com.veilnest.app.helper</string><key>ProgramArguments</key><array><string>$ROOT/veilnest-helper</string><string>serve</string><string>$ROOT</string></array><key>RunAtLoad</key><true/><key>KeepAlive</key><true/><key>ThrottleInterval</key><integer>5</integer></dict></plist>
PL
chown root:wheel "$PLIST"; chmod 644 "$PLIST"; launchctl bootstrap system "$PLIST"
echo 'Helper installed. Check helper in Veilnest Settings.'
