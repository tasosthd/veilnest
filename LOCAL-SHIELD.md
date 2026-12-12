# Veilnest Shield

Blocks listed domains on the computer itself. No Veilnest server or account is needed.

| Level | Blocks |
|---|---|
| 1 | Ads / Malware |
| 2 | Ads / Trackers / Malware |
| 3 | Ads / Trackers / Malware / Adult content |

## How it works
The Veilnest service answers DNS on 127.0.0.1 and ::1, and points every network connection at it. Listed names get NXDOMAIN. Other names go to Cloudflare (1.1.1.1), then Quad9, over HTTPS. Local network names, and networks that block encrypted DNS, use the resolver the network provided. No queries are stored.

With the VPN connected, the tunnel uses the same resolver. Disconnect before changing the level.

## Safety
The previous DNS settings are saved before any change and restored when Shield is turned off or Veilnest is uninstalled. The service restores protection after a restart. To restore DNS by hand, run the helper with `shield-off <helper folder>` as administrator.

## Lists
`scripts/build-blocklist.py` uses The Block List Project (Unlicense) and StevenBlack/hosts (MIT). They are downloaded when the app is built, so they update with each release.

## Limits
- DNS filtering cannot remove first-party ads, including many YouTube video ads. The bundled Browser Shield extension helps in Chrome, Edge and Brave.
- A browser or app set to use its own encrypted DNS bypasses the Shield.
- No list contains every ad, tracker or adult site.
- Another program using port 53 prevents Shield from starting.
- macOS needs the one-time administrator setup; existing installations must run it again to update the service.
