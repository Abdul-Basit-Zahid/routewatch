import 'package:flutter/material.dart';
import '../data.dart';
import '../main.dart';
import '../simulator.dart';
import '../widgets.dart';
import 'bus_badge.dart';

/// Minutes until the next bus of route [r] at [stop], in words.
String eta(Simulator sim, BusRoute r, int stop, {int? of}) {
  if (sim.isStopped(r)) return 'stopped';
  final bus = of ?? sim.nextBuses(r, count: 1, stop: stop).first;
  final wait = (sim.arrival(r, bus, stop) - sim.now).round();
  return '${wait <= 0 ? 'Now' : '$wait min'}${sim.delayOf(r, bus) > 0 ? ' (late)' : ''}';
}

/// The next buses leaving a stop, like the board at a station.
Future<void> showStopSheet(BuildContext context, AppModel app, Stop stop, {required VoidCallback onGo}) =>
    showSheet<void>(
      context,
      (sheet) {
        void close(VoidCallback then) {
          Navigator.pop(sheet);
          then();
        }

        return ListenableBuilder(
          listenable: app.sim,
          builder: (_, _) => ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Text(stop.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final r in allRoutes)
              if (r.stops.indexOf(stop) case final i when i >= 0 && i < r.stops.length - 1) _row(app.sim, r, i),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => close(onGo), child: const Text('Go here')),
            TextButton(onPressed: () => close(() => app.startAt(stop)), child: const Text('Start from here')),
          ]),
        );
      },
    );

Widget _row(Simulator sim, BusRoute r, int stop) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(width: 30, height: 30, child: BusBadge(r)),
        const SizedBox(width: 12),
        Expanded(child: Text('${r.label} to ${r.stops.last.name}')),
        Text(eta(sim, r, stop), style: const TextStyle(fontWeight: FontWeight.bold)),
      ]),
    );
