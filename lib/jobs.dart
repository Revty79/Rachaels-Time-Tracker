import 'package:sqflite/sqflite.dart';

import 'store.dart';
import 'work.dart';

const maxHourlyRateCents = 99999999;

int? parseHourlyRate(String input) {
  final match = RegExp(r'^(\d{1,6})(?:\.(\d{0,2}))?$').firstMatch(input.trim());
  if (match == null) return null;
  final cents =
      int.parse(match[1]!) * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
  return cents > 0 ? cents : null;
}

int invoiceAmountCents(int seconds, int rateCents) =>
    (seconds * rateCents + 1800) ~/ 3600;

class Job {
  const Job(this.id, this.name, this.client, this.rateCents);
  factory Job.fromRow(Map<String, dynamic> row) => Job(
    row['id'] as String,
    row['name'] as String,
    row['client'] as String,
    row['rate_cents'] as int,
  );

  final String id;
  final String name;
  final String client;
  final int rateCents;

  String get label => '$name ($client)';

  RowData toRow() => {
    'id': id,
    'name': name,
    'client': client,
    'rate_cents': rateCents,
  };
}

Future<String?> entryJobId(DatabaseExecutor db) async =>
    (await db.query(
          'jobs',
          columns: ['id'],
          where: 'selected = 1',
        )).firstOrNull?['id']
        as String?;

Future<Job> readJob(DatabaseExecutor db, String id) async => Job.fromRow(
  (await db.query('jobs', where: 'id = ?', whereArgs: [id])).single,
);

extension Jobs on Store {
  Future<List<Job>> jobs() async => [
    for (final row in await db.query('jobs', orderBy: 'name, client, id'))
      Job.fromRow(row),
  ];

  Future<void> saveJob(
    String name,
    String client,
    int? rateCents, {
    Job? original,
  }) async {
    final jobName = name.trim();
    final clientName = client.trim();
    if (jobName.isEmpty ||
        clientName.isEmpty ||
        jobName.length > 100 ||
        clientName.length > 100) {
      throw const FormatException('Enter a job and client name.');
    }
    if (rateCents == null || rateCents < 1 || rateCents > maxHourlyRateCents) {
      throw const FormatException(
        'Enter a positive hourly rate with up to two decimal places.',
      );
    }
    final job = Job(
      original?.id ?? Store.id.v4(),
      jobName,
      clientName,
      rateCents,
    );
    if (original == null) {
      await db.insert('jobs', job.toRow());
    } else {
      await db.update(
        'jobs',
        job.toRow(),
        where: 'id = ?',
        whereArgs: [job.id],
      );
    }
  }

  Future<void> selectEntryJob(String? id) => db.transaction((txn) async {
    await txn.update('jobs', {'selected': 0}, where: 'selected = 1');
    if (id != null) {
      await txn.update(
        'jobs',
        {'selected': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  });

  Future<void> assignJob(String table, RowData record, String? jobId) =>
      db.transaction((txn) async {
        if (table != 'work' && table != 'mileage') {
          throw ArgumentError('Only work and mileage records can be assigned.');
        }
        if (record['job_id'] == jobId) return;
        await changeRecord(txn, table, record, {
          ...record,
          'job_id': jobId,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        });
      });
}
