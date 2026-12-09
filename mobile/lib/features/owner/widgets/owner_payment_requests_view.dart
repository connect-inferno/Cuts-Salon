import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models.dart';
import '../../../data/payment_requests_provider.dart';
import '../../../theme.dart';
import '../../../widgets/async_state_views.dart';
import '../../../widgets/ds.dart';

String _rupees(double amount) {
  final whole = amount.round().toString();
  if (whole.length <= 3) return '₹$whole';
  final last3 = whole.substring(whole.length - 3);
  final rest = whole.substring(0, whole.length - 3);
  final grouped = rest.replaceAllMapped(RegExp(r'\B(?=(\d{2})+(?!\d))'), (m) => ',');
  return '₹$grouped,$last3';
}

const _kMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Settlement requests raised by staff, for the owner to approve or refuse.
///
/// Approving is what actually records the payment - see
/// PaymentRequestsNotifier.resolve, which runs recordPayment's transaction
/// first and stamps the request second, so the money and the customer's
/// outstanding balance move together or not at all.
class OwnerPaymentRequestsView extends ConsumerWidget {
  /// Shown above the payments (the bell puts Needs attention here).
  final Widget? header;

  const OwnerPaymentRequestsView({super.key, this.header});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(paymentRequestsProvider);
    return async.when(
      loading: () => const AppLoadingView(shape: SkeletonShape.list),
      error: (err, st) => AppErrorView(
        error: err,
        onRetry: () => ref.read(paymentRequestsProvider.notifier).refresh(),
      ),
      data: (requests) => _buildBody(context, ref, requests),
    );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref, List<PaymentRequest> requests) {
    final pending = requests.where((r) => r.status == 'PENDING').toList();
    final decided = requests.where((r) => r.status != 'PENDING').toList();

    return RefreshIndicator(
      onRefresh: () => ref.read(paymentRequestsProvider.notifier).refresh(),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        // Rows that are handled fold away instead of vanishing.
        child: AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (header != null) header!,
            // One card per list, the title inside it, as the design has it.
            _listCard('Payments staff collected', [
              if (pending.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('Nothing waiting. When staff collect a balance it comes here for you to confirm.',
                      style: TextStyle(fontSize: 13, height: 1.4, color: AppTheme.slateLight)),
                ),
              for (final (i, r) in pending.indexed) _requestRow(context, ref, r, first: i == 0, actionable: true),
            ]),
            if (decided.isNotEmpty) ...[
              const SizedBox(height: 12),
              _listCard('Decided', [
                for (final (i, r) in decided.indexed) _requestRow(context, ref, r, first: i == 0, actionable: false),
              ]),
            ],
          ],
        ),
        ),
      ),
    );
  }

  static Widget _listCard(String title, List<Widget> children) => DsCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.slateDark)),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      );

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes}m ago';
    if (d.inDays < 1) return '${d.inHours}h ago';
    return '${t.day} ${_kMonths[t.month - 1]}';
  }

  Widget _requestRow(BuildContext context, WidgetRef ref, PaymentRequest r,
      {required bool first, required bool actionable}) {
    final approved = r.status == 'APPROVED';
    final when = r.createdAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!first) const Divider(height: 1, color: AppTheme.bgMuted),
        const SizedBox(height: 10),
        Text(
          '${r.requestedByName ?? 'Staff'} collected ${_rupees(r.amount)} ${paymentMethodLabel(r.method)} '
          'from ${r.customerName ?? 'a client'}',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.35, color: AppTheme.slateDark),
        ),
        const SizedBox(height: 2),
        Text(
          [r.invoiceNumber ?? 'Bill', if (when != null) _ago(when)].join(' · '),
          style: const TextStyle(fontSize: 12, color: AppTheme.slateLight),
        ),
        if (r.note != null && r.note!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(r.note!, style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppTheme.slateMedium)),
        ],
        const SizedBox(height: 10),
        if (actionable)
          Row(
            children: [
              ElevatedButton(
                onPressed: () => _decide(context, ref, r, approve: true),
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 18)),
                child: const Text('Confirm'),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => _decide(context, ref, r, approve: false),
                style: TextButton.styleFrom(foregroundColor: AppTheme.slateMedium),
                child: const Text('Not received'),
              ),
            ],
          )
        else
          DsPill(approved ? 'Confirmed · recorded' : 'Not received',
              color: approved ? AppTheme.accentGreen : AppTheme.accentRed),
        const SizedBox(height: 12),
      ],
    );
  }

  Future<void> _decide(
    BuildContext context,
    WidgetRef ref,
    PaymentRequest r, {
    required bool approve,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(paymentRequestsProvider.notifier).resolve(r.id, approve: approve);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? '${_rupees(r.amount)} recorded against ${r.invoiceNumber ?? 'the bill'}.'
                : 'Request refused. The balance stays open.',
          ),
          backgroundColor: approve ? AppTheme.accentGreen : AppTheme.accentAmber,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          backgroundColor: AppTheme.accentRed,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}
