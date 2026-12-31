import 'package:flutter/material.dart';
import '../accounts.dart';
import '../bookings.dart';
import '../data.dart';
import '../main.dart';
import '../planner.dart';
import '../theme.dart';
import 'wallet_parts.dart';

/// One button that books the whole trip, also when it changes buses, and then the tickets.
/// The map, the Ask screen and My trip all use it.
class BookingPanel extends StatefulWidget {
  final AppModel app;
  final TripOption trip;
  const BookingPanel(this.app, this.trip, {super.key});

  @override
  State<BookingPanel> createState() => _BookingPanelState();
}

class _BookingPanelState extends State<BookingPanel> {
  bool sending = false;
  String? refused; // why the last try failed

  AppModel get app => widget.app;

  Future<void> _book(Account me, List<TripOption> rides) async {
    final model = app; // the sheet may be closed before the server answers
    setState(() => sending = true);
    String? error, trip = _part(me);
    for (final ride in rides) {
      if (error != null) break;
      final reply = await model.bookings.book(me, ride, partOf: trip);
      error = reply.error;
      trip ??= reply.booking?.trip;
    }
    model.followSeat();
    if (!mounted) return;
    setState(() {
      sending = false;
      refused = error;
    });
  }

  /// The number of this trip, if some of its rides are booked already.
  String? _part(Account me) =>
      [for (final ride in widget.trip.rides) ?app.bookings.activeFor(me.email, ride.route, ride.bus)?.trip].firstOrNull;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([app.bookings, app.sim]),
        builder: (context, _) {
          final me = app.accounts.current;
          if (me == null) return const SizedBox();
          Booking? ticketFor(TripOption ride) => app.bookings.activeFor(me.email, ride.route, ride.bus);
          final open = [for (final ride in widget.trip.rides) if (ticketFor(ride) == null) ride];
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final ride in widget.trip.rides)
              if (ticketFor(ride) case final ticket?) _ticket(ticket),
            if (open.isNotEmpty) _button(me, open),
            if (refused case final why? when open.isNotEmpty) Text(why, style: const TextStyle(color: bad)),
          ]);
        },
      );

  Widget _button(Account me, List<TripOption> open) {
    // One trip at a time: show the one the rider has, with its Cancel button.
    if (app.bookings.held(me.email) case final other? when other.trip != _part(me)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text(oneTripOnly, style: TextStyle(color: muted)),
        const SizedBox(height: 8),
        _ticket(other),
      ]);
    }
    final price = open.fold(0, (sum, ride) => sum + ride.fareAmount);
    final missing = price - app.bookings.balance(me.email);
    final full = [for (final ride in open) ?app.bookings.problem(me, ride, 1, partOf: _part(me))].where((p) => !p.startsWith('Your wallet'));
    if (full.isNotEmpty) return Text(full.first, style: const TextStyle(color: bad, fontWeight: FontWeight.w600));
    if (missing > 0) {
      return OutlinedButton.icon(
        onPressed: () => showAddMoney(context, app, me, missing: missing),
        icon: const Icon(Icons.account_balance_wallet_outlined),
        label: Text('Add money · Rs $missing short'),
      );
    }
    return OutlinedButton.icon(
      onPressed: sending ? null : () => _book(me, open),
      icon: const Icon(Icons.confirmation_number_outlined),
      label: Text(sending ? 'Booking…' : 'Book · Rs $price'),
    );
  }

  Widget _ticket(Booking b) => Row(children: [
        const Icon(Icons.confirmation_number_outlined, color: good),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${b.id} · ${b.status.label}', style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(
              '${b.route.label} at ${clock(b.boardTime)} · Rs ${b.totalFare} ${b.paid ? 'paid' : 'when you board'}${app.bookings.shared ? ' · Online' : ''}',
              style: const TextStyle(fontSize: 12, color: muted),
            ),
          ]),
        ),
        if (app.bookings.canCancel(b)) TextButton(onPressed: () => app.bookings.cancel(b), child: const Text('Cancel')),
      ]);
}
