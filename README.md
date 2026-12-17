# Rachael’s Timeclock

An offline Flutter app for recording personal work time and business mileage, planning caregiver shifts, and exporting Excel timesheets and weekly schedules.

The local `release/` folder holds the built packages. GitHub Release attachments are uploaded separately. Use these packages to update an existing installation of Rachael’s Timeclock.

## Detailed Work Breakdown preview · 1.1.1 build 16

**Reports → Export Detailed Breakdown** saves a separate workbook for the dates already shown. Each entry lists its credited time and description. Check the work notes before sharing. Previously generated copies appear under Saved reports. The approved regular timesheet, its revision numbering and submission status are independent.

The local candidate packages and sample are under `release/1.1.1-preview/` for review. See the [user guide](docs/USER_GUIDE.md) and [storage notes](docs/DATABASE.md) before installing. Use a private backup from each device. This preview adds a new archive table. Avoid opening upgraded data with an older app.

## Released version 1.1.0

Use the personal Rachael’s Timeclock packages. Create a separate private backup on each device first. Update Android in place or extract the Windows application into a new folder under the same account. Keep existing storage intact. [See the upgrade and payroll guide](docs/USER_GUIDE.md) before installing.

Version 1.1.0 retains stored manual dates until you confirm a payroll schedule. The employer export defaults to the single-sheet timesheet with weekly subtotals off. Existing saved workbooks are preserved. [Release verification](docs/VERIFICATION_1.1.0.md) and the [requirements checklist](docs/REQUIREMENTS_1.1.0.md) describe the tests and limitations.

## Install the Android acceptance build

Open the signed APK in the `release/` folder on an Android device running Android 7.0 or later. Allow installation from the app you used to open the file if Android asks. On an existing installation, choose **Update**. Stop if asked to uninstall or if an existing user is unexpectedly shown initial setup. Keep app storage intact.

For a USB-connected test device, install with:

```powershell
adb install -r release/Rachaels_Timeclock_1.1.0_Android.apk
```

## Open the portable Windows build

Extract all of `release/Rachaels_Timeclock_1.1.0_Windows_x64.zip`, then double-click `RachaelsTimeclock.exe` in the extracted folder. Keep its DLLs and `data` folder beside it. Windows stores actual and Practice Mode records in separate SQLite files under `%LOCALAPPDATA%\RachaelsTimeclock`. Use **Settings → Backup and restore** to move records to another computer.

## Build from source

The verified Windows toolchain uses Flutter 3.35.7, Dart 3.9.2, Java 17, and the Android SDK. Set `JAVA_HOME` and `ANDROID_HOME` for your installation. Flutter will report any required Android SDK components or licenses.

```powershell
flutter pub get
flutter analyze
flutter test --reporter expanded
flutter build apk --release
flutter build windows --release
```

The Windows build uses the Visual Studio Desktop development with C++ workload. The portable archive bundles the output from `build/windows/x64/runner/Release` and the Visual C++ runtime DLLs.

For the Windows SQLite tests, put a compatible x64 `sqlite3.dll` directory on `PATH` before `flutter test`. The verification machine used the bundled SQLite DLL in `C:\Python314\DLLs`. After the Flutter tests generate fictional samples, use `python -m pip install openpyxl` then run `python tool/verify_workbooks.py`, `python tool/verify_payroll.py` and `python tool/verify_breakdown.py` to independently check them. Sample outputs are written under `build/qa/`.

For a stable Android update line, use the same signing certificate and application ID. Create `android/timeclock-signing.properties` locally with these four keys. Use an absolute path with forward slashes for `storeFile`.

```properties
storeFile=C:/path/to/private/timeclock-android.p12
storePassword=your-store-password
keyAlias=your-key-alias
keyPassword=your-key-password
```

The release build uses that signing configuration when supplied. Builds without it use the Android debug certificate for development. Keep the private signing key and credentials outside Git. The application's ID is `com.rachaelstimeclock.rachaels_timeclock`.

The iOS source is included. Building for an iPhone requires macOS, Xcode, CocoaPods as needed, and Apple signing.

## Project documentation

- [Using the app](docs/USER_GUIDE.md)
- [Database and migration reference](docs/DATABASE.md)
- [V1.0.2 pay period and export acceptance build](docs/COMPLETION_1.0.2.md)
- [V1.0.1 Windows and Android completion report](docs/COMPLETION_1.0.1.md)
- [V1.0.0 release and completion report](docs/COMPLETION.md)

## Dependencies

The exact dependency versions are locked in `pubspec.lock`. Flutter and the selected client packages use open-source licenses. The runtime uses Sqflite and SQLite for storage, the IANA time-zone database and Flutter-timezone for calendar conversion, Archive for the ZIP container used by Excel, and native platform plugins for file dialogs, sharing, and biometrics. Crypto and Cryptography provide the integrity checksum and PIN verifier. Review dependency license files and their notices before any wider distribution. Flutter exposes bundled notices through **Settings → Open-source licenses**.
