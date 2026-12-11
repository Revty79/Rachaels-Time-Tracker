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
| 8 | Adds jobs with client names and hourly rates in cents. Work, mileage and reports can reference a job. Each job has its own report per pay period. Existing records start without a job assignment. |

Migrations run in sequence on both fresh and upgraded SQLite databases. Work, mileage, and schedule changes preserve original rows in the correction log. Removed records remain stored with a deletion marker and are excluded from active totals. Reports keep their generated workbook bytes and captured data on each revision. The submitted date is stored separately.

The selected pay-period dates are stored in preferences. On upgrade, an installation with only the old begin-date preference uses its previous calculated period until the user saves exact dates. Version 8 accepts version 6 and 7 portable backups and preserves the date range of each archived workbook.

Intervals are stored as UTC instants with integer-second duration, an original civil date and start time-zone, and endpoint offset and zone data where available. The calculation allocates overlapping intervals only once and splits them across civil dates using the stored time zone. An interval beginning in one zone uses its start zone for reporting-day allocation. Completed intervals use elapsed time across daylight saving changes. Duration-only entries contribute the confirmed additional portion. Mileage uses integer thousandths of a mile.

Portable backups contain all work-related tables and archived workbooks. The app checks file type, checksum, workspace and schema before restoring. Restore writes an app-private safety file and applies the replacement in a single SQLite transaction with foreign keys enabled. An interrupted transaction rolls back. The backup format supports up to 80 MB per file. Backups and the SQLite records are unencrypted.
