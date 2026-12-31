// Any place in the city can be a goal or a start, not only the stops.
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/bookings.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/places.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/simulator.dart';
import 'package:routewatch/trip.dart';
import 'package:routewatch/trip_agent.dart';
import '../helpers.dart';

/// Checks that every ride of [o] can really be caught and ends where the next one begins.
void expectWorks(TripOption o) {
  for (final ride in o.rides) {
    expect(ride.off, greaterThan(ride.board));
    if (ride.then case final next?) {
      expect(next.board, greaterThanOrEqualTo(ride.off + next.walk));
      if (next.walk == 0) expect(next.from.name, ride.to.name);
    }
  }
}

void main() {
  const mall = Spot('Some shop', LatLng(33.7077, 73.0498), {'Centaurus / F-8': 2}); // the walk is known, so nothing is looked up

  test('every stop can be reached from every other stop', () {
    final sim = Simulator();
    for (final a in allStops) {
      for (final b in allStops.where((b) => b != a)) {
        final best = Fastest().choose(findOptions(sim, b.name, from: a.at), null);
        expect(best, isNotNull, reason: '${a.name} to ${b.name}');
        expectWorks(best!);
      }
    }
  });

  test('any spot on the map gets a trip that ends at a stop close to it', () {
    final sim = Simulator(), random = Random(7);
    LatLng somewhere() => LatLng(33.56 + random.nextDouble() * 0.2, 72.9 + random.nextDouble() * 0.3);
    for (var i = 0; i < 150; i++) {
      final to = Spot('There', somewhere());
      final from = somewhere();
      final best = Fastest().choose(findOptions(sim, 'There', spot: to, from: from), null);
      if (best == null) {
        // Both are out past the same last stop, so there is nothing to ride.
        expect(closestStop(from), closestStop(to.at), reason: '$from to ${to.at}');
        continue;
      }
      expectWorks(best);
      final away = metresBetween(best.rides.last.to.at, to.at);
      expect(away, lessThanOrEqualTo(max(maxWalk, metresBetween(closestStop(to.at).at, to.at) + 500)));
    }
  });

  test('the walk from the last stop counts, also for a deadline', () async {
    final app = newApp()..goTo(mall, 10 * 60);
    final plan = await app.agent.plan(app.question.value!);
    final o = plan.option!;
    expect((o.goal.name, plan.arriveBy), ('Some shop', 600));
    expect(o.arrive, o.rides.last.off + o.rides.last.walkOn);
    expect(o.arrive, lessThanOrEqualTo(600));
    expect(plan.message, contains('walk ${o.rides.last.walkOn} min'));
  });

  test('a name with other words in it is not misread', () async {
    final app = newApp()..goTo(const Spot('University Road Home, F-10', LatLng(33.7077, 73.0498)));
    expect((await app.agent.plan(app.question.value!)).option!.goal.name, 'University Road Home, F-10');
  });

  test('a place that was typed is looked up, but a stop is not', () async {
    final app = newApp();
    final asked = <String>[];
    app.agent.searchOnline = (words) async {
      asked.add(words);
      return [mall];
    };
    final plan = await app.agent.plan('Take me to Safa Gold Mall by 10');
    expect((asked.single, plan.option!.goal.name, plan.arriveBy), ('safa gold mall', 'Some shop', 600));
    await app.agent.plan('Take me to Blue Area by 10');
    expect(asked, hasLength(1));
  });

  test('the name of a place is found in what the rider types', () {
    for (final (text, name) in [
      ('Faisal Mosque by 10', 'faisal mosque'),
      ('shifa hospital', 'shifa hospital'),
      ('take me to the Centaurus at 9:30', 'centaurus'),
      ('get me to Safa Gold Mall.', 'safa gold mall'),
      ('Centaurus in half an hour', 'centaurus'),
      ('make it 10', null),
      ('I want to arrive by 9', null),
      ('a later one', null),
      ('less walking', null),
      ('by van', null),
      ('not the Blue bus', null),
      ('good morning', null),
      ('I have to submit my assignment to my teacher', null),
      ('I want to go to NUST and I hate walking', 'nust'),
      ('what about I-8 instead', 'i-8'),
      ('COMSATS University but not the blue bus', 'comsats university'),
    ]) {
      expect(namedPlace(text), name, reason: text);
    }
  });

  test('a new place never leads to the old one', () async {
    final app = newApp();
    await app.agent.plan('Take me to Blue Area by 9');
    app.agent.searchOnline = (words) async => [mall];
    expect((await app.agent.plan('Some mall by 10')).option!.goal.name, 'Some shop');
    app.agent.searchOnline = (words) async => null; // no such place, or no internet
    final lost = await app.agent.plan('Atlantis by 10');
    expect(lost.option, isNull);
    expect(lost.message, startsWith('I could not find "atlantis"'));
  });

  test('a place around the corner needs no bus', () async {
    final app = newApp()..goTo(Spot('The corner', LatLng(home.latitude + 0.002, home.longitude)));
    final plan = await app.agent.plan(app.question.value!);
    expect(plan.option, isNull);
    expect(plan.message, contains('on foot, so you need no bus'));
  });

  group('A trip with a change', () {
    test('goes from ride to ride, and each one is paid when the rider boards', () async {
      final app = newApp();
      await app.useDemo(Role.rider);
      final me = app.accounts.current!;
      giveMoney(app.bookings.wallet, me.email);
      app.startAt(allStops.firstWhere((s) => s.name == 'F-10 Markaz'));
      final plan = await app.agent.plan('take me to Zero Point');
      final o = plan.option!;
      expect(o.rides.length, greaterThan(1));
      expect(app.trip.start(plan, 'x'), isTrue);
      final before = app.bookings.balance(me.email);
      String? trip;
      for (final ride in o.rides) {
        final reply = await app.bookings.book(me, ride, partOf: trip);
        expect(reply.error, isNull);
        trip = reply.booking!.trip;
      }
      for (final ride in o.rides) {
        app.sim.tick(ride.board - app.sim.now + 0.5);
        await pumpEventQueue();
        expect(app.trip.option!.sameBus(ride), isTrue);
        expect(app.trip.state, isA<Onboard>());
        expect(app.bookings.activeFor(me.email, ride.route, ride.bus)!.status, BookingStatus.boarded);
        app.sim.tick(ride.off - app.sim.now + 0.1);
        await pumpEventQueue();
      }
      expect(app.trip.state, isA<Arrived>());
      expect(before - app.bookings.balance(me.email), o.totalFare);
    });

    test('takes the next bus when the first is late, and moves the ticket too', () async {
      final app = newApp();
      await app.useDemo(Role.rider);
      final me = app.accounts.current!;
      giveMoney(app.bookings.wallet, me.email);
      app.startAt(allStops.firstWhere((s) => s.name == 'F-10 Markaz'));
      final plan = await app.agent.plan('take me to Zero Point');
      final o = plan.option!, second = o.then!;
      app.trip.start(plan, 'x');
      await app.bookings.book(me, second);
      app.sim.tick(o.board - app.sim.now + 0.5); // on the first bus
      app.sim.delay(o.route, second.board - o.off + 1, fromBus: o.bus);
      await pumpEventQueue();
      final now = app.trip.option!.then!;
      expect(now.sameBus(second), isFalse);
      expect(now.board, greaterThanOrEqualTo(app.trip.option!.off + now.walk));
      expect(app.bookings.activeFor(me.email, second.route, second.bus), isNull);
      expect(app.bookings.activeFor(me.email, now.route, now.bus), isNotNull);
    });

    test('ending it early gives back the seats of the later rides', () async {
      final app = newApp();
      await app.useDemo(Role.rider);
      final me = app.accounts.current!;
      giveMoney(app.bookings.wallet, me.email);
      app.startAt(allStops.firstWhere((s) => s.name == 'F-10 Markaz'));
      final plan = await app.agent.plan('take me to Zero Point');
      app.trip.start(plan, 'x');
      final second = plan.option!.then!;
      await app.bookings.book(me, second);
      await app.endTrip();
      expect(app.bookings.activeFor(me.email, second.route, second.bus), isNull);
    });
  });

  test('a search result is named with its area, and Urdu-only names are left out', () {
    expect(placeName({'name': 'Shifa Hospital', 'address': {'suburb': 'H-8'}}), 'Shifa Hospital, H-8');
    expect(placeName({'name': '', 'address': {'road': 'Street 53', 'neighbourhood': 'G-9/1'}}), 'Street 53, G-9/1');
    expect(placeName({'name': 'مسجد', 'address': {'suburb': 'G-9'}}), 'G-9');
    expect(placeName({'name': ''}), isNull);
  });
}
