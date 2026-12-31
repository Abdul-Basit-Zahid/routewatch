// Reliability: bad timing, broken buses, damaged storage, long days and random use.
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/agent.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/simulator.dart';
import 'package:routewatch/trip.dart';
import '../helpers.dart';

/// A model that answers with nonsense.
class _BrokenLlm implements Llm {
  final Map<String, dynamic> reply;
  _BrokenLlm(this.reply);
  @override
  Future<Map<String, dynamic>> next(List<Map<String, String>> messages, List<String> tools) async => reply;
}

void main() {
  final blue = routes[0], green = routes[2];
  Future<void> settle() => Future.delayed(Duration.zero);

  Future<AppModel> onTrip(String request) async {
    final app = newApp(role: Role.rider);
    app.trip.start(await app.agent.plan(request), request);
    return app;
  }

  test('once on the bus, the app no longer offers to switch', () async {
    final app = await onTrip('COMSATS University by 9');
    app.sim.delay(blue, 16, fromBus: app.trip.option!.bus);
    await settle();
    expect(app.trip.suggestion, isNotNull);
    app.sim.tick(app.trip.option!.board - app.sim.now + 1); // the rider ignored it and boarded
    expect(app.trip.state, isA<Onboard>());
    expect(app.trip.suggestion, isNull);
  });

  test('a suggested bus that has already left is withdrawn', () async {
    final app = await onTrip('COMSATS University by 9');
    app.sim.delay(blue, 16, fromBus: app.trip.option!.bus);
    await settle();
    app.sim.tick(app.trip.suggestion!.board - app.sim.now + 1);
    expect(app.trip.suggestion, isNull);
  });

  test('a rider on a bus that breaks down is told', () async {
    final app = await onTrip('COMSATS University by 9');
    app.sim.tick(app.trip.option!.board - app.sim.now + 1);
    app.sim.breakDown(blue);
    expect(app.trip.warning, 'Blue bus has stopped.');
  });

  test('the app survives being left running all day', () {
    final app = newApp();
    app.sim.tick(60 * 60); // 60 hours
    for (final r in routes) {
      expect(app.sim.nextBuses(r), isNotEmpty);
    }
    expect(app.sim.now, Simulator.endTime);
  });

  test('no way to get there is said plainly', () async {
    final app = newApp();
    app.sim
      ..breakDown(blue)
      ..breakDown(green);
    // Neither line that stops there is running, so the trip ends at a stop close by.
    final other = (await app.agent.plan('take me to F-10 Markaz')).option!;
    expect(other.goal.name, 'F-10 Markaz');
    expect(other.rides.last.walkOn, greaterThan(0));
    allRoutes.forEach(app.sim.breakDown);
    final plan = await app.agent.plan('take me to F-10 Markaz');
    expect(plan.option, isNull);
    expect(plan.message, 'No bus can take you to F-10 Markaz right now.');
  });

  test('a model that answers with nonsense does not break planning', () async {
    for (final reply in <Map<String, dynamic>>[
      {},
      {'tool': 'deleteEverything', 'args': {}},
      {'tool': 'finish', 'args': {'bus': 'Pink'}},
      {'tool': 'findRoutes', 'args': null},
    ]) {
      final app = AppModel(llm: _BrokenLlm(reply), mapTiles: false);
      final plan = await app.agent.plan('COMSATS University by 9');
      expect(plan.option!.arrive, lessThanOrEqualTo(9 * 60), reason: '$reply');
    }
  });

  test('a damaged database is replaced, and the app still opens', () async {
    final file = newDatabaseFile();
    File(file).writeAsStringSync('this is not a database' * 200);
    final db = await openTestDatabase(file, sample: true);
    expect(Accounts(db).count, 10);
  });

  test('two riders cannot be given the same seat', () async {
    final app = newApp();
    final trip = (await app.agent.plan('COMSATS University by 9 by van')).option!; // 14 seats
    Account rider(int i) => Account('Rider $i', 'r$i@example.com', Role.rider, '', '');
    for (var i = 0; i < 5; i++) {
      giveMoney(app.bookings.wallet, 'r$i@example.com');
    }
    final results = await Future.wait([for (var i = 0; i < 5; i++) app.bookings.book(rider(i), trip, seats: 4)]);
    expect(results.where((r) => r.booking != null), hasLength(3));
    expect(app.bookings.remainingSeats(trip.route, trip.bus), 2);
  });

  test('the fast list of buses on the road matches a slow full search, all day', () {
    final sim = Simulator();
    void compare() {
      final slow = {
        for (final r in allRoutes)
          for (var bus = 0; bus < 200; bus++)
            if (sim.position(r, bus) case final LatLng at) (r, bus): at,
      };
      expect({for (final b in sim.buses()) (b.route, b.bus): b.at}, slow, reason: clock(sim.now));
    }

    for (sim.now = 7 * 60; sim.now <= Simulator.endTime; sim.now += 7.5) {
      compare();
    }
    sim
      ..now = 480
      ..delay(allRoutes[5], 180, fromBus: 1)
      ..delay(allRoutes[2], 15, fromBus: 3)
      ..breakDown(allRoutes[4]);
    for (sim.now = 7 * 60; sim.now <= Simulator.endTime; sim.now += 7.5) {
      compare();
    }
  });

  test('5,000 random actions leave everything consistent', () async {
    final random = Random(7);
    final app = newApp(role: Role.rider);
    final me = app.accounts.current!;
    for (var i = 0; i < 5000; i++) {
      final route = allRoutes[random.nextInt(allRoutes.length)];
      final bus = app.sim.nextBuses(route).first;
      switch (random.nextInt(8)) {
        case 0: app.sim.breakDown(route);
        case 1: app.sim.delay(route, random.nextInt(20), fromBus: bus);
        case 2 || 3: app.sim.onTime(route);
        case 4 when app.trip.option != null: await app.bookings.book(me, app.trip.option!, seats: random.nextInt(8));
        case 5 when app.bookings.all.isNotEmpty: await app.bookings.cancel(app.bookings.all.last);
        case 6 when i % 20 == 0:
          final plan = await app.agent.plan('take me to ${allStops.elementAt(random.nextInt(allStops.length)).name}');
          if (plan.option != null) app.trip.start(plan, 'random');
        case 7: app.trip.switchBus();
        default: app.sim.tick(random.nextDouble());
      }
      if (app.sim.now >= 22 * 60) app.sim.now = 480;
      final taken = app.bookings.reservedSeats(route, bus);
      expect(taken, inInclusiveRange(0, 40));
    }
  });
}
