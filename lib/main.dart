import 'package:flutter/material.dart';

import 'calendar.dart';
import 'app_lock.dart';
import 'backup_ui.dart';
import 'practice.dart';
import 'report_ui.dart';
import 'report_data.dart';
import 'schedule_ui.dart';
import 'guidance.dart';
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

const version = '1.0.1';
const destinations = ['Home', 'Schedule', 'History', 'Reports', 'Settings'];
const weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Timeclock());
}

class Timeclock extends StatefulWidget {
  const Timeclock({super.key, this.open});
  final Future<Store> Function(bool practice)? open;

  @override
  State<Timeclock> createState() => _TimeclockState();
}

class _TimeclockState extends State<Timeclock> {
  late final Future<Store> _opening = _open(false);
  Store? _practice;
  Preferences? _settings;
  int _workspaceRevision = 0;

  Future<Store> _open(bool practice) =>
      widget.open?.call(practice) ?? Store.open(practice: practice);

  ThemeData theme(Brightness brightness) {
    final colors = ColorScheme.fromSeed(
      seedColor: const Color(0xff087c70),
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: "Rachael's Timeclock",
    debugShowCheckedModeBanner: false,
    builder: (context, child) =>
        LockGate(open: _opening, child: child ?? const SizedBox()),
    theme: theme(Brightness.light),
    darkTheme: theme(Brightness.dark),
    themeMode: switch (_settings?.appearance) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    },
    home: FutureBuilder<Store>(
      future: _opening,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Scaffold(
            body: Center(
              child: Text(
                'Your records could not be opened. Try closing and reopening the app.',
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return FutureBuilder<Preferences>(
          future: _settings == null
              ? snapshot.data!.preferences(DateTime.now())
              : Future.value(_settings),
          builder: (context, settings) {
            final value = _settings ?? settings.data;
            if (settings.hasError) {
              return const Scaffold(
                body: Center(
                  child: Text(
                    'Your settings could not be opened. Try reopening the app.',
                  ),
                ),
              );
            }
            if (value == null) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            final store = snapshot.data!;
            Future<void> save(Preferences next) async {
              await store.savePreferences(next);
              if (mounted) setState(() => _settings = next);
            }

            if (!value.ready) return Setup(settings: value, save: save);
            return Workspace(
              key: ValueKey(_workspaceRevision),
              store: store,
              settings: value,
              save: save,
              reload: () async {
                final restored = await store.preferences(DateTime.now());
                if (mounted) {
                  setState(() {
                    _settings = restored;
                    _workspaceRevision++;
                  });
                }
              },
              openPractice: (lesson, restart) async {
                final practice = _practice ??= await _open(true);
                if (!context.mounted) return;
                await practice.preparePractice(await Moment.now());
                if (lesson == null && restart) {
                  await practice.saveLearning('tour', '0');
                }
                final trial = await practice.preferences(DateTime.now());
                final saved = await practice.learningValue('tour');
                if (!context.mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Workspace(
                      store: practice,
                      settings: trial,
                      save: practice.savePreferences,
                      lesson: lesson,
                      lessonIndex: lesson == 'none'
                          ? -1
                          : (restart || lesson != null
                                ? 0
                                : (int.tryParse(saved ?? '') ?? 0)),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    ),
  );
}

class Workspace extends StatefulWidget {
  const Workspace({
    super.key,
    required this.store,
    required this.settings,
    required this.save,
    this.openPractice,
    this.lesson,
    this.lessonIndex = -1,
    this.reload,
  });
  final Store store;
  final Preferences settings;
  final Future<void> Function(Preferences) save;
  final Future<void> Function(String?, bool)? openPractice;
  final String? lesson;
  final int lessonIndex;
  final Future<void> Function()? reload;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  late final steps = stepsFor(widget.lesson);
  late int lessonIndex =
      widget.lessonIndex >= 0 && widget.lessonIndex < steps.length
      ? widget.lessonIndex
      : -1;
  late int page = lessonIndex < 0
      ? 0
      : destinations.indexOf(steps[lessonIndex].page);
  bool advancing = false;
  bool offerTour = false;

  @override
  void initState() {
    super.initState();
    if (!widget.store.practice) checkIntro();
  }

  Future<void> checkIntro() async {
    final offered = await widget.store.learningValue('intro-offered');
    if (mounted) setState(() => offerTour = offered == null);
  }

  Future<void> closeOffer(bool enter) async {
    await widget.store.saveLearning('intro-offered', 'yes');
    if (!mounted) return;
    setState(() => offerTour = false);
    if (enter) await widget.openPractice?.call(null, false);
  }

  Future<void> advance(int index) async {
    if (advancing) return;
    final next = index >= steps.length ? -1 : index;
    setState(() => advancing = true);
    try {
      if (widget.lesson == null) {
        await widget.store.saveLearning('tour', next < 0 ? '0' : '$next');
      }
      if (mounted) {
        setState(() {
          lessonIndex = next;
          if (next >= 0) page = destinations.indexOf(steps[next].page);
        });
      }
    } finally {
      if (mounted) setState(() => advancing = false);
    }
  }

  void learn(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => LearningCenter(
        launch: widget.openPractice!,
        practice: () => widget.openPractice!('none', false),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(destinations[page]),
      actions: [
        Guidance(
          target: lessonIndex < 0 ? null : steps[lessonIndex].target,
          child: GuidedTarget(
            'learning',
            child: TextButton.icon(
              onPressed: () => showHelp(
                context,
                destinations[page],
                learn: widget.openPractice == null
                    ? null
                    : () => learn(context),
              ),
              icon: const Icon(Icons.help_outline),
              label: const Text('Help'),
            ),
          ),
        ),
      ],
    ),
    body: Column(
      children: [
        if (offerTour && page == 0)
          Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: ListTile(
              title: const Text('Learn with practice records'),
              subtitle: const Text(
                'Try the clock, notes and reports in a short tour.',
              ),
              onTap: () => closeOffer(true),
              trailing: IconButton(
                tooltip: 'Later',
                onPressed: () => closeOffer(false),
                icon: const Icon(Icons.close),
              ),
            ),
          ),
        if (widget.store.practice)
          Material(
            color: Theme.of(context).colorScheme.tertiaryContainer,
            child: ListTile(
              leading: const Icon(Icons.school_outlined),
              title: const Text('Practice Mode'),
              trailing: TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Exit practice'),
              ),
            ),
          ),
        if (lessonIndex >= 0)
          LessonControls(
            step: steps[lessonIndex],
            number: lessonIndex + 1,
            total: steps.length,
            back: lessonIndex == 0 ? null : () => advance(lessonIndex - 1),
            next: () => advance(lessonIndex + 1),
            skip: () => advance(lessonIndex + 1),
            exit: () => Navigator.pop(context),
          ),
        Expanded(
          child: Guidance(
            target: lessonIndex < 0 ? null : steps[lessonIndex].target,
            child: switch (destinations[page]) {
              'Home' => WorkHome(
                store: widget.store,
                settings: widget.settings,
                openReports: () =>
                    setState(() => page = destinations.indexOf('Reports')),
                openSchedule: () =>
                    setState(() => page = destinations.indexOf('Schedule')),
                openTimesheet: () async {
                  final period = periodStart(
                    DateTime.now(),
                    widget.settings.anchor,
                  );
                  final reports = await widget.store.reportIndex();
                  if (!context.mounted) return;
                  if (reports.any(
                    (row) =>
                        row['start_day'] == dayKey(period) &&
                        row['status'] == 'submitted',
                  )) {
                    setState(() => page = destinations.indexOf('Reports'));
                    return;
                  }
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReportFlow(
                        store: widget.store,
                        settings: widget.settings,
                        first: period,
                      ),
                    ),
                  );
                  if (context.mounted) {
                    setState(() => page = destinations.indexOf('Reports'));
                  }
                },
              ),
              'Schedule' => SchedulePage(
                store: widget.store,
                settings: widget.settings,
              ),
              'History' => WorkHistory(
                store: widget.store,
                settings: widget.settings,
              ),
              'Reports' => ReportPage(
                store: widget.store,
                settings: widget.settings,
              ),
              _ => _settingsPage(context),
            },
          ),
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: page,
      onDestinationSelected: (index) => setState(() => page = index),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
        NavigationDestination(
          icon: Icon(Icons.calendar_month_outlined),
          label: 'Schedule',
        ),
        NavigationDestination(icon: Icon(Icons.history), label: 'History'),
        NavigationDestination(
          icon: Icon(Icons.summarize_outlined),
          label: 'Reports',
        ),
        NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          label: 'Settings',
        ),
      ],
    ),
  );

  Widget _settingsPage(BuildContext context) => PageList(
    children: [
      Text(
        widget.settings.employee,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const Text(
        'Update your details, pay period, appearance and communication estimates.',
      ),
      if (!widget.store.practice)
        FilledButton.tonalIcon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => Setup(
                settings: widget.settings,
                save: widget.save,
                editing: true,
              ),
            ),
          ),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Edit settings'),
        ),
      if (widget.openPractice != null)
        OutlinedButton.icon(
          onPressed: () => learn(context),
          icon: const Icon(Icons.school_outlined),
          label: const Text('Help and learning'),
        ),
      OutlinedButton.icon(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => SavedDescriptions(store: widget.store),
          ),
        ),
        icon: const Icon(Icons.notes),
        label: const Text('Saved work descriptions'),
      ),
      GuidedTarget(
        'backup',
        child: OutlinedButton.icon(
          onPressed: () async {
            final restored = await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => BackupPage(store: widget.store),
              ),
            );
            if (restored == true && mounted) {
              if (widget.reload != null) {
                await widget.reload!();
              } else if (context.mounted) {
                Navigator.pop(context);
              }
            }
          },
          icon: const Icon(Icons.save_outlined),
          label: const Text('Backup and restore'),
        ),
      ),
      if (!widget.store.practice)
        OutlinedButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => LockSettings(store: widget.store),
            ),
          ),
          icon: const Icon(Icons.lock_outline),
          label: const Text('App lock'),
        ),
      TextButton(
        onPressed: () => showLicensePage(
          context: context,
          applicationName: "Rachael's Timeclock",
          applicationVersion: version,
        ),
        child: const Text('Open-source licenses'),
      ),
      Text('Version $version'),
    ],
  );
}

class PageList extends StatelessWidget {
  const PageList({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: children
              .map(
                (child) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: child,
                ),
              )
              .toList(),
        ),
      ),
    ),
  );
}

Future<void> showHelp(
  BuildContext context,
  String screen, {
  VoidCallback? learn,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (context) => PageList(
    children: [
      Text('$screen help', style: Theme.of(context).textTheme.titleLarge),
      Text(switch (screen) {
        'Home' =>
          'Tap Clock In when you start and Clock Out when you finish. Your clock keeps running if you close the app. Add forgotten work here or review a note in History.',
        'History' =>
          'Choose a date and tap an entry to edit its notes or correct the time. Work with start and end times that overlap is counted once.',
        'Reports' =>
          'Check the two-week dates that apply to your current report.',
        'Schedule' =>
          'Choose a day, then add or edit a caregiver shift. Start Scheduling Work tracks the time you spend scheduling. Shifts show planned caregiver hours.',
        _ =>
          'Edit your name, pay schedule and preferences here. Open practice mode to learn using separate records.',
      }),
      if (learn != null)
        OutlinedButton(
          onPressed: () {
            Navigator.pop(context);
            learn();
          },
          child: const Text('Help and learning'),
        ),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  ),
);

class Setup extends StatefulWidget {
  const Setup({
    super.key,
    required this.settings,
    required this.save,
    this.editing = false,
  });
  final Preferences settings;
  final Future<void> Function(Preferences) save;
  final bool editing;

  @override
  State<Setup> createState() => _SetupState();
}

class _SetupState extends State<Setup> {
  late Preferences draft = widget.settings;
  late int step = widget.editing ? 0 : draft.step;
  final key = GlobalKey<FormState>();
  bool saving = false;
  String? error;

  Future<void> next(int target) async {
    if (target > step && !key.currentState!.validate()) return;
    final completed = target == 4;
    final updated = draft.copy({
      'step': completed ? 0 : target,
      'ready': completed || draft.ready,
    });
    setState(() {
      saving = true;
      error = null;
    });
    try {
      if (!widget.editing || completed) await widget.save(updated);
      if (!mounted) return;
      if (completed && widget.editing) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Settings saved.')));
        Navigator.pop(context);
      } else if (!completed) {
        setState(() => step = target);
      }
    } catch (_) {
      if (mounted) {
        setState(() => error = 'These settings could not be saved. Try again.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void change(String name, Object value) =>
      setState(() => draft = draft.copy({name: value}));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.editing ? 'Edit settings' : "Rachael’s Timeclock"),
    ),
    body: Form(
      key: key,
      child: PageList(
        children: [
          LinearProgressIndicator(
            value: (step + 1) / 4,
            semanticsLabel: 'Step ${step + 1} of 4',
          ),
          Text('Step ${step + 1} of 4'),
          Text(
            const [
              'Your details',
              'Your pay schedule',
              'Communication estimates',
              'Appearance and storage',
            ][step],
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          ...fields(context),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          FilledButton(
            onPressed: saving ? null : () => next(step + 1),
            child: Text(
              step == 3
                  ? (widget.editing ? 'Save settings' : 'Finish setup')
                  : 'Continue',
            ),
          ),
          if (step > 0)
            OutlinedButton(
              onPressed: saving ? null : () => next(step - 1),
              child: const Text('Back'),
            ),
        ],
      ),
    ),
  );

  List<Widget> fields(BuildContext context) => switch (step) {
    0 => [
      const Text(
        'Your name appears on the timesheet. Add your employer’s name if you want it printed there too.',
      ),
      TextFormField(
        key: const ValueKey('employee'),
        initialValue: draft.employee,
        textCapitalization: TextCapitalization.words,
        maxLength: 100,
        decoration: const InputDecoration(
          labelText: 'Employee name',
          hintText: 'For example, Rachael Smith',
        ),
        onChanged: (text) => change('employee', text.trim()),
        validator: (text) => text == null || text.trim().isEmpty
            ? 'Enter your name to continue.'
            : null,
      ),
      TextFormField(
        key: const ValueKey('employer'),
        initialValue: draft.employer,
        textCapitalization: TextCapitalization.words,
        maxLength: 100,
        decoration: const InputDecoration(
          labelText: 'Employer name (optional)',
        ),
        onChanged: (text) => change('employer', text.trim()),
      ),
    ],
    1 => [
      const Text(
        'Choose the first date on your current two-week pay period. If it starts on a Wednesday, choose that Wednesday.',
      ),
      OutlinedButton.icon(
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text('Pay period starts ${dayLabel(draft.anchor)}'),
        onPressed: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: draft.anchor,
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          );
          if (picked != null && mounted) change('anchor', dayKey(picked));
        },
      ),
      const Text(
        'Choose the day your employer starts each workweek. It can differ from the first day of the pay period.',
      ),
      DropdownButtonFormField<int>(
        initialValue: draft.workweek,
        decoration: const InputDecoration(labelText: 'Workweek starts'),
        items: [
          for (var i = 0; i < 7; i++)
            DropdownMenuItem(value: i + 1, child: Text(weekdayNames[i])),
        ],
        onChanged: (value) {
          if (value != null) change('workweek', value);
        },
      ),
    ],
    2 => [
      const Text(
        'Actual time comes from a clock or the time you enter. Estimates are your best guess. For example, two received texts at 2 minutes each give 4 estimated minutes. Choose values that fit your work.',
      ),
      for (final entry in communicationLabels.entries)
        TextFormField(
          key: ValueKey(entry.key),
          initialValue: (draft.estimates[entry.key]! ~/ 60).toString(),
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: entry.value,
            suffixText: 'minutes each',
          ),
          validator: (value) {
            final minutes = int.tryParse(value ?? '');
            return minutes == null || minutes < 1 || minutes > 60
                ? 'Enter 1 to 60 minutes.'
                : null;
          },
          onChanged: (text) {
            final value = int.tryParse(text);
            if (value != null && value >= 1 && value <= 60) {
              change('estimates', {...draft.estimates, entry.key: value * 60});
            }
          },
        ),
    ],
    _ => [
      const Text(
        'Your records stay on this device. Keep a backup somewhere you can reach if it is lost or replaced.',
      ),
      DropdownButtonFormField<String>(
        initialValue: draft.appearance,
        decoration: const InputDecoration(labelText: 'Appearance'),
        items: const [
          DropdownMenuItem(value: 'system', child: Text('Match device')),
          DropdownMenuItem(value: 'light', child: Text('Light')),
          DropdownMenuItem(value: 'dark', child: Text('Dark')),
        ],
        onChanged: (value) {
          if (value != null) change('appearance', value);
        },
      ),
    ],
  };
}
