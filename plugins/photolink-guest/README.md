# PhotoLinkGuest plugin

The PhotoLink guest app's native plugin, registered as `PhotoLinkGuest`. The website's `/app` page calls it through `src/config/guestBridge.js` (photoviewer repo), which also uses it to tell it's inside the app.

It's installed in the app from this folder (`"@creativemedia/photolink-guest": "file:plugins/photolink-guest"`), and `npx cap sync` adds it to the iPhone (Swift Package Manager) and Android (Gradle) builds.

## What the page calls

| Call | Does |
| --- | --- |
| `scanCode()` | Opens the camera to read one QR (the guest's receipt). Resolves `{ value }`, the QR's text. Rejects `"Cancelled"` when the guest closes the scanner, or with a message to show (for example camera access is off). |
| `savePhotos({ urls })` | Fetches the photos and saves them, in order, to Photos (iPhone, asking only to *add* photos) or `Pictures/PhotoLink` (Android). Resolves `{ saved }`. Rejects `"Photos access is off. Turn it on in Settings → PhotoLink."` (code `PHOTOS_DENIED`) when that's refused, and `"Saved 3 of 5 photos. Try again for the rest."` or `"Couldn't save the photos. Check you're online and try again."` (code `SAVE_FAILED`, data `{ saved, total }`) when some or all couldn't be saved. |
| `sharePhotos({ urls })` | Fetches the photos to the app's cache and opens the phone's share sheet (on iPad from the middle of the screen). Shares the photos that could be fetched. Resolves when shared; rejects `"Cancelled"` if the guest closes it (iPhone). The fetched files are deleted when the sheet closes (iPhone), or at the next share or start of the app (Android). |

Both take at most 50 addresses, each https on one of PhotoLink's photo hosts, and refuse the whole call otherwise (`"Choose up to 50 photos at a time."`, `"These photos can't be saved from here."`). The hosts are where the website's download page keeps its photos (`netlify/functions/framed-photo.mjs`): `media.creativemedia.sg` (PhotoLink's photo storage), `photolink.creativemedia.sg` (the site), `firebasestorage.googleapis.com/v0/b/photo-viewer-5eccb.firebasestorage.app/` (older copies) and Google Drive's `drive.google.com/uc` download, which Drive sends on from `drive.usercontent.google.com`. Redirects are followed only to those, and only real images are kept. Saved photos are named `PhotoLink-<date>-<nn>.jpg`.

Each call has limits (`DownloadBudget`): 40 MB a photo and 500 MB in all, counted as the bytes arrive, and 60 seconds a photo (start to end) and 5 minutes in all. A photo over its size stops at once and its partial file is deleted. Over the call's size, or its time, nothing more is fetched. The photos already fetched are still saved, and the call rejects with `SAVE_FAILED`, `{ saved, total }` and `"A photo was too large to save."`, `"Too many photos at once."` or `"Saved 3 of 5 photos. Try again for the rest."` (too slow, or failed).

The scanner is copied from PhotoLink Upload's camera plugin (`joepangyw/photolink-upload`, `plugins/photolink-camera`), with the guests' wording: on iPhone a full-screen AVFoundation camera (`ScanViewController`), on Android Google's code scanner (its own camera screen, no camera permission).

`PhotoFiles` (which addresses, the names, the messages) and `DownloadBudget` (the limits) are the same on both phones, with the same tests: on iPhone they're in the `ios/PhotoLinkGuestCore` package, with no Capacitor, and on Android `PhotoFiles.java` and `DownloadBudget.java`. On iPhone the core also has `PhotoFetcher`, the downloads themselves (its own URLSession, whose delegate checks every redirect and counts the bytes), tested against a stub server.

## Tests

- iPhone: `cd ios/PhotoLinkGuestCore && swift test` (on a Mac; the iPhone workflow runs it).
- Android: `cd android && ./gradlew :creativemedia-photolink-guest:testDebugUnitTest` (from the app's `android` folder, after `npx cap sync android`): `PhotoFilesTest`, `DownloadBudgetTest`, and `ScanMessagesTest` for the scanner's messages.
