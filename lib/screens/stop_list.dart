// A bus's route drawn as a line of stops, in the order the bus visits them.
import 'package:flutter/material.dart';
import '../data.dart';
import '../simulator.dart';
import '../theme.dart';
import 'bus_badge.dart';

class StopList extends StatelessWidget {
  final Simulator sim;
  final BusRoute route;
  final int bus;
  final int? on, off; // where the rider gets on and off

  const StopList(this.sim, this.route, this.bus, {super.key, this.on, this.off});

  @override
  Widget build(BuildContext context) {
    final next = sim.nextStop(route, bus);
    return Column(children: [for (var i = 0; i < route.stops.length; i++) _stop(i, next)]);
  }

  Widget _stop(int i, int? next) {
    final passed = next == null || i < next;
    final color = passed ? Colors.grey : route.color;
    final mine = i == on || i == off;
    final note = [
      if (i == on) 'Get on here',
      if (i == off) 'Get off here',
      if (i == next) sim.isStopped(route) ? 'Stopped before this stop' : 'Reaches here next',
    ].join(' · ');
    Widget line(bool hidden) => Expanded(child: Container(width: 4, color: hidden ? Colors.transparent : color));

    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 28,
          child: Column(children: [
            line(i == 0),
            if (i == next)
              SizedBox(width: 26, height: 26, child: BusBadge(route))
            else
              Icon(mine ? Icons.radio_button_checked : Icons.circle_outlined, size: 18, color: color),
            line(i == route.stops.length - 1),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                route.stops[i].name,
                style: TextStyle(
                  fontWeight: mine ? FontWeight.bold : FontWeight.normal,
                  color: passed ? Colors.grey : null,
                ),
              ),
              if (note.isNotEmpty) Text(note, style: TextStyle(fontSize: 12, color: color)),
            ]),
          ),
        ),
        Center(child: Text(clock(sim.arrival(route, bus, i)), style: TextStyle(color: passed ? Colors.grey : null))),
      ]),
    );
  }
}
