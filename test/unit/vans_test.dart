// The HiAce vans: their fares and seats, and riders who ask for one.
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/trip_agent.dart';
import '../helpers.dart';

void main() {
  final van = routeNamed('Van 1'), blue = routeNamed('Blue');

  test('a van charges Rs 50 for a short ride and Rs 100 for a long one', () {
    expect([for (var stops = 1; stops < van.stops.length; stops++) fareFor(van, 0, stops)], [50, 50, 50, 100, 100, 100]);
    expect(fareFor(blue, 1, 5), 80); // buses still charge by the stop
  });

  test('a van has 14 seats, and they run out', () async {
    final app = newApp(role: Role.rider);
    final trip = findOptions(app.sim, 'Saddar').firstWhere((o) => o.route.van);
    expect(app.bookings.remainingSeats(trip.route, trip.bus), 14);
    for (final (name, seats) in [('Ali', 6), ('Sara', 6)]) {
      final rider = Account(name, '$name@routewatch.demo', Role.rider, '', '');
      giveMoney(app.bookings.wallet, rider.email);
      expect((await app.bookings.book(rider, trip, seats: seats)).error, isNull);
    }
    final late = await app.bookings.book(app.accounts.current!, trip, seats: 3);
    expect(late.error, 'Only 2 seats left on this van.');
  });

  test('riders can ask for a van, or for no van', () {
    expect(Goal.read('take me to COMSATS University by van').van, isTrue);
    expect(Goal.read('any hiace to saddar').van, isTrue);
    expect(Goal.read('COMSATS University but not a van').van, isFalse);
    expect(Goal.read('no vans please, blue area').van, isFalse);
    expect(Goal.read('get me to COMSATS University by bus').van, isFalse);
    expect(Goal.read('get me to COMSATS University by 9').van, isNull);
    expect(Goal.read('saddar, not van 2').avoid, {'Van 2'});
    expect(Goal.read('saddar, not van 2').van, isNull);
  });

  test('the agent keeps to what was asked', () async {
    final agent = newApp(role: Role.rider).agent;
    expect((await agent.plan('COMSATS University by 9')).option!.route.label, 'Blue bus');
    final byVan = await agent.plan('by van'); // a follow-up: same place and time
    expect(byVan.option!.route.label, 'Van 1');
    expect(byVan.message, contains('To COMSATS University: take Van 1'));
    expect((await agent.plan('COMSATS University by 9 by bus')).option!.route.van, isFalse);
    expect((await agent.plan('Blue Area by van')).message, 'No van can take you to Blue Area right now.');
  });

  test('the cheapest way is the one with the lowest fare', () async {
    final app = newApp(role: Role.rider);
    final plan = await app.agent.plan('cheapest way to COMSATS University');
    final fares = findOptions(app.sim, 'COMSATS University').map((o) => o.fareAmount);
    expect(plan.option!.fareAmount, fares.reduce((a, b) => a < b ? a : b));
    expect((await app.agent.plan('why?')).message, contains('it is the cheapest, at Rs ${plan.option!.fareAmount}'));
  });
}
