# Lumen

Lumen is an iPhone and iPad IPTV player for sources you already have. It is a player only. The app ships with **no channels, no playlists, and no movies or series**. You add an M3U/M3U8 playlist or an Xtream Codes login, and Lumen organizes that library on the device.

It targets **iOS 18 and iPadOS 18**.

## What it does

- Add an M3U or M3U8 playlist by URL, import an M3U file, or sign in to Xtream Codes (server, username, password).
- Store Xtream passwords and parental-control PINs in the Keychain.
- Sort entries into Live TV, Movies, and Series, with categories, logos, and season/episode grouping when the playlist or API provides them.
- Tabs for Home (Continue Watching, Favorites, recent channels), Live TV, Movies, Series, Search, and Settings.
- Now/next on each channel, and a simple guide grid, from XMLTV or an Xtream `xmltv.php` guide.
- Playback with AVPlayer: Picture in Picture (including when you leave the app) and AirPlay.
- Favorites, watch history, and resume positions in SwiftData, kept per profile.
- More than one profile. Each profile can hide categories that look like adult content until a 4-digit PIN is entered.
- Follow a series and get a **local** notification when a later refresh finds a new episode id.
- A wider iPad layout with a sidebar.

## What is stubbed

- **MobileVLCKit is not linked.** Raw MPEG-TS (`.ts`) and containers AVPlayer does not decode (MKV, AVI, and similar) show an explanation and a “Try with AVPlayer” action. Xtream live TV defaults to HLS (`.m3u8`), which AVPlayer can play. See [Docs/VLCKit.md](Docs/VLCKit.md).
- **Gzipped XMLTV (`.xml.gz`) is rejected** with a message asking for an uncompressed guide. Requests send `Accept-Encoding: identity`.
- No catch-up/archive playback, no Stalker portal, no Plex/Jellyfin/Emby, no iCloud household sync, no Trakt.

## Layout

| Path | Role |
| --- | --- |
| `Sources/IPTVCore` | M3U parser, XMLTV parser, Xtream client, catalog assembly, search, playback strategy. No UI and no bundled content. |
| `Tests/IPTVCoreTests` | Unit tests for those pieces. They run on Linux and macOS with `swift test`. |
| `App` | SwiftUI app: SwiftData, Keychain, AVPlayer, tabs, guide. |
| `project.yml` | XcodeGen spec. Generates `Lumen.xcodeproj`. |
| `Docs/VLCKit.md` | How a VLC-based player would be added. |
| `Docs/PrivacyPolicy.md` | Draft policy to host before TestFlight. |

Parsing and the Xtream API client live in the Swift package so they can be tested without the iOS SDK. The iOS app imports that package.

## Tests

On macOS or Linux, with Swift 6:

```bash
swift test
```

Or `make test`.

The tests cover the M3U parser (attributes, titles that contain commas, series grouping, adult categories), the XMLTV parser (time zones, now/next, entities, doctypes), and the Xtream client (URL encoding, auth, mixed id types, VOD, series episodes, short EPG) using a fake HTTP transport. They do not call a real server.

**This repository was developed on Linux. The package tests are the part that can actually be executed here. The iOS app was not compiled, because this machine has no Xcode or iOS SDK.** The app code is written for the iOS 18 SDK (SwiftUI, SwiftData, AVKit) and checked by hand against those APIs. Build it once in Xcode before you treat a device install as done.

## Open and run in Xcode

You need a Mac with **Xcode 16** or newer (iOS 18 SDK).

```bash
brew install xcodegen
xcodegen generate
open Lumen.xcodeproj
```

`xcodegen generate` reads `project.yml` and writes `Lumen.xcodeproj`. That project is not committed; regenerate it after a clone.

1. Select the **Lumen** scheme.
2. Choose an iPhone or iPad simulator on iOS 18 or newer.
3. Set your team under Signing & Capabilities if Xcode asks. A simulator build can use a personal team.
4. Run.

The first screen is empty on purpose. Use **Add a source** and point it at a playlist you are allowed to watch. Nothing is fetched until you do that.

To run the package tests inside Xcode, open `Package.swift` as a separate workspace, or run `swift test` in Terminal. The app scheme builds the app and links `IPTVCore`.

## Install on a device

Connect the iPhone, select it as the run destination, and choose a team:

- **Free Apple ID.** Xcode installs a development build. It expires after about 7 days, then you run it from Xcode again. Local notifications and the Keychain work. You do not get TestFlight.
- **Paid Apple Developer Program.** The same Run button installs a development build that lasts longer, and you can archive for TestFlight or Ad Hoc.

Trust the developer certificate on the device if iOS asks: Settings → General → VPN & Device Management.

Lumen allows plain HTTP (`NSAllowsArbitraryLoads`) because many playlists and Xtream panels are still served that way. Playback goes to whatever host is in the playlist you add.

## TestFlight

1. Enroll in the [Apple Developer Program](https://developer.apple.com/programs/).
2. In Xcode, set the Lumen target’s **Team** and confirm the bundle id `app.lumen.player` (change it in `project.yml` if you need your own).
3. Host [Docs/PrivacyPolicy.md](Docs/PrivacyPolicy.md) at a public URL and put that URL in App Store Connect. Replace the contact line first.
4. Product → Archive. Distribute → App Store Connect → Upload.
5. In App Store Connect, wait for processing, then add yourself as an internal tester. Internal testing does not require Beta App Review. External testing does.
6. Export compliance: the app sets `ITSAppUsesNonExemptEncryption` to false. It only uses HTTPS through the operating system, plus whatever your own playlist servers require. Confirm that still matches what you ship if you add more networking later.

Suggested review note, since IPTV players are rejected when they bundle unlicensed streams:

> Lumen is a media player only. It does not include, host, or sell any channels, playlists, or video. The binary contains no stream URLs. Reviewers can add their own M3U URL or Xtream login from Add Source. Account credentials stay in the Keychain on device.

## Profiles and adult categories

The first launch creates a profile named Main with adult categories hidden. The check looks for words such as `xxx`, `porn`, `18+`, and a standalone `adult`. **Adult Swim** is left visible. The filter is a heuristic, not a content rating.

Turning the filter off asks for a 4-digit PIN, created the first time and stored in the Keychain. Deleting the profile deletes that PIN. The last remaining profile cannot be deleted.

## Series alerts

Follow on a series page asks for notification permission and remembers the episode ids already present. The next refresh notifies only about ids that were not in that set, so the existing season does not fire a notification for every episode. Notifications are local. There is no push server.

## Build note

`xcodebuild` and the iOS simulator are not available in the environment that produced this project. If `swift test` passes and Xcode reports an error in `App/`, the failure is in the SwiftUI target; the parsers themselves are covered by the package tests.
