# Rachael’s Timeclock 1.1.0 · Build 15

**December 16, 2026 · Personal Android and Windows x64 packages**

Both local packages passed verification using fictional employment records. The tests found no outstanding payroll discrepancy, reassigned work, lost review decision or changed historical workbook. The existing personal installations remain unchanged. No release has been uploaded.

[Upgrade instructions](USER_GUIDE.md) · [Requirements and changed files](REQUIREMENTS_1.1.0.md) · [Database and recovery](DATABASE.md) · [Employer print preview](../release/1.1.0/Previews/combined-1.png)

## Before updating

Create a private backup **on each device** in Settings → Backup and restore. Record the current dates, total hours, mileage and review count. Choose **Update** on Android. On Windows, close the old app and extract the whole new ZIP to a new folder under the same account. Stop if Android asks you to uninstall or the app unexpectedly opens first-time setup. Keep the existing app data intact.

Check Home, History and previously saved reports before confirming a pay schedule. No restore is needed for an ordinary update. Restoring a backup replaces the current records. Use the personal packages named below. Work Time Tracker is a separate product.

## What changed

- Home separates today’s hours from the pay period, with links to review, timers, History and submission reminders. Browsing dates leaves the payroll schedule unchanged.
- Eight scheduling options cover fixed intervals, calendar dates and individual periods. Existing manual dates stay in use until confirmed. Configure the schedule once, after checking the preview against the employer’s dates.
- History, settings, practice and report preparation have separate controls. Acceptance, allocation for overlaps and the decision to submit remain separate. The earlier acceptance repair does not run again.
- **Reports → Export Timesheet → Preview Timesheet → Save a Copy** produces the approved employer format by default. Preview archives a revision. Sharing or saving leaves submission for a separate confirmation.

## Final Excel retest

The signed APK and extracted Windows app each generated and saved a **single Timesheet worksheet**. The saved file on each platform equaled its own archived workbook, byte for byte. Both rendered as one US Letter page with identical images. Their daily headings were **Date**, **Time worked**, **Time details** and **Business miles**. The detail lines reconciled to each day. There were no weekly rows, extra tabs or private corrections.

| December 6–19 example | Expected | Android | Windows |
|---|---:|---:|---:|
| Recorded | 5:15:32 | 5:15:32 | 5:15:32 |
| Additional | 20:06:00 | 20:06:00 | 20:06:00 |
| **Time worked** | **25:21:32** | **25:21:32** | **25:21:32** |
| **Business miles** | **44.6** | **44.6** | **44.6** |

Weekly subtotals default to off. Explicit choices and older archives are preserved. Other formats remain available separately. The [workbook examples](../release/1.1.0/Samples) and [print previews](../release/1.1.0/Previews) use fictional data. The employer example is **combined.xlsx**.

## Verification results

| Check | Result |
|---|---|
| Automated suite | 35/35 baseline and 58/58 on final source. Flutter analysis, both release builds, native Windows integration and both Python readers exited successfully. Windows reported a NuGet fallback warning during compilation. |
| Android upgrade | Updated the populated 1.0.8 build 14 installation in place on an Android 17 emulator. Package identity, signing certificate and original installation time were unchanged. Launch and restart preserved every database byte. Integrity and foreign keys passed. |
| Windows upgrade | Verified the ZIP and extracted binaries. Opened the new executable twice using the isolated 1.0.8 profile. Database bytes stayed identical. Exercised Reports, Preview and Save a Copy in the extracted app. |
| Windows integration | Also tested the same app source with the native Flutter test runner. Saved through the system dialog, opened the file from the app in LibreOffice Calc and marked a synthetic revision submitted after changing weekly preferences. Restored 1.0.8 and 1.1.0 backups and compared archived files. |
| Preservation | Both first exports added only period, report and revision records. Original work, review statuses, submitted and unpublished revisions, mileage, corrections and caregiver plans were retained. Personal SQLite schema stays at 9. The closed Windows personal database still matched its pre-work safety copy. |
| Rollover | On the emulator, Reports advanced from December 16 to 17 and History from 17 to 18 across controlled midnights. The empty day showed zero. Changing schedule and crossing midnight changed only the intended preferences. Automated coverage includes resume, missed periods, leap years, DST and overnight clocks. |
| Shift separation | 120 planned hours, including 40 assigned to Rachael, left only 30 minutes of actual work and 12.345 miles in payroll after shift changes. On Android, a four-second scheduling timer separately raised the main example to 25:21:36. |
| Independent XLSX check | 318 formula results recomputed for 38 generated files. Checked all eight schedules with weekly rows on and off, original and optional formats, drafts, privacy, dates, mileage and durations over 24 hours. Checked four additional formulas per saved platform file. |
| Print and readability | Calc rendered the five requested sample types. Inspected pages and checked text bounds and overflow markers. The 366-day file retained all dates and its 1,200-character comment. A busy day retained all 300 activity descriptions and five credited hours. Long reports can use several pages of one sheet. |
| App screens | Checked mobile and desktop layouts and the narrow comment field at 150% text size. [Screenshots](../release/1.1.0/Screenshots) include final Android and portable Windows screens. |

## Limits and departures from the first drafts

The approved single-sheet format supersedes the proposed three-tab default, multiple daily hour columns and retention of the prior default on upgrades with no saved choice. Mileage locations are conditional in the original request. The app has no separate origin and destination fields, so it supplies no invented locations.

Microsoft Excel desktop, physical printing, hardware biometrics, Windows Hello and a full screen-reader review were not tested. Android testing used an emulator. The system share chooser opened and was cancelled. No email was sent. The local Windows test used an isolated profile directory.

## Package integrity

SHA-256 hashes for the two installation files follow.

| File | SHA-256 |
|---|---|
| Rachaels_Timeclock_1.1.0_Android.apk | `2c61c84edcd5a6d807d80f9b30dcdf74ddf1c97df7204c9fdd386b8d2837d88a` |
| Rachaels_Timeclock_1.1.0_Windows_x64.zip | `6dab62a5071e41ede44148d547aee7ea6adb2f9e49daf1311204051ec5ec6f5d` |

The Android application ID is `com.rachaelstimeclock.rachaels_timeclock`. The 1.0.8 and 1.1.0 signer certificate SHA-256 is `4760ac4fad02b55840663e4935384966cfcf0496afb48221926497e19c0101ce`.
