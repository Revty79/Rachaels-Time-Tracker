import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'breakdown.dart';
import 'calendar.dart';
import 'payroll.dart';
import 'payroll_ui.dart';
import 'files.dart';
import 'guidance.dart';
import 'main.dart' show PageList;
import 'mileage.dart';
import 'report_data.dart';
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';
import 'xlsx.dart';

class ReportPage extends StatefulWidget {
  const ReportPage({
    super.key,
    required this.store,
    required this.settings,
    this.initial,
  });
  final Store store;
  final Preferences settings;
  final PayPeriod? initial;
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> with PayrollDayWatcher {
  @override
  void dayChanged(DateTime before, DateTime after) {
    if (selected == widget.settings.payPeriodFor(before)) selected = null;
    refresh();
  }

  late PayPeriod? selected = widget.initial;
  PayPeriod? get shown =>
      selected ??
      widget.settings.payPeriodFor(DateTime.now()) ??
      (widget.settings.payroll.configured
          ? widget.settings.payroll.rules.last.periods.lastOrNull ??
                widget.settings.payroll.rules.first.at(
                  widget.settings.payroll.rules.first.effective,
                )
          : widget.settings.selectedPayPeriod);
  late Future<(ReportSnapshot, PeriodIndex, List<RowData>, List<RowData>)>
  data = load();
  Future<(ReportSnapshot, PeriodIndex, List<RowData>, List<RowData>)>
  load() async {
    final period = shown!;
    return (
      await widget.store.preview(
        period.first,
        widget.settings,
        last: period.last,
      ),
      await PeriodIndex.load(widget.store, widget.settings),
      await widget.store.workRecords(),
      await widget.store.breakdownIndex(),
    );
  }

  void refresh() {
    setState(() {
      data = load();
    });
  }

  void choose(PayPeriod selected) => setState(() {
    this.selected = selected;
    data = load();
  });

  Future<void> editDates() async {
    var draft = shown!;
    final selected = await showDialog<PayPeriod>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final error = payPeriodError(draft);
          return AlertDialog(
            title: const Text('Custom report dates'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Only this report changes. Your payroll schedule stays the same.',
                ),
                PayPeriodDateFields(
                  period: draft,
                  onChanged: (value) => update(() => draft = value),
                ),
                if (error != null) Text(error),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: error == null
                    ? () => Navigator.pop(context, draft)
                    : null,
                child: const Text('Use dates'),
              ),
            ],
          );
        },
      ),
    );
    if (selected == null || !mounted) return;
    choose(selected);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('The pay period could not be opened.'));
      }
      if (snapshot.connectionState != ConnectionState.done ||
          !snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final (report, dashboard, work, breakdowns) = snapshot.data!;
      // Only regular reports participate in payroll status and reminders.
      final archives = [...dashboard.reports, ...breakdowns];
      final period = report.period;
      final now = DateTime.now();
      final pending = dashboard.pending(
        civil(now),
        widget.settings,
        work,
        now.millisecondsSinceEpoch,
      );
      final changed = dashboard.changed;
      final first = report.first;
      final history = archives
          .where((row) => reportPeriod(row) == period)
          .toList();
      final status =
          history.where((r) => r['status'] != null).firstOrNull?['status']
              as String?;
      final otherReports = archives
          .where((row) => reportPeriod(row) != period)
          .toList();
      final overlapsSubmitted = otherReports.any((row) {
        final archived = reportPeriod(row);
        return row['status'] == 'submitted' &&
            !archived.last.isBefore(period.first) &&
            !archived.first.isAfter(period.last);
      });
      return PageList(
        children: [
          PeriodNavigation(
            settings: widget.settings,
            period: period,
            choose: choose,
            extra: {...archives.map(reportPeriod), ...pending},
          ),
          Text(
            '${report.closeout(now, status)}  ·  ${report.reviewCount} need review  ·  ${report.timerCount} active timers',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(
            '${liveLabel(report.combined)} total  ·  ${miles(report.total("miles"))} business miles',
          ),
          OutlinedButton.icon(
            onPressed: editDates,
            icon: const Icon(Icons.date_range_outlined),
            label: const Text('Custom report dates'),
          ),
          if (changed.contains(period))
            const Text(
              'Records changed after submission. Check the original and reopen for a revision if needed.',
            ),
          if (overlapsSubmitted)
            const Text(
              'These dates overlap a submitted timesheet. Check Saved reports before sharing.',
            ),
          if (report.needsReview)
            const Text(
              'Open timers or entries need review before a timesheet can be marked as submitted.',
            ),
          if (status == 'submitted') ...[
            const Text(
              'This pay period has a submitted timesheet. Reopen it to prepare a revision.',
            ),
            OutlinedButton(
              onPressed: () async {
                if (await confirm(
                  context,
                  'Reopen this pay period?',
                  'The submitted workbook stays saved. Your next report is a new revision.',
                  'Reopen',
                )) {
                  await widget.store.reopenPeriod(first, last: report.last);
                  if (mounted) refresh();
                }
              },
              child: const Text('Reopen for corrections'),
            ),
          ] else
            GuidedTarget(
              'timesheet',
              child: FilledButton.icon(
                icon: const Icon(Icons.description_outlined),
                label: const Text('Export Timesheet'),
                onPressed: () async {
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReportFlow(
                        store: widget.store,
                        settings: widget.settings,
                        period: period,
                      ),
                    ),
                  );
                  if (mounted) refresh();
                },
              ),
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.view_list_outlined),
            label: const Text('Export Detailed Breakdown'),
            onPressed: openingBreakdown ? null : () => openBreakdown(period),
          ),
          if (pending.isNotEmpty)
            ExpansionTile(
              title: Text('Awaiting submission (${pending.length})'),
              children: [
                for (final p in pending)
                  ListTile(
                    title: Text(p.label),
                    subtitle: Text(dashboard.periodStatus(p)),
                    onTap: () => choose(p),
                  ),
              ],
            ),
          if (report.needsReview)
            for (final row in report.work.where(
              (r) => needsTimeReview(r) || ongoing(r),
            ))
              ListTile(
                title: Text(workLabel(row)),
                subtitle: Text(recordSummary(context, row)),
                onTap: () async {
                  await showRecord(context, widget.store, row);
                  if (mounted) refresh();
                },
              ),
          Text('Saved reports', style: Theme.of(context).textTheme.titleLarge),
          if (history.isEmpty)
            const Text('No reports saved for this pay period.'),
          for (final row in history) _archiveTile(row),
          if (otherReports.isNotEmpty)
            ExpansionTile(
              title: const Text('Reports from other periods'),
              children: [
                for (final dates in otherReports.map(reportPeriod).toSet())
                  ExpansionTile(
                    title: Text(dates.label),
                    subtitle: changed.contains(dates)
                        ? const Text('Records changed after submission')
                        : null,
                    children: [
                      TextButton(
                        onPressed: () => choose(dates),
                        child: const Text('View this pay period'),
                      ),
                      for (final row in otherReports.where(
                        (r) => reportPeriod(r) == dates,
                      ))
                        _archiveTile(row),
                    ],
                  ),
              ],
            ),
          reportTotals(report),
          if (!report.weeklySubtotals)
            for (final day in report.days) _dayTile(day),
          if (report.weeklySubtotals)
            for (final (from, end) in report.weeks)
              ExpansionTile(
                title: Text(
                  '${dayLabel(daysAfter(first, from))} – ${dayLabel(daysAfter(first, end - 1))}',
                ),
                subtitle: Text(
                  end - from == 7 ? 'Workweek' : 'Partial workweek',
                ),
                children: [
                  for (final row in report.days.sublist(from, end))
                    _dayTile(row),
                  ListTile(
                    title: const Text('Workweek total'),
                    trailing: Text(
                      liveLabel(
                        report.days
                            .sublist(from, end)
                            .fold(
                              0,
                              (sum, row) =>
                                  sum +
                                  (row['actual'] as int) +
                                  (row['estimated'] as int),
                            ),
                      ),
                    ),
                    subtitle: Text(
                      '${miles(report.days.sublist(from, end).fold(0, (sum, row) => sum + (row['miles'] as int)))} miles',
                    ),
                  ),
                ],
              ),
          OutlinedButton.icon(
            onPressed: () => _personal(report),
            icon: const Icon(Icons.lock_outline),
            label: const Text('Private correction report'),
          ),
        ],
      );
    },
  );

  bool openingBreakdown = false;

  Future<void> openBreakdown(PayPeriod period, {String? id}) async {
    if (openingBreakdown) return;
    setState(() => openingBreakdown = true);
    try {
      final saved = id == null
          ? await widget.store.saveBreakdown(
              period,
              widget.settings,
              makeBreakdown,
            )
          : await widget.store.archivedBreakdown(id);
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => _BreakdownPreview(store: widget.store, saved: saved),
        ),
      );
      if (mounted && id == null) refresh();
    } catch (error) {
      if (mounted) feedback(context, errorText(error));
    } finally {
      if (mounted) setState(() => openingBreakdown = false);
    }
  }

  Widget _archiveTile(RowData row) {
    if (row['copy'] != null) {
      return ListTile(
        title: Text('$breakdownTitle • Copy ${row['copy']}'),
        subtitle: Text('${row['start_day']} to ${row['end_day']} • Saved'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openBreakdown(reportPeriod(row), id: row['id'] as String),
      );
    }
    return ListTile(
      title: Text(
        '${ReportLayout.values.byName(row['layout'] as String).label} • Revision ${row['revision']}',
      ),
      subtitle: Text(
        '${row['start_day']} to ${row['end_day']} • ${row['submitted_at'] == null ? 'Saved' : 'Submitted'}',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final report = await widget.store.archivedReport(row['id'] as String);
        if (!mounted) return;
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => ReportPreview(
              store: widget.store,
              settings: widget.settings,
              snapshot: report.snapshot,
              archived: report,
            ),
          ),
        );
        if (mounted) refresh();
      },
    );
  }

  Future<void> _personal(ReportSnapshot report) async {
    final all = await widget.store.db.query(
      'corrections',
      where: "collection IN ('work','mileage')",
      orderBy: 'changed_at',
    );
    final selected = all.where((row) {
      final before = correctionDay(row['prior'] as String);
      final after = correctionDay(row['updated'] as String);
      final from = dayKey(report.first);
      final to = dayKey(report.last);
      bool inPeriod(String? day) =>
          day != null && day.compareTo(from) >= 0 && day.compareTo(to) <= 0;
      return inPeriod(before) || inPeriod(after);
    }).toList();
    if (!mounted) return;
    final sheet = privateCorrections(selected, widget.store.practice);
    final bytes = writeWorkbook([
      privateSupportingWork(report, widget.store.practice),
      sheet,
    ]);
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(practiceTitle(widget.store, 'Private corrections')),
          ),
          body: PageList(
            children: [
              const Text(
                'This personal export contains correction history. Save it somewhere private.',
              ),
              Text('${dayLabel(report.first)} – ${dayLabel(report.last)}'),
              ExpansionTile(
                title: const Text('Supporting records'),
                children: [
                  for (final record in report.detailRows())
                    ListTile(
                      title: Text('${record['day']} • ${record['activity']}'),
                      subtitle: Text(record['notes'] as String),
                    ),
                ],
              ),
              for (final row in sheet.rows.skip(6))
                ListTile(
                  title: Text('${row.cells[2]} • ${row.cells[1]}'),
                  subtitle: Text(
                    'Before\n${(row.cells[3] as ExcelValue).value}\n\nAfter\n${(row.cells[4] as ExcelValue).value}',
                  ),
                ),
              if (selected.isEmpty)
                const Text('No corrections for this period.'),
              ExportButtons(
                store: widget.store,
                filename: reportFilename(
                  report,
                  ReportLayout.personal,
                  1,
                  widget.store.practice,
                ),
                bytes: bytes,
                allowShare: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget reportTotals(ReportSnapshot report) => Card(
  child: Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Total time worked  ${liveLabel(report.combined)}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        Text('Business miles  ${miles(report.total("miles"))}'),
        Text(
          '${liveLabel(report.total("actual"))} recorded  +  ${liveLabel(report.total("estimated"))} additional',
        ),
      ],
    ),
  ),
);

Widget _dayTile(RowData row, {String? details}) => ListTile(
  title: Text(dayLabel(excelDay(row))),
  subtitle: Text(
    'Recorded ${liveLabel(row['actual'] as int)} • Additional ${liveLabel(row['estimated'] as int)}'
    '${details == null ? '' : '\n$details'}',
  ),
  trailing: Text('${miles(row['miles'] as int)} mi'),
);

class ReportFlow extends StatefulWidget {
  const ReportFlow({
    super.key,
    required this.store,
    required this.settings,
    required this.period,
  });
  final Store store;
  final Preferences settings;
  final PayPeriod period;
  @override
  State<ReportFlow> createState() => _ReportFlowState();
}

class _ReportFlowState extends State<ReportFlow> {
  bool busy = false;
  late ReportLayout layout = ReportLayout.values.byName(
    widget.settings.reportLayout,
  );
  bool includeTrips = false;
  String comments = '';
  String? failure;
  late Future<ReportSnapshot> preview = load();

  Future<ReportSnapshot> load() => widget.store.preview(
    widget.period.first,
    widget.settings,
    last: widget.period.last,
  );

  Future<void> generate() async {
    setState(() {
      busy = true;
      failure = null;
    });
    try {
      final report = await widget.store.saveReport(
        widget.period.first,
        widget.settings,
        layout,
        comments.trim(),
        makeReport,
        tripNotes: includeTrips,
        last: widget.period.last,
      );
      if (!mounted) return;
      feedback(context, 'Excel report saved in Reports.');
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ReportPreview(
            store: widget.store,
            settings: widget.settings,
            snapshot: report.snapshot,
            archived: report,
          ),
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => failure = errorText(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(practiceTitle(widget.store, 'Prepare a timesheet')),
    ),
    body: FutureBuilder(
      future: preview,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Text('The report preview could not be opened.'),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        return PageList(
          children: [
            Text(
              'Pay period begins ${fullDate(data.first)}\nPay period ends ${fullDate(data.last)}',
            ),
            reportTotals(data),
            Text(
              layout == ReportLayout.combined
                  ? 'One sheet for your employer'
                  : layout.label,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (layout != ReportLayout.combined) Text(layout.description),
            if (layout == ReportLayout.clean)
              CheckboxListTile(
                title: const Text('Include trip notes as purposes'),
                subtitle: const Text('Check every note below before sharing.'),
                value: includeTrips,
                onChanged: busy
                    ? null
                    : (v) => setState(() => includeTrips = v!),
              ),
            if (layout == ReportLayout.clean && includeTrips)
              for (final trip in data.mileage)
                Text('${trip["local_day"]}  ${trip["note"]}'),
            if (layout != ReportLayout.supporting)
              Text(
                'Weekly subtotals ${data.weeklySubtotals ? "included" : "off"}',
              ),
            Text(
              '${data.reviewCount} need review  ·  ${data.timerCount} active timers',
            ),
            const Text(
              'Preview saves a copy in Reports. You choose when to send it.',
            ),
            if (layout.supportingNotes)
              const Text(
                'Supporting detail includes your work notes. Check them in the preview before sharing.',
              ),
            if (data.needsReview)
              Text(
                'This report is a draft until you resolve open entries below.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (failure != null)
              Text(
                failure!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            FilledButton(
              onPressed: busy ? null : generate,
              child: Text(
                layout == ReportLayout.supporting
                    ? 'Preview Supporting Report'
                    : 'Preview Timesheet',
              ),
            ),
            if (layout != ReportLayout.supporting)
              noteField(
                label: 'Employee comments (optional)',
                initial: comments,
                onChanged: (value) => comments = value,
              ),
            ExpansionTile(
              key: const PageStorageKey('timesheet-formats'),
              title: const Text('Other formats'),
              children: [
                DropdownButtonFormField<ReportLayout>(
                  initialValue: layout,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Report type'),
                  items: [
                    for (final value in [
                      ReportLayout.combined,
                      ReportLayout.clean,
                      ReportLayout.standard,
                      ReportLayout.supporting,
                      ReportLayout.both,
                    ])
                      DropdownMenuItem(value: value, child: Text(value.label)),
                  ],
                  onChanged: busy
                      ? null
                      : (value) {
                          if (value != null) setState(() => layout = value);
                        },
                ),
              ],
            ),
            if (data.needsReview)
              for (final row in data.work.where(
                (row) => needsTimeReview(row) || ongoing(row),
              ))
                ListTile(
                  title: Text(workLabel(row)),
                  subtitle: Text(recordSummary(context, row)),
                  onTap: busy
                      ? null
                      : () async {
                          await showRecord(context, widget.store, row);
                          if (mounted) {
                            setState(() {
                              preview = load();
                            });
                          }
                        },
                ),
          ],
        );
      },
    ),
  );
}

class ReportPreview extends StatefulWidget {
  const ReportPreview({
    super.key,
    required this.store,
    required this.settings,
    required this.snapshot,
    required this.archived,
  });
  final Store store;
  final Preferences settings;
  final ReportSnapshot snapshot;
  final ArchivedReport archived;
  @override
  State<ReportPreview> createState() => _ReportPreviewState();
}

class _ReportPreviewState extends State<ReportPreview> {
  late bool marked = widget.archived.submitted;
  bool busy = false;

  Future<void> submit() async {
    if (!await confirm(
      context,
      'Mark this timesheet as submitted?',
      widget.store.practice
          ? 'This is a practice confirmation.'
          : 'Confirm only after you send it to your employer. This saves the submitted version.',
      'Mark submitted',
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => busy = true);
    try {
      await widget.store.submitReport(widget.archived, widget.settings);
      if (mounted) {
        setState(() => marked = true);
        feedback(context, 'Timesheet marked as submitted.');
      }
    } catch (error) {
      if (mounted) feedback(context, errorText(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.snapshot;
    final archive = widget.archived;
    final simplified =
        archive.layout == ReportLayout.clean ||
        archive.layout == ReportLayout.combined;
    final timeDetails = simplified
        ? report.creditLines().map(
            (key, lines) => MapEntry(key, lines.join('\n')),
          )
        : report.timeDetails();
    final canSendTimesheet =
        archive.layout != ReportLayout.supporting && !report.needsReview;
    final dates = '${dayKey(report.first)} to ${dayKey(report.last)}';
    final exportButtons = ExportButtons(
      store: widget.store,
      filename: archive.filename,
      bytes: archive.bytes,
      emailSubject: canSendTimesheet
          ? 'Timesheet for ${report.employee}, $dates'
          : null,
      emailMessage: canSendTimesheet
          ? 'Hello,\n\nAttached is my timesheet for $dates.\n\nThank you,\n${report.employee}'
          : null,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          practiceTitle(
            widget.store,
            archive.layout == ReportLayout.supporting
                ? 'Report preview'
                : 'Preview Timesheet',
          ),
        ),
      ),
      body: PageList(
        children: [
          Text(
            archive.layout.label,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            '${report.employee} • Revision ${archive.revision}\n'
            'Pay period begins ${fullDate(report.first)}\n'
            'Pay period ends ${fullDate(report.last)}',
          ),
          if (report.needsReview)
            const Text(
              'Draft • Resolve the open entries and generate a fresh report before submitting.',
            ),
          if (archive.comments.isNotEmpty) Text(archive.comments),
          if (archive.layout != ReportLayout.supporting)
            Text(
              'Weekly subtotals ${report.weeklySubtotals ? "included" : "off"}',
            ),
          if (report.tripNotes)
            const Text('Includes mileage notes as trip purposes.'),
          if (archive.layout == ReportLayout.both)
            const Text('This workbook includes your supporting work notes.'),
          reportTotals(report),
          exportButtons,
          if (archive.layout != ReportLayout.supporting)
            ExpansionTile(
              title: const Text('Daily timesheet'),
              children: [
                for (final row in report.days)
                  if (simplified)
                    ListTile(
                      title: Text(
                        '${dayLabel(excelDay(row))} · ${liveLabel((row["actual"] as int) + (row["estimated"] as int))} worked',
                      ),
                      subtitle: Text(
                        [
                          if (timeDetails[row['day']] case final detail?)
                            detail,
                          '${miles(row["miles"] as int)} miles',
                        ].join('\n'),
                      ),
                    )
                  else
                    _dayTile(row, details: timeDetails[row['day']]),
              ],
            ),
          if (archive.layout == ReportLayout.clean) ...[
            ExpansionTile(
              title: const Text('Activity Details'),
              children: [
                for (final row in report.detailRows().where(
                  (r) => r['kind'] != 'mileage',
                ))
                  ListTile(
                    title: Text('${row["day"]} · ${row["activity"]}'),
                    subtitle: Text(
                      '${row["status"]} · ${liveLabel((row["actual"] as int) + (row["estimated"] as int))} credited',
                    ),
                  ),
              ],
            ),
            ExpansionTile(
              title: const Text('Mileage'),
              children: [
                for (final trip in report.mileage)
                  ListTile(
                    title: Text(
                      '${trip["local_day"]} · ${miles(trip["units"] as int)} miles',
                    ),
                    subtitle: report.tripNotes
                        ? Text(trip['note'] as String)
                        : null,
                  ),
              ],
            ),
          ],
          if (archive.layout.supportingNotes)
            ExpansionTile(
              title: const Text('Supporting detail and work notes'),
              initiallyExpanded: true,
              children: [
                if (report.detailRows().isEmpty)
                  const ListTile(
                    title: Text('No supporting records for this pay period.'),
                  ),
                for (final row in report.detailRows())
                  ListTile(
                    title: Text(
                      '${dayLabel(excelDay(row))} • ${row['activity']}',
                    ),
                    subtitle: Text(
                      [
                        if (row['status'] != null)
                          '${row['status']} • Recorded ${liveLabel(row['actual'] as int)} • Additional ${liveLabel(row['estimated'] as int)}',
                        if (communicationLabels.containsKey(row['kind']))
                          'Message count ${row['quantity']}',
                        if (row['miles'] != 0)
                          '${miles(row['miles'] as int)} miles',
                        if ((row['notes'] as String).isNotEmpty)
                          row['notes'] as String,
                      ].join('\n'),
                    ),
                  ),
              ],
            ),
          Text(archive.filename),
          if (marked)
            const ListTile(
              leading: Icon(Icons.check_circle_outline),
              title: Text('Marked as submitted'),
            ),
          if (!marked &&
              archive.status != 'submitted' &&
              !report.needsReview &&
              archive.layout != ReportLayout.supporting) ...[
            const Text(
              'After sending the timesheet, you can mark it as submitted.',
            ),
            OutlinedButton(
              onPressed: busy ? null : submit,
              child: const Text('Mark as Submitted'),
            ),
          ],
        ],
      ),
    );
  }
}

class _BreakdownPreview extends StatelessWidget {
  const _BreakdownPreview({required this.store, required this.saved});
  final Store store;
  final SavedBreakdown saved;

  @override
  Widget build(BuildContext context) {
    final data = saved.data;
    final dates = saved.period.label;
    return Scaffold(
      appBar: AppBar(title: Text(practiceTitle(store, 'Breakdown preview'))),
      body: PageList(
        children: [
          Text(
            breakdownTitle,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            [
              data.employee,
              if (data.employer.isNotEmpty) data.employer,
            ].join(' • '),
          ),
          Text(
            '$dates\nSaved ${fullDate(saved.generated)} • Copy ${saved.copy}',
          ),
          Text(
            'Total working time  ${liveLabel(data.total)}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (data.draft)
            Text(
              'Draft • Resolve open timers and entries needing review, then export again.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          const Text(
            'This file includes your work notes. Check them before sharing.',
          ),
          ExportButtons(
            store: store,
            filename: saved.filename,
            bytes: saved.bytes,
            emailLabel: 'Email or Share Breakdown',
            emailSubject: data.draft
                ? null
                : 'Detailed work breakdown for ${data.employee}, $dates',
            emailMessage: data.draft
                ? null
                : 'Hello,\n\nAttached is my detailed work breakdown for $dates.\n\nThank you,\n${data.employee}',
          ),
          if (data.entries.isEmpty)
            const Text('No work entries for these dates.'),
          for (final entry in data.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${fullDate(entry.day)} • ${entry.item}'),
              subtitle: Text(
                [
                  liveLabel(entry.seconds),
                  if (entry.description.isNotEmpty) entry.description,
                ].join('\n'),
              ),
            ),
        ],
      ),
    );
  }
}

class ExportButtons extends StatefulWidget {
  const ExportButtons({
    super.key,
    required this.store,
    required this.filename,
    required this.bytes,
    this.allowShare = true,
    this.emailLabel = 'Email or Share Timesheet',
    this.emailSubject,
    this.emailMessage,
  });
  final Store store;
  final String filename;
  final Uint8List bytes;
  final bool allowShare;
  final String emailLabel;
  final String? emailSubject;
  final String? emailMessage;
  @override
  State<ExportButtons> createState() => _ExportButtonsState();
}

class _ExportButtonsState extends State<ExportButtons> {
  bool busy = false;
  String? savedPath;
  Future<void> export(bool share) async {
    setState(() => busy = true);
    try {
      if (share) {
        await shareWorkbook(
          context,
          widget.filename,
          widget.bytes,
          subject: widget.emailSubject,
          message: widget.emailMessage,
        );
      } else {
        final saved = await saveFile(widget.filename, widget.bytes);
        if (saved != null && mounted) {
          setState(() => savedPath = saved);
          feedback(context, 'Saved to ${fileSaveLocation(saved)}.');
        }
      }
    } catch (error) {
      if (mounted) {
        feedback(
          context,
          share && Platform.isWindows
              ? 'Windows could not open sharing. Save a copy and attach it in your email app.'
              : 'The file could not be opened for ${share ? 'sharing' : 'saving'}. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final timesheet = widget.emailSubject != null;
    final showShare = widget.allowShare && !widget.store.practice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (timesheet && showShare) ...[
          FilledButton.icon(
            icon: const Icon(Icons.mail_outline),
            onPressed: busy ? null : () => export(true),
            label: Text(widget.emailLabel),
          ),
          const Text(
            'Choose your email app from the sharing menu. Add your employer’s address and send it there.',
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.save_alt),
              onPressed: busy ? null : () => export(false),
              label: const Text('Save a Copy'),
            ),
            if (!timesheet && showShare)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.ios_share),
                onPressed: busy ? null : () => export(true),
                label: const Text('Share Excel file'),
              ),
          ],
        ),
        if (savedPath case final file?) ...[
          const SizedBox(height: 6),
          SelectableText('Saved to ${fileSaveLocation(file)}'),
          if (Platform.isWindows)
            TextButton.icon(
              onPressed: () async {
                try {
                  if (await openSpreadsheet(file)) return;
                } catch (_) {
                  // The selected copy is still available to open manually.
                }
                if (context.mounted) {
                  feedback(
                    context,
                    'Windows could not open this spreadsheet. Find it at $file.',
                  );
                }
              },
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open in spreadsheet app'),
            ),
        ],
        if (widget.allowShare && widget.store.practice)
          Text(
            timesheet
                ? 'In your regular records, ${widget.emailLabel} opens your device’s sharing options.'
                : 'In your regular records, Share Excel file opens your device’s sharing options.',
          ),
      ],
    );
  }
}
