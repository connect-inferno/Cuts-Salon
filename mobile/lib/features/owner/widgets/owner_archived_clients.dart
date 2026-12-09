import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../data/app_data_provider.dart';
import '../../../data/client_retention.dart';
import '../../../data/models.dart';
import '../../../theme.dart';
import '../../../widgets/app_dialog.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/ds.dart';

/// The archived-client list and DPDP retention clean-up.
class OwnerArchivedClientsView extends ConsumerWidget {
  const OwnerArchivedClientsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncData = ref.watch(appDataProvider);

    return asyncData.when(
      loading: () => const AppLoadingView(shape: SkeletonShape.list),
      error: (err, st) => AppErrorView(
        error: err,
        onRetry: () => ref.read(appDataProvider.notifier).refresh(),
      ),
      data: (state) {
        final archived = state.archivedCustomers;
        final due = clientsPastRetention(
          [...state.customers, ...archived],
          state.clientPackages,
          DateTime.now(),
        ).length;
        if (archived.isEmpty && due == 0) {
          return const _EmptyArchive();
        }

        return ListView(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 32 + MediaQuery.paddingOf(context).bottom),
          children: [
            if (due > 0) ...[RetentionCard(count: due), const SizedBox(height: 16)],
            if (archived.isNotEmpty)
              DsCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (var i = 0; i < archived.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16, color: AppTheme.borderSubtle),
                      _ArchivedRow(customer: archived[i]),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Clients gone for [kClientRetentionYears] years: one confirmed tap erases
/// their personal details.
class RetentionCard extends ConsumerStatefulWidget {
  const RetentionCard({super.key, required this.count});
  final int count;

  @override
  ConsumerState<RetentionCard> createState() => RetentionCardState();
}

class RetentionCardState extends ConsumerState<RetentionCard> {
  bool _busy = false;

  String get _who => widget.count == 1 ? '1 client' : '${widget.count} clients';

  Future<void> _erase() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        icon: PhosphorIconsRegular.eraser,
        title: 'Erase $_who?',
        actions: AppDialogActions(
          submitLabel: 'Erase',
          submitColor: AppTheme.accentRed,
          onCancel: () => Navigator.pop(ctx, false),
          onSubmit: () => Navigator.pop(ctx, true),
        ),
        child: const Text(
          'Their name, phone, email, birthday and notes are removed for good. '
          'Their bills stay, under "Removed client". This cannot be undone.',
          style: TextStyle(fontSize: 14, color: AppTheme.slateMedium, height: 1.4),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final n = await ref.read(appDataProvider.notifier).eraseClientsPastRetention();
      messenger.showSnackBar(SnackBar(content: Text(n == 1 ? '1 client erased.' : '$n clients erased.')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text("Couldn't finish: $e"), backgroundColor: AppTheme.accentRed));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DsCard(
      key: const Key('retentionCard'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            "$_who haven't visited in $kClientRetentionYears years — they owe nothing and have no package credit",
            style: const TextStyle(fontSize: 14, height: 1.4, color: AppTheme.slateDark),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 48,
            child: ElevatedButton(
              key: const Key('eraseRetention'),
              style: ElevatedButton.styleFrom(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _busy ? null : _erase,
              child: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Erase their details'),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            "This can't be undone",
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppTheme.slateLight),
          ),
        ],
      ),
    );
  }
}

class _EmptyArchive extends StatelessWidget {
  const _EmptyArchive();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(color: AppTheme.primaryLight, shape: BoxShape.circle),
              child: const Icon(PhosphorIconsRegular.archive, size: 30, color: AppTheme.primaryBlue),
            ),
            const SizedBox(height: 16),
            const Text('Nothing archived', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
            const SizedBox(height: 5),
            const Text(
              'Archiving a client hides them from the directory and from '
              'billing. Their past bills are always kept.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppTheme.slateLight, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArchivedRow extends ConsumerStatefulWidget {
  final Customer customer;

  const _ArchivedRow({required this.customer});

  @override
  ConsumerState<_ArchivedRow> createState() => _ArchivedRowState();
}

class _ArchivedRowState extends ConsumerState<_ArchivedRow> {
  bool _busy = false;

  String _lastVisitSubtitle(Customer cust) {
    if (cust.erased) return 'Bills kept for tax records';
    final last = cust.lastVisitAt;
    if (last == null) return '${cust.phone} · No visits';
    final days = DateTime.now().difference(last).inDays;
    final when = days >= 365
        ? '${(days / 365).floor()} yr${(days / 365).floor() == 1 ? '' : 's'} ago'
        : days >= 30
            ? '${(days / 30).floor()} mo ago'
            : '$days days ago';
    return '${cust.phone} · Last visit $when';
  }

  Future<void> _confirmRestore() async {
    final cust = widget.customer;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        icon: PhosphorIconsRegular.arrowCounterClockwise,
        title: 'Restore ${cust.name}?',
        actions: AppDialogActions(
          submitLabel: 'Restore',
          onCancel: () => Navigator.pop(ctx, false),
          onSubmit: () => Navigator.pop(ctx, true),
        ),
        child: const Text(
          'They will appear in the client directory and can be billed again.',
          style: TextStyle(fontSize: 14, color: AppTheme.slateMedium),
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await ref.read(appDataProvider.notifier).unarchiveCustomer(cust.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${cust.name} restored.'), backgroundColor: AppTheme.accentGreen, behavior: SnackBarBehavior.floating),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed));
      }
    }
  }

  Future<void> _confirmErase() async {
    final cust = widget.customer;
    final finishing = cust.erased;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        icon: PhosphorIconsRegular.trash,
        iconColor: AppTheme.accentRed,
        iconBackground: const Color(0xFFFEE2E2),
        title: finishing ? 'Finish erasing?' : 'Erase ${cust.name}\'s details?',
        actions: AppDialogActions(
          submitLabel: finishing ? 'Finish' : 'Erase',
          submitColor: AppTheme.accentRed,
          onCancel: () => Navigator.pop(ctx, false),
          onSubmit: () => Navigator.pop(ctx, true),
        ),
        child: Text(
          finishing
              ? 'Erasing stopped partway last time. This removes the client\'s name from the rest of their bills and messages.'
              : 'Their name, phone number, email, gender, birthday, notes and WhatsApp consent are removed for good. '
                  'Bill amounts and dates are kept for your accounts. This cannot be undone.',
          style: const TextStyle(fontSize: 13, color: AppTheme.slateMedium, height: 1.4),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(appDataProvider.notifier).eraseCustomer(cust.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Client details erased.'), backgroundColor: AppTheme.accentGreen),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()), backgroundColor: AppTheme.accentRed));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cust = widget.customer;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cust.erased ? 'Removed client' : cust.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: cust.erased ? FontWeight.w500 : FontWeight.w600,
                    fontStyle: cust.erased ? FontStyle.italic : FontStyle.normal,
                    color: cust.erased ? AppTheme.slateLight : AppTheme.slateDark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _lastVisitSubtitle(cust),
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.slateLight),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (_busy)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else if (cust.erased && cust.erasureDone)
            const SizedBox.shrink()
          else if (cust.erased)
            TextButton(
              onPressed: _confirmErase,
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primaryBlue,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('Finish erasing', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            )
          else ...[
            TextButton(
              onPressed: _confirmRestore,
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primaryBlue,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('Unarchive', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            IconButton(
              icon: const Icon(PhosphorIconsRegular.trash, size: 16, color: AppTheme.slateLight),
              tooltip: 'Erase details',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              onPressed: _confirmErase,
            ),
          ],
        ],
      ),
    );
  }
}
