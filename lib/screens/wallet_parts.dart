// The rider's wallet.
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../accounts.dart';
import '../data.dart';
import '../main.dart';
import '../theme.dart';
import '../wallet.dart';
import '../widgets.dart';
import 'checkout_screen.dart';

/// What the rider can spend.
class WalletCard extends StatelessWidget {
  final AppModel app;
  final Account rider;
  const WalletCard(this.app, this.rider, {super.key});

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
          title: const Text('Wallet', style: TextStyle(color: muted)),
          subtitle: Text('Rs ${app.bookings.balance(rider.email)}',
              style: const TextStyle(color: ink, fontSize: 28, fontWeight: FontWeight.w800)),
          onTap: () => _showPayments(context),
          trailing: FilledButton(onPressed: () => showAddMoney(context, app, rider), child: const Text('Add money')),
        ),
      );

  /// Every payment into the wallet, the newest first.
  Future<void> _showPayments(BuildContext context) => showSheet(
        context,
        (_) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          const Text('Payments', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          for (final t in app.bookings.wallet.of(rider.email).toList().reversed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Rs ${t.amount}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('${dayText(t.at)} ${clock(t.at.hour * 60 + t.at.minute)}\n'
                  '${t.id.startsWith('start-') ? 'Demo starting money' : 'No. ${t.id.substring(max(0, t.id.length - 10))}'}'),
              trailing: Text(t.status.label, style: TextStyle(color: t.status == PaymentStatus.paid ? good : muted)),
            ),
        ]),
      );
}

/// Asks how much to add. [missing] is what a booking still needs.
Future<void> showAddMoney(BuildContext context, AppModel app, Account rider, {int missing = 0}) =>
    showSheet(context, (_) => _AddMoney(app, rider, missing));

class _AddMoney extends StatefulWidget {
  final AppModel app;
  final Account rider;
  final int missing;
  const _AddMoney(this.app, this.rider, this.missing);

  @override
  State<_AddMoney> createState() => _AddMoneyState();
}

class _AddMoneyState extends State<_AddMoney> {
  late final amount = TextEditingController(text: '${widget.missing > 500 ? (widget.missing / 100).ceil() * 100 : 500}');
  String? problem;

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final rupees = int.tryParse(amount.text) ?? 0;
    setState(() => problem = topUpProblem(rupees));
    if (problem != null) return;
    await openCheckout(context, widget.app, rupees: rupees);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom), // above the keyboard
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Add money', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
            decoration: InputDecoration(labelText: 'Amount', prefixText: 'Rs ', errorText: problem),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            for (final rupees in [500, 1000, 2000])
              ActionChip(label: Text('Rs $rupees'), onPressed: () => setState(() => amount.text = '$rupees')),
          ]),
          const SizedBox(height: 16),
          FilledButton(onPressed: widget.app.polar.takesMoney ? _add : null, child: const Text('Pay')),
          const SizedBox(height: 8),
          Text(
              widget.app.polar.takesMoney
                  ? 'Test mode. Card 4242 4242 4242 4242, any future date and code. '
                      'Polar refuses made-up email addresses.'
                  : 'Payments are not set up in this version.',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: muted)),
        ]),
      );
}
