// The route is listed stop by stop, in the order the bus visits them.
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/screens/bus_badge.dart';
import 'package:routewatch/screens/city_map.dart';
import 'package:routewatch/screens/stop_list.dart';
import 'package:routewatch/simulator.dart';
import 'package:routewatch/street_path.dart';
import '../helpers.dart';

void main() {
  test('knows which stop a bus reaches next', () {
    final sim = Simulator();
    final blue = routes[0], bus = sim.nextBuses(blue).first;
    expect(sim.nextStop(blue, bus), 0); // not at its first stop yet
    sim.tick(sim.arrival(blue, bus, 2) - sim.now);
    expect(sim.nextStop(blue, bus), 2);
    sim.tick(120);
    expect(sim.nextStop(blue, bus), isNull);
  });

  test('knows which way a bus is driving', () {
    final sim = Simulator();
    final blue = routes[0], back = allRoutes.firstWhere((r) => r.name == blue.name && r != blue);
    for (final (route, bus) in [(blue, sim.nextBuses(blue).first), (back, sim.nextBuses(back).first)]) {
      sim.now = sim.arrival(route, bus, 2) + 1.0;
      final heading = sim.heading(route, bus), before = sim.position(route, bus)!;
      sim.now += 0.02; // about one second later it is a few metres further, in that direction
      final after = sim.position(route, bus)!;
      final moved = StreetPath([before, after]).headingAt(0);
      expect(cos(heading - moved), greaterThan(0.7), reason: route.name);
    }
  });

  testWidgets('lists the stops in order, with where to get on and off', (tester) async {
    final sim = Simulator();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StopList(sim, routes[0], 2, on: 1, off: 5))));
    var above = -1.0;
    for (final stop in routes[0].stops) {
      final y = tester.getTopLeft(find.text(stop.name)).dy;
      expect(y, greaterThan(above));
      above = y;
    }
    expect(find.textContaining('Get on here'), findsOneWidget);
    expect(find.textContaining('Get off here'), findsOneWidget);
  });

  testWidgets('tapping a bus on the map screen shows its stops', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RouteWatchApp(newApp(role: Role.rider)));
    final row = find.text('Orange bus').first;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.textContaining('Orange bus to '), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Rawal Chowk'), 100, scrollable: find.byType(Scrollable).last);
    expect(find.text('Rawal Chowk'), findsOneWidget);
  });

  testWidgets('tapping a bus on the map says where it is headed', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn());
    await tester.pumpWidget(RouteWatchApp(app));
    await tester.pumpAndSettle();

    // A bus that no other marker or card covers.
    await tester.tap(find.descendant(of: find.byType(CityMap), matching: find.byType(BusBadge)).hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.textContaining('seats free'), findsOneWidget);
  });
}
