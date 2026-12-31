// The rider's position, the destination and the path on the map.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/planner.dart';
import '../helpers.dart';

void main() {
  setUpAll(useCityPlaces);
  const nearH8 = LatLng(33.6810, 73.0590); // a short walk from the H-8 stop
  const lahore = LatLng(31.5204, 74.3587);

  AppModel newApp() => AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn());

  test('a trip starts from where the phone is', () async {
    final app = newApp()..movePhone(nearH8);
    final plan = await app.agent.plan('COMSATS University by 9');
    expect(plan.option!.from.name, 'H-8');
    expect(plan.option!.walk, lessThan(4));
    expect(app.you, nearH8);
  });

  test('the planned walk is long enough for real streets', () async {
    final app = newApp()..movePhone(const LatLng(33.6950, 73.0590)); // 1.4 km from H-8 in a straight line
    final h8 = routes[0].stops.firstWhere((s) => s.name == 'H-8').at;
    final walk = boarding(routes[0], routes[0].stops.length - 1, app.agent.from)!.walk;
    expect(walk * walkSpeed, greaterThanOrEqualTo(1.4 * metresBetween(app.you, h8)));
  });

  test('a phone far from every bus falls back to the demo home', () async {
    final app = newApp()..movePhone(lahore);
    final plan = await app.agent.plan('COMSATS University by 9');
    expect(plan.option!.from.name, 'G-9 Markaz');
    expect(app.you, home);
  });

  test('being there already is said plainly', () async {
    final app = newApp()..movePhone(allStops.firstWhere((s) => s.name == 'Blue Area').at);
    final plan = await app.agent.plan('take me to Blue Area');
    expect(plan.message, 'You are already at Blue Area.');
  });

  test('the demo rider walks, rides and arrives', () async {
    final app = newApp();
    app.trip.start(await app.agent.plan('COMSATS University by 9'), 'COMSATS University by 9');
    final o = app.trip.option!;
    expect(app.you, home);
    app.sim.tick(o.board - app.sim.now + 5); // on the bus
    expect(app.you, app.sim.position(o.route, o.bus));
    app.sim.tick(60);
    expect(app.you, o.to.at);
  });

  testWidgets('the map shows you, the destination and where to board', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final app = newApp();
    await tester.pumpWidget(RouteWatchApp(app));
    expect(find.text('Where to?'), findsOneWidget);

    Future<void> tapTab(String name) async {
      await tester.tap(find.byTooltip(name));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> tap(String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    await tapTab('Ask');
    await tap('Get me to university by 9:00');
    await tap('COMSATS University');
    await tester.tap(find.byTooltip('Show on map'));
    await tester.pumpAndSettle();
    expect(find.text('To COMSATS University'), findsOneWidget);
    expect(find.text('COMSATS University'), findsOneWidget); // the pin's label
    expect(find.text('Board here'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
  });
}
