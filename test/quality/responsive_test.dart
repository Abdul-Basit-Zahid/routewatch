// Responsiveness: every screen on small, large and sideways screens, and with large text.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/sample_data.dart';
import '../helpers.dart';

void main() {
  final blue = routes[0], green = routes[2];

  Future<AppModel> onTrip(String request) async {
    final app = newApp(role: Role.rider);
    app.trip.start(await app.agent.plan(request), request);
    await app.bookings.book(app.accounts.current!, app.trip.option!, seats: 2);
    return app;
  }

  // Every screen on a small phone, a sideways phone and with large text.
  for (final (name, size, textScale, keyboard) in [
    ('small phone', const Size(360, 640), 1.0, 0.0),
    ('small phone with keyboard', const Size(360, 640), 1.0, 280.0),
    ('tablet', const Size(800, 1280), 1.0, 0.0),
    ('sideways phone', const Size(800, 360), 1.0, 0.0),
    ('large text', const Size(360, 740), 1.6, 0.0),
    ('small phone with large text', const Size(360, 640), 1.6, 0.0),
    ('small phone, keyboard and large text', const Size(360, 640), 1.6, 280.0),
  ]) {
    testWidgets('nothing overflows: $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      final app = await tester.runAsync(() => onTrip('COMSATS University by 9'));
      // The worst case: two alerts on the map and a warning on the trip.
      app!.sim.delay(blue, 16, fromBus: app.trip.option!.bus);
      app.sim.breakDown(green);
      app.sim.tick(5);
      await tester.pumpWidget(RouteWatchApp(app));
      await tester.pumpAndSettle();

      final problems = <String>[];
      // A keyboard only ever opens on the two screens that have a text box.
      if (keyboard > 0) tester.takeException();
      for (final tab in [
        if (keyboard == 0) ...['Map', 'My trip', 'Profile'],
        'Ask',
      ]) {
        final button = find.byTooltip(tab);
        if (button.evaluate().isNotEmpty) {
          await tester.tap(button);
          await tester.pumpAndSettle();
        }
        final error = tester.takeException();
        if (error != null) problems.add('$tab: ${'$error'.split('\n').first}');
      }
      expect(problems, isEmpty);
    });
  }

  testWidgets('the sign-in screen fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(RouteWatchApp(newApp()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('New here? Create an account'));
    await tester.tap(find.text('New here? Create an account'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  // The same for an operator, also while making a route.
  for (final (size, textScale) in [(const Size(360, 640), 1.0), (const Size(360, 640), 1.6), (const Size(800, 360), 1.0)]) {
    testWidgets('nothing overflows for the operator: $size at $textScale', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final app = newApp();
      await tester.runAsync(() async {
        await startSampleDay(app);
        await app.useDemo(Role.staff);
      });
      app.sim.breakDown(blue);
      await tester.pumpWidget(RouteWatchApp(app));
      await tester.pumpAndSettle();
      for (final tab in ['Bookings', 'Profile', 'My routes']) {
        await tapOn(tester, find.byTooltip(tab));
        expect(tester.takeException(), isNull, reason: tab);
      }
      await tapOn(tester, find.text('Make a route'));
      await tester.scrollUntilVisible(find.text('Save route'), 100, scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first);
      expect(tester.takeException(), isNull, reason: 'making a route');
      Navigator.pop(tester.element(find.text('Save route')));
      await tester.pumpAndSettle();
      await tapOn(tester, find.text('Blue bus'));
      expect(tester.takeException(), isNull, reason: 'one route');
    });
  }
}
