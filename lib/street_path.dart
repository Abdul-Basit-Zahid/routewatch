// A line along real streets, and how to move along it.
import 'dart:math';
import 'package:latlong2/latlong.dart';
import 'data.dart';
import 'planner.dart';
import 'roads.dart';

/// A way along streets, on foot or by bus.
class StreetPath {
  final List<LatLng> points;
  final List<(double, String)> turns; // for walking: metres from the start, and what to do there
  StreetPath(this.points, [this.turns = const []]);

  /// Metres from the start to each point.
  late final List<double> _at = () {
    var total = 0.0;
    return [0.0, for (var i = 1; i < points.length; i++) total += metresBetween(points[i - 1], points[i])];
  }();

  double get length => _at.last;

  static LatLng _partOf(LatLng a, LatLng b, double t) =>
      LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t);

  /// Where somebody is after [metres].
  LatLng pointAt(double metres) {
    for (var i = 1; i < points.length; i++) {
      if (metres <= _at[i]) {
        final span = _at[i] - _at[i - 1];
        final part = span <= 0 ? 1.0 : (metres - _at[i - 1]) / span;
        return _partOf(points[i - 1], points[i], part.clamp(0, 1));
      }
    }
    return points.last;
  }

  /// The part already done after [metres], and the part still ahead.
  List<LatLng> before(double metres) =>
      [for (var i = 0; i < points.length; i++) if (_at[i] < metres) points[i], pointAt(metres)];
  List<LatLng> after(double metres) =>
      [pointAt(metres), for (var i = 0; i < points.length; i++) if (_at[i] > metres) points[i]];

  /// Direction along the path at [metres], in radians clockwise from north.
  double headingAt(double metres) {
    // The part of the path being travelled. Two points at the same place have no direction, so skip those.
    var direction = 0.0;
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      if (a != b) direction = atan2((b.longitude - a.longitude) * cos(a.latitude * pi / 180), b.latitude - a.latitude);
      if (metres <= _at[i]) break;
    }
    return direction;
  }

  /// How far along the path somebody at [p] is, and how far off it.
  ({double walked, double off}) locate(LatLng p) {
    var best = (walked: 0.0, off: double.infinity);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final x = b.longitude - a.longitude, y = b.latitude - a.latitude;
      final size = x * x + y * y;
      final t = size == 0 ? 0.0 : (((p.longitude - a.longitude) * x + (p.latitude - a.latitude) * y) / size).clamp(0.0, 1.0);
      final off = metresBetween(p, _partOf(a, b, t));
      if (off < best.off) best = (walked: _at[i - 1] + t * (_at[i] - _at[i - 1]), off: off);
    }
    return best;
  }

  /// The next thing to do, for somebody who has walked [metres].
  String next(double metres) {
    for (final (at, what) in turns) {
      if (at > metres + 5) return 'In ${(at - metres).round()} m, $what';
    }
    return 'Walk on to the stop';
  }
}

final _between = <(Stop, Stop), StreetPath>{};

/// The road from one stop to the next. The way back uses the same road.
StreetPath roadBetween(Stop a, Stop b) => _between[(a, b)] ??= () {
      List<num>? road(Stop a, Stop b) => roads['${a.name} > ${b.name}'] ?? madeRoads['${a.name} > ${b.name}'];
      final there = road(a, b), back = road(b, a);
      final numbers = there ?? back ?? const [];
      final points = [for (var i = 0; i < numbers.length; i += 2) LatLng(numbers[i].toDouble(), numbers[i + 1].toDouble())];
      return StreetPath([a.at, ...(there == null ? points.reversed : points), b.at]);
    }();

/// The road along all these stops, to draw on a map.
List<LatLng> roadAlong(List<Stop> stops) =>
    [for (var i = 1; i < stops.length; i++) ...roadBetween(stops[i - 1], stops[i]).points];
