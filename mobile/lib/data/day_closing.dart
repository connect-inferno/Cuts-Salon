/// Daily closing: every rupee that changed hands on one day, by how it was
/// paid. Not the same as takings - an old due paid today is today's cash but
/// the old bill's sale, and package credit spent is a sale with no cash.
library;

import 'client_package.dart';
import 'models.dart';
import 'staff_advance.dart';

/// The expense that holds a whole day's spending as one figure (Basic).
String dayExpenseId(DateTime day) =>
    'day_${day.year}-${'${day.month}'.padLeft(2, '0')}-${'${day.day}'.padLeft(2, '0')}';

double _r2(num n) => (n * 100).round() / 100;

enum MoneyKind { bill, due, package, expense, advance }

class MoneyLine {
  final MoneyKind kind;
  final String title;
  final String method;
  final double amount;

  /// The expense this is, so a mistyped one can be taken off.
  final Expense? expense;

  const MoneyLine(this.kind, this.title, this.method, this.amount, {this.expense});

  bool get isOut => kind == MoneyKind.expense || kind == MoneyKind.advance;
}

class DayClosing {
  final List<MoneyLine> lines;
  const DayClosing(this.lines);

  Iterable<MoneyLine> of(MoneyKind kind) => lines.where((l) => l.kind == kind);

  double total({MoneyKind? kind, String? method, bool? out}) => _r2(lines
      .where((l) =>
          (kind == null || l.kind == kind) &&
          (method == null || l.method == method) &&
          (out == null || l.isOut == out))
      .fold(0.0, (s, l) => s + l.amount));

  /// What the day added to [method]: money in less money out.
  double left(String method) => _r2(total(method: method, out: false) - total(method: method, out: true));
}

/// One payment taken after its bill was made.
typedef LaterPayment = ({String billId, double amount, String method});

bool _on(DateTime? at, DateTime day) =>
    at != null && at.year == day.year && at.month == day.month && at.day == day.day;

/// The money of [day], at [branchId] (null = the whole salon).
///
/// [bills] must hold every bill of the day and every bill in [payments] that
/// may be counted; a payment whose bill isn't there is left out, which is how
/// cancelled bills and other branches' bills drop out.
DayClosing dayClosing({
  required DateTime day,
  required Iterable<Bill> bills,
  required Iterable<LaterPayment> payments,
  required Iterable<ClientPackage> packages,
  required Iterable<Expense> expenses,
  required Iterable<StaffAdvance> advances,
  String? branchId,
  String Function(String customerId)? clientName,
  String Function(String employeeId)? staffName,
}) {
  bool here(String? branch) => branchId == null || branch == branchId;
  final byId = {
    for (final b in bills)
      if (!b.isCancelled && here(b.branchId)) b.id: b,
  };
  final lines = <MoneyLine>[];
  String client(Bill b) => b.customerName ?? clientName?.call(b.customerId) ?? 'Client';

  for (final b in byId.values.where((b) => _on(b.createdAt, day))) {
    final later = b.laterPaymentsByMethod.values.fold(0.0, (s, v) => s + v);
    final atCounter = _r2(b.amountPaid - later - b.packageAmount);
    if (atCounter > 0) lines.add(MoneyLine(MoneyKind.bill, client(b), b.paymentMethod, atCounter));
  }
  for (final p in payments) {
    final b = byId[p.billId];
    if (b == null) continue;
    // The second half of a split payment is still that day's bill.
    final sameDay = _on(b.createdAt, day);
    lines.add(MoneyLine(sameDay ? MoneyKind.bill : MoneyKind.due,
        sameDay ? client(b) : '${client(b)} · ${b.invoiceNumber}', p.method, p.amount));
  }
  for (final p in packages.where((p) => here(p.branchId) && _on(p.soldAt, day))) {
    lines.add(MoneyLine(MoneyKind.package, clientName?.call(p.customerId) ?? 'Client', p.paymentMethod, p.paidAmount));
  }
  for (final e in expenses.where((e) => here(e.branchId) && _on(e.date, day))) {
    lines.add(MoneyLine(MoneyKind.expense, e.title, e.method, e.amount, expense: e));
  }
  for (final a in advances.where((a) => here(a.branchId) && _on(a.createdAt, day))) {
    lines.add(MoneyLine(MoneyKind.advance, staffName?.call(a.employeeId) ?? 'Staff', a.method, a.amount));
  }
  return DayClosing(lines);
}
