# Work Time Tracker

An offline Flutter app for recording work time and business mileage, planning shifts, and exporting Excel timesheets and weekly schedules. Each user enters their own name and exact pay-period dates. An employer name and the shift schedule are optional.

## Test on Android

The APK is for local acceptance testing on Android 7.0 or later. To test an in-place update, keep the existing installation and install the APK over it on a connected test device.

```powershell
adb install -r release/Work_Time_Tracker_1.2.0_Android.apk
```

## Distribute to phones

Give users a store install link to avoid the unknown-source warning. Android can show install or Play Protect prompts when someone opens a directly downloaded APK, even when the APK is signed. [Google Play Protect](https://support.google.com/googleplay/answer/2812853)

### Android

1. Use a verified, owner-controlled Play Console developer account. Set up the listing with screenshots, a support email, a public privacy policy URL and a way to open the policy in the app. Review the Flutter dependencies and complete Data safety and the other Play Console declarations. The app stores records on the device and hands off files when the user saves or shares them. The policy should cover those flows and unencrypted exported backups. [Play Console setup](https://support.google.com/googleplay/android-developer/answer/9859152) · [User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311)
2. To preserve installed records through an update, keep the existing package ID `com.rachaelstimeclock.rachaels_timeclock` and import the original release key as the **app signing key** in Play App Signing. Register a separate **upload key** and sign the App Bundle with it. Confirm that Play reports the same app signing certificate fingerprint as the current APK, which can be checked with `apksigner verify --print-certs`. If the store version uses a new app ID or incompatible signing identity, export a backup before switching, then restore it in the store build. [Android app signing](https://developer.android.com/studio/publish/app-signing)
3. Upload the signed `.aab` to the Play testing track and share the opt-in link. Test a fresh install and an update over 1.0.2 on a physical phone. New personal Play Console accounts subject to the production-access rule need at least 12 testers continuously opted in to a closed test for 14 days before applying for public release. [Play testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465)

### iPhone

Use an owner-controlled Apple Developer Program account and build on macOS with Xcode and Apple signing. Upload through App Store Connect, use TestFlight for beta installs, and use the App Store link after approval for regular distribution. Verify a real iPhone install, backup and Excel sharing before release. The repository includes iOS source. [Apple Developer Program](https://developer.apple.com/programs/) · [TestFlight](https://developer.apple.com/testflight/)

## Open the portable Windows build

Extract all of `release/Work_Time_Tracker_1.2.0_Windows_x64.zip`, then double-click `WorkTimeTracker.exe` in the extracted folder. Keep its DLLs and `data` folder beside it. Windows opens the same actual and Practice Mode files as earlier versions under `%LOCALAPPDATA%\RachaelsTimeclock`. Use **Settings → Backup and restore** to move records to another computer.

## Build from source

The verified Windows toolchain uses Flutter 3.35.7, Dart 3.9.2, Java 17, and the Android SDK. Set `JAVA_HOME` and `ANDROID_HOME` for your installation. Flutter will report any required Android SDK components or licenses.

```powershell
flutter pub get
flutter analyze
flutter test --reporter expanded
flutter build apk --debug
flutter build windows --release
```

The Windows build uses the Visual Studio Desktop development with C++ workload. The portable archive bundles the output from `build/windows/x64/runner/Release` and the Visual C++ runtime DLLs.

For the Windows SQLite tests, put a compatible x64 `sqlite3.dll` directory on `PATH` before `flutter test`. The verification machine used the bundled SQLite DLL in `C:\Python314\DLLs`. After the Flutter tests generate fictional samples, use `python -m pip install openpyxl` and `python tool/verify_workbooks.py` to independently check them. Sample outputs are written under `build/qa/`.

For a stable Android update line, use the same signing certificate and application ID. Create `android/timeclock-signing.properties` locally with these four keys. Use an absolute path with forward slashes for `storeFile`.

```properties
storeFile=C:/path/to/private/timeclock-android.p12
storePassword=your-store-password
keyAlias=your-key-alias
keyPassword=your-key-password
```

Android release builds require signing credentials. Keep private keys and credentials outside Git. Run `flutter build apk --release` with the original app key for a local upgrade APK. To make a Play App Bundle with the separate upload key, set `ORG_GRADLE_PROJECT_timeclockSigningFile` to the absolute path of its properties file and run `flutter build appbundle --release`.

If the Windows Android SDK tools fail to run from a Java installation under `Program Files (x86)`, use a `JAVA_HOME` path without parentheses and retry.

## Project documentation

- [Using the app](docs/USER_GUIDE.md)
- [Database and migration reference](docs/DATABASE.md)
- [V1.0.2 pay period and export acceptance build](docs/COMPLETION_1.0.2.md)
- [V1.0.1 Windows and Android completion report](docs/COMPLETION_1.0.1.md)
- [V1.0.0 release and completion report](docs/COMPLETION.md)

## Dependencies

The exact dependency versions are locked in `pubspec.lock`. Flutter and the selected client packages use open-source licenses. The runtime uses Sqflite and SQLite for storage, the IANA time-zone database and Flutter-timezone for calendar conversion, Archive for the ZIP container used by Excel, and native platform plugins for file dialogs, sharing, and biometrics. Crypto and Cryptography provide the integrity checksum and PIN verifier. Review dependency license files and their notices before any wider distribution. Flutter exposes bundled notices through **Settings → Open-source licenses**.
