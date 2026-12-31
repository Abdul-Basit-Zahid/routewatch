// Guiding the rider on foot to the bus stop.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/screens/guide_screen.dart';
import 'package:routewatch/screens/map_parts.dart';
import 'package:routewatch/screens/city_map.dart';
import 'package:routewatch/street_path.dart';
import '../helpers.dart';

void main() {
  // East 0.001 degrees, then north 0.001 degrees: about 93 m and 111 m.
  final walk = StreetPath(
      const [LatLng(33.686, 73.035), LatLng(33.686, 73.036), LatLng(33.687, 73.036)], [(93.0, 'turn left')]);

  test('the path knows how far along somebody is', () {
    expect(walk.length, closeTo(204, 3));
    expect(walk.locate(const LatLng(33.686, 73.0355)).walked, closeTo(46, 2));
    expect(walk.locate(const LatLng(33.6865, 73.036)).walked, closeTo(149, 3));
    expect(walk.locate(const LatLng(33.6865, 73.037)).off, greaterThan(80));
    expect(walk.pointAt(0), walk.points.first);
    expect(walk.pointAt(1000), walk.points.last);
  });

  test('the next turn is told with its distance', () {
    expect(walk.next(13), 'In 80 m, turn left');
    expect(walk.next(120), 'Walk on to the stop');
  });

  testWidgets('the rider is guided to the stop and told on arriving', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn());
    await tester.pumpWidget(RouteWatchApp(app));

    // Pick the Blue bus in the list, then ask to be taken to its stop.
    await tester.ensureVisible(find.text('Blue bus').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blue bus').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Walk to G-9 Markaz'), findsOneWidget);
    await tester.tap(find.textContaining('Walk to G-9 Markaz'));
    await tester.pumpAndSettle();
    expect(find.text('Your bus stop: G-9 Markaz'), findsOneWidget);

    await tester.tap(find.text('Start'));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('You are there'), findsOneWidget);
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 250)); // the demo goes on until the bus is at the stop
    }
    expect(find.textContaining('you can catch: here now'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  });

  testWidgets('with GPS the guide follows the phone', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn())..movePhone(home);
    await tester.pumpWidget(RouteWatchApp(app));

    await tester.ensureVisible(find.text('Blue bus').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blue bus').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Walk to G-9 Markaz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.textContaining('demo walk'), findsNothing);
    expect(find.text('You are there'), findsNothing);
    app.movePhone(allStops.firstWhere((s) => s.name == 'G-9 Markaz').at); // the rider arrives
    await tester.pumpAndSettle();
    expect(find.text('You are there'), findsOneWidget);
  });

  test('pointAt interpolates sub-meter segments smoothly and headingAt gives bearing', () {
    // Sub-meter segment: ~0.4m north, plus a duplicate point (0m span).
    const a = LatLng(33.686000, 73.035000);
    const b = LatLng(33.686004, 73.035000); // ~0.44m north
    final shortWalk = StreetPath([a, a, b]);
    expect(shortWalk.length, closeTo(0.44, 0.05));
    final mid = shortWalk.pointAt(shortWalk.length / 2);
    expect(mid.latitude, closeTo(33.686002, 0.0000005));
    expect(shortWalk.headingAt(0.1), closeTo(0.0, 0.05)); // north

    // Multi-segment walk: east (~pi/2) then north (~0).
    expect(walk.headingAt(30), closeTo(1.57, 0.05));
    expect(walk.headingAt(120), closeTo(0.0, 0.05));
    expect(walk.headingAt(1000), closeTo(0.0, 0.05));
    expect(StreetPath([a]).headingAt(0), 0.0);
  });

  testWidgets('the guide follows the rider, shows progress and can be re-centred',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);

    final stop = allStops.firstWhere((s) => s.name == 'G-9 Markaz');
    final app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn())
      ..movePhone(home)
      ..turnPhone(0.8);

    await tester.pumpWidget(MaterialApp(home: GuideScreen(app, stop, route: routes[0])));
    await tester.pumpAndSettle();

    // UserPointer renders with CustomPaint.
    expect(find.byType(UserPointer), findsOneWidget);
    expect(find.descendant(of: find.byType(UserPointer), matching: find.byType(CustomPaint)), findsOneWidget);
    expect(tester.widget<UserPointer>(find.byType(UserPointer)).heading, closeTo(0.8, 0.001));

    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();

    final initialDistanceText = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((s) => s.contains('  ·  '));
    final initialProgress = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value!;

    // Move halfway toward G-9 Markaz.
    final mid = LatLng((home.latitude + stop.at.latitude) / 2, (home.longitude + stop.at.longitude) / 2);
    app.movePhone(mid);
    await tester.pumpAndSettle();

    expect(tester.widget<CityMap>(find.byType(CityMap)).lines.length, 3); // the bus's way, walked and still to walk
    final midProgress = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value!;
    expect(midProgress, greaterThan(initialProgress));
    expect(midProgress, lessThan(1.0));
    final midDistanceText = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((s) => s.contains('  ·  '));
    expect(midDistanceText, isNot(initialDistanceText));

    // Pan the map -> Re-center button appears -> tap Re-center -> disappears.
    await tester.drag(find.byType(CityMap), const Offset(120, 120));
    await tester.pumpAndSettle();
    expect(find.text('Re-center'), findsOneWidget);

    await tester.tap(find.text('Re-center'));
    await tester.pumpAndSettle();
    expect(find.text('Re-center'), findsNothing);
  });

  test('very short walks have a position and a direction everywhere', () {
    const p = LatLng(33.6867, 73.0340);
    final zeroWalk = StreetPath([p, p]);
    expect(zeroWalk.length, 0);
    expect(zeroWalk.pointAt(0), p);
    expect(zeroWalk.headingAt(0), 0);

    final p1 = const LatLng(33.686700, 73.034000);
    final p2 = const LatLng(33.686702, 73.034000);
    final p3 = const LatLng(33.686702, 73.034000);
    final p4 = const LatLng(33.686702, 73.035000);
    final subMeter = StreetPath([p1, p2, p3, p4]);
    for (var d = 0.0; d <= subMeter.length; d += subMeter.length / 20) {
      expect(subMeter.pointAt(d).latitude.isNaN, isFalse);
      expect(subMeter.headingAt(d).isNaN, isFalse);
    }
    expect(subMeter.headingAt(0.1), closeTo(0, 0.05));
    expect(subMeter.headingAt(subMeter.length * 0.8), closeTo(pi / 2, 0.05));
  });

  testWidgets('opening the guide at the stop itself says you have arrived', (tester) async {
    final stop = allStops.first;
    final app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn())..movePhone(stop.at);

    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => openGuide(ctx, app, stop),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(find.text('Arrived'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving the guide while the position is still changing is safe', (tester) async {
    final app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn())..movePhone(home);
    final g9 = allStops.firstWhere((s) => s.name == 'G-9 Markaz');
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => openGuide(ctx, app, g9),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 50));

    for (var i = 1; i <= 25; i++) {
      final t = i / 50.0;
      app.movePhone(LatLng(
        home.latitude + (g9.at.latitude - home.latitude) * t,
        home.longitude + (g9.at.longitude - home.longitude) * t,
      ));
      app.turnPhone(i * 0.1);
      await tester.pump(const Duration(milliseconds: 16));
    }

    Navigator.of(tester.element(find.byType(GuideScreen))).pop();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
