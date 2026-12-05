import 'client_package.dart';
import 'models.dart';

/// How long a salon keeps a client's personal details after their last visit.
/// DPDP says keep personal data only while it is needed; three years without
/// a visit is past any reasonable "they may come back". Bills are kept (GST
/// needs them) - only the name, phone and so on are erased.
const kClientRetentionYears = 3;

/// The clients whose details are due to be erased: no visit (or, never
/// visited, added) in [kClientRetentionYears], owing nothing, with no unused
/// package credit, and not erased already. Someone who owes money or has
/// credit left still has business with the salon, so they are kept.
List<Customer> clientsPastRetention(
  Iterable<Customer> clients,
  Iterable<ClientPackage> packages,
  DateTime now,
) {
  final cutoff = DateTime(now.year - kClientRetentionYears, now.month, now.day);
  final withCredit = {
    for (final p in packages)
      if (p.balance > 0 && p.expiresAt.isAfter(now)) p.customerId,
  };
  return [
    for (final c in clients)
      if (c.erasedAt == null &&
          c.outstandingBalance <= 0 &&
          !withCredit.contains(c.id) &&
          (c.lastVisitAt ?? c.createdAt)?.isBefore(cutoff) == true)
        c,
  ];
}
