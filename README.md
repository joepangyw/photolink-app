# PhotoLink (guests' app)

PhotoLink, the guests' app for iPhone (Android later): it keeps every digital purchase a guest adds, by scanning the QR on their receipt or typing their photo pass number, from any PhotoLink company, and reminds them before the photos end. The photographers' app is PhotoLink Upload (`joepangyw/photolink-upload`), built the same way.

- The app opens the website's `/app` page (`capacitor.config.json`, `server.url`), so changes to the page reach the app without a store update. `www/offline.html` shows when the site can't be reached.
- The app adds `PhotoLinkApp/1` to its user agent (`appendUserAgent`). The website's `/app` page and its `guest-app` function look for it: without it, `/app` shows the "Get the PhotoLink app" page and the function refuses the call.
- The native parts are the local plugin in `plugins/photolink-guest` (registered as `PhotoLinkGuest`; see its README): the receipt scanner, copied from PhotoLink Upload's, and saving photos to the phone and sharing them.
- App id `sg.creativemedia.photolink`, name "PhotoLink".
- Design and plan: the website repo `joepangyw/photolink`, `docs/superpowers/specs/2026-12-20-photolink-guest-app-design.md` and `docs/superpowers/plans/2026-12-20-photolink-guest-app.md`.

## Push reminders

The website sends a reminder 3 days before a visit's photos end (its `guest-reminders` function, through Firebase Cloud Messaging HTTP v1). The app's side is the `@capacitor-firebase/messaging` plugin (Firebase's iOS SDK through Swift Package Manager: FirebaseCore and FirebaseMessaging only, no Analytics):

- The page asks for permission (`FirebaseMessaging.requestPermissions()`), gets this phone's **FCM registration token** (`getToken()`, never Apple's own push token) and saves it to the guest's account.
- **Nothing reaches Firebase before the guest turns reminders on.** Firebase isn't started and the phone isn't registered with Apple for push at launch. Both happen only when the guest allows notifications, or when the page asks for the token, or at launch if they allowed notifications on an earlier launch (`PushGate` in `plugins/photolink-guest/ios/PhotoLinkGuestCore`, used by `PushSetup` in `AppDelegate.swift`). To keep it so:
  - the plugin is patched (`patches/@capacitor-firebase+messaging+9.0.0.patch`, applied by `npm install`/`npm ci` through patch-package) so it neither starts Firebase nor registers for push when it loads, as it otherwise does;
  - `Info.plist` turns off Firebase's app delegate proxy (`FirebaseAppDelegateProxyEnabled`) and FCM auto-init (`FirebaseMessagingAutoInitEnabled`);
  - `AppDelegate.swift` hands Apple's push address to Firebase itself. `getToken()` is answered only once that address is in, without holding Capacitor's bridge queue (which every plugin call shares): it refuses if notifications aren't allowed, and gives up 10 seconds after registering (one limit per registration, so the page's retries wait only for what's left). After a failed registration, the next `getToken()` registers again;
  - CI checks these settings and the patch, and PushGate's tests check the start.
- A reminder carries `data.visit`; tapping it opens that visit (`notificationActionPerformed`).
- `App.entitlements` has `aps-environment` = `production`, and `Info.plist` the `remote-notification` background mode.
- **Without `ios/App/App/GoogleService-Info.plist`** the app still builds and runs, with no push: Firebase isn't started, and the page isn't offered `FirebaseMessaging`, so it says "Reminders come in the PhotoLink app." The Xcode build phase "Bundle GoogleService-Info.plist if present" copies the file into the app once it's there (a missing file is only a build warning), and CI notes whether the build has push.
- TestFlight builds: the archive is signed ad hoc with `App.entitlements` before the App Store export, which keeps the entitlements it's signed with. CI checks the archived app, and then the App Store-signed IPA before uploading it, carries `aps-environment` = `production` (`scripts/check-push-entitlement.sh`); a build without it isn't uploaded.

Android: `android/app/google-services.json` (Firebase's Android app `sg.creativemedia.photolink`) turns on push, through the same plugin. As on iPhone, no token is fetched before the guest turns reminders on (`firebase_messaging_auto_init_enabled` off in the manifest). Reminders show PhotoLink's linked frames (`ic_stat_photolink`) in the status bar, tinted navy.

## Building

Capacitor 9 needs Node 24 (here it comes from the `node` dev dependency: `export PATH="$PWD/node_modules/.bin:$PATH"`).

```bash
npm ci
npx cap sync
```

Then open `ios/App/App.xcodeproj` in Xcode (Swift Package Manager, no CocoaPods), or `android` in Android Studio.

GitHub Actions builds the iPhone app on every push to `main` and every pull request (a branch is built once its pull request is open, or by running the workflow by hand): it runs the guest plugin's tests, compiles the app for the simulator, archives it for phones and, on `main` (or when run by hand) with all four App Store Connect secrets set, uploads a build to TestFlight. If any secret is missing, the upload is skipped and the run shows a notice naming the missing ones. Build numbers are the run number plus 1.

GitHub Actions also builds the Android app on every push to `main` and every pull request (`.github/workflows/android.yml`, on Linux; this repo is public, so neither workflow uses the account's Actions minutes): it runs the guest plugin's tests (`cd android && ./gradlew :creativemedia-photolink-guest:testDebugUnitTest`, after `npx cap sync android`) and builds the release APK, as Play gets it (not shrunk: Capacitor's default). It's signed with the private key in the secrets `ANDROID_KEYSTORE_B64` and `ANDROID_KEYSTORE_PASSWORD` (pull requests' builds too, so every build installs over the last). Without them it's signed with the test key (`android/app/photolink-test.keystore`, in this public repo, so anyone could sign with it: to test only, never for customers or Play). With `FIREBASE_APP_DISTRIBUTION_KEY` set (a service account JSON with the Firebase App Distribution Admin role), every pull request's build and every build of `main` also goes to Firebase App Distribution, group `creativemedia-singapore` (CreativeMedia Singapore): testers install and update it from Google's App Tester app, like TestFlight. Otherwise it's in the run's Artifacts. With the private key, a push to `main` (or running it by hand) also builds the App Bundle (`.aab`) for Play. Version codes are the run number.

**The public Android download**, until the app is on Google Play: each build of `main` signed with the private key replaces the file on the release `android`, so it's always at https://github.com/joepangyw/photolink-app/releases/download/android/PhotoLink.apk. The website's `/app` page links to it and says how to install it. PhotoLink Upload's download is on this repo's release `upload-android`, put there by its own workflow (that repo is private). Phones don't update an app installed this way by themselves; the app opens the website, so most changes need no update. Once `GUEST_PLAY_STORE_URL` is set on the website, its page shows Google Play instead. Give Play this same key as the app signing key (Play Console → Play app signing, before the first public release), so phones with the download can update from Play.

On Android the app is edge to edge on every version, its bars see-through with dark icons (`MainActivity`, and `SystemBars` in `capacitor.config.json`, which also tells Capacitor the page uses `viewport-fit=cover` from the start), the theme is always light (a dark theme would make the web view darken the page), and the window behind the bars is the page's grey. The back button goes back in the page (the web view's history, `MainActivity`) and leaves the app from its first page.

## What the owner sets up

1. **Store records.** In the Apple developer portal, register the bundle id `sg.creativemedia.photolink` with the **Push Notifications** capability, and create the App Store Connect app "PhotoLink" (TestFlight uploads fail until it exists). Create the Play Console app "PhotoLink" (package `sg.creativemedia.photolink`). Privacy policy URL: `https://photolink.creativemedia.sg/privacy/apps#guest-app`.
2. **Firebase** (project `photo-viewer-5eccb`): add the iOS and Android apps `sg.creativemedia.photolink`, then put `GoogleService-Info.plist` in `ios/App/App/` and `google-services.json` in `android/app/` and commit them (they're client config, not secrets). Upload the Apple **APNs auth key** under Project settings → Cloud Messaging, and make sure the **Firebase Cloud Messaging API (V1)** is on in Google Cloud. They're needed for push reminders; until then the app builds and runs without them, with no push.
3. **Netlify**: the service account in `FIREBASE_SERVICE_ACCOUNT` must be allowed to send FCM messages (role "Firebase Cloud Messaging API Admin"; the default `firebase-adminsdk` account has it), and Email/Password sign-in must be on in Firebase Auth.
4. **GitHub Actions secrets** on this repo, the same values as PhotoLink Upload's: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`. For Android: `ANDROID_KEYSTORE_B64` (the private key's file, base64) and `ANDROID_KEYSTORE_PASSWORD`, the same ones as PhotoLink Upload's (`ANDROID_KEY_ALIAS` if its name isn't `photolink`, `ANDROID_KEY_PASSWORD` if the key has its own password). Keep the key file and its password somewhere safe as well: phones and Play only accept updates signed with it.
