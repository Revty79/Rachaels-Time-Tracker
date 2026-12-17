import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;
import 'package:uuid/uuid.dart';

import 'calendar.dart';
import 'payroll.dart';
import 'review_migration.dart';

const communicationLabels = {
  'text_in': 'Received text',
  'text_out': 'Sent text',
  'email_in': 'Received email',
  'email_out': 'Sent email',
};
const defaultEstimates = {
  'text_in': 120,
  'text_out': 180,
  'email_in': 180,
  'email_out': 300,
};

class Preferences {
  Preferences.fromJson(this.values);
  factory Preferences.defaults(DateTime today) => Preferences.fromJson({
    'employee': '',
    'employer': '',
    'anchor': dayKey(today),
    'period_end': dayKey(today),
    'workweek': DateTime.monday,
    'appearance': 'system',
    'estimates': defaultEstimates,
    'step': 0,
    'ready': false,
  });

  final Map<String, dynamic> values;
  String get employee => values['employee'] as String;
  String get employer => values['employer'] as String;
  DateTime get anchor => payrollDate(values['anchor'] as String);
  PayPeriod? get selectedPayPeriod {
    final end = values['period_end'] as String?;
    return end == null ? null : (first: anchor, last: payrollDate(end));
  }

  late final Payroll payroll = Payroll([
    for (final json in values['payroll'] as List? ?? [])
      PayrollRule.fromJson(json as Map),
  ], legacy: selectedPayPeriod);
  // Only older installations without exact dates already had a biweekly anchor.
  PayPeriod? payPeriodFor(DateTime day) =>
      !payroll.configured && selectedPayPeriod == null
      ? payPeriodStarting(periodStart(day, anchor))
      : payroll.at(day);
  Preferences withPayroll(Payroll plan) => copy({
    'payroll': [for (final rule in plan.rules) rule.toJson()],
  });
  String get reportLayout => values['report_layout'] as String? ?? 'combined';
  bool get weeklySubtotals => values['weekly_subtotals'] as bool? ?? false;
  void validatePayroll() {
    if (!['standard', 'clean', 'combined'].contains(reportLayout) ||
        values.containsKey('payroll') && !payroll.configured ||
        values.containsKey('weekly_subtotals') &&
            values['weekly_subtotals'] is! bool) {
      throw const FormatException('Check the payroll and reporting settings.');
    }
    if (selectedPayPeriod case final old?
        when payroll.configured &&
            payroll.rules.first.effective.isAfter(old.first) &&
            payroll.rules.first.effective != old.after) {
      throw const FormatException(
        'The payroll schedule leaves a gap or overlap.',
      );
    }
  }

  int get workweek => values['workweek'] as int;
  String get appearance => values['appearance'] as String;
  Map<String, int> get estimates =>
      Map<String, int>.from(values['estimates'] as Map);
  int get step => values['step'] as int;
  bool get ready => values['ready'] as bool;

  Preferences copy(Map<String, dynamic> updates) =>
      Preferences.fromJson({...values, ...updates});

  Preferences withPayPeriod(PayPeriod period) =>
      copy({'anchor': dayKey(period.first), 'period_end': dayKey(period.last)});
}

class Store {
  Store(this.db, {required this.practice});

  final Database db;
  final bool practice;
  static const id = Uuid();
  static const schemaVersion = 10;

  static Future<Store> open({
    required bool practice,
    String? directory,
    DatabaseFactory? factory,
  }) async {
    final windows = Platform.isWindows && factory == null;
    if (windows) sqfliteFfiInit();
    final backend = factory ?? (windows ? databaseFactoryFfi : databaseFactory);
    final folder =
        directory ??
        (windows ? _windowsFolder() : await backend.getDatabasesPath());
    if (Platform.isIOS && directory == null && factory == null) {
      await const MethodChannel(
        'rachaels_timeclock/storage',
      ).invokeMethod<void>('excludeFromBackup', folder);
    }
    final file = path.join(
      folder,
      practice ? 'practice.sqlite' : 'timeclock.sqlite',
    );
    final db = await backend.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) => migrate(db, 0, version),
        onUpgrade: (db, from, to) => migrate(db, from, to, practice: practice),
      ),
    );
    return Store(db, practice: practice);
  }

  static String _windowsFolder() {
    final localData = Platform.environment['LOCALAPPDATA'];
    if (localData == null || localData.isEmpty) {
      throw StateError('Windows local application storage is unavailable.');
    }
    return path.join(localData, 'RachaelsTimeclock');
  }

  static Future<void> migrate(
    Database db,
    int from,
    int to, {
    bool practice = false,
    bool replay108Fixture = false,
  }) async {
    // Schema 8 is the separate multi-job Work Time Tracker product.
    if (from == 8) {
      throw const FormatException(
        'Use Work Time Tracker to open this database.',
      );
    }
    if (from < 1 && to >= 1) {
      for (final sql in schemaV1) {
        await db.execute(sql);
      }
    }
    if (from < 2 && to >= 2) {
      for (final sql in schemaV2) {
        await db.execute(sql);
      }
    }
    if (from < 3 && to >= 3) {
      await db.execute('ALTER TABLE work ADD COLUMN applied_estimate INTEGER');
      await db.execute(
        "CREATE UNIQUE INDEX one_active_task ON work(kind) WHERE kind = 'task' AND start_at IS NOT NULL AND end_at IS NULL AND deleted = 0",
      );
    }
    if (from < 4 && to >= 4) {
      await db.execute(
        "ALTER TABLE report_revisions ADD COLUMN layout TEXT NOT NULL DEFAULT 'standard'",
      );
      await db.execute(
        "ALTER TABLE report_revisions ADD COLUMN comments TEXT NOT NULL DEFAULT ''",
      );
      await db.execute(
        'CREATE UNIQUE INDEX one_report_per_period ON reports(period_id)',
      );
    }
    if (from < 5 && to >= 5) {
      for (final sql in schemaV5) {
        await db.execute(sql);
      }
    }
    if (from < 6 && to >= 6) {
      await db.execute('''CREATE TABLE app_lock (
        id INTEGER PRIMARY KEY CHECK(id = 1), salt BLOB NOT NULL, verifier BLOB NOT NULL,
        biometric INTEGER NOT NULL CHECK(biometric IN (0,1)),
        failed INTEGER NOT NULL DEFAULT 0, blocked_until INTEGER NOT NULL DEFAULT 0
      )''');
    }
    if (from < 7 && to >= 7) {
      for (final sql in schemaV7) {
        await db.execute(sql);
      }
    }
    if (from < 9 && to >= 9) {
      await upgradeReviewStatus(
        db,
        existing: from != 0,
        practice: practice,
        replay108Fixture: replay108Fixture,
      );
    }
    // Independent copies have no payroll status, period or revision links.
    if (from < 10 && to >= 10) {
      await db.execute('''CREATE TABLE breakdowns (
        id TEXT PRIMARY KEY, start_day TEXT NOT NULL, end_day TEXT NOT NULL,
        copy INTEGER NOT NULL CHECK(copy > 0), generated_at INTEGER NOT NULL,
        snapshot TEXT NOT NULL, filename TEXT NOT NULL, workbook BLOB NOT NULL,
        CHECK(end_day >= start_day), UNIQUE(start_day, end_day, copy)
      )''');
    }
  }

  static const schemaV7 = [
    '''CREATE TABLE periods_v7 (
      id TEXT PRIMARY KEY, start_day TEXT NOT NULL, end_day TEXT NOT NULL,
      CHECK (end_day >= start_day), UNIQUE(start_day, end_day)
    )''',
    '''CREATE TABLE reports_v7 (
      id TEXT PRIMARY KEY, period_id TEXT NOT NULL REFERENCES periods_v7(id),
      status TEXT NOT NULL, reopened_at INTEGER
    )''',
    '''CREATE TABLE report_revisions_v7 (
      id TEXT PRIMARY KEY, report_id TEXT NOT NULL REFERENCES reports_v7(id),
      revision INTEGER NOT NULL, generated_at INTEGER NOT NULL, submitted_at INTEGER,
      snapshot TEXT NOT NULL, filename TEXT NOT NULL, workbook BLOB NOT NULL,
      layout TEXT NOT NULL DEFAULT 'standard', comments TEXT NOT NULL DEFAULT '',
      UNIQUE(report_id, revision)
    )''',
    'INSERT INTO periods_v7 SELECT * FROM periods',
    'INSERT INTO reports_v7 SELECT * FROM reports',
    'INSERT INTO report_revisions_v7 SELECT * FROM report_revisions',
    'DROP TABLE report_revisions',
    'DROP TABLE reports',
    'DROP TABLE periods',
    'ALTER TABLE periods_v7 RENAME TO periods',
    'ALTER TABLE reports_v7 RENAME TO reports',
    'ALTER TABLE report_revisions_v7 RENAME TO report_revisions',
    'CREATE UNIQUE INDEX one_report_per_period ON reports(period_id)',
  ];

  static const schemaV5 = [
    '''CREATE TABLE caregivers (
      id TEXT PRIMARY KEY, label TEXT NOT NULL, color INTEGER NOT NULL,
      deleted INTEGER NOT NULL DEFAULT 0 CHECK(deleted IN (0,1)),
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
    )''',
    '''CREATE TABLE shifts (
      id TEXT PRIMARY KEY, caregiver_id TEXT REFERENCES caregivers(id), series_id TEXT,
      local_day TEXT NOT NULL, zone TEXT NOT NULL, start_minute INTEGER NOT NULL, end_minute INTEGER NOT NULL,
      start_at INTEGER NOT NULL, end_at INTEGER NOT NULL CHECK(end_at > start_at),
      label TEXT NOT NULL DEFAULT '', note TEXT NOT NULL DEFAULT '',
      deleted INTEGER NOT NULL DEFAULT 0 CHECK(deleted IN (0,1)),
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
    )''',
    'CREATE INDEX shifts_date ON shifts(local_day)',
    'CREATE INDEX shifts_series ON shifts(series_id, start_at)',
    'CREATE INDEX shifts_caregiver ON shifts(caregiver_id, start_at)',
  ];

  static const schemaV2 = [
    "ALTER TABLE work ADD COLUMN start_note TEXT NOT NULL DEFAULT ''",
    "ALTER TABLE work ADD COLUMN end_note TEXT NOT NULL DEFAULT ''",
    'ALTER TABLE work ADD COLUMN end_zone TEXT',
    'ALTER TABLE work ADD COLUMN boot_count INTEGER',
    'ALTER TABLE work ADD COLUMN boot_elapsed INTEGER',
    'CREATE TABLE descriptions (id TEXT PRIMARY KEY, description TEXT NOT NULL COLLATE NOCASE UNIQUE)',
  ];

  static const schemaV1 = [
    'CREATE TABLE preferences (id INTEGER PRIMARY KEY CHECK(id = 1), payload TEXT NOT NULL)',
    'CREATE TABLE estimate_history (id TEXT PRIMARY KEY, changed_at INTEGER NOT NULL, payload TEXT NOT NULL)',
    'CREATE TABLE periods (id TEXT PRIMARY KEY, start_day TEXT NOT NULL UNIQUE, end_day TEXT NOT NULL)',
    '''CREATE TABLE work (
      id TEXT PRIMARY KEY, kind TEXT NOT NULL, local_day TEXT NOT NULL, zone TEXT NOT NULL,
      start_at INTEGER, end_at INTEGER, start_offset INTEGER, end_offset INTEGER,
      seconds INTEGER CHECK(seconds >= 0), unit_estimate INTEGER, quantity INTEGER NOT NULL DEFAULT 1,
      classification TEXT NOT NULL DEFAULT 'review', extra_seconds INTEGER,
      category TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', issue TEXT,
      deleted INTEGER NOT NULL DEFAULT 0 CHECK(deleted IN (0, 1)),
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
    )''',
    'CREATE INDEX work_day ON work(local_day)',
    '''CREATE UNIQUE INDEX one_active_clock ON work(kind)
      WHERE kind = 'clock' AND end_at IS NULL AND deleted = 0''',
    '''CREATE TABLE mileage (
      id TEXT PRIMARY KEY, local_day TEXT NOT NULL, units INTEGER NOT NULL CHECK(units > 0),
      start_units INTEGER, end_units INTEGER, note TEXT NOT NULL DEFAULT '',
      deleted INTEGER NOT NULL DEFAULT 0 CHECK(deleted IN (0, 1)),
      created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
    )''',
    'CREATE INDEX mileage_day ON mileage(local_day)',
    'CREATE TABLE categories (id TEXT PRIMARY KEY, label TEXT NOT NULL COLLATE NOCASE UNIQUE)',
    '''CREATE TABLE corrections (
      id TEXT PRIMARY KEY, target_id TEXT NOT NULL, collection TEXT NOT NULL,
      changed_at INTEGER NOT NULL, prior TEXT NOT NULL, updated TEXT NOT NULL
    )''',
    '''CREATE TABLE reports (
      id TEXT PRIMARY KEY, period_id TEXT NOT NULL REFERENCES periods(id),
      status TEXT NOT NULL, reopened_at INTEGER
    )''',
    '''CREATE TABLE report_revisions (
      id TEXT PRIMARY KEY, report_id TEXT NOT NULL REFERENCES reports(id),
      revision INTEGER NOT NULL, generated_at INTEGER NOT NULL, submitted_at INTEGER,
      snapshot TEXT NOT NULL, filename TEXT NOT NULL, workbook BLOB NOT NULL,
      UNIQUE(report_id, revision)
    )''',
    'CREATE TABLE backup_log (id TEXT PRIMARY KEY, created_at INTEGER NOT NULL, action TEXT NOT NULL)',
    'CREATE TABLE learning (name TEXT PRIMARY KEY, value TEXT NOT NULL)',
  ];

  Future<Preferences> preferences(DateTime today) async {
    final rows = await db.query('preferences');
    if (rows.isNotEmpty) {
      return Preferences.fromJson(
        jsonDecode(rows.single['payload'] as String) as Map<String, dynamic>,
      );
    }
    final defaults = Preferences.defaults(today);
    if (!practice) return defaults;
    return defaults.copy({
      'employee': 'Practice Employee',
      'employer': 'Sample Employer',
      'ready': true,
    });
  }

  Future<void> savePreferences(Preferences settings) async {
    await db.transaction((txn) async {
      final previous = await txn.query('preferences');
      final before = previous.isEmpty
          ? null
          : Preferences.fromJson(
              jsonDecode(previous.single['payload'] as String)
                  as Map<String, dynamic>,
            );
      settings.validatePayroll();
      if (before != null &&
          jsonEncode(before.values['payroll']) !=
              jsonEncode(settings.values['payroll'])) {
        final next = settings.payroll;
        if (!next.configured) {
          throw const FormatException('Choose a payroll rule first.');
        }
        // Revalidate against persisted settings and submissions in the write transaction.
        final proposed = before.payroll.change(
          next.rules.last,
          DateTime.now(),
          submitted: [
            for (final row in await txn.rawQuery(
              '''SELECT DISTINCT p.start_day,p.end_day FROM periods p
            JOIN reports r ON r.period_id=p.id JOIN report_revisions v ON v.report_id=r.id
            WHERE v.submitted_at IS NOT NULL''',
            ))
              (
                first: payrollDate(row['start_day'] as String),
                last: payrollDate(row['end_day'] as String),
              ),
          ],
        );
        if (jsonEncode(proposed.rules) != jsonEncode(next.rules)) {
          throw const FormatException(
            'The schedule has changed. Reopen settings and try again.',
          );
        }
      }
      final estimates = jsonEncode(settings.estimates);
      if (settings.ready &&
          (before == null ||
              !before.ready ||
              jsonEncode(before.estimates) != estimates)) {
        await txn.insert('estimate_history', {
          'id': id.v4(),
          'changed_at': DateTime.now().millisecondsSinceEpoch,
          'payload': estimates,
        });
      }
      await txn.insert('preferences', {
        'id': 1,
        'payload': jsonEncode(settings.values),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<String?> learningValue(String name) async {
    final rows = await db.query(
      'learning',
      where: 'name = ?',
      whereArgs: [name],
    );
    return rows.firstOrNull?['value'] as String?;
  }

  Future<void> saveLearning(String name, String value) async {
    await db.insert('learning', {
      'name': name,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
