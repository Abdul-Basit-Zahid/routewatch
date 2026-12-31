import 'package:flutter/material.dart';
import '../data.dart';
import '../main.dart';
import '../planner.dart';
import '../simulator.dart';
import '../theme.dart';
import '../widgets.dart';
import 'booking_panel.dart';
import 'bus_badge.dart';
import 'guide_screen.dart';
import 'stop_list.dart';

/// One bus or van: where it is going, a way to book it, and its whole route.
Future<void> showBusSheet(BuildContext context, AppModel app, BusTrip bus) {
  final (route, number) = bus;
  return showSheet<void>(
    context,
    maxHeight: 0.5, // the map above keeps showing the route
    (sheet) => ListenableBuilder(
      listenable: Listenable.merge([app.sim, app.bookings]),
      builder: (_, _) {
        final place = boardingPlace(app, route);
        return ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SizedBox(width: 44, height: 44, child: BusBadge(route)),
            title: Text('${route.label} to ${route.stops.last.name}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            subtitle: Text('${_heading(app.sim, bus)} · ${plural(app.bookings.remainingSeats(route, number), 'seat')} free'),
          ),
          if (place != null) ..._board(context, sheet, app, bus, place),
          const SizedBox(height: 12),
          StopList(app.sim, route, number, on: place?.stop),
        ]);
      },
    ),
  );
}

/// Where the rider would get on a bus of route [r], and how far away that is.
({int stop, int walk})? boardingPlace(AppModel app, BusRoute r) => boarding(r, r.stops.length - 1, app.agent.from, app.agent.walks);

List<Widget> _board(
    BuildContext context, BuildContext sheet, AppModel app, BusTrip bus, ({int stop, int walk}) place) {
  final (route, number) = bus;
  final stop = route.stops[place.stop];
  final trip = TripOption(route, number, place.stop, route.stops.length - 1, place.walk, 0, 0).refresh(app.sim);
  if (trip.board < app.sim.now) return [Text('It has passed ${stop.name}.', style: const TextStyle(color: muted))];
  return [
    BookingPanel(app, trip),
    TextButton(
      onPressed: () {
        Navigator.pop(sheet);
        openGuide(context, app, stop, route: route);
      },
      child: Text('Walk to ${stop.name} · ${place.walk} min'),
    ),
  ];
}

/// Where a bus is headed next.
String _heading(Simulator sim, BusTrip bus) {
  final (route, number) = bus;
  final next = sim.nextStop(route, number);
  if (next == null) return 'Finished its trip';
  if (sim.isStopped(route)) return 'Stopped before ${route.stops[next].name}';
  final wait = (sim.arrival(route, number, next) - sim.now).round();
  return '${route.stops[next].name} ${wait <= 0 ? 'now' : 'in $wait min'}';
}
