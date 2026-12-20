# PhotoLinkGuest plugin

The PhotoLink guest app's native plugin, registered as `PhotoLinkGuest`. The website's `/app` page calls it through `src/config/guestBridge.js` (photoviewer repo), which also uses it to tell it's inside the app.

It's installed in the app from this folder (`"@creativemedia/photolink-guest": "file:plugins/photolink-guest"`), and `npx cap sync` adds it to the iPhone (Swift Package Manager) and Android (Gradle) builds.

## What the page calls

| Call | Does |
| --- | --- |
| `scanCode()` | Opens the camera to read one QR (the guest's receipt). Resolves `{ value }`, the QR's text. Rejects `"Cancelled"` when the guest closes the scanner, or with a message to show (for example camera access is off). |
| `savePhotos({ urls })` | Will save the photos to the phone's library and resolve `{ saved }`. For now it rejects `"Not yet"`. |
| `sharePhotos({ urls })` | Will open the phone's share sheet with the photos. For now it rejects `"Not yet"`. |

The scanner is copied from PhotoLink Upload's camera plugin (`joepangyw/photolink-upload`, `plugins/photolink-camera`), with the guests' wording: on iPhone a full-screen AVFoundation camera (`ScanViewController`), on Android Google's code scanner (its own camera screen, no camera permission).

## Tests

- Android: `cd android && ./gradlew :creativemedia-photolink-guest:testDebugUnitTest` (from the app's `android` folder, after `npx cap sync android`): `ScanMessagesTest`, the scanner's messages.
