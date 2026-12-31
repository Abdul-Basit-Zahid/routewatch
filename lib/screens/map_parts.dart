// Small things on the 3D map: the rider, pins, dots and name tags.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:maplibre/maplibre.dart' show Marker;
import '../data.dart';
import '../planner.dart';
import '../simulator.dart';
import '../street_path.dart';
import '../theme.dart';
import 'bus_badge.dart';
import 'city_map.dart';

/// The part of the route the rider travels, as a thick blue line.
MapLine ridePath(TripOption o) => MapLine(roadAlong(o.ride), way, width: 9);

/// The rider. With a known [heading] an arrow and a soft beam show which way they face.
class UserPointer extends StatelessWidget {
  final double? heading; // radians clockwise from north
  const UserPointer({super.key, this.heading});

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _UserPointerPainter(heading == null ? null : onScreen(context, heading!)),
        child: const SizedBox.expand(),
      );
}

final _shadow = Paint()
  ..color = Colors.black26
  ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);

class _UserPointerPainter extends CustomPainter {
  final double? heading; // on the screen
  const _UserPointerPainter(this.heading);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    final dot = radius * 0.34;
    canvas.translate(size.width / 2, size.height / 2); // draw around the middle
    canvas.rotate(heading ?? 0);

    if (heading != null) {
      const wide = math.pi / 2.6; // about 70 degrees
      final beam = Rect.fromCircle(center: Offset.zero, radius: radius);
      final fade = RadialGradient(colors: [way.withValues(alpha: 0.45), way.withValues(alpha: 0)]);
      canvas.drawArc(beam, -math.pi / 2 - wide / 2, wide, true, Paint()..shader = fade.createShader(beam));
    }
    canvas.drawCircle(Offset.zero, dot + 3, _shadow);
    canvas.drawCircle(Offset.zero, dot + 2.5, Paint()..color = Colors.white);
    canvas.drawCircle(Offset.zero, dot, Paint()..color = way);
    if (heading == null) {
      canvas.drawCircle(Offset.zero, dot * 0.44, Paint()..color = Colors.white);
    } else {
      final arrow = [Offset(0, -dot * 0.66), Offset(dot * 0.52, dot * 0.42), Offset(0, dot * 0.16), Offset(-dot * 0.52, dot * 0.42)];
      canvas.drawPath(Path()..addPolygon(arrow, true), Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_UserPointerPainter old) => old.heading != heading;
}

/// A round white pin with a yellow ring.
Widget pin(IconData icon) => Container(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: yellow, width: 3),
      ),
      child: Icon(icon, size: 16, color: ink),
    );

/// A dot for a stop or a person.
Widget mapDot(Color fill, Color edge) => Container(
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(width: 3, color: edge)),
    );

/// A small name tag on the map.
Widget mapLabel(String words) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Text(
        words,
        maxLines: 1,
        textScaler: TextScaler.noScaling, // map labels stay map-sized
        style: const TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );

/// Where a bus is, also while it still waits at its first stop. Null once it has finished.
LatLng? whereIs(Simulator sim, BusTrip trip, [double ahead = 0]) =>
    sim.position(trip.$1, trip.$2, ahead) ??
    (sim.arrival(trip.$1, trip.$2, 0) > sim.now + ahead ? trip.$1.stops.first.at : null);

/// The bus the rider is looking for, ringed and named so that it cannot be missed. [stop] is where they get on.
List<Marker> yourBus(Simulator sim, BusTrip trip, int stop, {bool own = true, double ahead = 0}) {
  final (route, bus) = trip;
  final at = whereIs(sim, trip, ahead);
  if (at == null) return const [];
  final name = own ? 'Your ${route.kind}' : route.label;
  final minutes = (sim.arrival(route, bus, stop) - sim.now - ahead).round();
  final leaves = sim.arrival(route, bus, 0);
  final words = sim.isStopped(route)
      ? '$name has stopped'
      : leaves > sim.now + ahead // it stands at its first stop until then
      ? '$name · leaves ${clock(leaves)}'
      : minutes < 0 ? name : minutes == 0 ? '$name · here now' : '$name · $minutes min';
  return [
    mark(
      at,
      52,
      52,
      IgnorePointer(
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: const BoxDecoration(
              color: yellow, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 6)]),
          child: BusBadge(route),
        ),
      ),
    ),
    mark(at, 180, 52, IgnorePointer(child: Column(children: [mapLabel(words)])), anchor: Alignment.bottomCenter),
  ];
}
