# Local verification record — 2026-12-08

## Passed
- Node 22.16.0 backend `npm ci` (dependency-free lock), `npm test`: 3 test cases covering IP allocation/exhaustion, Stripe signature mutation/window rejection, and real HTTP/SQLite account verification, signed node synchronization/replay, peer configuration acknowledgement, plan expiration/revocation, webhook replay.
- Desktop `npm test`: 3 test cases covering OpenSSL X25519 public key derivation, WireGuard configuration injection rejection, mocked helper state transitions, key privacy, expired-plan gating, updater state reducer.
- Go `go test -v ./...`: 2 test cases covering helper config validation, injected directives/invalid endpoints, unsupported kill switch rejection, local certificate generation/hostname and refusing credential overwrite.
- Go cross-compiled helper for Windows amd64 and arm64; macOS amd64 and arm64. Cross-compiling is not executing on those operating systems.
- Node syntax checks, Bash syntax checks for provisioning and macOS installer.

## Blocked / not verified
- npm registry DNS EAI_AGAIN; Electron, electron-builder, electron-updater, ESLint and Playwright npm dependencies could not be installed. No fabricated desktop lockfile. No Electron launch, packaging, GitHub release or update execution. Workflow and tests are supplied for actual execution. Dependency versions and compatibility must be confirmed by npm.
- Browser-only renderer smoke attempt blocked by Chromium administrative policy on both local HTTP and file URL; no visual verification or interaction pass claimed.
- No real Windows/macOS machine, Linux VPN VPS, Railway deployment, payment/email credentials, installer signing identity, notarization or packet capture. Native helpers cross-compiled, not executed on Windows/macOS. Windows helper is a SYSTEM scheduled task controlling official WireGuard tunnel service, with manual one-time administrator setup; macOS root launchd daemon uses manually installed WireGuard tools. Signed automated helper integration and macOS kill switch are missing. Windows kill switch, DNS/IPv6 behavior, recovery, actual firewall/NAT and real data-plane routing remain unverified.
- No actual paid subscription lifecycle or Stripe/Resend calls verified, only local signed webhook checks; password hashing is built-in scrypt, not requested bcrypt/Argon2. No password reset/account deletion UI. See README and private backend docs for further limitations.

## Release decision
Engineering preview source only. Do not sell or distribute to consumers as a proven secure VPN. Complete the documented release gates first.

## Follow-up verification — Windows service and network safety

The installer checks the SYSTEM startup task and cleans up orphaned helper processes from the exact installed path. The app retries only read-only status probes on transient transport errors. CI exercises the task stop/start lifecycle with authenticated HTTPS, not a physical reboot. On a real Windows machine, disconnect, reboot, sign in without elevation, connect, and compare the app's public IP with an independent IP check. Run DNS and IPv6 leak tests on each supported network type. For Windows kill-switch testing, use a disposable test machine or a local console: establish a tunnel, observe continuous traffic, temporarily interrupt only the VPN endpoint while keeping the underlying network available, verify no traffic escapes through the original public IP, restore the endpoint and verify recovery. Also test sleep/resume and process failure. A normal manual disconnect is not a kill-switch failure test. Record results; do not claim no leaks or a verified kill switch from a handshake alone.

## Existing-node feature release checks
- Windows: clean install, service restart, uninstall, physical reboot, reconnect, signed update and rollback/recovery. CI restart is not a physical reboot.
- Kill switch: from a locally controlled client, confirm the normal exit IP, interrupt the node's WireGuard UDP path at the server or upstream firewall, test new IPv4/IPv6/DNS requests and restore the path. Do not remove the tunnel or its firewall during the failure test. Verify explicit disconnect restores connectivity. The Windows WireGuard firewall only applies while the tunnel service exists; helper watchdog/service crash/reboot protection is not an always-on kill switch. Automatic recovery does not remove a kill-enabled tunnel on error. Test crash cases separately.
- Shield: activate the node capability only after verifying filtered and normal DNS, no public listener, reboot persistence, and no leaks. The client must reject unavailable Shield rather than silently fall back. DNS filtering is not a guarantee of blocking all ads.
- Traffic: compare local WireGuard counters and UI values during transfer and idle; no speed-test traffic is generated. Old helpers without counters display unavailable values.
- macOS: universal packaging fix is not equivalent to a self-contained signed VPN installer. Native engine installation, kill switch and real-device validation remain outstanding.
- Per-app split tunneling requires a separate routing/filtering design (Windows WFP or platform-native equivalents) and coexistence tests with kill switch. Do not simulate it with a cosmetic toggle.
