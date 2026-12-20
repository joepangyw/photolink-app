# PhotoLink (guests' app)

PhotoLink, the guests' app for iPhone (Android later): it keeps every digital purchase a guest adds, by scanning the QR on their receipt or typing their photo pass number, from any PhotoLink company, and reminds them before the photos end. The photographers' app is PhotoLink Upload (`joepangyw/photolink-upload`), built the same way.

- The app opens the website's `/app` page (`capacitor.config.json`, `server.url`), so changes to the page reach the app without a store update. `www/offline.html` shows when the site can't be reached.
- The app adds `PhotoLinkApp/1` to its user agent (`appendUserAgent`). The website's `/app` page and its `guest-app` function look for it: without it, `/app` shows the "Get the PhotoLink app" page and the function refuses the call.
- The native parts are the local plugin in `plugins/photolink-guest` (registered as `PhotoLinkGuest`; see its README): the receipt scanner, copied from PhotoLink Upload's, and saving photos to the phone and sharing them.
- App id `sg.creativemedia.photolink`, name "PhotoLink".
- Design and plan: the website repo `joepangyw/photolink`, `docs/superpowers/specs/2026-12-20-photolink-guest-app-design.md` and `docs/superpowers/plans/2026-12-20-photolink-guest-app.md`.

## Building

Capacitor 9 needs Node 24 (here it comes from the `node` dev dependency: `export PATH="$PWD/node_modules/.bin:$PATH"`).

```bash
npm ci
npx cap sync
```

Then open `ios/App/App.xcodeproj` in Xcode (Swift Package Manager, no CocoaPods), or `android` in Android Studio.

GitHub Actions builds the iPhone app on every push to `main` and every pull request (a branch is built once its pull request is open, or by running the workflow by hand): it compiles the app for the simulator and, on `main` (or when run by hand) with all four App Store Connect secrets set, uploads a build to TestFlight. If any secret is missing, the upload is skipped and the run shows a notice naming the missing ones. Build numbers are the run number plus 1.

Android isn't built by CI yet: the iPhone app comes first. The Android project is here, and the plugin's Android test runs with `cd android && ./gradlew :creativemedia-photolink-guest:testDebugUnitTest` (after `npx cap sync android`).

## What the owner sets up

1. **Store records.** In the Apple developer portal, register the bundle id `sg.creativemedia.photolink` with the **Push Notifications** capability, and create the App Store Connect app "PhotoLink" (TestFlight uploads fail until it exists). Create the Play Console app "PhotoLink" (package `sg.creativemedia.photolink`). Privacy policy URL: `https://photolink.creativemedia.sg/privacy/apps#guest-app`.
2. **Firebase** (project `photo-viewer-5eccb`): add the iOS and Android apps `sg.creativemedia.photolink`, then put `GoogleService-Info.plist` in `ios/App/App/` and `google-services.json` in `android/app/` and commit them (they're client config, not secrets). Upload the Apple **APNs auth key** under Project settings → Cloud Messaging, and make sure the **Firebase Cloud Messaging API (V1)** is on in Google Cloud. They're needed for reminders (push notifications), which come in a later version; until then the app builds without them.
3. **Netlify**: the service account in `FIREBASE_SERVICE_ACCOUNT` must be allowed to send FCM messages (role "Firebase Cloud Messaging API Admin"; the default `firebase-adminsdk` account has it), and Email/Password sign-in must be on in Firebase Auth.
4. **GitHub Actions secrets** on this repo, the same values as PhotoLink Upload's: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`.
