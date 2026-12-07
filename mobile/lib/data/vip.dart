import 'models.dart';

/// Whether a client wears the VIP badge: the owner marked them
/// (Customer.isVip), or their total spend reached the salon's
/// "VIP from" amount (SalonSettings.vipSpendFrom, 0 = off). Worked out
/// when shown, so changing the amount re-badges everyone with no writes.
bool isVipClient(Customer c, SalonSettings? settings) {
  if (c.erased) return false;
  final from = settings?.vipSpendFrom ?? 0;
  return c.isVip || (from > 0 && c.totalSpent >= from);
}
