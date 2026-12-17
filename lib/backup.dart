import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import 'breakdown.dart';
import 'calendar.dart';
import 'report_data.dart';
import 'store.dart';
import 'work.dart';

const backupLimit = 80 * 1024 * 1024;
const backupTables = [
  'preferences',
  'estimate_history',
  'periods',
  'work',
  'mileage',
  'categories',
  'descriptions',
  'corrections',
  'reports',
  'report_revisions',
  'backup_log',
  'learning',
  'caregivers',
  'shifts',
  'breakdowns',
];

Iterable<String> _tablesFor(int schema) =>
    backupTables.where((name) => schema >= 10 || name != 'breakdowns');

class BackupData {
  const BackupData(
    this.tables,
    this.practice,
    this.createdAt, {
    this.schema = Store.schemaVersion,
  });
  final int schema;
  final Map<String, List<RowData>> tables;
  final bool practice;
  final int createdAt;

  static Future<BackupData> capture(
    DatabaseExecutor db,
    bool practice, {
    int? schema,
  }) async {
    final version =
        schema ??
        (await db.rawQuery('PRAGMA user_version')).single.values.single as int;
    return BackupData(
      {
        for (final name in _tablesFor(version))
          // Android can cache SELECT * column names across ALTER TABLE.
          // Never reuse a pre-upgrade statement for the new work schema.
          name: version < 9 && name == 'work'
              ? await db.rawQuery('SELECT work.* FROM work ORDER BY rowid')
              : await db.query(name, orderBy: 'rowid'),
      },
      practice,
      DateTime.now().millisecondsSinceEpoch,
      schema: version,
    );
  }

  Uint8List encode() {
    final payload = jsonEncode({
      'format': 'rachaels-timeclock-backup',
      'schema': schema,
      'practice': practice,
      'created_at': createdAt,
      'tables': {
        for (final entry in tables.entries)
          entry.key: [
            for (final row in entry.value)
              row.map(
                (key, value) => MapEntry(
                  key,
                  value is Uint8List ? base64Encode(value) : value,
                ),
              ),
          ],
      },
    });
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'sha256': sha256.convert(utf8.encode(payload)).toString(),
          'payload': payload,
        }),
      ),
    );
  }

  static BackupData decode(Uint8List bytes, {required bool practice}) {
    if (bytes.isEmpty || bytes.length > backupLimit) {
      throw const FormatException(
        'This backup is empty or exceeds the 80 MB restore limit.',
      );
    }
    final outer = jsonDecode(utf8.decode(bytes, allowMalformed: false));
    if (outer is! Map ||
        outer['payload'] is! String ||
        outer['sha256'] is! String) {
      throw const FormatException(
        'Choose a backup made by Rachael’s Timeclock.',
      );
    }
    final payload = outer['payload'] as String;
    if (sha256.convert(utf8.encode(payload)).toString() != outer['sha256']) {
      throw const FormatException(
        'The backup did not pass its integrity check.',
      );
    }
    final decoded = jsonDecode(payload);
    if (decoded is! Map ||
        decoded['format'] != 'rachaels-timeclock-backup' ||
        ![6, 7, 9, Store.schemaVersion].contains(decoded['schema'])) {
      throw const FormatException(
        'This backup needs a compatible app version.',
      );
    }
    if (decoded['practice'] != practice) {
      throw const FormatException(
        'Practice and actual backup files cannot be exchanged.',
      );
    }
    final expected = _tablesFor(decoded['schema'] as int);
    final tables = decoded['tables'];
    final created = decoded['created_at'];
    if (tables is! Map || created is! int || tables.length != expected.length) {
      throw const FormatException('This backup is missing records.');
    }
    final records = <String, List<RowData>>{};
    for (final name in expected) {
      final raw = tables[name];
      if (raw is! List || raw.any((row) => row is! Map<String, dynamic>)) {
        throw const FormatException(
          'This backup is missing a required record group.',
        );
      }
      records[name] = [
        for (final item in raw)
          Map<String, Object?>.from(item as Map<String, dynamic>),
      ];
      if (name == 'report_revisions' || name == 'breakdowns') {
        for (final row in records[name]!) {
          final workbook = row['workbook'];
          if (workbook is! String) {
            throw const FormatException('An archived Excel file is missing.');
          }
          final file = base64Decode(workbook);
          if (file.length < 4 ||
              file[0] != 80 ||
              file[1] != 75 ||
              file[2] != 3 ||
              file[3] != 4) {
            throw const FormatException(
              'An archived Excel file could not be read.',
            );
          }
          row['workbook'] = file;
        }
      }
    }
    return BackupData(
      records,
      practice,
      created,
      schema: decoded['schema'] as int,
    );
  }

  Future<void> check(DatabaseExecutor db) async {
    for (final entry in tables.entries) {
      final columns = await db.rawQuery('PRAGMA table_info(${entry.key})');
      final names = {
        for (final column in columns) column['name'] as String: column,
      };
      final ids = <Object>{};
      for (final row in entry.value) {
        if (row.length != names.length ||
            row.keys.any((name) => !names.containsKey(name))) {
          throw const FormatException(
            'Some backup records have an unexpected format.',
          );
        }
        for (final cell in row.entries) {
          final definition = names[cell.key]!;
          final value = cell.value;
          final required = definition['notnull'] == 1 || definition['pk'] == 1;
          final valid = switch (definition['type']) {
            'INTEGER' => value is int,
            'TEXT' => value is String,
            'BLOB' => value is Uint8List,
            _ => false,
          };
          if ((value == null && required) || (value != null && !valid)) {
            throw const FormatException(
              'Some backup values are incomplete or invalid.',
            );
          }
          if (definition['pk'] == 1 && !ids.add(value!)) {
            throw const FormatException('The backup has duplicate records.');
          }
        }
        for (final name in ['local_day', 'start_day', 'end_day']) {
          if (row[name] case final String date) {
            final parsed = DateTime.tryParse('${date}T00:00:00Z');
            if (parsed == null || dayKey(parsed) != date) {
              throw const FormatException(
                'The backup contains an invalid date.',
              );
            }
          }
        }
        if (entry.key == 'work' &&
            schema >= 9 &&
            (legacyReviewStatus(row) == 'denied' &&
                    reviewState(row) != 'denied' ||
                reviewState(row) == 'accepted' &&
                    row['classification'] == 'review')) {
          throw const FormatException(
            'A work record has conflicting review information.',
          );
        }
        if (row['zone'] case final String zone) localAt(0, zone);
        if (row['end_zone'] case final String zone) localAt(0, zone);
      }
    }
    for (final row in tables['preferences']!) {
      final prefs = Preferences.fromJson(
        jsonDecode(row['payload'] as String) as Map<String, dynamic>,
      );
      if (prefs.selectedPayPeriod?.isValid == false ||
          prefs.workweek < 1 ||
          prefs.workweek > 7 ||
          (prefs.ready && prefs.employee.trim().isEmpty) ||
          prefs.estimates.keys
              .toSet()
              .difference(communicationLabels.keys.toSet())
              .isNotEmpty ||
          communicationLabels.keys.any(
            (kind) => (prefs.estimates[kind] ?? 0) < 1,
          ) ||
          !['system', 'light', 'dark'].contains(prefs.appearance)) {
        throw const FormatException('Backup settings are invalid.');
      }
      prefs.anchor;
      prefs.validatePayroll();
    }
    for (final row in tables['breakdowns'] ?? const <RowData>[]) {
      final saved = SavedBreakdown(row);
      if (!saved.period.isValid ||
          saved.copy < 1 ||
          saved.filename != saved.filename.split(RegExp(r'[/\\]')).last ||
          !saved.filename.endsWith('.xlsx')) {
        throw const FormatException('A saved work breakdown is invalid.');
      }
      saved.data.validate(saved.period);
    }
    for (final row in tables['report_revisions']!) {
      final snapshot = ReportSnapshot(
        jsonDecode(row['snapshot'] as String) as Map<String, dynamic>,
      );
      if (!snapshot.period.isValid ||
          snapshot.days.length != snapshot.period.dayCount ||
          !ReportLayout.values.any((layout) => layout.name == row['layout'])) {
        throw const FormatException(
          'A saved report in this backup is invalid.',
        );
      }
    }
  }
}

class Backups {
  const Backups(this.store);
  final Store store;
  String get safetyPath => path.join(
    path.dirname(store.db.path),
    store.practice
        ? 'practice-before-restore.rtbak'
        : 'timeclock-before-restore.rtbak',
  );

  Future<BackupData> inspect(Uint8List bytes) async {
    try {
      var data = BackupData.decode(bytes, practice: store.practice);
      // Restoring a historical backup must reproduce its original pending rows.
      // The one-time acceptance is exclusively a database upgrade operation.
      if (data.schema < 9) {
        for (final row in data.tables['work']!) {
          row['review_status'] = legacyReviewStatus(row);
        }
        data = BackupData(
          data.tables,
          data.practice,
          data.createdAt,
          schema: 9,
        );
      }
      await data.check(store.db);
      return data;
    } on FormatException catch (error) {
      if (error.source != null) {
        throw const FormatException(
          'The backup file is damaged or has an invalid format.',
        );
      }
      rethrow;
    } on Exception {
      throw const FormatException(
        'The backup file is damaged or has an invalid format.',
      );
    } on TypeError {
      throw const FormatException('The backup file has incomplete data.');
    }
  }

  Future<Uint8List> create() async {
    final data = await store.db.transaction(
      (txn) => BackupData.capture(txn, store.practice),
    );
    final bytes = data.encode();
    if (bytes.length > backupLimit) {
      throw const FormatException(
        'Your records exceed the 80 MB backup limit.',
      );
    }
    return bytes;
  }

  Future<void> log(String action) => store.db.insert('backup_log', {
    'id': Store.id.v4(),
    'created_at': DateTime.now().millisecondsSinceEpoch,
    'action': action,
  });

  Future<void> restore(BackupData data) async {
    if (data.practice != store.practice) {
      throw const FormatException(
        'Practice and actual backup files cannot be exchanged.',
      );
    }
    await store.db.transaction((txn) async {
      await data.check(txn);
      final current = await BackupData.capture(txn, store.practice);
      final safety = current.encode();
      if (safety.length > backupLimit) {
        throw const FormatException(
          'A safety backup could not be created within the backup limit.',
        );
      }
      final staged = File('$safetyPath.${Store.id.v4()}.pending');
      try {
        await staged.writeAsBytes(safety, flush: true);
        await staged.rename(safetyPath);
      } finally {
        if (await staged.exists()) await staged.delete();
      }
      for (final name in current.tables.keys.toList().reversed) {
        await txn.delete(name);
      }
      for (final name in current.tables.keys) {
        // Older backups predate the independent breakdown archive.
        if (name == 'breakdowns' && data.schema < 10) continue;
        final batch = txn.batch();
        for (final row in data.tables[name]!) {
          batch.insert(name, row);
        }
        await batch.commit(noResult: true);
      }
      final problems = await txn.rawQuery('PRAGMA foreign_key_check');
      if (problems.isNotEmpty) {
        throw const FormatException(
          'The backup contains records with missing links.',
        );
      }
      await txn.insert('backup_log', {
        'id': Store.id.v4(),
        'created_at': DateTime.now().millisecondsSinceEpoch,
        'action': 'restored',
      });
    });
  }
}
