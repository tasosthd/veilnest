# Veilnest Shield browser extension

## Supported browsers

Chrome, Microsoft Edge and Brave on Windows and macOS. This is a Chromium Manifest V3 extension. Safari requires a separate Safari Web Extension wrapper and is not included in this Chromium build.

## Install once

1. In Veilnest, open Shield and click **Prepare browser extension**. The app copies the extension to your user profile and opens the folder.
2. In Chrome open `chrome://extensions`, in Edge open `edge://extensions`, or in Brave open `brave://extensions`.
3. Enable **Developer mode**.
4. Click **Load unpacked** and select the opened **Veilnest Shield** folder.
5. Pin Veilnest Shield if you want its toolbar control.

Browsers require the user to approve installation. Veilnest cannot silently install an unpublished extension. A store release can remove the Developer mode step after store approval.

## Protection model

- Network filtering compiled from EasyList and EasyPrivacy.
- Rules are split into static rulesets of at most 25,000 rules. The extension enables as many rulesets as Chromium's shared static-rule capacity permits; at least the first 25,000-rule core set is guaranteed by Chromium's documented minimum allowance.
- To protect page performance, generic cosmetic selectors are capped at 1,800 and per-domain selectors at 120; omitted selector counts are recorded in generated metadata.
- Cosmetic filtering removes supported ad placeholders and sponsored page elements.
- YouTube cleanup hides common overlay/companion ad elements and clicks skip controls when YouTube exposes them. It does not claim to defeat every in-stream video ad.
- The extension does not connect to a Veilnest VPN server, send browsing history, or require the native hosts-file helper.

Filter rules are bundled with each Veilnest application release. Re-open the extension folder after updating Veilnest and reload the unpacked extension from the browser's extensions page if the browser has not picked up the updated files.

## Build

From the repository root, run `npm run build:shield-extension -- --version=0.1.33`, then `npm run test:shield-extension` and `npm run test:shield-extension:browser`. The build fetches current EasyList and EasyPrivacy sources over HTTPS, validates regex filters with RE2, compiles supported network rules, and fails rather than silently truncating the network ruleset if browser limits are exceeded. Cosmetic selector caps are reported explicitly in filter metadata.
