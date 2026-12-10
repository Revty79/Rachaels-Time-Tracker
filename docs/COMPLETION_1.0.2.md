# Rachael’s Timeclock 1.0.2

Set **Pay period begins** and **Pay period ends** in setup or choose **Reports → Change Pay Period Dates** on an existing installation. Both dates are included. Choose the same date for a daily timesheet. Choose the 1st–15th or 16th through month-end when those are the dates the employer uses. The selected dates persist in the workspace until changed. Existing installations use their previous date defaults until the user saves a range. A range can cover up to 366 days.

**Reports → Export Timesheet → Preview Timesheet → Save a Copy** saves the employer workbook. The preview also offers sharing and the app retains the report under **Saved reports**. Choose a date in the intended week and open **Schedule → Export Weekly Schedule → Save a Copy** to save the separate caregiver workbook. Both previews put the save action near the top.

## Packages

- Windows x64 portable ZIP at `D:\Rachaels Time Tracker\release\Rachaels_Timeclock_1.0.2_Windows_x64.zip`. Extract all files and open `RachaelsTimeclock.exe`.
- Signed Android APK at `D:\Rachaels Time Tracker\release\Rachaels_Timeclock_1.0.2_Android.apk`. Install it over the previous version. It uses the same application ID and signing certificate with build number 8.
- Package checksums at `D:\Rachaels Time Tracker\release\SHA256SUMS-1.0.2.txt`.

## Acceptance checks

The migration test upgraded a populated version 6 database and compared the original submitted workbook bytes. It verified a one-day export, December 16–31, a leap-year February end date, separate revisions for ranges sharing a start date, and restoring the exact dates from backup. An independent spreadsheet reader checked all 16 reporting dates through December 31 and reconciled the standard and supporting workbook totals.

The Windows app launched from the extracted ZIP and opened the existing database at schema 7 with consistent report references. The Android emulator accepted the in-place upgrade and saved both Excel exports through its file picker. Both saved files reopened as valid Excel workbooks. Interactive testing of the Windows file picker, sharing, touchscreen and Windows Hello remains open.

See [Using Rachael’s Timeclock](USER_GUIDE.md) for the current workflows and the [1.0.1 completion report](COMPLETION_1.0.1.md) for the original Windows packaging and sample workbook details.
