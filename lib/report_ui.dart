import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'calendar.dart';
import 'files.dart';
import 'guidance.dart';
import 'job_ui.dart';
import 'jobs.dart';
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
    this.savePeriod,
  });
  final Store store;
  final Preferences settings;
  final PayPeriod? initial;
  final Future<void> Function(Preferences)? savePeriod;
  @override
  State<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<ReportPage> {
  late PayPeriod period =
      widget.initial ?? widget.settings.payPeriodFor(DateTime.now());
  String? jobId;
  late Future<(ReportSnapshot, List<RowData>, List<Job>)> data = load();

  Future<(ReportSnapshot, List<RowData>, List<Job>)> load() async => (
    await widget.store.preview(
      period.first,
      widget.settings,
      last: period.last,
      jobId: jobId,
    ),
    await widget.store.reportIndex(jobId: jobId),
    await widget.store.jobs(),
  );
  void refresh() {
    setState(() {
      data = load();
    });
  }

  void choose(PayPeriod selected) => setState(() {
    period = selected;
    data = load();
  });

  Future<void> editDates() async {
    var draft = period;
    final selected = await showDialog<PayPeriod>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final error = payPeriodError(draft);
          return AlertDialog(
            title: const Text('Pay period dates'),
            scrollable: true,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                child: const Text('Save Dates'),
              ),
            ],
          );
        },
      ),
    );
    if (selected == null || !mounted) return;
    try {
      await widget.savePeriod?.call(widget.settings.withPayPeriod(selected));
      if (mounted) choose(selected);
    } catch (error) {
      if (mounted) feedback(context, errorText(error));
    }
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
      final (report, archives, jobs) = snapshot.data!;
      final invoice = report.job != null;
      final document = invoice ? 'invoice' : 'timesheet';
      final first = report.first;
      final history = archives
          .where((row) => reportPeriod(row) == period)
          .toList();
      final status = history.firstOrNull?['status'] as String?;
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
          if (jobs.isNotEmpty)
            JobPicker(
              jobs: jobs,
              selected: jobId,
              label: 'Report for',
              none: 'All work',
              onChanged: (id) => setState(() {
                jobId = id;
                data = load();
              }),
            ),
          Text(
            'Pay period begins ${fullDate(first)}\nPay period ends ${fullDate(report.last)}',
          ),
          OutlinedButton.icon(
            onPressed: editDates,
            icon: const Icon(Icons.date_range_outlined),
            label: const Text('Change Pay Period Dates'),
          ),
          if (overlapsSubmitted)
            Text(
              'These dates overlap a submitted $document. Check Saved reports before sharing.',
            ),
          if (report.jobConflicts.isNotEmpty)
            const Text(
              'Time assigned to this job overlaps another job. Review the entries before exporting.',
            )
          else if (report.needsReview)
            Text(
              'Open timers or entries need review before a $document can be marked as submitted.',
            ),
          if (status == 'submitted') ...[
            Text(
              'This pay period has a submitted $document. Reopen it to prepare a revision.',
            ),
            OutlinedButton(
              onPressed: () async {
                if (await confirm(
                  context,
                  'Reopen this pay period?',
                  'The submitted workbook stays saved. Your next report is a new revision.',
                  'Reopen',
                )) {
                  await widget.store.reopenPeriod(
                    first,
                    last: report.last,
                    jobId: jobId,
                  );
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
                label: Text(invoice ? 'Export Invoice' : 'Export Timesheet'),
                onPressed: () async {
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReportFlow(
                        store: widget.store,
                        settings: widget.settings,
                        period: period,
                        jobId: jobId,
                      ),
                    ),
                  );
                  if (mounted) refresh();
                },
              ),
            ),
          Text('Saved reports', style: Theme.of(context).textTheme.titleLarge),
          if (history.isEmpty)
            const Text('No reports saved for this pay period.'),
          for (final row in history) _archiveTile(row, invoice: invoice),
          if (otherReports.isNotEmpty)
            ExpansionTile(
              title: const Text('Reports from other periods'),
              children: [
                for (final row in otherReports) ...[
                  _archiveTile(row, invoice: invoice),
                  TextButton(
                    onPressed: () => choose(reportPeriod(row)),
                    child: const Text('View this pay period'),
                  ),
                ],
              ],
            ),
          reportTotals(report),
          for (final (from, end) in report.weeks)
            ExpansionTile(
              title: Text(
                '${dayLabel(daysAfter(first, from))} – ${dayLabel(daysAfter(first, end - 1))}',
              ),
              subtitle: Text(end - from == 7 ? 'Workweek' : 'Partial workweek'),
              children: [
                for (final row in report.days.sublist(from, end)) _dayTile(row),
                ListTile(
                  title: const Text('Workweek total'),
                  trailing: Text(
                    hours(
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
          if (!invoice)
            OutlinedButton.icon(
              onPressed: () => _personal(report),
              icon: const Icon(Icons.lock_outline),
              label: const Text('Private correction report'),
            ),
        ],
      );
    },
  );

  Widget _archiveTile(RowData row, {required bool invoice}) => ListTile(
    title: Text(
      '${invoice ? 'Invoice and timesheet' : ReportLayout.values.byName(row['layout'] as String).label} • Revision ${row['revision']}',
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
  child: Column(
    children: [
      if (report.job case final job?) ...[
        ListTile(
          title: const Text('Hourly rate (USD)'),
          trailing: Text(usd(job.rateCents)),
        ),
        if (report.jobConflicts.isEmpty)
          ListTile(
            title: Text(
              report.needsReview ? 'Draft amount (USD)' : 'Amount due (USD)',
            ),
            trailing: Text(
              usd(invoiceAmountCents(report.combined, job.rateCents)),
            ),
          ),
      ],
      ListTile(
        title: const Text('Actual working time'),
        trailing: Text(hours(report.total('actual'))),
      ),
      ListTile(
        title: const Text('Additional activity time'),
        trailing: Text(hours(report.total('estimated'))),
      ),
      ListTile(
        title: const Text('Combined working time'),
        trailing: Text(hours(report.combined)),
      ),
      ListTile(
        title: const Text('Business mileage'),
        trailing: Text('${miles(report.total('miles'))} miles'),
      ),
    ],
  ),
);

Widget _dayTile(RowData row, {String? details}) => ListTile(
  title: Text(dayLabel(excelDay(row))),
  subtitle: Text(
    'Recorded ${hours(row['actual'] as int)} • Additional ${hours(row['estimated'] as int)}'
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
    this.jobId,
  });
  final Store store;
  final Preferences settings;
  final PayPeriod period;
  final String? jobId;
  @override
  State<ReportFlow> createState() => _ReportFlowState();
}

class _ReportFlowState extends State<ReportFlow> {
  bool busy = false;
  ReportLayout layout = ReportLayout.standard;
  String comments = '';
  String? failure;
  late Future<ReportSnapshot> preview = load();

  Future<ReportSnapshot> load() => widget.store.preview(
    widget.period.first,
    widget.settings,
    last: widget.period.last,
    jobId: widget.jobId,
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
        last: widget.period.last,
        jobId: widget.jobId,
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
      title: Text(
        practiceTitle(
          widget.store,
          widget.jobId == null ? 'Prepare a timesheet' : 'Prepare an invoice',
        ),
      ),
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
            if (data.job case final job?)
              Text('Bill to ${job.client}\nJob ${job.name}')
            else
              DropdownButtonFormField<ReportLayout>(
                initialValue: layout,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Report type'),
                items: [
                  for (final value in [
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
            if (layout != ReportLayout.standard)
              const Text(
                'Supporting detail includes your work notes. Check them in the preview before sharing.',
              ),
            if (data.jobConflicts.isNotEmpty)
              const Text(
                'These entries overlap work assigned to another job. Correct their times or job assignments before creating an invoice.',
              )
            else if (data.needsReview)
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
              onPressed: busy || data.jobConflicts.isNotEmpty ? null : generate,
              child: Text(
                layout == ReportLayout.supporting
                    ? 'Preview Supporting Report'
                    : data.job != null
                    ? 'Preview Invoice'
                    : 'Preview Timesheet',
              ),
            ),
            if (layout != ReportLayout.supporting)
              noteField(
                label: 'Employee comments (optional)',
                initial: comments,
                onChanged: (value) => comments = value,
              ),
            if (data.needsReview)
              for (final row in data.work.where(
                (row) =>
                    row['issue'] != null ||
                    row['classification'] == 'review' ||
                    ongoing(row) ||
                    data.jobConflicts.contains(row['id']),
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
            reportTotals(data),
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
    final document = widget.snapshot.job == null ? 'timesheet' : 'invoice';
    if (!await confirm(
      context,
      'Mark this $document as submitted?',
      widget.store.practice
          ? 'This is a practice confirmation.'
          : 'Confirm after sending the $document. This saves the submitted version.',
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
        feedback(
          context,
          widget.snapshot.job == null
              ? 'Timesheet marked as submitted.'
              : 'Invoice marked as submitted.',
        );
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
    final invoice = report.job;
    final document = invoice == null ? 'timesheet' : 'invoice and timesheet';
    final archive = widget.archived;
    final timeDetails = report.timeDetails();
    final canSendTimesheet =
        archive.layout != ReportLayout.supporting && !report.needsReview;
    final dates = '${dayKey(report.first)} to ${dayKey(report.last)}';
    final exportButtons = ExportButtons(
      store: widget.store,
      filename: archive.filename,
      bytes: archive.bytes,
      emailSubject: canSendTimesheet
          ? '${invoice == null ? 'Timesheet' : 'Invoice for ${invoice.name}'} from ${report.employee}, $dates'
          : null,
      emailMessage: canSendTimesheet
          ? 'Hello,\n\nAttached is my $document for $dates.\n\nThank you,\n${report.employee}'
          : null,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          practiceTitle(
            widget.store,
            archive.layout == ReportLayout.supporting
                ? 'Report preview'
                : invoice == null
                ? 'Preview Timesheet'
                : 'Preview Invoice',
          ),
        ),
      ),
      body: PageList(
        children: [
          Text(
            invoice == null ? archive.layout.label : 'Invoice and timesheet',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          Text(
            '${report.employee} • Revision ${archive.revision}\n'
            'Pay period begins ${fullDate(report.first)}\n'
            'Pay period ends ${fullDate(report.last)}',
          ),
          if (invoice != null)
            Text('Bill to ${invoice.client}\nJob ${invoice.name}'),
          if (report.needsReview)
            const Text(
              'Draft • Resolve the open entries and generate a fresh report before submitting.',
            ),
          if (archive.comments.isNotEmpty) Text(archive.comments),
          if (archive.layout == ReportLayout.both)
            const Text('This workbook includes your supporting work notes.'),
          exportButtons,
          reportTotals(report),
          if (archive.layout != ReportLayout.supporting)
            ExpansionTile(
              title: const Text('Daily timesheet'),
              children: [
                for (final row in report.days)
                  _dayTile(row, details: timeDetails[row['day']]),
              ],
            ),
          if (archive.layout != ReportLayout.standard)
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
                          '${row['status']} • Recorded ${hours(row['actual'] as int)} • Additional ${hours(row['estimated'] as int)}',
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
            Text('After sending the $document, you can mark it as submitted.'),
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

class ExportButtons extends StatefulWidget {
  const ExportButtons({
    super.key,
    required this.store,
    required this.filename,
    required this.bytes,
    this.allowShare = true,
    this.emailSubject,
    this.emailMessage,
  });
  final Store store;
  final String filename;
  final Uint8List bytes;
  final bool allowShare;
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
            label: const Text('Email or Share Timesheet'),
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
                ? 'In your regular records, Email or Share Timesheet opens your device’s sharing options.'
                : 'In your regular records, Share Excel file opens your device’s sharing options.',
          ),
      ],
    );
  }
}
