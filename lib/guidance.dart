import 'package:flutter/material.dart';

import 'main.dart' show PageList;

class LessonStep {
  const LessonStep(this.page, this.target, this.instruction);
  final String page;
  final String target;
  final String instruction;
}

class Lesson {
  const Lesson(this.title, this.steps);
  final String title;
  final List<LessonStep> steps;
}

const lessons = [
  Lesson('Working with the clock', [
    LessonStep(
      'Home',
      'clock',
      'This is today’s time. Tap Clock In when you begin work. Try it now.',
    ),
    LessonStep(
      'Home',
      'clock',
      'Watch the session timer. Tap Clock Out to save your work.',
    ),
    LessonStep(
      'Home',
      'summary',
      'Add an optional work summary, save it, or skip it.',
    ),
  ]),
  Lesson('Find your way around Home', [
    LessonStep(
      'Home',
      'attention',
      'Open Needs your attention. Tap an item to go to the record or workflow that can resolve it.',
    ),
    LessonStep(
      'Home',
      'today_schedule',
      'Open today’s caregiver schedule. Tap a shift to edit it, or open the full Schedule.',
    ),
    LessonStep(
      'Home',
      'pay_period',
      'Tap the pay-period totals to see individual dates. Open a date to edit work or mileage.',
    ),
  ]),
  Lesson('Forgotten work, corrections and notes', [
    LessonStep(
      'Home',
      'forgotten',
      'Open Add forgotten work. Enter when you worked, or enter the duration and choose whether it was already counted.',
    ),
    LessonStep(
      'History',
      'history_records',
      'Tap a saved entry. Open Edit notes to add a note, or Correct this entry to fix the time.',
    ),
  ]),
  Lesson('Texts and batches', [
    LessonStep(
      'Home',
      'batch',
      'Open Batch texts. Choose received or sent, then enter how many work texts you handled. Enter 1 for a single text.',
    ),
    LessonStep(
      'Home',
      'batch',
      'In Batch texts, choose Already included if you handled the texts during time you’ve recorded. Choose Partially included if only some were already counted.',
    ),
    LessonStep(
      'Home',
      'batch',
      'Save the batch when you’re ready. Use Undo after saving if you entered it by mistake.',
    ),
  ]),
  Lesson('Calls, email and task timers', [
    LessonStep(
      'Home',
      'phone',
      'Log a phone call. If you know the start and end, the app checks it against other recorded work.',
    ),
    LessonStep(
      'Home',
      'email',
      'Open Email and choose received or sent. Use an estimate or enter your actual time.',
    ),
    LessonStep(
      'Home',
      'task',
      'Open Other Work. Try starting and stopping a task timer, or add work you already finished.',
    ),
  ]),
  Lesson('Review your day', [
    LessonStep(
      'Home',
      'review_day',
      'Review My Day walks you through missing work, notes and activity totals. You can still make changes after the review.',
    ),
  ]),
  Lesson('Record business mileage', [
    LessonStep(
      'Home',
      'mileage',
      'Open Mileage, then enter the distance or two odometer readings. Travel time is a separate choice after saving.',
    ),
  ]),
  Lesson('Prepare and submit a timesheet', [
    LessonStep(
      'Reports',
      'timesheet',
      'Use the arrows or choose a pay period from the list. Check review items and timers, then open Export Timesheet.',
    ),
    LessonStep(
      'Reports',
      'timesheet',
      'Check your total time and mileage. Preview the one-sheet timesheet before saving or sharing.',
    ),
    LessonStep(
      'Reports',
      'timesheet',
      'On the preview you can save a practice file and try marking the report submitted. In regular records, Email or Share Timesheet opens your device’s sharing options.',
    ),
  ]),
  Lesson('Explore pay periods', [
    LessonStep(
      'Settings',
      'payroll',
      'Open Pay-period configuration. Choose a schedule and check its preview. You can try this with practice dates.',
    ),
    LessonStep(
      'History',
      'period_history',
      'Choose Pay period to browse daily totals. Filters help find work that needs review.',
    ),
  ]),
  Lesson('Build a caregiver schedule', [
    LessonStep(
      'Schedule',
      'roster',
      'Open Caregivers. Add a name and choose a color so you can recognize their shifts.',
    ),
    LessonStep(
      'Schedule',
      'shift',
      'Choose a date and tap Add shift. Assign a caregiver, or leave it unassigned if you need coverage.',
    ),
    LessonStep(
      'Schedule',
      'shift',
      'Use Repeat weekly on selected days, pick an ending date and review the list before saving.',
    ),
    LessonStep(
      'Schedule',
      'reassign',
      'Tap a shift to change the caregiver or date. An overlap warning tells you when a caregiver already has a shift.',
    ),
    LessonStep(
      'Schedule',
      'copy_week',
      'Copy this week to reuse its shifts. Choose the destination week and check the preview before saving.',
    ),
    LessonStep(
      'Schedule',
      'export_schedule',
      'Open the weekly Excel preview and check the assignments. Practice files are marked and safe to try.',
    ),
    LessonStep(
      'Schedule',
      'scheduling_timer',
      'Use Start Scheduling Work to time your own work. Stop it when you finish and add a note if you like.',
    ),
  ]),
  Lesson('Keep your records safe', [
    LessonStep(
      'Settings',
      'backup',
      'Open Backup and restore. Use Create backup and choose where to save the practice copy. Keep real backups somewhere you can reach if you lose your device.',
    ),
    LessonStep(
      'Settings',
      'learning',
      'Use Help on each main screen. In your real workspace, Help and learning lets you restart the tour or replay one feature.',
    ),
  ]),
];

List<LessonStep> stepsFor(String? title) => [
  for (final lesson in lessons)
    if (title == null || lesson.title == title) ...lesson.steps,
];

class Guidance extends InheritedWidget {
  const Guidance({super.key, required this.target, required super.child});
  final String? target;
  static String? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Guidance>()?.target;
  @override
  bool updateShouldNotify(Guidance oldWidget) => target != oldWidget.target;
}

class GuidedTarget extends StatefulWidget {
  const GuidedTarget(this.target, {super.key, required this.child});
  final String target;
  final Widget child;

  @override
  State<GuidedTarget> createState() => _GuidedTargetState();
}

class _GuidedTargetState extends State<GuidedTarget> {
  var highlighted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = Guidance.of(context) == widget.target;
    if (next && !highlighted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && highlighted) {
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 300),
            alignment: .25,
          );
        }
      });
    }
    highlighted = next;
  }

  @override
  Widget build(BuildContext context) {
    if (!highlighted) return widget.child;
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        border: Border.all(color: colors.tertiary, width: 3),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(padding: const EdgeInsets.all(5), child: widget.child),
    );
  }
}

class LearningCenter extends StatelessWidget {
  const LearningCenter({
    super.key,
    required this.launch,
    required this.practice,
  });
  final Future<void> Function(String? lesson, bool restart) launch;
  final Future<void> Function() practice;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Help and learning')),
    body: PageList(
      children: [
        const Text(
          'Follow a short lesson using the real app controls. Practice has its own records, so you can try things freely.',
        ),
        FilledButton(
          onPressed: () => launch(null, false),
          child: const Text('Start or resume tour'),
        ),
        OutlinedButton(
          onPressed: () => launch(null, true),
          child: const Text('Restart Tour'),
        ),
        OutlinedButton(
          onPressed: practice,
          child: const Text('Open practice without a lesson'),
        ),
        Text(
          'Practice a feature',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        for (final lesson in lessons)
          Card(
            child: ListTile(
              title: Text(lesson.title),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => launch(lesson.title, true),
            ),
          ),
      ],
    ),
  );
}

class LessonControls extends StatelessWidget {
  const LessonControls({
    super.key,
    required this.step,
    required this.number,
    required this.total,
    required this.back,
    required this.next,
    required this.skip,
    required this.exit,
  });
  final LessonStep step;
  final int number;
  final int total;
  final VoidCallback? back;
  final VoidCallback next;
  final VoidCallback skip;
  final VoidCallback exit;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.tertiaryContainer,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Practice lesson • $number of $total',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(step.instruction),
          Wrap(
            spacing: 4,
            children: [
              TextButton(onPressed: back, child: const Text('Back')),
              FilledButton.tonal(
                onPressed: next,
                child: Text(number == total ? 'Finish' : 'Next'),
              ),
              TextButton(onPressed: skip, child: const Text('Skip')),
              TextButton(onPressed: exit, child: const Text('Exit')),
            ],
          ),
        ],
      ),
    ),
  );
}
