// What an operator sees: the booked seats, and the routes.
import 'package:flutter/material.dart';

import '../bookings.dart';
import '../data.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets.dart';
import 'bus_badge.dart';
import 'make_route_screen.dart';

/// Who has booked: how many seats, from which stop to which, and for how long.
class OperatorBookings extends StatelessWidget {
  final AppModel app;
  final VoidCallback onRoutes;
  const OperatorBookings(this.app, {super.key, required this.onRoutes});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app.bookings, app.sim, app.accounts]),
    builder: (context, _) {
      final me = app.accounts.current?.email ?? '';
      final booked = app.bookings.forOperator(me);
      final buses = {for (final b in booked) (b.route, b.bus)};
      return Scaffold(
        appBar: AppBar(title: Text('Bookings  ·  ${clock(app.sim.now)}')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Expanded(child: _number('${booked.fold(0, (sum, b) => sum + b.seats)}', 'seats booked')),
                    Expanded(child: _number('Rs ${app.bookings.earned(me)}', 'earned')),
                  ],
                ),
              ),
            ),
            if (app.routeBook.of(me).isEmpty)
              FilledButton(onPressed: onRoutes, child: const Text('Make your first route')),
            for (final (route, bus) in buses)
              Section(
                '${route.label} · ${app.bookings.reservedSeats(route, bus)} of ${route.seats} seats',
                children: [for (final b in booked.where((b) => b.isOn(route, bus))) _booking(b)],
              ),
          ],
        ),
      );
    },
  );

  Widget _number(String value, String what) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(value, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
      Text(what, style: const TextStyle(color: muted)),
    ],
  );

  Widget _booking(Booking b) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: CircleAvatar(
      backgroundColor: b.status == BookingStatus.boarded ? const Color(0xFFD5EFDF) : canvas,
      foregroundColor: ink,
      child: Text('${b.seats}', style: const TextStyle(fontWeight: FontWeight.w800)),
    ),
    title: Text('${b.from} → ${b.to}', style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text('${clock(b.boardTime)} – ${clock(b.arriveTime)} · ${b.minutes} min · ${b.riderName}'),
  );
}

/// The operator's routes, and a way to make more.
class OperatorRoutes extends StatelessWidget {
  final AppModel app;
  const OperatorRoutes(this.app, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([app.routeBook, app.sim, app.accounts]),
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('My routes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FilledButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MakeRouteScreen(app))),
            icon: const Icon(Icons.add),
            label: const Text('Make a route'),
          ),
          const SizedBox(height: 12),
          for (final r in app.routeBook.of(app.accounts.current?.email ?? ''))
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: SizedBox(width: 40, height: 40, child: BusBadge(r)),
                title: Text(r.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${r.stops.first.name} → ${r.stops.last.name}'),
                trailing: Text(
                  app.sim.isStopped(r) ? 'Stopped' : app.sim.isLate(r) ? 'Late' : 'On time',
                  style: TextStyle(color: app.sim.isStopped(r) || app.sim.isLate(r) ? bad : good),
                ),
                onTap: () => _open(context, r),
              ),
            ),
        ],
      ),
    ),
  );

  /// One route: how it is running, and its stops.
  Future<void> _open(BuildContext context, BusRoute r) => showSheet<void>(
    context,
    (sheet) => ListenableBuilder(
      listenable: app.sim,
      builder: (_, _) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text(r.label, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          Text('Every ${r.every} min · ${r.seats} seats', style: const TextStyle(color: muted)),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: [for (final how in ['On time', '10 min late', 'Stopped']) ButtonSegment(value: how, label: Text(how))],
            selected: {app.sim.isStopped(r) ? 'Stopped' : app.sim.isLate(r) ? '10 min late' : 'On time'},
            showSelectedIcon: false,
            onSelectionChanged: (choice) => switch (choice.first) {
              'Stopped' => app.sim.breakDown(r),
              '10 min late' => app.sim.delay(r, 10),
              _ => app.sim.onTime(r),
            },
          ),
          const SizedBox(height: 8),
          for (final (i, stop) in r.stops.indexed)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(stop.name),
              trailing: Text('${r.minutesTo(i)} min', style: const TextStyle(color: muted)),
            ),
          if (r.made)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: bad),
              onPressed: () {
                Navigator.pop(sheet);
                _close(context, r);
              },
              child: const Text('Remove this route'),
            ),
        ],
      ),
    ),
  );

  Future<void> _close(BuildContext context, BusRoute r) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Remove ${r.theLabel}?'),
        content: const Text('Riders who booked it get their money back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Remove')),
        ],
      ),
    );
    if (sure == true) await app.closeRoute(r);
  }
}
