import 'dart:math';
import 'package:flutter/material.dart';
import '../data.dart';
import '../main.dart';
import '../planner.dart';
import '../theme.dart';
import '../trip.dart';
import '../widgets.dart';
import 'booking_panel.dart';
import 'checkout_screen.dart';
import 'guide_screen.dart';
import 'ride_map.dart';
import 'stop_list.dart';

class TripScreen extends StatelessWidget {
  final AppModel app;
  final VoidCallback onAsk;
  const TripScreen(this.app, {super.key, required this.onAsk});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([app.sim, app.trip, app.accounts]),
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: Text('My trip  ·  ${clock(app.sim.now)}')),
          body: app.trip.option == null
              ? EmptyState(
                  const Art('empty_trip.png', size: 200, fallback: Logo(size: 80)),
                  'No trip yet',
                  'Ask for one, and RouteWatch watches the bus for you.',
                  action: FilledButton(onPressed: onAsk, child: const Text('Plan a trip')),
                )
              : _trip(context),
        ),
      );

  Widget _trip(BuildContext context) {
    final trip = app.trip;
    final o = trip.option!;
    final cameFrom = trip.first!.from;
    return ListView(padding: const EdgeInsets.all(16), children: [
      RideMap(app, (o.route, o.bus), o.ride,
          key: ValueKey('${o.from.name} ${o.to.name}'), following: trip.state is Onboard),
      _summary(o),
      if (trip.warning != null) _warning(),
      if (trip.state is! Arrived)
        Card(child: Padding(padding: const EdgeInsets.all(14), child: BookingPanel(app, o))),
      if ((trip.state is Planned || trip.state is Waiting) && o.walk > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.icon(
            onPressed: () => openGuide(context, app, o.from, route: o.route),
            icon: const Icon(Icons.directions_walk),
            label: Text('Take me to ${o.from.name}'),
          ),
        ),
      if (trip.state is Arrived && o.spot != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.icon(
            onPressed: () => openGuide(context, app, o.goal, from: o.to.at),
            icon: const Icon(Icons.directions_walk),
            label: Text('Walk to ${o.goal.name}'),
          ),
        ),
      if (trip.state is Arrived)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.icon(
            onPressed: () {
              trip.end();
              app.startAt(o.goal); // the rider is there now
              onAsk();
              app.goTo(cameFrom);
            },
            icon: const Icon(Icons.u_turn_left),
            label: const Text('Plan the way back'),
          ),
        ),
      for (final ride in o.rides.skip(1))
        _later(Icons.sync_alt, 'Change to ${ride.route.label}', '${clock(ride.board)} from ${ride.from.name}'),
      if (o.goal is Spot && trip.state is! Arrived)
        _later(Icons.directions_walk, 'Walk to ${o.goal.name}', 'There at ${clock(o.arrive)}'),
      if (trip.state is! Arrived)
        Card(
          child: app.canAutopilot
              ? SwitchListTile(
                  title: const Text('Autopilot'),
                  subtitle: const Text('Switches buses for you'),
                  value: trip.autopilot,
                  onChanged: trip.setAutopilot,
                )
              : ListTile(
                  title: const Text('Autopilot'),
                  subtitle: const Text('Premium'),
                  trailing: const Icon(Icons.lock_outline),
                  onTap: () => openCheckout(context, app),
                ),
        ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: StopList(app.sim, o.route, o.bus, on: o.fromStop, off: o.toStop),
        ),
      ),
      TextButton(
        onPressed: app.endTrip,
        style: TextButton.styleFrom(foregroundColor: bad),
        child: const Text('End trip'),
      ),
    ]);
  }

  /// What to do next, in big letters, and how far along the rider is.
  Widget _summary(TripOption o) {
    final done = ((app.sim.now - o.leave) / max(1, o.arrive - o.leave)).clamp(0.0, 1.0);
    final icon = switch (app.trip.state) {
      Planned() => Icons.schedule,
      Waiting() => Icons.directions_walk,
      Onboard() => Icons.directions_bus,
      _ => Icons.flag,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, size: 34),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_headline(), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                Text('${o.route.label}: ${o.from.name} → ${o.to.name}', style: const TextStyle(color: muted)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
                value: app.trip.state is Arrived ? 1 : done, minHeight: 8, backgroundColor: canvas),
          ),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(clock(o.leave), style: const TextStyle(color: muted, fontSize: 12)),
            Text(clock(o.arrive), style: const TextStyle(color: muted, fontSize: 12)),
          ]),
        ]),
      ),
    );
  }

  Widget _later(IconData icon, String title, String detail) =>
      Card(child: ListTile(leading: Icon(icon, color: ink), title: Text(title), subtitle: Text(detail)));

  String _headline() {
    final o = app.trip.option!;
    int minutesUntil(int time) => max(0, (time - app.sim.now).ceil());
    if (app.sim.isStopped(o.route) && app.trip.state is! Arrived) return '${o.route.label} has stopped';
    return switch (app.trip.state) {
      Planned() => 'Leave in ${minutesUntil(o.leave)} min',
      Waiting() => '${o.route.van ? 'Van' : 'Bus'} arrives in ${minutesUntil(o.board)} min',
      Onboard() => '${minutesUntil(o.off)} min to ${o.to.name}',
      _ => o.spot == null ? 'You have arrived' : 'Walk ${o.walkOn} min to ${o.goal.name}',
    };
  }

  Widget _warning() {
    final trip = app.trip;
    final better = trip.suggestion;
    // "the Blue bus is late, take the Blue bus" needs saying which one.
    final name = better == null || better.route != trip.option!.route
        ? better?.route.label
        : '${better.board < trip.option!.board ? 'earlier' : 'later'} ${better.route.label}';
    final color = trip.acted ? good : bad;
    return Card(
      color: trip.acted ? const Color(0xFFE6F4EC) : const Color(0xFFFDECEA),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(trip.acted ? Icons.auto_awesome : Icons.warning_amber_rounded, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(trip.warning!, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          ]),
          if (better != null) ...[
            const SizedBox(height: 8),
            Text('${capital(name!)} at ${clock(better.board)} from ${better.from.name} gets you there at ${clock(better.arrive)}.'),
            const SizedBox(height: 10),
            FilledButton(onPressed: trip.switchBus, child: Text('Switch to $name')),
          ],
          TextButton(onPressed: trip.keep, child: Text(better == null ? 'OK' : 'Keep ${trip.option!.route.label}')),
        ]),
      ),
    );
  }
}
