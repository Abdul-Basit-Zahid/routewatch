// Performance: how long the heavy work takes. The limits are loose, so a slow computer still
// passes. The measured times are printed. Frame times are measured on a phone, in integration_test/.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/places.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/simulator.dart';
import '../helpers.dart';

/// Milliseconds for one [run]: the middle of [times] tries, so one busy moment of the computer does not count.
Future<double> time(String what, int times, Future<void> Function() run) async {
  await run(); // the first one is slow because the code is still being compiled
  final tries = <int>[];
  for (var i = 0; i < times; i++) {
    final watch = Stopwatch()..start();
    await run();
    tries.add(watch.elapsedMicroseconds);
  }
  tries.sort();
  final middle = tries[times ~/ 2] / 1000;
  debugPrint('PERF  $what: ${middle.toStringAsFixed(3)} ms');
  return middle;
}

void main() {
  test('finding every bus on the road fits easily in a frame', () async {
    final sim = Simulator();
    expect(await time('positions of all buses', 500, () async => sim.buses()), lessThan(4));
  });

  test('searching every trip to a stop is quick', () async {
    final sim = Simulator();
    expect(await time('search all trips', 100, () async => findOptions(sim, 'COMSATS University')), lessThan(60));
  });

  test('searching a way with changes to any place is quick', () async {
    final sim = Simulator();
    const mosque = Spot('Faisal Mosque', LatLng(33.7295, 73.0372));
    expect(findOptions(sim, mosque.name, spot: mosque).first.rides.length, greaterThan(1));
    expect(await time('search trips with changes', 50, () async => findOptions(sim, mosque.name, spot: mosque)), lessThan(150));
  });

  test('the agent plans quickly without the model', () async {
    final app = newApp(role: Role.rider);
    expect(await time('plan a trip (rules)', 50, () async => app.agent.plan('COMSATS University by 9')), lessThan(250));
  });

  test('searching 5,900 places is quick enough for every letter typed', () async {
    useCityPlaces();
    expect(await time('search all places', 20, () async => searchPlaces('i8', near: home)), lessThan(100));
  });

  test('checking a password is slow on purpose, but not annoying', () async {
    expect(await time('hash a password', 5, () async => hashPassword('demo1234', 'salt')), inInclusiveRange(2, 1000));
  });

  test('the database opens and saves quickly', () async {
    final file = newDatabaseFile();
    final watch = Stopwatch()..start();
    final db = await openTestDatabase(file, sample: true);
    debugPrint('PERF  create the database with sample data: ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(5000));
    final app = AppModel(llm: FakeLlm(), db: db);
    await app.useDemo(Role.rider);
    expect(await time('save all accounts', 20, () => app.accounts.update((u) => u.homeStop = 'H-8')), lessThan(200));
  });

  test('screens other than the moving markers are redrawn every two seconds, not ten times a second', () {
    final sim = Simulator();
    var moves = 0, redraws = 0;
    sim.motion.addListener(() => moves++);
    sim.addListener(() => redraws++);
    for (var i = 0; i < 100; i++) {
      sim.tick(1 / 600); // 10 seconds, as start() does it
    }
    expect(moves, closeTo(100, 2));
    expect(redraws, closeTo(5, 1));
  });

  test('past trips cover every line and hour', () {
    expect(history, hasLength(14 * routes.length * 12));
  });
}
