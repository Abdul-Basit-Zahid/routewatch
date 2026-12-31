// System test: the whole app on a real phone or emulator, as every kind of user, with a real
// database, and the real AI model if Ollama is running. It also measures the frames.
//
//   flutter drive --profile --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/bookings.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/database.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/places.dart';
import 'package:routewatch/sample_data.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('the whole journey, as rider, operator and conductor', (tester) async {
    tester.testTextInput.register(); // or what the test types never reaches the app on a device
    loadPlaces(await rootBundle.loadString('assets/places.json'));
    final file = join(await getDatabasesPath(), 'system_test.db');
    await deleteDatabase(file);
    final db = await AppDatabase.open(path: file, sample: sampleData);
    final app = AppModel(db: db);
    await startSampleDay(app);
    // The clock is not started, so times are predictable.
    await tester.pumpWidget(RouteWatchApp(app));

    /// Waits (up to 90 s) for something to appear, because the AI takes a moment.
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 450 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(finder, findsWidgets);
    }

    Future<void> tapOn(Finder finder) async {
      await waitFor(finder);
      await tester.ensureVisible(finder.last);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(finder.last);
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> tap(String text) => tapOn(find.text(text));
    Future<void> tapTab(String name) => tapOn(find.byTooltip(name));

    // ---- Rider: ask the AI, book a seat, start the trip, and change buses when it runs late.
    await tap('Demo rider');
    await tapTab('Ask');
    await tap('Get me to university by 9:00');
    await tap('COMSATS University'); // the agent asked which one
    await waitFor(find.text('Start trip'));
    await tapOn(find.textContaining(RegExp('AI:|without AI'))); // says how it was planned
    debugPrint('RIDER  ${tester.widget<Text>(find.textContaining('Agent steps')).data}');
    await tap('Start trip');
    await waitFor(find.textContaining('Leave in'));
    await tap('Book · Rs ${app.trip.option!.fareAmount}');
    final me = app.accounts.current!;
    final booked = app.bookings.forRider(me.email).first;
    expect(booked.status, BookingStatus.confirmed);

    app.sim.delay(app.trip.option!.route, 16, fromBus: app.trip.option!.bus);
    // The model may offer another line or an earlier bus. Both arrive in time.
    await tapOn(find.textContaining('Switch to'));
    expect(find.textContaining('Switch to'), findsNothing);
    final trip = app.trip.option!;
    expect(trip.arrive, lessThanOrEqualTo(9 * 60));
    expect(app.bookings.activeFor(me.email, trip.route, trip.bus), isNotNull); // the ticket moved too

    // ---- Rider: a place that is no stop, tapped on the real map.
    await app.endTrip();
    await tapTab('Map');
    await tester.pump(const Duration(seconds: 3));
    await tester.tapAt(const Offset(60, 300));
    await waitFor(find.text('Go here'));
    // The button works once the name of the place has been found.
    for (var i = 0; i < 100 && find.text('Finding the name…').evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    app.startAt(stopNamed('Faizabad')); // far enough from the spot to need a bus
    await tap('Go here');
    await waitFor(find.textContaining('Get off at'));
    final there = app.planned.value!;
    debugPrint('PLACE  ${there.goal.name}: ${there.label}, then ${there.rides.last.walkOn} min on foot');
    expect(there.goal, isA<Spot>());

    // ---- Operator: see the booked seats, make a route, and stop a line.
    await app.accounts.signOut();
    await tester.pump(const Duration(seconds: 1));
    await tap('Demo operator');
    await waitFor(find.textContaining(' of 40 seats'));
    await tapTab('My routes');
    await tap('Make a route');
    for (final typed in ['I8', 'Quaid-e-Azam University']) {
      await tap('Add a stop, or tap the map');
      await tester.enterText(find.byType(TextField).last, typed);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byType(ListTile).hitTestable().first);
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.enterText(find.widgetWithText(TextFormField, 'Name of the route'), 'Campus Van');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 1));
    await tap('Save route');
    await tap('Campus Van'); // its road was found
    final made = routeNamed('Campus Van');
    debugPrint('ROUTE  ${made.stops.map((s) => s.name).join(' -> ')}: ${made.minutesTo(1)} min');
    await tap('Stopped');
    expect(app.sim.isStopped(made), isTrue);

    // ---- Conductor: register a van and count a cash passenger.
    await app.accounts.signOut();
    await tester.pump(const Duration(seconds: 1));
    await tap('Demo conductor');
    await waitFor(find.text('Register'));
    await tester.enterText(find.byType(TextFormField).first, 'LEA-1234');
    await tapOn(find.byType(DropdownButtonFormField<String>));
    await tap('Van 1');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 1));
    await tap('Register');
    await waitFor(find.textContaining('0 cash'));
    final seats = find.descendant(of: find.byType(Card), matching: find.byIcon(Icons.event_seat));
    await tapOn(seats); // the last seat of the van, which is free
    await waitFor(find.textContaining('1 cash'));
    debugPrint('SEATS  ${tester.widget<Text>(find.textContaining('1 cash')).data}');

    // ---- Close the app and open it again: everything is still in the database.
    final ticket = app.bookings.forRider(me.email).first;
    await db.close();
    final again = await AppDatabase.open(path: file);
    final reopened = AppModel(db: again);
    expect(reopened.accounts.current!.role, Role.conductor);
    expect(reopened.routeBook.vehicles.values.single['plate'], 'LEA-1234');
    final kept = reopened.bookings.forRider(me.email).first;
    expect((kept.id, kept.status, kept.totalFare), (ticket.id, ticket.status, ticket.totalFare));
    expect(reopened.accounts.count, 11);
    expect(reopened.routeBook.of(demoOperator).any((r) => r.name == 'Campus Van'), isTrue);
    await again.close();
  });

  testWidgets('frames while the live map is moving', (tester) async {
    final app = AppModel(accounts: Accounts());
    await app.useDemo(Role.rider);
    await tester.pumpWidget(RouteWatchApp(app));
    app.sim.start();
    await tester.pump(const Duration(seconds: 3)); // let the map pictures load
    final frames = <FrameTiming>[];
    void add(List<FrameTiming> timings) => frames.addAll(timings);
    binding.addTimingsCallback(add);
    await Future.delayed(const Duration(seconds: 15));
    binding.removeTimingsCallback(add);
    app.sim.dispose();

    String describe(String name, Duration Function(FrameTiming) part) {
      final ms = [for (final f in frames) part(f).inMicroseconds / 1000]..sort();
      return '$name: median ${ms[ms.length ~/ 2].toStringAsFixed(1)} ms, '
          '90% under ${ms[ms.length * 9 ~/ 10].toStringAsFixed(1)} ms';
    }

    debugPrint('FRAMES ${frames.length} in 15 s');
    debugPrint('FRAMES ${describe('build', (f) => f.buildDuration)}');
    debugPrint('FRAMES ${describe('draw', (f) => f.rasterDuration)}');
    expect(frames, isNotEmpty);
  });
}
