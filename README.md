# Veilnest desktop — engineering preview

Product `Veilnest` · `com.veilnest.app` · public `tasosthd/veilnest` · private companion `tasosthd/veilnest-backend` (Railway + Linux VPS nodes). Inspired by the reference recordings' simple VPN dashboard, not a Proton clone. No backend secrets in this repository. **Do not distribute this build as a production privacy product until the release gates below pass.**

## 1. Push and configure GitHub
Deploy the private backend first using its README. Create an empty PUBLIC `tasosthd/veilnest` and a private `tasosthd/veilnest-backend`. In the desktop repository GitHub Settings → Secrets and variables → Actions:

- Repository variable `VEILNEST_API_URL`: actual Railway HTTPS origin (without a path).
- Repository secret `BACKEND_REPO_TOKEN`: fine-grained read-only token for the private backend (Contents: read). Required because the workflow tests against real backend source. No token in Git or frontend. The public workflow must never upload backend source/artifacts.
- Optional signing secrets listed below. Restrict write access, require reviewed changes and protect main. Do not expose private backend source in build logs.

Then from this directory (Node 22+, npm and Git installed):

```bash
npm install --package-lock-only --ignore-scripts
npm ci
npm run lint
npm test
git init -b main
git add .
git commit -m "Veilnest desktop MVP source"
git remote add origin https://github.com/tasosthd/veilnest.git
git push -u origin main
```

The desktop lockfile is intentionally not fabricated: npm registry DNS was unavailable in the build environment. The first command generates the real dependency lock; commit it for reproducible builds. The CI can bootstrap the first lock if omitted and passes that exact lock to the matrix, but commit it locally as above. Update dependencies deliberately and audit advisories. The backend has its real lockfile already (no external dependencies). The GitHub workflow checks JS syntax/ESLint, core tests, source Electron integration and Linux packaged test against the private backend; then it computes the next patch tag and publishes once. Mac and Windows build jobs share that version and upload to the same public GitHub release. First release v0.1.0; subsequent pushes increment patch automatically. If the build fails after release creation, release may be incomplete; rerun failed jobs, or remove incomplete release manually after checking clients have not received it. Published releases are visible before both matrices finish (as requested); staging and atomic promotion are safer for a production channel. No hand tagging required. GitHub concurrency allows one running and one pending run; GitHub can cancel an older pending run when superseded, so it is not an unlimited FIFO queue.

## 2. Run and build locally

```bash
# bash/zsh
export VEILNEST_API_URL=https://YOUR-RAILWAY-DOMAIN
npm run prepare:renderer
npm start
# Build on each target OS with Go installed:
npm run dist
```

PowerShell:

```powershell
$env:VEILNEST_API_URL='https://YOUR-RAILWAY-DOMAIN'
npm run prepare:renderer
npm start
npm run dist
```

Replace `YOUR-RAILWAY-DOMAIN` with actual domain. The production app refuses an absent/non-HTTPS API origin. The native helper is **not** installed by the one-click NSIS/DMG at this stage; see the admin installation below. Sign in, verify email, see online locations after provisioning. The UI shows an honest error if the helper is not installed. No real tunnel on Linux (CI only). Test commands, with backend at `../veilnest-backend`:

```bash
npm test
xvfb-run -a npm run test:e2e
```

The E2E suite uses actual backend code with a fake email delivery, signed mock node and explicitly simulated helper. A Linux packaged build can use the simulation only with both test environment flags; Windows/macOS packaged builds never allow it. No mock protection claim. The workflow tests source and packaged Linux; native Windows/macOS must still be exercised physically. Tests were authored but could not be run in the current environment because npm DNS failed.

## 3. Native helper installation (preview only)

The helper is a Go binary with certificate-verified TLS on loopback and an authenticated local credential. Only the main process can use it via a narrow IPC API. It validates the exact WireGuard config shape, never executes arbitrary renderer-supplied commands, writes config inside a protected root-owned directory, and uses the official WireGuard tunnel implementation. A watchdog attempts cleanup after 90 seconds without authenticated app heartbeat. The installer scripts require administrative privileges, and should only be used with trusted built/signed files. **For public launch, replace manual setup with signed, authenticated installer integration, OS-managed privilege checks and independent review.** Same-user malware is outside the threat model. The helper certificate/key and client token are generated once at install.

### Windows 10/11
1. Install the official signed WireGuard from https://www.wireguard.com/install/ . Ensure its `wireguard.exe` and `wg.exe` are under Program Files/WireGuard. Use a matching architecture.
2. Install Veilnest NSIS or build from source. In regular PowerShell run `whoami` and `$env:LOCALAPPDATA` to identify the intended desktop user. Locate `install-helper.ps1` and `native/x64/veilnest-helper.exe` or `native/arm64/veilnest-helper.exe` under the installed app's `resources` folder (or `scripts/` and `native-dist/` in source). Verify file signatures and integrity before elevation; unsigned preview is for your own isolated test machine only.
3. In an Administrator PowerShell (same machine), execute the following from the trusted resources directory, replacing the account/path with the output from step 2:

```powershell
.\install-helper.ps1 -HelperExe '.\native\x64\veilnest-helper.exe' -ClientUser 'COMPUTER\YourUser' -ClientLocalAppData 'C:\Users\YourUser\AppData\Local'
```

If running from source, substitute `scripts\install-helper.ps1` and `native-dist\x64\veilnest-helper.exe`. The script provisions a SYSTEM scheduled task at boot; the actual WireGuard tunnel uses the official `WireGuardTunnel$veilnest` service. This is not a custom SCM service and there is no automated elevation from the app. The official WireGuard `/0` routes enable its tunnel-specific blocking behavior when selected; turning off the toggle uses split default routes. Actual Windows firewall and IPv6 behavior are unverified. No always-on permanent firewall after disconnection. Official driver signing is already supplied by WireGuard; your own helper and installer still need signing.

Emergency recovery if disconnected UI cannot restore network, in Administrator PowerShell:

```powershell
Stop-ScheduledTask -TaskName VeilnestHelper
& "$env:ProgramFiles\WireGuard\wireguard.exe" /uninstalltunnelservice veilnest
& "$env:ProgramFiles\VeilnestHelper\veilnest-helper.exe" recover "$env:ProgramFiles\VeilnestHelper"
```

If uninstalling, additionally unregister the task (`Unregister-ScheduledTask -TaskName VeilnestHelper -Confirm:$false`), remove only the VeilnestHelper directory after confirming tunnel service removal, remove helper-token/helper-cert.pem from the desktop user's Veilnest local app data, uninstall app. Do not reset unrelated Windows firewall rules. Reinstall helper to restore service. If Windows Installer/SmartScreen blocks unsigned software, do not instruct consumers to bypass it.

### macOS (Intel and Apple Silicon)
1. Install trusted WireGuard CLI (`brew install wireguard-tools wireguard-go`) using Homebrew on your development Mac. Verify the tools and helper binaries before elevating. A release must package and sign vetted tools instead of trusting arbitrary paths. `wg-quick` will be copied into root-owned storage along with `wg` and `wireguard-go`; no root execution from a user-writable Homebrew folder afterward.
2. Open the DMG, install Veilnest. From Terminal, select matching x64/arm64 resource directory. Example for Apple Silicon:

```bash
cd /Applications/Veilnest.app/Contents/Resources
sudo bash install-helper.sh "$PWD/native/arm64/veilnest-helper" "$(command -v wg)" "$(command -v wg-quick)" "$(command -v wireguard-go)" "$(id -un)"
```

Intel: use `native/x64`. In source use `scripts/install-helper.sh` and `native-dist/...`. Installer creates root-owned launchd daemon. macOS kill switch is intentionally unavailable; WireGuard uses wg-quick routing and DNS and routes IPv6 into the tunnel, but DNS/IPv6 leak protection cannot be claimed until tested. Apple Developer ID Application and notarization are needed for trustworthy distribution outside App Store; a signed installer/package and proper privileged helper lifecycle are release requirements. Manual local sudo installation on your own test machine does not itself require Apple Developer membership. SMAppService/SMJobBless integration, updater-safe helper upgrade and dedicated macOS firewall controls are not implemented. Do not bypass Gatekeeper for customers.

Emergency recovery (admin Terminal):

```bash
sudo launchctl bootout system /Library/LaunchDaemons/com.veilnest.app.helper.plist
sudo /Library/PrivilegedHelperTools/com.veilnest.app/veilnest-helper recover /Library/PrivilegedHelperTools/com.veilnest.app
```

If uninstalling, after successful recovery remove `/Library/LaunchDaemons/com.veilnest.app.helper.plist`, `/Library/PrivilegedHelperTools/com.veilnest.app`, and the two helper client credential files in `~/Library/Application Support/Veilnest/`; then remove the app. If recovery fails, inspect the WireGuard interface and DNS settings with a qualified operator; never flush unrelated system firewall rules. Reinstall helper to restore daemon.

## 4. Releases and signing

- Windows: one-click per-user NSIS x64/arm64; Mac universal DMG+ZIP. Build matrices specified in `.github/workflows/release.yml`. Native helpers built separately for both architectures and included as resources. Signing not verified. Set `WIN_CSC_LINK` and `WIN_CSC_KEY_PASSWORD` for Windows; configure a trustworthy code-signing certificate/service. Set `CSC_LINK`, `CSC_KEY_PASSWORD`, `APPLE_ID`, `APPLE_APP_SPECIFIC_PASSWORD`, `APPLE_TEAM_ID` for macOS. Secrets are exported only if non-empty; unsigned Mac disables identity discovery. Notarization hook skips missing credentials. Inspect signed nested helpers and all executables separately; electron-builder's app signing does not prove that the Windows helper resource itself has an Authenticode signature. A public release requires this verification and a signed installer path. Apple notarization credentials alone do not sign code.
- Auto updater uses GitHub releases with autoDownload, card progress and explicit restart. Auto-install-on-quit is enabled only after a successful disconnect to prevent losing network or updating mid-transition; an update restart is refused while the tunnel is not disconnected. Background status is quiet until ready. Linux test build doesn't get a published release. Actual downloaded update, signature and relaunch have not been tested; macOS auto-update generally requires signing. Verify old-to-new version across architectures and ensure assets/metadata match. Update errors should never be interpreted as protection status.
- No automatic elevated helper update; use separate signed migration/upgrade installer before changing helper protocol. The app can work with an installed matching helper. Release pipeline must be exercised in GitHub before calling it successful. For CI credentials, protect workflow branches and review supply chain changes.

## 5. What is done versus what is still required

Implemented source: account email/password + verification, device key generation/encrypted storage, device list/revoke, server selection, connection state with confirmed handshake, disconnect, timer, IP observed by API, Windows optional official tunnel firewall, macOS route/DNS approach (not proven), tray, shortcut, launch at login, persistence, reconnect attempt when auto-connect enabled, diagnostics, billing portal/Checkout, updater UI and release pipeline. No renderer access to key/helper/API cookies. CSP and custom scheme with sender validation. Windows and Mac helper source and manual install scripts. No placeholder buttons; unavailable features are disabled or return an explicit error. No server geographic ping measurement; load is allocated peer capacity and automatic selection picks lowest online load.

Local evidence: backend tests and core tests pass; JS syntax checks and shell syntax checks pass; native Go builds attempted and results recorded in VERIFICATION.md. No live Railway, Stripe, Resend, actual Linux node, Electron packaging, signed installer, real updater or Windows/macOS tunnel was verified here. npm registry DNS unavailable, so no desktop dependency installation, ESLint execution or Playwright Electron execution. A browser-only renderer smoke test was attempted, but Chromium blocked both local HTTP and file navigation by administrator policy; no renderer interaction test is claimed. No public release yet. Do not claim production-ready or guaranteed kill switch/DNS/IPv6 leak protection.

Required before public beta: signed automatic privilege setup, macOS kill switch, true multi-platform leak tests with packet capture, real helper status and watchdog recovery, retry/timeout behavior, actual sleep/resume/hotspot, credentials storage and installer ACL review, Stripe billing reconciliation and abuse controls, password reset and account deletion, accessibility checks, security review. Verify Windows x64/ARM64 and Mac Intel/ARM64, two real VPS nodes, Railway volume persistence/restore, Stripe test mode, correct source IP behind Railway, email verification, subscriptions and expiry. Kill app and helper while connected, reboot and test recovery; simulate API outage and node outage. Confirm no real traffic or DNS logs in VPS/infra configuration. Run a small closed beta first.
