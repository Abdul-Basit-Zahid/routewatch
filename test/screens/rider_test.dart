// The everyday things a rider tries.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:routewatch/trip_agent.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import '../helpers.dart';

void main() {
  setUpAll(useCityPlaces);
  const atComsats = LatLng(33.6520, 73.1560);
  AppModel riderApp() => newApp(role: Role.rider);

  test('every stop can be asked for', () {
    for (final stop in allStops) {
      expect(Goal.read('take me to ${stop.name}').destination, stop.name);
    }
  });

  test('"take me home" works from somewhere else', () async {
    final app = riderApp()..movePhone(atComsats);
    final plan = await app.agent.plan('take me home');
    expect(plan.option!.to.name, 'G-9 Markaz');
    expect((await riderApp().agent.plan('take me home')).message, 'You are already at home.');
  });

  test('other buses are offered too', () async {
    final plan = await riderApp().agent.plan('COMSATS University by 9');
    expect(plan.others, hasLength(2));
    expect(plan.others.first.route.van, isTrue); // a van beside the bus
    expect(plan.others.any((o) => o.sameBus(plan.option!)), isFalse);
  });

  test('the rider is told when to leave, get on, get off and that they arrived', () async {
    final app = riderApp();
    app.trip.start(await app.agent.plan('COMSATS University by 9'), 'COMSATS University by 9');
    final o = app.trip.option!;
    expect(app.trip.prompt, isNull);
    app.sim.tick(o.leave - app.sim.now);
    expect(app.trip.prompt, startsWith('Time to leave'));
    app.sim.tick(o.board - app.sim.now);
    expect(app.trip.prompt, startsWith('Get on the Blue bus'));
    app.sim.tick(o.arrive - 2 - app.sim.now);
    expect(app.trip.prompt, startsWith('Get off soon'));
    app.sim.tick(2);
    expect(app.trip.prompt, 'You have arrived at COMSATS University.');
  });

  Future<void> phone(WidgetTester tester, AppModel app) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RouteWatchApp(app));
  }

  testWidgets('the map shows the way to the stop only until the rider is on board', (tester) async {
    final app = riderApp();
    app.trip.start(await app.agent.plan('COMSATS University by 9'), 'COMSATS University by 9');
    await phone(tester, app);
    expect(find.text('Take me to G-9 Markaz'), findsOneWidget);
    app.sim.tick(app.trip.option!.board + 1 - app.sim.now);
    await tester.pumpAndSettle();
    expect(find.text('Take me to G-9 Markaz'), findsNothing);
  });

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('a place can be picked without typing', (tester) async {
    await phone(tester, riderApp());
    await tap(tester, find.text('Where to?'));
    await tap(tester, find.text('H-8').last);
    expect(find.textContaining('To H-8: take the Blue bus'), findsOneWidget);
    expect(find.textContaining('Or Van'), findsOneWidget);
  });

  testWidgets('after arriving, the way back can be planned', (tester) async {
    final app = riderApp();
    await phone(tester, app);
    await tap(tester, find.byTooltip('Ask'));
    await tap(tester, find.text('Get me to university by 9:00'));
    await tap(tester, find.text('COMSATS University'));
    await tap(tester, find.text('Start trip'));
    app.sim.tick(60);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Plan the way back'));
    expect(app.chosen.value!.name, 'COMSATS University');
    expect(find.textContaining('To G-9 Markaz: take the'), findsOneWidget);
  });

  testWidgets('any typed place is found, however it is written', (tester) async {
    await phone(tester, riderApp());
    await tap(tester, find.text('Where to?'));
    for (final (query, expected) in [
      ('I8', 'I-8 Markaz'),
      ('i 8/3', 'I-8/3'),
      ('nust', 'NUST (H-12)'),
      ('quaid', 'Quaid-e-Azam University'),
      ('faisal masjid', 'Faisal Mosque'),
      ('centarus', 'Centaurus / F-8'), // a typing mistake
    ]) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(find.text(expected), findsWidgets, reason: query);
    }
  });

  testWidgets('any place on the map can be tapped to go there', (tester) async {
    final app = riderApp();
    await phone(tester, app);
    await tester.tapAt(const Offset(30, 300));
    await tester.pumpAndSettle();
    expect(find.textContaining('Closest stop:'), findsOneWidget);
    await tap(tester, find.text('Go here'));
    await tester.pumpAndSettle();
    final o = app.planned.value!;
    expect(o.goal, isA<Spot>());
    expect(o.goal.name, startsWith('Near '));
    expect(find.textContaining('To ${o.goal.name}: take'), findsOneWidget);
    // The answer can be followed, booked ride by ride, and saved.
    await tap(tester, find.byTooltip('Save this commute'));
    expect(app.accounts.current!.commutes.last.place, o.goal);
    await tap(tester, find.text('Start trip'));
    app.sim.tick(o.arrive - app.sim.now + 60);
    await tester.pumpAndSettle();
    expect(find.text('Walk to ${o.goal.name}'), findsWidgets);
  });

  testWidgets('trips can start from any place on the map', (tester) async {
    final app = riderApp();
    await phone(tester, app);
    await tester.tapAt(const Offset(60, 430));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Start from here'));
    expect(app.chosen.value, isA<Spot>());
    expect(app.start, app.chosen.value!.at);
  });
}
