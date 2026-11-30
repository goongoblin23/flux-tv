# Lumen privacy policy

Lumen is a media player. It does not ship channels, playlists, movies, or series, and it does not operate an account server.

## Data stored on the device

- Playlist addresses, Xtream server URLs, and usernames are stored in the app’s local database (SwiftData).
- Xtream passwords and parental-control PINs are stored in the iOS Keychain and are not uploaded by Lumen.
- Favorites, watch progress, followed series, and cached guide data stay in the app’s local storage.
- The active profile id and an optional playback User-Agent are stored in UserDefaults.

## Network

Lumen contacts only the addresses you add: playlist URLs, Xtream servers, logo URLs, and guide URLs. Those requests go directly from your device to those servers. Stream URLs for Xtream servers contain the username and password because that is how those servers authorize playback. Lumen does not send that information to anyone else.

## Notifications

If you follow a series, Lumen can schedule a local notification when a later refresh sees a new episode id. Notifications are created on the device. There is no remote push service.

## Tracking

Lumen does not include analytics, advertising, or tracking SDKs. It does not collect personal data for Lumen’s own use.

## Children

The app can hide categories that look like adult content. That filter runs on device. It is a simple keyword check, not a guarantee.

## Contact

Replace this sentence with your support email before you submit the app to TestFlight or the App Store. Host this file at a public URL and put that URL in App Store Connect.
