# Veilnest Shield Local — Windows and macOS development preview

Shield opens directly from the sidebar, even without an account or VPN connection. The original Open prototype button is also available on the dashboard. A separate optional VPN filtered DNS setting still uses a server. Local Shield blocks 16 exact advertising and tracking hostnames through the native OS hosts file; it does not hide IP addresses, encrypt traffic, block all ads (including YouTube video ads), or count blocked requests. Apps may bypass system name resolution. Rules persist across restart and VPN disconnection.

The existing authenticated, certificate-verified local helper applies a reversible, exact managed section; foreign hosts entries are preserved. Windows uninstall includes cleanup. On macOS, disable Shield before deleting the application or removing the helper.

## macOS development setup (trusted build only)

A macOS DMG does not automatically install the privileged helper. On Apple Silicon, from an installed trusted build in /Applications:

```bash
cd /Applications/Veilnest.app/Contents/Resources
# New Shield-only installation; no WireGuard CLI or VPN node required:
sudo /bin/bash install-helper.sh "$PWD/native/arm64/veilnest-helper" "$(id -un)"
# OR upgrade an existing helper, with the VPN disconnected:
sudo /bin/bash upgrade-helper.sh "$PWD/native/arm64/veilnest-helper"
```

Intel uses native/x64. The Shield-only setup does not install WireGuard and cannot create VPN tunnels until the full VPN helper setup is performed. To replace it with a full helper, first disable Shield, recover and remove the Shield-only helper using the README's manual removal instructions, then install the full helper. Before manual removal, if the app is unavailable, the installed helper supports `sudo /Library/PrivilegedHelperTools/com.veilnest.app/veilnest-helper local-shield-off /Library/PrivilegedHelperTools/com.veilnest.app`. Do not delete the helper if cleanup fails.

## Release gates

Run the preview CI and verify real OS behavior on disposable Windows and macOS machines: native helper install and upgrade, enable and disable with VPN disconnected, DNS resolution of blocked and allowed hosts, persistence, simultaneous VPN and Shield, removal, cache, conflicting rules and file permissions. CI unit tests do not write the actual hosts file. The engineering-preview release workflow now exercises actual system hosts filtering and restoration on disposable Windows/macOS runners. This is not a comprehensive real-device or security certification.
