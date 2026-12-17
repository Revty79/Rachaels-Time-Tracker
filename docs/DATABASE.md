# SQLite structure and migrations

The application opens `timeclock.sqlite` in app-private storage. Practice uses `practice.sqlite` with an independent connection and its own settings, seed data, backup type, and archive. Android backup and transfer are excluded in the manifest and data extraction rules. iOS source excludes the SQLite folder from OS backup before opening it.

| Version | Changes |
|---|---|
| 1 | Creates preferences, estimate history, pay periods, work records, mileage, custom categories, corrections, reports, revisions, backup history and learning state. Adds the partial unique index for one active clock. |
| 2 | Adds separate clock-in and clock-out notes, end time-zone, optional Android boot markers, and reusable work descriptions. |
| 3 | Adds a captured estimate alongside the estimate currently counted, and a partial unique index for one running task. |
| 4 | Adds report format and comments to revisions, and a unique report identity per archived period. |
| 5 | Adds caregiver roster, shift records, repeat-series IDs and schedule indexes. Caregivers and planned shifts are separate from personal work records. |
| 6 | Adds the installation-local PIN verifier and biometric preference. The portable backup omits this device setting. |
| 7 | Identifies archived pay periods by their exact begin and end dates. The migration retains period IDs, report revisions, submitted flags, snapshots and workbook bytes. |
| 9 | Adds the authoritative work.review_status and device-local review_upgrade receipt. Version 8 belongs to the separate multi-job app and is refused. |
| 10 | Adds the independent detailed work breakdown archive. |

Migrations run in sequence on both fresh and upgraded SQLite databases. Work, mileage, and schedule changes preserve original rows in the correction log. Removed records remain stored with a deletion marker and are excluded from active totals. Reports keep their generated workbook bytes and captured data on each revision. The submitted date is stored separately.

The selected pay-period dates are stored in preferences. On upgrade, an installation with only the old begin-date preference uses its previous calculated period until the user saves exact dates. Version 7 accepts portable backups made on version 6 and preserves the date range of each archived workbook.

Intervals are stored as UTC instants with integer-second duration, an original civil date and start time-zone, and endpoint offset and zone data where available. The calculation allocates overlapping intervals only once and splits them across civil dates using the stored time zone. An interval beginning in one zone uses its start zone for reporting-day allocation. Completed intervals use elapsed time across daylight saving changes. Duration-only entries contribute the confirmed additional portion. Mileage uses integer thousandths of a mile.

Portable backups contain all work-related tables and archived workbooks. The app checks file type, checksum, workspace and schema before restoring. Restore writes an app-private safety file and applies the replacement in a single SQLite transaction with foreign keys enabled. An interrupted transaction rolls back. The backup format supports up to 80 MB per file. Backups and the SQLite records are unencrypted.

## Review status in version 9

For current rows, `review_status` is `accepted`, `pending` or `denied`. A soft deletion always excludes a row. The historical `classification` now describes the accounting choice (interval, outside, included, partial or undecided). An `issue` is explanatory text. Only legacy data without a status needs the old interpretation. New edits and reviews preserve row identities and write before/after correction records. Accepting a day rereads the work and mileage, checks the snapshot, verifies writes, and commits the completion fingerprint with the changes. The fingerprint identifies a reviewed snapshot. It confers no approval on later work.

The historical 1.0.8 repair applied only to its original authorized upgrade and is retained solely for isolated regression fixtures. Normal 1.1.0 upgrades from pre-v9 personal databases capture and verify a pre-change portable backup, derive legacy statuses without running historical acceptance and commit the schema and receipt together. If an upgrade fails, the SQLite transaction rolls back. Keep the database and backup, resolve the failure and retry. The commercial version 8 database remains incompatible.

Schema 9 accepts backup formats 6, 7 and 9. Restoring an older file converts the status representation only. It never reruns historical acceptance. The pre-update copy, installation-local receipt and PIN stay on the device across portable restores. The receipt always describes the original upgrade, even after later edits or a restore.

## 1.1.1 detailed breakdown archive

Schema 10 adds only the breakdowns table. A 1.1.0 upgrade creates the table in the existing SQLite upgrade transaction. It leaves review decisions, the original migration receipt, periods, reports and revisions untouched. Copies have their own sequence per date range. Each stores the preview fields and original XLSX bytes. There is no submission status or link to a timesheet revision.

Backup format 10 includes the breakdown archive. Restore still accepts personal formats 6, 7 and 9. Restoring an older backup replaces the workspace with its older state, including an empty breakdown archive. Keep the safety copy. Do not open a schema 10 database with an older installation.

## 1.1.0 storage and recovery

An installation already at schema 9, including 1.0.8, opens without schema migration. Opening, browsing and rolling over do not write new payroll decisions or regenerate files. Before updating, save a private portable backup from the old installation. The built-in historical repair backup is separate. See [safe update steps](USER_GUIDE.md).

- Existing anchor and period_end values remain available as a manual selection. No recurrence is inferred from a pair of dates. A legacy anchor without an end retains its previous two-week interpretation until a schedule is confirmed.
- A confirmed payroll list in the preferences JSON holds rule type, effective civil start, plus fixed length, monthly days and short-month handling or explicit date pairs as applicable. Rules start at validated boundaries. An expired list has no implicit next period. Existing rules and submitted intervals are checked again in the preferences transaction.
- The report_layout and weekly_subtotals preferences affect new reports. The current default is combined (the one-sheet employer file) with subtotals off. Legacy snapshots with no weekly flag keep their original weekly presentation. Missing historical snapshot end dates retain the old 14-day meaning. New ranges use their exact endpoints.
- Submitted revision IDs, dates, snapshots, bytes and submission timestamps are retained. A current record comparison surfaces subsequent corrections. Reopening changes the period status and the next export receives another revision. Changing presentation preferences leaves an existing revision valid for explicit submission.
- Portable restores validate schedule and layout fields, preserve the workspace distinction and save a local safety copy before a transactional replacement. A 1.1.0 backup can contain layouts unknown to older versions. Do not downgrade in place or open newer data with an older executable. Preserve both copies and use a compatible version for recovery.
