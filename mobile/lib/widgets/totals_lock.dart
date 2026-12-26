import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_data_provider.dart';
import '../features/auth/auth_provider.dart';
import '../firebase/salon_auth.dart';
import '../theme.dart';
import 'app_dialog.dart';
import 'ds.dart';

/// The PIN that hides the salon's totals on this device, for a counter where
/// staff bill on the owner's login (Basic). Kept on the device, so the owner's
/// own phone can stay open. [on] is the lock's switch: switched off, the PIN is
/// kept for next time. [ready] is false for the moment it takes to read.
typedef TotalsPin = ({String? pin, bool on, bool open, bool ready});

final totalsPinProvider = NotifierProvider<TotalsPinNotifier, TotalsPin>(TotalsPinNotifier.new);

class TotalsPinNotifier extends Notifier<TotalsPin> {
  /// Long enough to read a page, short enough that a forgotten one shuts itself.
  static const openFor = Duration(minutes: 2);

  late String _key;
  Timer? _timer;

  @override
  TotalsPin build() {
    final key = _key = 'stylux.totalsPin.${ref.watch(authControllerProvider.select((a) => a.salonId)) ?? ''}';
    ref.onDispose(() => _timer?.cancel());
    void loaded(String? pin, bool on) {
      if (key == _key && !state.ready) state = (pin: pin, on: on, open: false, ready: true);
    }

    // shortcut: kept as typed, and it hides screens, not data: someone who can
    // open the browser's tools on this device gets past it. A real wall is the
    // person's own login (the receptionist's).
    SharedPreferences.getInstance()
        .then((p) => loaded(p.getString(key), p.getBool('$key.off') != true))
        .catchError((_) => loaded(null, false));
    return (pin: null, on: false, open: false, ready: false);
  }

  void unlock() {
    _timer?.cancel();
    _timer = Timer(openFor, lock);
    state = (pin: state.pin, on: state.on, open: true, ready: true);
  }

  void lock() {
    _timer?.cancel();
    state = (pin: state.pin, on: state.on, open: false, ready: true);
  }

  /// A new PIN, and the lock on. Throws when this browser can't keep it.
  Future<void> save(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, pin);
    await prefs.remove('$_key.off');
    _timer?.cancel();
    state = (pin: pin, on: true, open: false, ready: true);
  }

  Future<void> turn(bool on) async {
    await (await SharedPreferences.getInstance()).setBool('$_key.off', !on);
    _timer?.cancel();
    state = (pin: state.pin, on: on, open: false, ready: true);
  }
}

/// Whether takings are hidden right now. Only on Basic, and only for the owner:
/// the front desk and stylists have their own logins, which never see them.
final totalsHiddenProvider = Provider<bool>((ref) {
  if (!ref.watch(authControllerProvider.select((a) => a.isOwner))) return false;
  if (ref.watch(appDataProvider.select((d) => d.valueOrNull?.plan.isFull ?? true))) return false;
  final lock = ref.watch(totalsPinProvider);
  return !lock.ready || lock.pin != null && lock.on && !lock.open;
});

/// Stands where the figures would be, with the way to see them.
class TotalsLockedCard extends ConsumerWidget {
  final String title;

  const TotalsLockedCard({super.key, this.title = 'Totals are locked'});

  @override
  Widget build(BuildContext context, WidgetRef ref) => !ref.watch(totalsPinProvider).ready
      ? const SizedBox.shrink()
      : DsCard(
          color: AppTheme.primaryDarker,
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 18),
          child: Row(
            children: [
              const Icon(PhosphorIconsRegular.lockKey, size: 26, color: Colors.white),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                    const SizedBox(height: 2),
                    const Text('Only the owner can open this', style: TextStyle(fontSize: 13, color: AppTheme.onNavyMuted)),
                  ],
                ),
              ),
              TextButton(
                key: const Key('enterPin'),
                style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(44, 44)),
                onPressed: () => unlockTotals(context, ref),
                child: const Text('Enter PIN'),
              ),
            ],
          ),
        );
}

/// A whole page, locked.
class TotalsLockedPage extends StatelessWidget {
  const TotalsLockedPage({super.key});

  @override
  Widget build(BuildContext context) => const Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: SizedBox(width: 680, child: TotalsLockedCard(title: 'This page is locked')),
        ),
      );
}

/// Asks for the PIN. When it's forgotten, the account password sets a new one.
Future<void> unlockTotals(BuildContext context, WidgetRef ref) async {
  final lock = ref.read(totalsPinProvider.notifier);
  final pin = ref.read(totalsPinProvider).pin;
  final done = await showAppDialog<String>(
    context: context,
    builder: (_) => _PinDialog(
      title: 'Enter your PIN',
      check: (typed) => typed == pin ? null : 'That is not the PIN',
      forgot: true,
    ),
  );
  if (done == null || !context.mounted) return;
  if (done != _forgot || await setTotalsPin(context, ref)) lock.unlock();
}

/// Only the owner's password sets, changes or turns off the PIN: staff know
/// the PIN's place on screen, and may be using the owner's login.
Future<bool> _isOwner(BuildContext context, {String submit = 'Continue'}) async =>
    await showAppDialog<bool>(context: context, builder: (_) => _PasswordDialog(submit: submit)) ?? false;

/// The lock's switch. The first time on, it asks for a PIN; after that on is one
/// tap, and only off needs the password.
Future<void> switchTotalsLock(BuildContext context, WidgetRef ref, bool on) async {
  final lock = ref.read(totalsPinProvider.notifier);
  if (on && ref.read(totalsPinProvider).pin == null) {
    await setTotalsPin(context, ref);
  } else if (on || await _isOwner(context, submit: 'Turn lock off')) {
    await lock.turn(on);
  }
}

/// Sets the first PIN, or a new one. True once it is kept.
Future<bool> setTotalsPin(BuildContext context, WidgetRef ref) async {
  if (!await _isOwner(context) || !context.mounted) return false;
  final pin = await showAppDialog<String>(
    context: context,
    builder: (_) => const _PinDialog(
      title: 'Choose a PIN',
      subtitle: 'This device is then for billing. Home takings, End of day, Staff work and Team open only with the PIN.',
    ),
  );
  if (pin == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(totalsPinProvider.notifier).save(pin);
    return true;
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
      content: Text("This browser can't keep a PIN. Turn off private browsing and try again."),
      backgroundColor: AppTheme.accentRed,
    ));
    return false;
  }
}

/// Profile's row: a switch, and once there is a PIN, the row itself changes it.
class TotalsPinRow extends ConsumerWidget {
  const TotalsPinRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lock = ref.watch(totalsPinProvider);
    final on = lock.pin != null && lock.on;
    return DsListRow(
      key: const Key('totalsPin'),
      title: 'PIN lock',
      subtitle: on ? 'On. Tap here to change the PIN' : 'Off. Let staff bill here and lock the rest',
      showChevron: false,
      trailing: Semantics(
        label: 'PIN lock',
        child: Switch(
          key: const Key('totalsLockSwitch'),
          value: on,
          onChanged: lock.ready ? (v) => switchTotalsLock(context, ref, v) : null,
        ),
      ),
      onTap: () => on ? setTotalsPin(context, ref) : switchTotalsLock(context, ref, true),
    );
  }
}

const _forgot = 'forgot';

class _PinDialog extends StatefulWidget {
  final String title;
  final String? subtitle;

  /// What's wrong with the PIN typed, or null. Absent when choosing one.
  final String? Function(String typed)? check;
  final bool forgot;

  const _PinDialog({required this.title, this.subtitle, this.check, this.forgot = false});

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pin = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  void _submit() {
    final error = _pin.text.length < 4 ? 'Enter 4 numbers' : widget.check?.call(_pin.text);
    if (error == null) return Navigator.pop(context, _pin.text);
    setState(() => _error = error);
    if (_pin.text.length == 4) _pin.clear();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
        title: widget.title,
        subtitle: widget.subtitle,
        actions: AppDialogActions(submitLabel: widget.check == null ? 'Set PIN' : 'Unlock', onSubmit: _submit),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('pinBox'),
              controller: _pin,
              autofocus: true,
              // Hidden from whoever is standing there; in view when choosing
              // one, so a slip doesn't lock the owner out.
              obscureText: widget.check != null,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: 8, color: AppTheme.slateDark),
              decoration: appDialogFieldDecoration(label: '4-number PIN', error: _error),
              onSubmitted: (_) => _submit(),
            ),
            if (widget.forgot)
              TextButton(
                key: const Key('forgotPin'),
                onPressed: () => Navigator.pop(context, _forgot),
                child: const Text('Forgot PIN?'),
              ),
          ],
        ),
      );
}

/// The password of the signed-in owner.
class _PasswordDialog extends ConsumerStatefulWidget {
  final String submit;

  const _PasswordDialog({required this.submit});

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_password.text.isEmpty) return setState(() => _error = 'Enter your password');
    setState(() => _busy = true);
    try {
      await ref.read(checkPasswordProvider)(_password.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AppDialog(
        title: "Owner's password",
        subtitle: 'The one you sign in with. Only you can set, change or turn off the PIN.',
        actions: AppDialogActions(submitLabel: widget.submit, submitting: _busy, onSubmit: _submit),
        child: TextField(
          key: const Key('pinPassword'),
          controller: _password,
          autofocus: true,
          obscureText: true,
          autofillHints: null, // a password this browser saved must not fill itself in
          decoration: appDialogFieldDecoration(label: 'Password', error: _error),
          onSubmitted: (_) => _submit(),
        ),
      );
}

/// Throws, in plain words, unless it is the signed-in person's password.
final checkPasswordProvider = Provider<Future<void> Function(String)>((ref) => (password) {
      final salonId = ref.read(authControllerProvider).salonId;
      final app = salonId == null ? null : SalonAuth.currentApp(salonId);
      if (app == null) throw SalonAuthException('Not signed in');
      return SalonAuth.checkOwnPassword(app, password);
    });
