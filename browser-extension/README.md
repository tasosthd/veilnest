# Veilnest Shield browser extension

## Supported browsers

Chrome, Microsoft Edge and Brave on Windows and macOS. This is a Chromium Manifest V3 extension. Safari requires a separate Safari Web Extension wrapper and is not included in this package.

## Install once

1. In Veilnest, open Shield and click **Prepare browser extension**. The app copies the extension to your user profile and opens the folder.
2. In Chrome open `chrome://extensions`, in Edge open `edge://extensions`, or in Brave open `brave://extensions`.
3. Enable **Developer mode**.
4. Click **Load unpacked** and select the opened **Veilnest Shield** folder.
5. Pin Veilnest Shield if you want its toolbar control.

Browsers require the user to approve installation. Veilnest cannot silently install an unpublished extension. A store release can remove the Developer mode step after store approval.

## Protection model

- Manifest V3 declarative network rules compiled from EasyList and EasyPrivacy.
- Cosmetic rules remove common ad slots and sponsored placements.
- YouTube cleanup hides common overlay/companion ad elements and clicks skip controls when YouTube exposes them.
- The extension does not connect to a Veilnest VPN server, send browsing history, or require the native hosts-file helper.
- YouTube ad delivery is frequently changed. Unskippable video ads may still appear; this is not represented as guaranteed blocking.

Filter rules are bundled with each Veilnest application release. Re-open the extension folder after updating Veilnest and reload the unpacked extension from the browser's extensions page if the browser has not picked up the updated files.

## Build

From the repository root, run `npm run build:shield-extension -- --version=0.1.33`, then `npm run test:shield-extension`. The build fetches current EasyList and EasyPrivacy sources and compiles supported network rules. It fails rather than silently truncating the ruleset if the browser-safe rule budget is exceeded.
