// The money riders put into the app, one Polar payment at a time. Polar runs in test mode, so it is test money.
import 'package:flutter/foundation.dart';
import 'data.dart';
import 'database.dart';
import 'online.dart';
import 'polar.dart';

enum PaymentStatus {
  pending('Not finished'),
  paid('Paid'),
  cancelled('Cancelled');

  final String label;
  const PaymentStatus(this.label);
}

/// One payment into a wallet. Its id is Polar's number for it.
class TopUp {
  final String id, email;
  final int amount; // rupees
  final DateTime at;
  final PaymentStatus status;
  const TopUp(this.id, this.email, this.amount, this.at, [this.status = PaymentStatus.paid]);

  DbRow toRow() => {'id': id, 'email': email, 'amount': amount, 'at': at.toIso8601String(), 'status': status.name};
  factory TopUp.fromRow(Map<String, dynamic> r) =>
      TopUp(r['id'], r['email'], r['amount'], DateTime.parse(r['at']), PaymentStatus.values.byName(r['status'] ?? 'paid'));
}

/// Only what was added is kept here. What is left is worked out from the bookings,
/// so a balance can never disagree with them.
class Wallet extends ChangeNotifier {
  final AppDatabase? db; // null in tests: nothing is kept
  final all = <TopUp>[]; // oldest first
  Online? online; // null in tests: money stays on this phone

  Wallet([this.db]) {
    all.addAll((db?.loaded('top_ups') ?? const []).map(TopUp.fromRow));
  }

  Iterable<TopUp> of(String email) => all.where((t) => t.email == email);

  /// Only finished payments count.
  int added(String email) => of(email).where((t) => t.status == PaymentStatus.paid).fold(0, (sum, t) => sum + t.amount);

  /// Asks Polar about a payment and writes the answer down. Only Polar can say that it was paid.
  /// [left] means that the rider closed the page.
  Future<PaymentStatus> check(Polar polar, String email, String id, {bool left = false}) async {
    final payment = await polar.find(id);
    final old = all.where((t) => t.id == id).firstOrNull;
    // A finished payment never changes again.
    if (payment == null || (old != null && old.status != PaymentStatus.pending)) return old?.status ?? PaymentStatus.pending;
    final status = switch (payment.status) {
      'succeeded' => PaymentStatus.paid,
      'expired' || 'failed' => PaymentStatus.cancelled,
      'open' when left => PaymentStatus.cancelled,
      _ => PaymentStatus.pending,
    };
    if (old != null && status == PaymentStatus.pending) return status;
    final topUp = TopUp(id, email, payment.rupees, old?.at ?? DateTime.now(), status);
    all
      ..remove(old)
      ..add(topUp);
    if (status == PaymentStatus.paid) online?.addMoney(topUp);
    await _save();
    return status;
  }

  /// Finds out about payments that were cut off, for example because the app was closed.
  Future<void> checkUnfinished(Polar polar, String email) async {
    for (final t in of(email).where((t) => t.status == PaymentStatus.pending).toList()) {
      await check(polar, email, t.id, left: true);
    }
  }

  /// Money added on another phone.
  Future<void> receive(Map<String, Map<String, dynamic>?> changed) async {
    all.removeWhere((t) => changed.containsKey(t.id));
    all.addAll(changed.values.nonNulls.map(TopUp.fromRow));
    await _save();
  }

  Future<void> forget(String email) async {
    all.removeWhere((t) => t.email == email);
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    await db?.save({
      'top_ups': [for (final t in all) t.toRow()],
    });
  }
}
