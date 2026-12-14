import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:sqflite/sqflite.dart';

import 'main.dart' show PageList;
import 'store.dart';
import 'work.dart';
import 'work_ui.dart';

class AppLock {
  const AppLock(this.store);
  final Store store;

  Future<RowData?> status() async =>
      (await store.db.query('app_lock')).firstOrNull;

  static bool validPin(String pin) => RegExp(r'^\d{6}$').hasMatch(pin);

  static Future<List<int>> derive(String pin, List<int> salt) =>
      Isolate.run(() async {
        final key = await Pbkdf2(
          macAlgorithm: Hmac.sha256(),
          iterations: 210000,
          bits: 256,
        ).deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
        return key.extractBytes();
      });

  Future<void> enable(String pin, {required bool biometrics}) async {
    if (!validPin(pin)) throw const FormatException('Choose a six-digit PIN.');
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final verifier = await derive(pin, salt);
    await store.db.insert('app_lock', {
      'id': 1,
      'salt': Uint8List.fromList(salt),
      'verifier': Uint8List.fromList(verifier),
      'biometric': biometrics ? 1 : 0,
      'failed': 0,
      'blocked_until': 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> disable() async => store.db.delete('app_lock');

  Future<bool> verify(String pin, {DateTime? at}) async {
    if (!validPin(pin)) {
      throw const FormatException('Enter your six-digit PIN.');
    }
    final now = (at ?? DateTime.now()).millisecondsSinceEpoch;
    final snapshot = await status();
    if (snapshot == null) return false;
    if ((snapshot['blocked_until'] as int) > now) {
      throw const FormatException(
        'Too many attempts. Wait a minute or unlock with biometrics.',
      );
    }
    final expected = snapshot['verifier'] as Uint8List;
    final computed = await derive(pin, snapshot['salt'] as Uint8List);
    var differences = 0;
    for (var i = 0; i < expected.length; i++) {
      differences |= expected[i] ^ computed[i];
    }
    return store.db.transaction((txn) async {
      final row = (await txn.query('app_lock')).firstOrNull;
      if (row == null ||
          base64Encode(row['verifier'] as Uint8List) !=
              base64Encode(expected)) {
        return false;
      }
      if ((row['blocked_until'] as int) > now) {
        throw const FormatException(
          'Too many attempts. Wait a minute or unlock with biometrics.',
        );
      }
      final failures = differences == 0 ? 0 : (row['failed'] as int) + 1;
      await txn.update('app_lock', {
        'failed': failures >= 5 ? 0 : failures,
        'blocked_until': failures >= 5 ? now + 60000 : 0,
      }, where: 'id = 1');
      return differences == 0;
    });
  }

  Future<bool> biometricAvailable() async {
    try {
      final auth = LocalAuthentication();
      if (Platform.isWindows) return auth.isDeviceSupported();
      return (await auth.getAvailableBiometrics()).isNotEmpty;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> biometric() => LocalAuthentication().authenticate(
    localizedReason: 'Unlock your timeclock',
    options: AuthenticationOptions(
      biometricOnly: !Platform.isWindows,
      stickyAuth: true,
    ),
  );

  Future<void> clearFailures() async => store.db.update('app_lock', {
    'failed': 0,
    'blocked_until': 0,
  }, where: 'id = 1');
}

class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.open, required this.child});
  final Future<Store> open;
  final Widget child;
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  AppLock? locker;
  bool ready = false;
  bool locked = true;
  bool failedOpen = false;
  bool biometric = false;
  bool authorizing = false;
  bool backgrounded = false;
  String? problem;
  final pin = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  Future<void> refresh() async {
    try {
      locker ??= AppLock(await widget.open);
      final status = await locker!.status();
      if (mounted) {
        setState(() {
          ready = true;
          failedOpen = false;
          locked = status != null;
          biometric = status?['biometric'] == 1;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          ready = true;
          failedOpen = true;
          locked = true;
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (authorizing || locker == null) return;
    if (state == AppLifecycleState.paused) {
      backgrounded = true;
      FocusManager.instance.primaryFocus?.unfocus();
      refresh();
    } else if (state == AppLifecycleState.resumed && backgrounded) {
      backgrounded = false;
      refresh();
    }
  }

  Future<void> unlock(bool useBiometrics) async {
    final gate = locker;
    if (gate == null || authorizing) return;
    setState(() {
      authorizing = true;
      problem = null;
    });
    try {
      final accepted = useBiometrics
          ? await gate.biometric()
          : await gate.verify(pin.text);
      if (accepted) await gate.clearFailures();
      if (!mounted) return;
      pin.clear();
      setState(() {
        locked = !accepted;
        if (!accepted && !useBiometrics) problem = 'That PIN did not match.';
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => problem = error is FormatException
              ? error.message
              : 'Could not unlock. Try your PIN.',
        );
      }
    } finally {
      if (mounted) setState(() => authorizing = false);
    }
  }

  @override
  void dispose() {
    pin.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeSemantics(
        excluding: locked,
        child: ExcludeFocus(
          excluding: locked,
          child: IgnorePointer(ignoring: locked, child: widget.child),
        ),
      ),
      if (locked)
        BlockSemantics(
          child: Scaffold(
            appBar: AppBar(title: const Text('Rachael’s Timeclock')),
            body: ready
                ? failedOpen
                      ? const Center(
                          child: Text(
                            'Your records could not be opened. Keep the app and its data. Check free space for the update backup, then close and reopen the app.',
                          ),
                        )
                      : PageList(
                          children: [
                            Text(
                              'Unlock your timeclock',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            TextField(
                              controller: pin,
                              obscureText: true,
                              maxLength: 6,
                              enabled: !authorizing,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Six-digit PIN',
                              ),
                              onSubmitted: (_) => unlock(false),
                            ),
                            if (problem != null)
                              Text(
                                problem!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            FilledButton(
                              onPressed: authorizing
                                  ? null
                                  : () => unlock(false),
                              child: const Text('Unlock'),
                            ),
                            if (biometric)
                              OutlinedButton.icon(
                                onPressed: authorizing
                                    ? null
                                    : () => unlock(true),
                                icon: const Icon(Icons.fingerprint),
                                label: Text(
                                  Platform.isWindows
                                      ? 'Unlock with Windows Hello'
                                      : 'Unlock with biometrics',
                                ),
                              ),
                          ],
                        )
                : const Center(child: CircularProgressIndicator()),
          ),
        ),
    ],
  );
}

class LockSettings extends StatefulWidget {
  const LockSettings({super.key, required this.store});
  final Store store;
  @override
  State<LockSettings> createState() => _LockSettingsState();
}

class _LockSettingsState extends State<LockSettings> {
  late final lock = AppLock(widget.store);
  late Future<RowData?> status = lock.status();
  late final available = lock.biometricAvailable();
  bool working = false;

  Future<void> edit(
    RowData? current,
    bool hasBiometrics, {
    bool remove = false,
  }) async {
    var existing = '';
    var fresh = '';
    var repeated = '';
    var enabled = current?['biometric'] == 1 && hasBiometrics;
    var saving = false;
    String? error;
    setState(() => working = true);
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: Text(
              remove
                  ? 'Remove app lock'
                  : current == null
                  ? 'Set a PIN'
                  : 'Change app lock',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (current != null)
                    _pinField('Current PIN', (value) => existing = value),
                  if (!remove) ...[
                    _pinField('New six-digit PIN', (value) => fresh = value),
                    _pinField('Confirm new PIN', (value) => repeated = value),
                    if (hasBiometrics)
                      SwitchListTile(
                        title: Text(
                          Platform.isWindows
                              ? 'Allow Windows Hello'
                              : 'Allow biometric unlocking',
                        ),
                        value: enabled,
                        onChanged: saving
                            ? null
                            : (value) => update(() => enabled = value),
                      ),
                  ],
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        update(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          if (current != null && !await lock.verify(existing)) {
                            throw const FormatException(
                              'That current PIN did not match.',
                            );
                          }
                          if (remove) {
                            await lock.disable();
                          } else {
                            if (!AppLock.validPin(fresh) || fresh != repeated) {
                              throw const FormatException(
                                'Enter the same six-digit PIN twice.',
                              );
                            }
                            if (enabled &&
                                current?['biometric'] != 1 &&
                                !await lock.biometric()) {
                              throw const FormatException(
                                'Biometric setup was canceled. Try again or save with a PIN.',
                              );
                            }
                            await lock.enable(fresh, biometrics: enabled);
                          }
                          if (context.mounted) {
                            Navigator.pop(context);
                            feedback(context, 'App lock updated.');
                          }
                        } catch (exception) {
                          if (context.mounted) {
                            update(() {
                              saving = false;
                              error = errorText(exception);
                            });
                          }
                        }
                      },
                child: Text(remove ? 'Remove lock' : 'Save lock'),
              ),
            ],
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          working = false;
          status = lock.status();
        });
      }
    }
  }

  Widget _pinField(String label, ValueChanged<String> change) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      obscureText: true,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      decoration: InputDecoration(labelText: label),
      onChanged: change,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('App lock')),
    body: FutureBuilder(
      future: status,
      builder: (context, snapshot) => FutureBuilder(
        future: available,
        builder: (context, support) => PageList(
          children: [
            Text(
              Platform.isWindows
                  ? 'Use a six-digit PIN to open the app. You can also enable Windows Hello if it is set up on this computer.'
                  : 'Use a six-digit PIN when opening the app. If your phone has enrolled biometrics, you can enable those too.',
            ),
            const Text(
              'App lock protects access through this app. Keep a private backup somewhere you can reach if you forget your PIN or lose your phone.',
            ),
            if (snapshot.hasError)
              const Text('The lock settings could not be opened.')
            else if (snapshot.connectionState == ConnectionState.done) ...[
              Text(
                snapshot.data == null ? 'App lock is off.' : 'App lock is on.',
              ),
              if (snapshot.data?['biometric'] == 1)
                Text(
                  Platform.isWindows
                      ? 'Windows Hello unlocking is on.'
                      : 'Biometric unlocking is on.',
                ),
              FilledButton(
                onPressed: working
                    ? null
                    : () => edit(snapshot.data, support.data == true),
                child: Text(
                  snapshot.data == null ? 'Set PIN' : 'Change app lock',
                ),
              ),
              if (snapshot.data != null)
                OutlinedButton(
                  onPressed: working
                      ? null
                      : () => edit(
                          snapshot.data,
                          support.data == true,
                          remove: true,
                        ),
                  child: const Text('Remove app lock'),
                ),
            ],
          ],
        ),
      ),
    ),
  );
}
