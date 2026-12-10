# Rachael’s Timeclock 1.0.1

This release includes the portable Windows x64 app and the Android upgrade. Both builds use the existing Flutter project and local SQLite storage. The [V1.0.0 completion report](COMPLETION.md) records the original development passes and acceptance evidence.

## Packages and fictional samples

The files are under `D:\Rachaels Time Tracker\release`.

| Deliverable | File |
|---|---|
| Windows x64 portable ZIP | `Rachaels_Timeclock_1.0.1_Windows_x64.zip` |
| Signed Android APK | `Rachaels_Timeclock_1.0.1_Android.apk` |
| Fictional 14-day employer timesheet | `Rachaels_Timeclock_Sample_Timesheet.xlsx` |
| Fictional supporting report | `Rachaels_Timeclock_Sample_Supporting_Work.xlsx` |
| Fictional weekly caregiver schedule | `Rachaels_Timeclock_Sample_Weekly_Caregiver_Schedule.xlsx` |
| SHA-256 checksums | `SHA256SUMS-1.0.1.txt` |

On Windows, extract the entire ZIP and double-click `RachaelsTimeclock.exe` in the extracted folder. Keep the DLLs and `data` folder beside it. The archive includes Flutter, SQLite, the Windows plugins and the Visual C++ runtime. Windows stores regular and practice records in separate SQLite files under `%LOCALAPPDATA%\RachaelsTimeclock`. Use **Settings → Backup and restore** to move records between devices.

On Android 7.0 or newer, open the APK on the phone and allow installation from the file-opening app if prompted. Install it over V1.0.0 to keep existing records. With a USB-connected test device, run `adb install -r release/Rachaels_Timeclock_1.0.1_Android.apk`. The app ID remains `com.rachaelstimeclock.rachaels_timeclock`. The signed release is version `1.0.1`, build `7`, with the same certificate as build `6`. It includes ARM64, ARMv7 and x86-64.

## Report workflow

**Preview Timesheet** opens the pay-period review and workbook preview. The employer workbook and preview display **Pay period begins** and **Pay period ends** from the report dates. Daily time notes list clock times and credited work such as calls, scheduling, texts and emails. Message counts appear in the notes for credited entries and in the activity summary. Supporting reports show message counts, work notes and whether time was already included. **Additional activity time** identifies credited time calculated separately from recorded time. Included activity contributes zero additional time.

**Email or Share Timesheet** opens the system sharing menu with the Excel file and suggested email text. Choose an email app if it appears. **Save a Copy** lets you choose a location and displays the saved path. On Windows you can open the saved copy in the installed spreadsheet app or attach it to an email manually. **Mark as Submitted** records the status after you send the report. Previously archived exports keep their original contents. Generate a fresh report to use the revised layout.

The fictional timesheet covers November 23 through December 6, 2026. Its 76 h 31 m of recorded time and 1 h 14 m of additional activity time sum to 77 h 45 m, with 84.8 business miles. The supporting workbook matches those totals and includes clock event notes and activity notes. The caregiver workbook covers November 30 through December 6 and contains 162 scheduled hours, including 8 unassigned hours. All three samples were generated from a separate fictional practice database.

## Verification

- Flutter analysis and all 14 automated tests passed. The suite covers personal time and mileage, overlap prevention, notes and report revisions, caregiver schedules and overnight shifts, backup and restore, Practice Mode isolation, and guided learning. The widget suite exercises the five destinations at 540 × 760 and 980 × 620 logical pixels.
- An independent XLSX reader verified the dates, counts, formulas, totals, and supporting-report reconciliation. LibreOffice rendered the three sample workbooks for layout review.
- The portable release was extracted and launched on Windows 11 x64. It loaded existing local settings and opened initial setup with a fresh SQLite database in a separate test profile.
- Android’s verifier matched the signing certificates. The API 36 emulator accepted the in-place upgrade from `1.0.0+6` to `1.0.1+7` and opened the app with its existing setup. The upgraded app offered both batch-text directions, generated a preview with both pay-period dates, and opened Android sharing with the XLSX attachment.

## Acceptance limits

The Windows host had the Visual C++ development environment installed. The ZIP includes the runtime DLLs for a computer without the development environment. Interactive Windows testing stopped when computer control was canceled. Windows file dialogs, opening a saved file from the app, Windows sharing, physical touch and Windows Hello still need interactive acceptance. The automated checks exercised the shared backup, restore and export code on Windows. The spreadsheet layout was reviewed in LibreOffice. The installed email apps determine which sharing options appear. No report was transmitted during testing. This delivery includes no iOS build.

See the [user guide](USER_GUIDE.md) for daily recording, schedule planning, submission and recovery.
