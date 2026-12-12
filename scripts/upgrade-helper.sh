#!/bin/bash
# Manual developer-preview upgrade. Use only a trusted Veilnest release binary.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
[[ $EUID -eq 0 && $# -eq 1 ]] || { echo 'Usage: sudo upgrade-helper.sh HELPER_BINARY'; exit 1; }
NEW=$1
ROOT=/Library/PrivilegedHelperTools/com.veilnest.app
PLIST=/Library/LaunchDaemons/com.veilnest.app.helper.plist
LABEL=com.veilnest.app.helper
OLD="$ROOT/veilnest-helper"
[[ -d "$ROOT" && ! -L "$ROOT" && -f "$OLD" && ! -L "$OLD" && -f "$PLIST" && ! -L "$PLIST" && -f "$NEW" && ! -L "$NEW" ]] || { echo 'Existing helper or replacement missing; use the installer for a new setup.'; exit 1; }
[[ "$(/usr/bin/stat -f '%u:%Lp' "$ROOT")" == '0:700' && "$(/usr/bin/stat -f '%u:%Lp' "$OLD")" == '0:700' ]] || { echo 'Unexpected helper permissions'; exit 1; }
[[ "$(/usr/bin/stat -f '%u' "$PLIST")" == '0' ]] || { echo 'Unexpected launch daemon owner'; exit 1; }
[[ ! -e "$ROOT/veilnest.conf" ]] || { echo 'Disconnect the VPN and recover before upgrading.'; exit 1; }
umask 077
STAGE=$(/usr/bin/mktemp "$ROOT/.upgrade.XXXXXXXX")
BACKUP=$(/usr/bin/mktemp "$ROOT/.backup.XXXXXXXX")
STOPPED=0
SWAPPED=0
cleanup() {
  result=$?
  trap - EXIT
  if [[ "$result" -ne 0 ]]; then
    if [[ "$SWAPPED" -eq 1 ]]; then
      /bin/launchctl bootout "system/$LABEL" >/dev/null 2>&1 || true
      /bin/mv -f "$BACKUP" "$OLD" || { echo 'Manual recovery required; backup retained'; exit 1; }
    fi
    if [[ "$STOPPED" -eq 1 ]]; then /bin/launchctl bootstrap system "$PLIST" || echo 'Restart the helper manually'; fi
  fi
  /bin/rm -f "$STAGE" "$BACKUP"
  exit "$result"
}
trap cleanup EXIT
/usr/bin/install -o root -g wheel -m 700 "$NEW" "$STAGE"
/usr/bin/install -o root -g wheel -m 700 "$OLD" "$BACKUP"
/bin/launchctl bootout "system/$LABEL"
STOPPED=1
"$OLD" recover "$ROOT"
/bin/mv -f "$STAGE" "$OLD"
SWAPPED=1
LIST="$(/usr/bin/dirname "$NEW")/../../shield/blocklist.bin"
[[ ! -f "$LIST" ]] || /usr/bin/install -o root -g wheel -m 600 "$LIST" "$ROOT/shield.bin"
/bin/launchctl bootstrap system "$PLIST"
/bin/launchctl print "system/$LABEL" >/dev/null
echo 'Helper upgraded. Open Shield in Veilnest and check its status.'
