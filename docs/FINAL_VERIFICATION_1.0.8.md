# Rachael’s Timeclock 1.0.8 · Final installation verification

December 13, 2026 · Build 14 · Database schema 9 · Branch `main`

Install **1.0.8** directly over Rachael’s Timeclock 1.0.6. Skip 1.0.7. The tested application and regression tests are at [6bc5a3ff6f5b9d3d71d94b945c81ab3334e183e0](https://github.com/Revty79/Rachaels-Time-Tracker/commit/6bc5a3ff6f5b9d3d71d94b945c81ab3334e183e0). The release documentation follows in a separate commit. This verification used only synthetic records in isolated app installations. No personal phone or live database was accessed.

## Safe phone update

1. In the current app, finish any timers that should be stopped. Open **Settings → Backup and restore → Create backup**. Save the file outside the app in a private location and verify that it exists. Backups are unencrypted.
2. Open `Rachaels_Timeclock_1.0.8_Android.apk` on the phone. Choose **Update**. Stop if Android asks to uninstall, reports a conflict or downgrade, or identifies another application. Never clear storage or uninstall to force an update.
3. Open the app and allow the first launch to finish. Verify **Settings → Version 1.0.8**. Stop if unexpected first-time setup appears. If opening fails, keep the installation and records intact, check free space, then close and reopen. Keep the external backup.
4. Open **Settings → Backup and restore**. Check the count and all-date totals under **Review update**, then **Save the pre-update backup** separately. Check Home, History and the relevant pay periods. Actual correction counts and totals are unique to this device.
5. Do not restore a file as an update step. **Restore from a file** replaces current records, including subsequent work. If recovery is necessary, preserve a fresh copy first and check the date and counts before confirming. **Save the safety copy** exports the state before the last restore.

On Windows, close the older app. Extract the complete ZIP to a new folder, retaining its DLLs and data directory. Open `RachaelsTimeclock.exe` under the same account. Keep the old data directory intact. Do not open the upgraded database with an older version.

## What changed during verification

The review covered all changes since [1.0.6](https://github.com/Revty79/Rachaels-Time-Tracker/commit/68ebea4f84a4ce8f57336f78e5001f749ebf7953), including the database, clock, activity editors, shared actions, dashboard, review transaction, reporting, backup, restore and tests. [The original investigation](COMPLETION_1.0.7.md) contains the earlier reproduction and repair details.

In 1.0.6, clock-out or saving a timed interval that added coverage could rewrite accepted same-day untimed outside and partial entries as pending. The old overlap routine had no timestamps for those durations. Daily review saved valid decisions, then a later save could undo them in SQLite. Home also showed pending work across dates alongside a date-specific review marker.

The repair stores review status separately from time allocation. New timed work cannot revoke another activity’s approval. Overlapping intervals contribute only their union. An untimed entry depends on its saved allocation. Already included adds zero, partial adds only the extra part, and outside adds its full duration. An undecided duration accepted without a saved split counts in full. An existing saved split is retained. Choose **Edit** when the allocation itself needs correction.

**New finding in 1.0.7.** A denied row in a legacy supporting report could appear as “Already included” because it had zero credit. A targeted test reproduced the wrong label. Version 1.0.8 checks the denial first and displays “Denied”. The previous payable amount was zero. The fix leaves historical files intact and changes no time calculation, schema, migration or worksheet layout. The original app offers no Deny command, so denial cases used deliberately seeded data.

## One-time repair and failure handling

The v7-to-v9 upgrade writes a unique portable backup, flushes and rereads it, verifies its bytes and SHA-256 and checks its format and all 14 groups before changing review data. The device PIN stays on the device. An invalid backup or a file over the existing 80 MB limit prevents the upgrade. SQLite commits the schema, work changes, audit, receipt and version together.

The personal verification covers eligible work through December 13, 2026 inclusive in the stored time zone. Later creations and edits, intervals extending beyond the cutoff, deleted or denied entries and practice approvals are excluded. Missing, running, reversed or future time values are never filled in automatically. Fresh installs and portable restores skip historical acceptance. Reopening, repeating migration or later adding backdated work cannot grant acceptance.

| Direct upgrade from 1.0.6 | Android 17, API 37 | Android 8, API 26 | Windows x64 |
|---|---:|---:|---:|
| Original IDs retained | 17/17 | 17/17 | 17/17 |
| Corrected rows and corresponding audit entries | 12 | 12 | 12 |
| Active accepted / active pending | 15 / 0 | 15 / 0 | 15 / 0 |
| Denied / deleted preserved | 1 / 1 | 1 / 1 | 1 / 1 |
| Credited seconds before → after | 9,420 → 13,020 | 9,420 → 13,020 | 9,420 → 13,020 |
| Mileage | 2.5 | 2.5 | 2.5 |
| Backup comparison, database integrity, foreign keys, restart | Pass | Pass | Pass |

The installed 1.0.6 packages initialized each test database. The checks compared every work field and every portable group, including settings, mileage and schedule rows. Only intended status, allocation and warning changes were allowed. Correction history retained the old values. Both Android devices also had a standard draft and a supporting workbook saved by 1.0.6 before the upgrade.

A failed backup validation, a forced SQL error during correction and an exception after writing the receipt but before commit all left schema 7 intact. A separate test stopped the packaged Windows process during an active migration after creating the backup. SQLite recovered every original table, with no receipt. Retrying produced one committed repair and 12 corrections. Both attempts retained their own backup.

## Working time and earlier reports

The initial **2 h 37 m** comprised 9,180 seconds recorded plus 240 additional seconds. Six batches of two received texts at 120 seconds each added 1,440 seconds. Six batches of two sent texts at 180 seconds each added 2,160 seconds. The entire increase of 3,600 seconds is accounted for. The included six minutes, denied entry and deleted entry added zero.

A new accepted text added 120 seconds immediately. A second text saved as Needs review added zero until daily review, then 120 seconds once. The total became **3 h 41 m**. Daily and pay-period workbook totals reconciled to 9,180 recorded plus 4,080 additional seconds and 2.5 miles.

**Why a prior Excel file might be low.** If a draft was generated after the old overlap routine reopened entries and before they were accepted again, their additional credit was excluded even when message counts remained visible. A draft could be exported while unresolved. The submission guard blocked marking that draft submitted inside the app. An attention count by itself cannot establish an error in a specific file. Previously saved files remain unchanged. Compare affected periods with a new preview. If a submitted period needs correction, keep the earlier file, use **Reopen for corrections** and generate a revision.

## Final regression evidence

- **Static analysis and automated suite** — Flutter 3.35.7 and Dart 3.9.2. No issues from `flutter analyze --no-pub`. All **35** tests passed with `flutter test --no-pub -r expanded`. The cases cover both communication directions, calls, manual entries, tasks, clocks, overlap choices, notes, undo, stale edits, all four activity actions, day review, other dates, restart, invalid timers, practice, schedules, mileage, report revisions, PIN and backups. The status tests inspect persisted records. Ignored work and completion writes rolled back together.
- **New tests** — The archived denial test failed on 1.0.7 and passed on 1.0.8. Additional cases verified failure after the upgrade receipt and two restores of backdated work on a fresh install. The initial UI test checked too early under load. It now waits for the expected screen with a bounded timeout and keeps the database assertions. The Windows test also scrolls to reach Continue on long lists. All affected checks passed on rerun.
- **Independent time checks** — 100 deterministic sets of 60 timed entries, with overlaps, pending, denied and deleted records. Both input orders and per-entry allocations matched an independent count of occupied seconds on all sets.
- **Excel** — `python tool/verify_workbooks.py` passed on freshly generated workbooks. Independent openpyxl reads checked daily, week and period totals, formulas, supporting rows, date limits, mileage, print settings and the weekly schedule. Re-rendering each original Android standard draft on the same inputs with the final code matched all seven original workbook parts byte for byte after decompression. The reviewed version drops the existing draft-warning row, which changes row positions as designed. The style definitions matched. Both original saved Android revisions survived byte for byte.
- **Android release APK** — Fresh API 37 and 26 x86_64 emulator profiles. Both updated directly from build 12 to 14 without uninstalling. The first-install timestamps were unchanged. Both apps retained the pending entry over a cold restart, accepted only that row on completion, cleared attention and retained identical database tables after repeating review. A third report contained only active work. Each phone exported the automatic backup through the system file picker. Each exported file matched the private original. Restoring it and restarting showed the original 12 pending entries and 2 h 37 m. Restoring the safety copy brought back all 19 rows, all three revisions and 3 h 41 m. A subsequent clock-out credited exactly the new session, nine seconds on API 37 and eight on API 26. Neither changed a prior row. Both installed apps showed **Denied**, zero recorded and zero additional time when opening the legacy supporting preview. Its saved workbook retains the original wording.
- **Android activity menus** — On both releases of Android, a new pending received text changed to sent via **Edit**. **Accept** cleared attention and credited three minutes. **Needs review** in History reversed that credit and restored one attention item. Confirmed **Delete** cleared the item and kept its time excluded. The four audited transitions used a single ID, preserved all 20 other rows and survived restarts.
- **Windows x64** — Extracted 1.0.6 and 1.0.8 executables ran under an isolated local profile. The native Flutter integration test ran against a copy of the migrated database with byte-identical application sources. It entered both statuses, completed daily review, saved Excel, restored the automatic backup and recovered the new records from the safety copy. The packaged executable reopened this recovered database with all tables unchanged. Native UI automation ran in the Flutter integration build. The release executable handled the upgrade, interruption, retry and restart checks.
- **Build identity** — Release builds used `flutter build apk --release --no-pub` and `flutter build windows --release --no-pub`. The signed APK matches the build output. Both signatures verified with the same application ID `com.rachaelstimeclock.rachaels_timeclock` and signer SHA-256 `4760ac4fad02b55840663e4935384966cfcf0496afb48221926497e19c0101ce`. The minimum SDK is 24 and the target is 36. The APK includes arm64-v8a, armeabi-v7a and x86_64. ZIP alignment and all four ARM64 libraries passed 16 KB checks. All 19 Windows output files matched the extracted archive, with ten matching prior runtime DLLs and the start guide. Both archives passed integrity checks.

## Packages and scope

The local packages are in `D:\Rachaels Time Tracker\release`. Their SHA-256 checksums are also in `SHA256SUMS-1.0.8.txt`.

| File | SHA-256 |
|---|---|
| `Rachaels_Timeclock_1.0.8_Android.apk` | `9d0cb9b40408c0854cc2227618e4021f830dbe75d2bb8b386cd4027dc26e6079` |
| `Rachaels_Timeclock_1.0.8_Windows_x64.zip` | `4abae8a68682f26e9ff201cccd6d4c66cfc15ab17fca85733dcb75acfd368a2d` |

Only source, tests and documentation belong in the Git update. Packages, emulator profiles, synthetic databases, backups and signing material stay local. No store publication or personal-device installation was performed. The emulator results establish Android 17 compatibility in the tested environment. They cannot verify the phone’s installed product, signing history, free space, policies or actual records. The separate multi-job Work Time Tracker database is incompatible with this update.

**GO — Ready for installation over the existing application.**
