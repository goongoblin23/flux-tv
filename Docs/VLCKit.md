# VLC fallback plan

Lumen plays with **AVPlayer** (AVKit). That covers the streams most playlists can expose as HLS or progressive MP4/MOV, and it is what provides Picture in Picture and AirPlay.

`PlaybackStrategy` in `IPTVCore` sends these to AVPlayer:

- `.m3u8`, `.m3u`, `.mp4`, `.mov`, `.m4v`
- MIME types containing `mpegurl`, `mp4`, or `quicktime`

It sends these to the VLC fallback:

- `.ts`, `.mts`, `.m2ts`, `.mpeg`, `.mpg` (raw MPEG-TS)
- `.mkv`, `.avi`, `.wmv`, `.flv`, `.mpd`
- MIME types containing `mp2t`, `mpegts`, `matroska`, or `x-msvideo`

The app does **not** link MobileVLCKit. `VLCFallback.isLinked` is `false`. When a URL is classified as a fallback stream, playback shows an explanation and a **Try with AVPlayer** action. AVPlayer sometimes still opens a `.ts` URL if the server is actually sending HLS, which is why the action exists.

Xtream sources default to **Prefer HLS**, so live URLs are built as `…/live/user/pass/id.m3u8` instead of `.ts`. Leave that on unless a provider only offers MPEG-TS.

## Why it is not bundled

- MobileVLCKit adds a large binary (on the order of 100 MB) and a noticeable App Store download.
- Linking it well means choosing LGPL-compatible dynamic linking, shipping the license notices, and letting users replace the library. That is real packaging work, not a one-line dependency.
- This environment cannot compile the iOS app, so a half-integrated binary would not be verifiable here.

## How to add it later

1. Add MobileVLCKit with Swift Package Manager or CocoaPods. Confirm the version supports your Xcode and iOS 18.
2. In `App/Playback/VLCFallback.swift`, set `isLinked` from a real availability check and add a player view behind `#if canImport(MobileVLCKit)`.
3. Implement the same chrome Lumen already has: close, AirPlay is AV-only so keep AVPlayer for HLS, and use VLC’s own picture-in-picture or external playback hooks for the fallback path.
4. Teach `PlayerScreen` to construct the VLC view when `PlaybackStrategy.engine(for:)` returns `.vlcFallback` and `VLCFallback.isLinked` is true, instead of showing the explanation.
5. Keep AVPlayer for HLS. Do not route `.m3u8` through VLC unless you have a measured reason; AVPlayer’s Picture in Picture and AirPlay are the native path.
6. Archive a Release build and confirm the app still launches on a device. GPL/LGPL obligations travel with the binary you ship.

Until that work is done, the honest behavior is the interstitial plus “Try with AVPlayer”, not a silent failure.
