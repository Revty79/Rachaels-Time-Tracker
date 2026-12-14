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

Migrations run in sequence on both fresh and upgraded SQLite databases. Work, mileage, and schedule changes preserve original rows in the correction log. Removed records remain stored with a deletion marker and are excluded from active totals. Reports keep their generated workbook bytes and captured data on each revision. The submitted date is stored separately.

The selected pay-period dates are stored in preferences. On upgrade, an installation with only the old begin-date preference uses its previous calculated period until the user saves exact dates. Version 7 accepts portable backups made on version 6 and preserves the date range of each archived workbook.

Intervals are stored as UTC instants with integer-second duration, an original civil date and start time-zone, and endpoint offset and zone data where available. The calculation allocates overlapping intervals only once and splits them across civil dates using the stored time zone. An interval beginning in one zone uses its start zone for reporting-day allocation. Completed intervals use elapsed time across daylight saving changes. Duration-only entries contribute the confirmed additional portion. Mileage uses integer thousandths of a mile.

Portable backups contain all work-related tables and archived workbooks. The app checks file type, checksum, workspace and schema before restoring. Restore writes an app-private safety file and applies the replacement in a single SQLite transaction with foreign keys enabled. An interrupted transaction rolls back. The backup format supports up to 80 MB per file. Backups and the SQLite records are unencrypted.

## Review status in version 9

For current rows, `review_status` is `accepted`, `pending` or `denied`. A soft deletion always excludes a row. The historical `classification` now describes the accounting choice (interval, outside, included, partial or undecided). An `issue` is explanatory text. Only legacy data without a status needs the old interpretation. New edits and reviews preserve row identities and write before/after correction records. Accepting a day rereads the work and mileage, checks the snapshot, verifies writes, and commits the completion fingerprint with the changes. The fingerprint identifies a reviewed snapshot. It confers no approval on later work.

The schema upgrade captures a checksummed, restorable v7 portable backup in the database directory, flushes it and reads it back before changing review data. SQLite keeps the upgrade and database version change in one transaction. Personal records within the authorized scope are reconciled using the same acceptance and time-credit rules as day review. The device-local receipt records the file name, time, cutoff, counts, and before/after seconds. No account data, work description, duration or timestamp is rewritten. Practice upgrades copy the old statuses without applying the personal approval. Fresh databases skip historical acceptance.

Restore accepts formats 6, 7 and 9. Restoring an older file converts the status representation only. It never reruns historical acceptance. The pre-update copy, installation-local receipt and PIN stay on the device across portable restores. The receipt always describes the original upgrade, even after later edits or a restore.
