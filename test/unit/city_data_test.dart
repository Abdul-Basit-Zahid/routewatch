// The sample city: its lines, stops and past delays, and the words riders use for them.
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/street_path.dart';
import 'package:routewatch/trip_agent.dart';

void main() {
  test('8 bus lines and 4 van lines run in both directions between 45 stops with addresses', () {
    expect((routes.length, allRoutes.length, allStops.length), (12, 24, 45));
    expect(allStops.where((s) => s.address.isEmpty), isEmpty);
    for (final r in routes) {
      expect(r.legs, hasLength(r.stops.length - 1), reason: r.name);
    }
  });

  test('every line follows a real road from stop to stop', () {
    for (final r in allRoutes) {
      for (var i = 1; i < r.stops.length; i++) {
        final a = r.stops[i - 1], b = r.stops[i], road = roadBetween(a, b);
        final reason = '${a.name} > ${b.name}', straight = metresBetween(a.at, b.at);
        expect(road.points.length, greaterThan(5), reason: reason);
        expect((road.points.first, road.points.last), (a.at, b.at), reason: reason);
        expect(road.length, inInclusiveRange(straight, straight * 2.5 + 300), reason: reason);
      }
    }
  });

  test('every stop and deadline is understood', () {
    for (final stop in allStops) {
      expect(Goal.read('take me to ${stop.name}').destination, stop.name);
      expect(Goal.read('take me to ${stop.name.toLowerCase()}').destination, stop.name);
      expect(Goal.read('take me to ${stop.name.toUpperCase()}').destination, stop.name);
    }

    expect(Goal.read('COMSATS University quarter to 25', now: 480).arriveBy, isNull);
    expect(Goal.read('COMSATS University by 12:00 pm', now: 480).arriveBy, 12 * 60);
    expect(Goal.read('COMSATS University by 12:00 am', now: 480).arriveBy, 24 * 60); // the coming midnight
    expect(Goal.read('COMSATS University by 9:75', now: 480).arriveBy, isNull);
    expect(Goal.read('COMSATS University in 0 min', now: 480).arriveBy, 480);

    expect(Goal.read('take me to COMSATS, not Blue Area').avoid, isEmpty);
    expect(Goal.read('take me to Blue Area, not Blue').avoid, {'Blue'});
  });
}
