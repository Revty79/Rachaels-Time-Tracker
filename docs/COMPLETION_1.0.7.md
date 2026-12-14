# Rachael’s Timeclock 1.0.7 · Review repair and upgrade report

**Superseded for installation.** Use [1.0.8 and the final verification report](FINAL_VERIFICATION_1.0.8.md). This page records the earlier investigation and 1.0.7 test results.

December 13, 2026 · Build 13 · SQLite schema 9 · Local source commit `8582700ce43c3e8a11d65c2e8b2296fc0c353e86` on `main`, based on 1.0.6 at `68ebea4`.

**All test records were synthetic.** Neither Rachael’s phone nor her live database was accessed. The actual number corrected and change in working time will be available on her device in **Settings → Backup and restore** after the first upgrade. The test results below describe the test installations only.

## Install and verify

1. In the current app, finish any running timers that should be stopped. Open **Settings → Backup and restore → Create backup**. Save the file in a private location outside the app and check that the file is there. Backups are unencrypted. Keep this copy and leave the old application data in place.
2. **Android** — Open `release/Rachaels_Timeclock_1.0.7_Android.apk` on the phone. Choose **Update**. If Android requests removal of the existing installation, reports a signing conflict or offers a downgrade, stop. Do not uninstall, clear storage or bypass an installation warning. Confirm the installed app is Rachael’s Timeclock. The separate Work Time Tracker product uses a different database schema.
3. **Windows x64** — Close the existing program. Extract the complete `release/Rachaels_Timeclock_1.0.7_Windows_x64.zip` to a new folder. Open `RachaelsTimeclock.exe` as the same Windows user, keeping the DLLs and data directory together. It reuses `%LOCALAPPDATA%\RachaelsTimeclock\timeclock.sqlite`. Practice has a separate file. Never open the upgraded database with the older executable.
4. Let the first open finish. Check **Settings → Version 1.0.7** and **Backup and restore**. Save the **pre-update backup** separately. The displayed before and after times include all dates at the instant of upgrade. Check Home, the dates concerned in History, and the pay period before sending a report. There is no extra approval step for the authorized repair.
5. If opening fails, keep the installation and data intact. Check free storage, close the app, then reopen. An unsuccessful upgrade rolls back. The existing portable backup ceiling is 80 MB. A backup that exceeds it or fails validation stops the upgrade. If it still fails, retain the files for recovery.

### Recovery

For a normal update, leave **Restore from a file** alone. To deliberately recover the pre-update state, save a fresh copy of current records first, then use **Settings → Backup and restore → Restore from a file** in 1.0.7. Select the saved pre-update `.rtbak`, verify the date and counts, and confirm only if replacement is intended. Restoring replaces current work with the saved snapshot. The app saves a separate before-restore copy, exportable via **Save the safety copy**. Later work is absent from an older snapshot. A restored old snapshot keeps its old pending decisions. Use **History → Review this day** for dates you then wish to approve. The one-time upgrade does not run on portable restore. The installation PIN stays local.

## What went wrong

| Finding | Evidence and consequence |
|---|---|
| Previously accepted entries were reopened by a later save | In 1.0.6, `WorkRecords._flagOverlaps` ran when clocking out or saving an interval that added coverage. It changed **every** same-day untimed outside or partial entry to `classification = review` with an issue. No start or end existed to prove an overlap. This was a persisted change. A restart kept it. Two batches accepted at entry became two pending batches after clock-out in the baseline test. |
| Daily acceptance could be undone | Before 1.0.6 the completion marker recorded a snapshot without accepting work. The 1.0.6 transaction did accept eligible rows, but a later timed save could rewrite them again. On unmodified 1.0.6 the test accepted 12 batches, confirmed zero pending, repeated review, then saved a call. All 12 became pending again. Earlier tests even expected duration rows to be reopened. |
| Home combined different scopes | The day label covers one date. Attention searches all dates. The prior count also included a day reminder and optional summaries alongside schedule and report reminders. An independent test reproduced **Reviewed today**, **2 h 37 m**, and **12** outstanding batches by putting those batches on the preceding date. Those entries genuinely belong to that earlier date. A same-day pending row did not qualify as reviewed on 1.0.6 after a fresh load. The observed display alone cannot identify which path affected Rachael. |
| Status and accounting were combined | A classification described both payment allocation and whether review was needed. An issue could independently put an entry back into review. Several screens repeated these checks. Record details showed the allocation or issue without a separate accepted state. A denied test record carrying a warning could be counted as unresolved by 1.0.6. |
| Completed tasks could look like timers | A duration-only completed task also has a null end. The running-task lookup accepted this row, which has no start. The new query requires a start instant, consistent with the existing index. |

The audit covered Home, History, Review My Day, report preparation, batch entry and undo, both communication directions, calls, manual durations and intervals, other-work tasks, scheduling timers, travel via Mileage, clock edits, notes, SQLite, backups, archived revisions, and all working-time and workbook paths. The entry forms had no separate legacy “Complete” bit. A confirmed included, outside or partial choice, or a valid interval, represented an accepted entry.

## Corrected behavior

- **Storage and accounting** — `lib/work.dart`, `lib/activities.dart`, `lib/practice.dart` and `lib/store.dart` use one persisted `work.review_status`. Its values are `accepted`, `pending` and `denied`. Soft deletion takes precedence. The allocation and any explanatory issue remain separate. Only legacy data without the column requires the older interpretation. A later timed save can no longer rewrite unrelated work. Real timed intervals still count once across overlaps, midnight and daylight saving changes. A duration-only entry depends on the person’s allocation. If a later session covers it, use **Edit** to change that allocation.
- **Entry and actions** — `lib/activity_ui.dart` and `lib/work_ui.dart` retain the overlap options and show **Accepted** or **Needs review**. Timed entry can also be saved pending. Shared activity details expose **Accept** when pending, **Edit**, **Needs review** when accepted, and confirmed **Delete** for completed entries. Notes and timer controls remain available. Editing a pending entry keeps the existing allocation when applicable. The status change and its correction history use the same row ID.
- **Review** — The existing final step previews the same acceptance logic used to save. The transaction rereads work and mileage, rejects stale snapshots, checks each write, rereads the results and verifies the completion marker. Invalid entries remain actionable. A failed transaction cannot report success. Repeating a review adds no credited time or correction. Genuine overnight intervals are one record and credit the dates they span. Unrelated days stay independent.
- **Home and reporting** — `lib/dashboard.dart` dates pending work and counts each unresolved entry once. The daily marker stays by **Review My Day** and optional summaries are in **Today’s activity**. Long-running timers, schedules and unsubmitted periods can still need attention. The review list and activity groups recheck saved details after editing. `lib/report_data.dart`, `lib/report_ui.dart` and `lib/xlsx.dart` use shared status checks, preserve the worksheet layout and retain the distinction between accepted work and how much time it adds.
- **Denial** — The audited 1.0.6 app has no individual Deny command or dedicated denial field. The final four-action menu is preserved. Tests seeded denial values and verified their exclusion and protection against edits, individual acceptance, daily acceptance, migration and reporting. No interactive Deny action is claimed. Legacy denied, rejected and deleted classifications are protected separately from the deletion flag. No descriptions or notes are interpreted as status.

## One-time repair

`lib/review_migration.dart` runs inside the SQLite version upgrade from the Rachael line through v7. Version 8 is reserved by the separate multi-job product. A fresh database creates the schema only. Practice receives the schema without personal authorization. Routine opens do not run the repair.

The upgrade writes a unique private v7-compatible backup, flushes it, reads back and compares the bytes, verifies the checksum and validates all 14 portable groups before changing review state. `lib/backup.dart` supports formats 6, 7 and 9. `lib/backup_ui.dart` exposes the receipt and pre-update copy. The device-only PIN verifier is left in place and excluded from portable copies.

Personal active pending work through **December 13, 2026 inclusive** is eligible. Creation and last-change times must also precede December 14 in the stored time zone. This protects later backdated work and later changes. Intervals extending past the boundary are excluded. Valid intervals are accepted using their original endpoints. An included entry stays included, a partial entry keeps its saved additional seconds, and an undecided duration without an adjustment counts in full under the existing daily-review rule. No times are manufactured for missing, reversed, open or future intervals. Unusable values need correction. Existing denied and deleted entries stay excluded.

Every correction is audited. The upgrade compares the complete expected and saved work rows, checks credited seconds before and after with a single reference instant, and verifies database integrity and foreign keys before committing. The device-local `review_upgrade` receipt includes version, cutoff, timestamp, backup name, counts and seconds. Initial upgrade QA exposed a transaction lock and an Android 8 cached-column problem after ALTER TABLE. The final version uses the open upgrade transaction and distinct pre- and post-upgrade work queries. On Android the failed candidate rolled back to v7 and the corrected package successfully retried. A separate clean in-place upgrade was also verified.

## Time and Excel findings

The same calculation supplies Home, History, the review preview, pay-period totals and the workbook. It excludes pending credit and uses the full, partial or zero additional allocation for duration-only activities. It merges timed intervals and distributes the credited seconds to the dates covered. No new time counter was added.

**Earlier drafts or exports could understate hours.** In 1.0.6, a reopened duration was omitted from credited time even if its message count still appeared in an activity summary. A total could still include clocked work or another accepted entry. An attention count alone cannot establish whether a specific workbook was wrong. The original submission guard blocked finalizing an unresolved snapshot within the app, but an exported draft could still have been shared. A saved or submitted workbook is a fixed revision. This release does not rewrite or send past files.

Compare each affected period’s saved workbook against the new preview. Check the dates, credited durations and the recorded overlap choices. If correction is needed, use **Reopen for corrections** on a submitted period, then generate a revision. Keep the earlier file for comparison.

## Verification results

Flutter 3.35.7 and Dart 3.9.2 on Windows x64. Static analysis reported no issues. All **32 Flutter tests** passed. The independent Python/openpyxl workbook verification also passed.

| Test | Observed result |
|---|---|
| Baseline reproduction and rerun | Both new regression assertions failed on the original 1.0.6 source. The same sequences now leave zero pending rows after clock-out and after a later timed call. |
| Entry matrix | Received and sent texts and email, incoming and outgoing calls, manual and completed task entries were exercised with outside, included, partial, pending and timed cases. Clock, task, scheduling and travel paths passed. Message estimates, actual overrides and undo were checked. |
| Individual controls | The Flutter test drove entry, Home, History, Accept, Needs review, Edit, Delete with confirmation and the day flow. Changing a batch retained its ID. A stale edit failed. Denied and deleted fixtures remained excluded. |
| Daily review | Twelve mixed text batches plus accepted, denied and deleted records. Two reviews credited the same **2 h 37 m**. A new pending entry alone returned to attention. Other dates were preserved. Invalid times and open timers stayed actionable. |
| Atomicity | A stale snapshot and ignored writes to a work row or completion marker caused no partial approvals, audit additions or false success. |
| Upgrade and rollback | Tests covered v1, v6 and populated v7 databases, original reports, settings, PIN, schedules, notes, mileage, partial allocations, day boundaries, future dates, later backdates and edits, and repeated migration. A forced mid-upgrade failure kept v7 intact and retry succeeded. An unrestorable safety copy stopped the change. Missing or reversed times were preserved. |
| Restart and recovery | Reopen retained statuses. Direct migration replay produced no additional changes. Restoring the pre-update backup brought back its original pending state and retained the installation PIN. Practice never applied personal approvals. |
| Excel | For 18 received and 18 sent messages in 12 batches the pre-review workbook showed 4,020 seconds and the post-review workbook 9,420 seconds. Supporting detail reconciled to 4,020 actual plus 5,400 additional seconds. Formulas, weekly and custom-period totals, date boundaries, mileage, preserved revisions and the separate schedule workbook passed. |
| Windows | The 1.0.6 and extracted 1.0.7 portable applications ran with a dedicated test LOCALAPPDATA. The updated executable reported 1.0.7+13. Restart preserved all application tables. A separate native Windows Flutter integration run with identical application source passed the complete Home and History interaction test. |
| Android 8 | The signed APK installed over 1.0.6 on an API 26 emulator. Three newly accepted received texts added six minutes with zero pending. A sent text added exactly one pending item and no time. After restart and daily acceptance Home showed **3 h 46 m**, Reviewed today and zero items. The APK-generated Excel file independently read back as 9,180 actual plus 4,380 additional seconds and 2.5 miles. A later clock-in and clock-out left those batches accepted. The backup screen showed the migration counts and export action. |
| Android 17 | API 37 AOSP emulator, x86_64. The release APK updated 1.0.6 in place. A newly accepted batch of two received texts added four minutes without an alert. Six new received and six new sent entries stayed pending across a restart. Home showed 12 items and **3 h 41 m**. One Complete review changed exactly 12 of 30 work rows with zero new IDs and 12 audit entries. Home showed **4 h 11 m**, Reviewed today and zero alerts, including after restart. The saved Excel file independently reconciled to 9,180 actual plus 5,880 additional seconds and 2.5 miles. One more pending text brought back exactly one item, leaving the total unchanged. |

### Package upgrade reconciliation

All three clean upgrades used 17 synthetic records in a database initialized by the original 1.0.6 package. The previous 2 h 37 m came from 2 h 33 m recorded work plus four accepted estimated minutes. Twelve pending batches added one hour under the authorized acceptance rule.

| Check | Android 8 | Android 17 | Windows x64 |
|---|---:|---:|---:|
| Work IDs retained | 17/17 | 17/17 | 17/17 |
| Corrected and audited | 12 | 12 | 12 |
| Active accepted after upgrade | 15 | 15 | 15 |
| Denied and deleted retained | 1 each | 1 each | 1 each |
| Active pending after upgrade | 0 | 0 | 0 |
| Before → after, seconds | 9,420 → 13,020 | 9,420 → 13,020 | 9,420 → 13,020 |
| Backup checksum and comparison to original | Passed | Passed | Passed |
| Integrity, foreign keys and unchanged restart | Passed | Passed | Passed |

On each platform the pre-update backup matched all 14 portable record groups. The comparison checked every original work column, allowing only intended classification and warning changes. The deleted fixture kept its old pending allocation with its deletion flag set. It was absent from active pending counts, totals and the report. The separate automated test used a populated PIN row. The historical review did not create new work rows or rewrite saved files.

### Release verification and limits

- Android application ID `com.rachaelstimeclock.rachaels_timeclock`, version code 12 → 13. The APK passed signature verification and retained certificate SHA-256 `4760ac4fad02b55840663e4935384966cfcf0496afb48221926497e19c0101ce`. Both Android installations used the update option and retained their first-install timestamps.
- The APK includes arm64-v8a, armeabi-v7a and x86_64. Its minimum SDK is 24 and target is 36. The actual [Android 17 compatibility test](https://developer.android.com/about/versions/17/migration) ran on API 37. The archive passed 16 KB ZIP alignment checks. All four ARM64 libraries have load-segment alignment of at least 16 KB. Emulators cannot verify a particular handset’s installation policy, installed signer, available storage or actual records.
- The portable Windows ZIP passed archive verification. The extracted executable and application library matched the build output. The native interaction test ran separately with the same Dart sources. No personal installation was opened.
- Both packages are local in `release/`. No GitHub Release, store publication or installation on a personal device was performed. The unrelated Work Time Tracker branch is unchanged.
- Reproduce the automated checks with `flutter analyze --no-pub`, `flutter test --no-pub -r expanded`, then `python tool/verify_workbooks.py`. Run the tests before the verifier so it reads fresh samples. The new suites are `test/review_regression_test.dart`, `test/review_ui_test.dart` and `test/review_upgrade_test.dart`.

| Package | SHA-256 |
|---|---|
| Rachaels_Timeclock_1.0.7_Android.apk | `1a66bbaebceb4caa5cf38cb98c9a6f7f73ac3944847e4ad5c31e1f1a801120a3` |
| Rachaels_Timeclock_1.0.7_Windows_x64.zip | `6417d789b48311a8829161cdbbd8c880d17a3ee7dfe84a3508fe01491fd66a06` |
