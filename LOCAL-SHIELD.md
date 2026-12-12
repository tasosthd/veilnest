# Veilnest Shield Local — Windows and macOS development preview

Shield opens directly from the sidebar, even without an account or VPN connection. The original Open prototype button is also available on the dashboard. A separate optional VPN filtered DNS setting still uses a server. Local Shield blocks 16 exact advertising and tracking hostnames through the native OS hosts file; it does not hide IP addresses, encrypt traffic, block all ads (including YouTube video ads), or count blocked requests. Apps may bypass system name resolution. Rules persist across restart and VPN disconnection.

The existing authenticated, certificate-verified local helper applies a reversible, exact managed section; foreign hosts entries are preserved. Windows uninstall includes cleanup. On macOS, disable Shield before deleting the application or removing the helper.

## macOS setup from the app

Install the trusted Veilnest app in Applications, open Shield, and click Set up and enable Shield. The app installs or upgrades its bundled helper after the macOS administrator prompt is approved. No Terminal interaction is needed. The setup is specific to local Shield; it does not install WireGuard or enable VPN tunneling on a new Mac. The user must disconnect an active VPN before upgrading the helper. Disable Shield before removing the app; the privileged helper is not removed by dragging an app to Trash.

## Release gates

Run the preview CI and verify real OS behavior on disposable Windows and macOS machines: native helper install and upgrade, enable and disable with VPN disconnected, DNS resolution of blocked and allowed hosts, persistence, simultaneous VPN and Shield, removal, cache, conflicting rules and file permissions. CI unit tests do not write the actual hosts file. The engineering-preview release workflow now exercises actual system hosts filtering and restoration on disposable Windows/macOS runners. This is not a comprehensive real-device or security certification.
