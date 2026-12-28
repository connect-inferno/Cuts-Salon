import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/attendance_qr.dart' show kAttendanceQrOn;
import '../../data/salon_plan.dart';
import '../../data/support_contact.dart';
import '../../theme.dart';
import '../../widgets/app_sub_page.dart';
import '../../widgets/ds.dart';
import '../../widgets/install_app.dart';
import '../../widgets/open_link.dart';
import '../legal/legal_pages.dart';
import '../../widgets/whatsapp_send.dart';

/// Menu > Help & support, for every role: reach the Stylux team, short
/// answers, add the app to the home screen, and the legal pages.
class HelpSupportPage extends StatelessWidget {
  final String salonName;
  final String role;

  /// Tests pass a fixed value; the app asks the browser.
  final InstallHow? install;

  /// Leaves out answers about screens this salon doesn't have.
  final SalonPlan plan;

  const HelpSupportPage({super.key, required this.salonName, required this.role, this.install, this.plan = SalonPlan.full});

  /// Only salon name and role: never a client's name, phone or bill.
  String get _message => 'Hi, I need help with Stylux.\nSalon: $salonName\nI am: $role';

  void _open(BuildContext context, String url) {
    if (!openLink(url)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Could not open that here. Email $kSupportEmail instead.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final how = install ?? installHow();
    final answers = _answersFor(plan);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        const DsSectionLabel('Talk to us'),
        DsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              DsListRow(
                leading: const _Icon(kWhatsAppIcon, color: AppTheme.whatsapp, tint: AppTheme.whatsappBg),
                title: 'WhatsApp us',
                subtitle: 'Fastest. We reply in working hours.',
                onTap: () => _open(context, 'https://wa.me/$kSupportWhatsApp?text=${Uri.encodeComponent(_message)}'),
              ),
              const Divider(height: 1, color: AppTheme.borderSubtle),
              DsListRow(
                leading: const _Icon(PhosphorIconsRegular.envelopeSimple),
                title: 'Email us',
                subtitle: kSupportEmail,
                onTap: () => _open(
                  context,
                  'mailto:$kSupportEmail?subject=${Uri.encodeComponent('Stylux help - $salonName')}'
                  '&body=${Uri.encodeComponent(_message)}',
                ),
              ),
            ],
          ),
        ),
        if (how != InstallHow.none && how != InstallHow.installed) ...[
          const SizedBox(height: 20),
          const DsSectionLabel('Add Stylux to your home screen'),
          DsCard(child: _InstallSteps(how: how)),
        ],
        const SizedBox(height: 20),
        const DsSectionLabel('Quick answers'),
        DsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < answers.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppTheme.borderSubtle),
                _Answer(question: answers[i].$1, answer: answers[i].$2),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        DsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              DsListRow(title: 'Privacy policy', onTap: () => openPrivacyPolicy(context)),
              const Divider(height: 1, color: AppTheme.borderSubtle),
              DsListRow(title: 'Disclaimer', onTap: () => openDisclaimer(context)),
            ],
          ),
        ),
      ],
    );
  }
}

List<(String, String)> _answersFor(SalonPlan plan) => [
  (
    'I forgot my password',
    'On the sign-in screen tap "Forgot password?" and enter your email. '
        'You get an email with a link to set a new one.',
  ),
  if (kAttendanceQrOn && plan.has(SalonFeature.attendance)) (
    "I can't clock in",
    'Clocking in needs the owner\'s QR code: the owner opens Team > Attendance > '
        '"Show attendance QR for staff", then you tap Clock in and scan it. '
        'Allow the camera when the phone asks.',
  ),
  (
    'How do I collect dues?',
    '${plan.has(SalonFeature.clients) ? 'Clients' : 'Menu'} > Dues lists every client with money due. Tap the client, then Collect, '
        'and choose Cash or UPI.',
  ),
  (
    'How do I add or change a service?',
    'The owner opens Menu > Services. Tap a service to change its price, '
        'or Add for a new one.',
  ),
  (
    'The app looks old or something is missing',
    'Close the app completely and open it again - that loads the newest '
        'version. Still wrong? WhatsApp us.',
  ),
];

/// One question that opens to show its answer.
class _Answer extends StatelessWidget {
  final String question;
  final String answer;

  const _Answer({required this.question, required this.answer});

  @override
  Widget build(BuildContext context) {
    return Theme(
      // No divider lines from the tile itself; the card draws its own.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        title: Text(question, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppTheme.slateDark)),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        expandedAlignment: Alignment.centerLeft,
        children: [Text(answer, style: const TextStyle(fontSize: 14, height: 1.45, color: AppTheme.slateMedium))],
      ),
    );
  }
}

class _InstallSteps extends StatelessWidget {
  final InstallHow how;

  const _InstallSteps({required this.how});

  @override
  Widget build(BuildContext context) {
    const why = 'It opens full screen like an app, stays signed in, and the camera for '
        'clocking in works better.';
    if (how == InstallHow.prompt) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(why, style: TextStyle(fontSize: 14, height: 1.45, color: AppTheme.slateMedium)),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: promptInstall,
            icon: const Icon(PhosphorIconsRegular.downloadSimple, size: 18),
            label: const Text('Add to home screen'),
          ),
        ],
      );
    }
    final steps = how == InstallHow.ios
        ? const [
            (PhosphorIconsRegular.export, 'Tap Share - the square with an arrow. In Safari it is at the bottom, in Chrome at the top.'),
            (PhosphorIconsRegular.plusSquare, 'Scroll down and tap "Add to Home Screen".'),
            (PhosphorIconsRegular.checkCircle, 'Tap "Add". Stylux is now on your home screen.'),
          ]
        : const [
            (PhosphorIconsRegular.dotsThreeVertical, "Open your browser's menu (the three dots)."),
            (PhosphorIconsRegular.plusSquare, 'Tap "Install app" or "Add to Home screen".'),
            (PhosphorIconsRegular.checkCircle, 'Tap "Install" or "Add".'),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(why, style: TextStyle(fontSize: 14, height: 1.45, color: AppTheme.slateMedium)),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Icon(steps[i].$1),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('${i + 1}. ${steps[i].$2}', style: const TextStyle(fontSize: 14, height: 1.4, color: AppTheme.slateDark)),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A small navy icon tile, like the rest of the app's rows.
class _Icon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color tint;

  const _Icon(this.icon, {this.color = AppTheme.primaryBlue, this.tint = AppTheme.primaryLight});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, size: 19, color: color),
    );
  }
}


/// A one-time card on Home: "Add Stylux to your home screen". Hidden once
/// it's on the home screen, in the Android app, or after "Not now" (kept on
/// this device).
class InstallAppCard extends StatefulWidget {
  final String salonName;
  final String role;

  /// Tests pass a fixed value; the app asks the browser.
  final InstallHow? install;

  const InstallAppCard({super.key, required this.salonName, required this.role, this.install});

  static const dismissedKey = 'stylux.installCardDismissed';

  @override
  State<InstallAppCard> createState() => _InstallAppCardState();
}

class _InstallAppCardState extends State<InstallAppCard> {
  late final InstallHow _how = widget.install ?? installHow();
  bool _show = false;

  @override
  void initState() {
    super.initState();
    if (_how == InstallHow.none || _how == InstallHow.installed) return;
    SharedPreferences.getInstance().then((prefs) {
      if (mounted && prefs.getBool(InstallAppCard.dismissedKey) != true) setState(() => _show = true);
    });
  }

  Future<void> _dismiss() async {
    setState(() => _show = false);
    (await SharedPreferences.getInstance()).setBool(InstallAppCard.dismissedKey, true);
  }

  void _add() {
    // Android Chrome installs in one tap; elsewhere the Help page shows the steps.
    if (_how == InstallHow.prompt && promptInstall()) {
      _dismiss();
      return;
    }
    openAppSubPage(
      context,
      title: 'Help & support',
      child: HelpSupportPage(salonName: widget.salonName, role: widget.role, install: _how),
    );
  }

  // Small to look at; the padded tap target keeps it easy to press.
  static const _small = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 34)),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14, vertical: 6)),
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.padded,
  );

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DsCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Icon(PhosphorIconsRegular.deviceMobile),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Add Stylux to your home screen',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.slateDark)),
                      SizedBox(height: 2),
                      Text('Opens like an app and stays signed in.',
                          style: TextStyle(fontSize: 13, color: AppTheme.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _dismiss,
                  style: _small,
                  child: const Text('Not now', style: TextStyle(fontSize: 13)),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  onPressed: _add,
                  style: _small,
                  child: Text(_how == InstallHow.prompt ? 'Add' : 'Show me how', style: const TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
