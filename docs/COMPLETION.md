# Rachael’s Timeclock V1.0.0

## Release status

V1.0.0 is a private Android build for independent acceptance testing. It runs locally with Flutter and SQLite. It includes personal time and notes, mileage, caregiver scheduling, Excel reports, guided learning, the daily dashboard, and recovery tools.

The source repository is the local `rachaels-timeclock` project on branch `main`, in `D:\Rachaels Time Tracker`. No remote repository or public release was created.

| Pass | Version | Commit | Scope |
|---|---|---|---|
| 1 | 0.1.0 | `0e38237` | Setup, settings, navigation, SQLite and independent practice storage |
| 2 | 0.2.0 | `2c3a85f` | Sessions, timestamp and duration calculation, corrections and notes |
| 3 | 0.3.0 | `ff29813` | Communications, task timers, overlap review and daily review |
| 4 | 0.4.0 | `63a8702` | Quick and odometer mileage, historical trip correction and travel time |
| 5 | 0.5.0 | `48e19f1` | Excel report revisions, caregiver schedule builder and dashboard |
| 6 | 1.0.0 | `5ccc05b` (`v1.0.0`) | Backups, app lock, integrated guided learning, regression testing and Android APK |

## What’s included

- Five primary screens with light, dark and phone-matched appearance. Home offers quick entry, hours, mileage, schedule and pay-period summaries, and links to records needing review. Optional work notes are suggested separately from time or coverage issues.
- One active primary clock, a task timer, actual intervals or duration-only work, custom categories, reusable descriptions, separate event notes, multiline notes, and visible corrections. Keyboard dictation is available when the phone keyboard provides it.
- Individual and batch text and email entry, calls without call-log access, saved estimates, overrides with actual time, and Undo for quick texts. Unknown overlap stays in review until resolved.
- Quick mileage and odometer entry, daily through monthly mileage views, and separate travel time.
- Caregiver names, colors and active status, month and week views, shifts that cross midnight, repeat and copy previews, overlap warnings, and unassigned coverage. The scheduling timer records the time spent on the schedule. Planned shifts use separate storage and reporting.
- Guided setup, interactive lessons using the app’s controls, practice reports, contextual Help, a daily review, and guided timesheet submission. Practice uses a separate SQLite file. Practice reports can be saved with a practice label. External sharing is available from the real workspace.
- Standard timesheets, an activity summary, optional supporting work notes, a private correction export, and a separate weekly caregiver workbook. Draft generation, export, and manual submission status are distinct actions. Submitted Excel files and their snapshots are preserved when a period is reopened.
- File-based backup and restore, a pre-restore safety copy, a six-digit PIN with attempt throttling, and optional device biometrics.

See the [database and migration reference](DATABASE.md) for storage, six schema versions, timestamps, correction history and recovery behavior. See [Using Rachael’s Timeclock](USER_GUIDE.md) for the full workflows.

## Calculation and test evidence

| Check | Result |
|---|---|
| Required communications scenario | 2 h 50 m actual, 14 m additional estimated, 3 h 04 m combined. The included call and texts added no duplicate time. |
| Overnight and time zones | 11:50 p.m. to 12:10 a.m. allocated 10 minutes to each day. The tests covered daylight-saving gaps and repeated times, overlapping recorded intervals with different zones, and questionable Android wall-clock adjustments. |
| Mileage | 12.4 + 7.6 produced exactly 20.0 miles. Recording mileage alone left the personal working total unchanged. |
| 14-day work and Excel scenario | The independent expected totals were 29 h 05 m actual, 19 m estimated, 29 h 24 m combined and 20.0 miles. The generated Timesheet and Supporting work sheets reconciled to those amounts. |
| Caregiver hours | 120 planned caregiver hours added no personal time. A 30-minute personal scheduling timer overlapping a clock session produced 30 minutes of personal work in total. |
| Caregiver export | Independently reopened the weekly workbook and checked dates, overnight shifts, per-caregiver hours and unassigned coverage. |
| Revision and privacy | Generated and submitted the original, reopened the period, edited a note and submitted revision 2. The original workbook bytes and snapshot stayed intact. The standard workbook omitted supporting notes. |
| Recovery | Restored settings, notes, mileage, caregivers, shifts, correction history and both report revisions. A corrupted or cross-workspace backup was rejected. An invalid foreign key during replace rolled the transaction back. The safety copy retained the previous records. |
| PIN | Verified correct and incorrect PINs, persisted lock settings, rate limiting, and omission of the local verifier from the portable backup. |
| Guided learning | Widget tests exercised the setup Back and resume behavior, all primary destinations, actual practice Clock In and Clock Out controls, tour exit, resume, restart, Skip, Back, and individual lesson replay. Practice work, shifts, reports, and mileage use the separate store. |
| Dashboard | Tests checked underlying totals, overnight coverage, review state after changes, open pay periods disappearing after submission, and practice isolation. |

The 14-day fixture includes repeated sessions, overnight work, overlapping calls, forgotten work, sent and received communications, changed estimates, note corrections, reopening the database, separate mileage, and preserved report revisions. A complementary recovery test restores data into a different database. Flutter’s analyzer and the 14 automated tests passed on the Windows development environment, and the independent workbook reader used openpyxl. LibreOffice opened the Excel files and rendered the print layouts. The worksheet-order check passed for timesheet, supporting and weekly schedule exports.

On the Android emulator with airplane mode enabled, the 0.1.0 installation upgraded to 1.0.0 and retained the employee setup. An active clock survived a force-stop and an emulator reboot. The app restored the 14-day fixture through Android’s file picker, reopened the original submitted workbook, saved it to Downloads, and opened the Android sharing sheet. An independent reader verified the file saved from the emulator. Creating a backup from the app saved a validated file containing both submitted versions. The guided daily review updated the Home review status. App lock accepted both the PIN and an enrolled virtual fingerprint after relaunch.

A fresh installation of the final signed APK completed offline setup. Clock In, quick text entry, Clock Out and both ends of the scheduling timer worked. The clock control remained accessible in dark mode at 360 by 640 logical pixels.

## Android package and installation

The private APK is `release/Rachaels_Timeclock_1.0.0_Android.apk`. Install it on Android 7.0 or newer by opening the file on the phone, or use `adb install -r` with its path. The Android installer may ask for permission to install from the file-opening app.

The build uses a project-specific signing certificate. Keep that key for future upgrades. A debug or differently signed installation needs a backup and a separate installation. The native package identity is `com.rachaelstimeclock.rachaels_timeclock`. The APK includes ARM64, ARMv7 and x86-64 builds. Android’s APK verifier confirmed its signature. The release manifest grants access to the system biometric APIs and the libraries’ private receiver permission. The APK hash is recorded alongside the installer in `release/SHA256SUMS.txt`. Build instructions, version requirements and dependency notices are in the [README](../README.md).

## Dependencies and licensing

`pubspec.lock` records the tested dependency versions. SQLite is public domain. Sqflite uses BSD-2-Clause. Dart and Flutter ecosystem libraries include BSD-family licenses, the Excel ZIP writer and file picker use MIT, and Flutter-timezone and Cryptography use Apache-2.0. Dependency license texts are available from Settings. Keep the applicable notices with any later redistribution.

## Known limitations and verification boundaries

- Independent human acceptance remains open. Windows cannot build or run the iOS release. The iOS source includes platform settings for local backup exclusion and Face ID.
- The Excel files were read independently and rendered with LibreOffice. Desktop Microsoft Excel was unavailable on the verification computer.
- Physical fingerprint and Face ID hardware require a device test. Device-specific keyboard dictation is controlled by the phone’s keyboard.
- Windows and Android emulator tests covered persistence and upgrades. Confirm background behavior and device-specific file sharing on the phone Rachael will use.
- Mileage accepts up to three decimal places. Backup files are limited to 80 MB and are unencrypted. The device-local PIN and biometric preference are excluded from portable backups.
- When a session spans time-zone changes, it is allocated to its start zone for report dates. Android uses a monotonic comparison for wall-clock changes within the same boot. Across reboots and on iOS, saved wall timestamps are used and obvious inconsistencies are flagged.
- A matching caregiver assignment is blocked. The user can explicitly save an overlapping assignment, which stays marked for review. Scheduled export totals represent planned shift hours.
- The supplied assignment did not include the named reference workbook, so the app uses a new layout based on its listed requirements. The preview is an in-app review of the export data, with print layout checked separately.
- The foundation exposed setup and navigation first. Buttons for time, mileage, and Excel generation were introduced in the passes that implemented their full workflows.
- The APK is provided privately for acceptance testing. Production readiness requires the user’s acceptance.

## Independent human acceptance sequence

Give an unfamiliar tester the APK and ask them to complete the following without developer help. Let them use Help and learning when they need it.

1. Set up the app with a midweek pay-period start. Back up a step, reopen the app, and finish. Try the practice tour, replay a lesson, and exit practice.
2. Clock in, close or restart the phone, and clock out. Add the clock-in, clock-out and session notes later. Correct a timestamp and check History.
3. Enter and undo a text, enter a batch with included and additional messages, and log an overlapping call. Change an estimate and check that earlier entries keep their original duration.
4. Log 12.4 and 7.6 miles using both methods. Add optional travel time as a separate work entry, then complete Review My Day. Add another trip and check the changed review status on Home.
5. Add caregivers and build a week with overnight, unassigned and recurring shifts. Try a conflicting assignment, reassign one shift, copy a week, and preview the weekly workbook. Time a scheduling task while clocked in and check that the personal elapsed time is counted once.
6. Generate a standard timesheet. Preview the supporting version and check which notes it includes. Save and open both files in desktop Excel. Open native sharing using a test destination. Mark the report submitted manually, reopen the period, create a revision and reopen the original.
7. Save a backup off the phone. Restore it in a disposable installation and confirm the settings, notes, schedules, mileage and both submitted versions. Set a PIN, close and reopen the app, and test biometrics if available.
8. Repeat common actions offline, in dark mode and with larger device text. Record any places that require explanation, unreadable controls, confusing totals or extra taps before acceptance.
