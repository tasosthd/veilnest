#!/bin/bash
# Only run on a disposable GitHub-hosted macOS runner. Exercises the real OS hosts file.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_OS:-}" == macOS ]] || { echo 'CI runner only'; exit 1; }
case "$(uname -m)" in arm64) arch=arm64;; x86_64) arch=x64;; *) exit 1;; esac
BIN="$PWD/native-dist/$arch/veilnest-helper"
ROOT=$(mktemp -d)
BEFORE="$ROOT/original-hosts"
cp /private/etc/hosts "$BEFORE"
if grep -Fq 'VEILNEST LOCAL SHIELD V1' "$BEFORE"; then echo 'Unexpected existing rules'; exit 1; fi
cleanup() {
  result=$?
  trap - EXIT
  sudo "$BIN" local-shield-off "$ROOT" || result=1
  cmp -s "$BEFORE" /private/etc/hosts || { echo 'Hosts restore verification failed'; result=1; }
  rm -rf "$ROOT"
  exit "$result"
}
trap cleanup EXIT
sudo "$BIN" local-shield-on "$ROOT"
grep -Fq '0.0.0.0 ad.doubleclick.net' /private/etc/hosts
python3 - <<'PY'
import socket
result = socket.getaddrinfo('ad.doubleclick.net', None, socket.AF_INET)
assert result and all(x[4][0] == '0.0.0.0' for x in result), 'OS resolver failed to block test domain'
PY
sudo "$BIN" local-shield-off "$ROOT"
cmp "$BEFORE" /private/etc/hosts
echo 'Real macOS Local Shield enabled, blocked domain resolved locally, original hosts restored.'
