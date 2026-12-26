import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/auth_provider.dart';
import '../firebase/firestore_app_data.dart';
import '../firebase/salon_auth.dart';
import '../firebase/salon_firestore.dart';
import 'app_data_provider.dart';
import 'insights.dart';

/// The rollup docs behind Reports' charts, loaded when Reports opens (owner
/// only - the rules keep both collections owner-only) rather than at
/// sign-in: ~13 month docs, ~30 day docs and one flag, about 45 reads.
class InsightsData {
  /// 'YYYY-MM' -> that month's totals, for the last 12 months.
  final Map<String, RollupStats> months;

  /// 'YYYY-MM-DD' -> that day's totals, for the last 31 days (so all of this month).
  final Map<String, RollupStats> days;

  /// When live rollups started (the earliest `liveSince`), or null if no
  /// bill has been raised since this version shipped.
  final DateTime? liveSince;
  final bool backfillDone;

  const InsightsData({
    required this.months,
    required this.days,
    required this.liveSince,
    required this.backfillDone,
  });

  RollupStats month(DateTime m) => months[monthKey(m)] ?? RollupStats.empty;

  RollupStats window(List<DateTime> ms) => RollupStats.sum(ms.map(month));

  /// Whether months before the live rollups could still be filled in from
  /// the bills.
  bool needsBackfill(DateTime? oldestKnownBill) {
    if (backfillDone || oldestKnownBill == null) return false;
    final since = liveSince;
    return since == null || oldestKnownBill.isBefore(since);
  }
}

class InsightsNotifier extends AutoDisposeAsyncNotifier<InsightsData> {
  SalonFirestore? _fs;
  String? _salonId;

  @override
  Future<InsightsData> build() async {
    final auth = ref.watch(authControllerProvider);
    if (!auth.isAuthenticated || !auth.isOwner) {
      return const InsightsData(months: {}, days: {}, liveSince: null, backfillDone: true);
    }
    final app = SalonAuth.currentApp(auth.salonId!);
    if (app == null) throw Exception('Not signed in');
    final fs = _fs = SalonFirestore(app);
    _salonId = auth.salonId;
    return _load(fs);
  }

  /// [fresh] skips the cache: the backfill has just rewritten past months.
  Future<InsightsData> _load(SalonFirestore fs, {bool fresh = false}) async {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month - 11, 1);
    final dayFrom = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 30));

    // Finished months come from the device's cache when this device last
    // read them after they ended (monthCachePlan). Day totals are always
    // read fresh: a due cleared later changes its bill's day.
    // A bill cancelled or corrected in a finished month changes the key, so
    // every device reads its months afresh once.
    final meta = await fs.monthlyMeta();
    final changed = meta['changedAt'];
    final prefsKey = 'stylux.reportsSettled.${_salonId ?? ''}'
        '${changed is Timestamp ? '.${changed.millisecondsSinceEpoch}' : ''}';
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {}
    final saved = fresh ? null : prefs?.getStringList(prefsKey);
    final plan = monthCachePlan(
      settledThrough: saved == null || saved.isEmpty ? null : saved.first,
      settledKeys: saved == null || saved.isEmpty ? const {} : saved.skip(1).toSet(),
      fromKey: monthKey(from),
    );
    final results = await Future.wait([
      fs.listMonthlyStats(from, cachedThrough: plan.cachedThrough, mustHave: plan.mustHave),
      fs.listDailyStatsSince(dayFrom),
    ]);
    final monthDocs = results[0];
    final dayDocs = results[1];

    // Every month before this one is now known as of after it ended.
    final settledThrough = monthKey(DateTime(now.year, now.month - 1, 1));
    try {
      await prefs?.setStringList(prefsKey, [
        settledThrough,
        for (final k in monthDocs.keys) if (k.compareTo(settledThrough) <= 0) k,
      ]);
    } catch (_) {}

    DateTime? liveSince;
    for (final d in monthDocs.values) {
      final t = d['liveSince'];
      if (t is Timestamp && (liveSince == null || t.toDate().isBefore(liveSince))) liveSince = t.toDate();
    }
    return InsightsData(
      months: {for (final e in monthDocs.entries) e.key: RollupStats.fromDoc(e.value)},
      days: {for (final e in dayDocs.entries) e.key: RollupStats.fromDoc(e.value)},
      liveSince: liveSince,
      backfillDone: meta['backfilledAt'] != null,
    );
  }

  /// Fills in the months before live rollups started, from the bills
  /// themselves: one read per bill and item in the last 12 months, once.
  /// Bills raised from here on already roll themselves up.
  Future<void> backfill() async {
    final fs = _fs;
    final current = state.value;
    final appData = ref.read(appDataProvider).value;
    if (fs == null || current == null || appData == null) throw Exception('Not ready yet - try again in a moment');

    final now = DateTime.now();
    final windowStart = DateTime(now.year, now.month - 11, 1);
    final cutoff = current.liveSince ?? now;
    final raw = await fs.listBillsWithItemsBetween(windowStart, cutoff);
    final bills = [for (final (b, items) in raw) billFromFS(b, items: items)];
    final byMonth = backfillMonthlyRollups(
      bills: bills,
      customers: [...appData.customers, ...appData.archivedCustomers],
      services: appData.services,
      inventory: appData.inventory,
      cutoff: cutoff,
      windowStart: windowStart,
    );
    await fs.saveMonthlyBackfill(byMonth, cutoff);
    state = AsyncData(await _load(fs, fresh: true));
  }

  Future<void> refresh() async {
    final fs = _fs;
    if (fs == null) return;
    state = await AsyncValue.guard(() => _load(fs));
  }
}

/// One finished month's day docs added up: what was collected by each method is
/// only kept per day. Read when Reports steps back to that month.
final pastMonthDaysProvider = FutureProvider.autoDispose.family<RollupStats, DateTime>((ref, month) async {
  final app = SalonAuth.currentApp(ref.watch(authControllerProvider).salonId ?? '');
  if (app == null) return RollupStats.empty;
  final docs = await SalonFirestore(app).listDailyStatsSince(month, before: DateTime(month.year, month.month + 1, 1));
  return RollupStats.sum(docs.values.map(RollupStats.fromDoc));
});

final insightsProvider =
    AsyncNotifierProvider.autoDispose<InsightsNotifier, InsightsData>(InsightsNotifier.new);

/// One month's totals (one read), by "YYYY-MM". Read again when a bill is
/// added here, or on another device.
final monthTotalsProvider = FutureProvider.autoDispose.family<RollupStats, String>((ref, key) async {
  ref.watch(appDataProvider.select((d) => d.valueOrNull?.bills.firstOrNull?.id));
  final app = SalonAuth.currentApp(ref.watch(authControllerProvider.select((a) => a.salonId)) ?? '');
  if (app == null) return RollupStats.empty;
  return RollupStats.fromDoc(await SalonFirestore(app).monthTotals(key));
});
