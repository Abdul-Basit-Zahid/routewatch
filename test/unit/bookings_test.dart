// Seat bookings: fares, free seats, boarding and cancelling.
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/bookings.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/simulator.dart';
import '../helpers.dart';

void main() {
  Account rider([String email = 'rider@example.com', String name = 'Sana']) =>
      Account(name, email, Role.rider, '', '');

  Bookings newBookings(Simulator sim) {
    final bookings = Bookings(sim);
    giveMoney(bookings.wallet, 'rider@example.com');
    giveMoney(bookings.wallet, 'b@example.com');
    return bookings;
  }

  test('books seats, and works out the fare from the number of stops', () async {
    final sim = Simulator();
    final bookings = newBookings(sim);

    final option = findOptions(sim, 'COMSATS University').firstWhere((o) => o.route == routes[0]);
    // G-9 Markaz (1) -> COMSATS University (5) = 4 legs => 50 + (4 - 1) * 10 = 80
    expect(option.fareAmount, 80);

    final res = await bookings.book(rider(), option, seats: 2);
    expect(res.error, isNull);
    final b = res.booking!;
    expect(b.id, 'RW-1001');
    expect(b.totalFare, 160);
    expect(bookings.remainingSeats(option.route, option.bus), 38);
  });

  test('rejects stopped, departed, invalid and too large bookings', () async {
    final sim = Simulator();
    final bookings = newBookings(sim);
    final option = findOptions(sim, 'COMSATS University').firstWhere((o) => o.route == routes[0]);
    for (var i = 0; i < 37; i++) {
      bookings.all.add(Booking('RW-$i', 'x$i@x.com', 'X', option.route, option.bus, 0, 5, 0, 0, 1, 50, day: sim.day));
    }
    for (final (seats, why) in [(0, 'Choose between'), (7, 'Choose between'), (4, 'Only 3 seats left on this bus.')]) {
      expect((await bookings.book(rider(), option, seats: seats)).error, startsWith(why));
    }
    sim.breakDown(option.route);
    expect((await bookings.book(rider(), option, seats: 2)).error, contains('has stopped'));
    sim.onTime(option.route);
    sim.tick(option.board - sim.now + 5);
    expect((await bookings.book(rider(), option, seats: 2)).error, contains('already departed'));
  });

  test('an operator sees the seats of their own routes, the next bus first', () async {
    final sim = Simulator();
    final bookings = newBookings(sim);
    final [first, second, ...] = findOptions(sim, 'COMSATS University').where((o) => o.route == routes[0]).toList();
    await bookings.book(rider(), second, seats: 3);
    await bookings.book(rider('b@example.com', 'Bilal'), first, seats: 2);
    final seen = bookings.forOperator(demoOperator);
    expect([for (final b in seen) (b.seats, b.from, b.to, b.minutes)],
        [(2, 'G-9 Markaz', 'COMSATS University', 28), (3, 'G-9 Markaz', 'COMSATS University', 28)]);
    expect(seen.first.boardTime, lessThan(seen.last.boardTime));
    expect(bookings.forOperator('somebody@else.com'), isEmpty);
    await bookings.board(seen.first);
    expect((bookings.earned(demoOperator), bookings.earned('somebody@else.com')), (160, 0));
  });

  test('cancelling frees the seats, and a new day closes the rest', () async {
    final sim = Simulator();
    final bookings = newBookings(sim);
    final option = findOptions(sim, 'COMSATS University').firstWhere((o) => o.route == routes[0]);

    final b1 = (await bookings.book(rider(), option, seats: 2)).booking!;
    await bookings.book(rider('b@example.com', 'Bilal'), option, seats: 3);
    expect(bookings.remainingSeats(option.route, option.bus), 35);

    await bookings.cancel(b1);
    expect(b1.status, BookingStatus.cancelled);
    expect(bookings.remainingSeats(option.route, option.bus), 37);

    sim
      ..day = '2099-01-01'
      ..tick(1);
    expect(bookings.all.where((b) => b.active), isEmpty);
  });

  test('the fare is Rs 50, plus Rs 10 for every stop after the first, in both directions', () {
    for (final (from, to, expected) in [(0, 1, 50), (1, 3, 60), (1, 5, 80), (5, 1, 80)]) {
      expect(fareFor(routes[0], from, to), expected);
    }
  });

  test('a trip with changes is one booking of several rides', () async {
    final sim = Simulator();
    final bookings = newBookings(sim);
    final [one, two, ...] = findOptions(sim, 'COMSATS University');
    final first = (await bookings.book(rider(), one)).booking!;
    final second = (await bookings.book(rider(), two, partOf: first.trip)).booking!;
    expect(second.trip, first.trip);
    expect((await bookings.book(rider(), findOptions(sim, 'Saddar').first)).error, oneTripOnly);
  });

  test('an operator hears about a new booking from another phone, but not about a cancelled one', () async {
    final sim = Simulator();
    final bookings = newBookings(sim);
    final made = (await bookings.book(rider(), findOptions(sim, 'COMSATS University').first)).booking!;
    await bookings.receive({'RW-1': {...made.toRow(), 'id': 'RW-1', 'status': 'cancelled'}}, announce: true);
    expect(bookings.newest, isNull);
    await bookings.receive({'RW-2': {...made.toRow(), 'id': 'RW-2'}}, announce: true);
    expect(bookings.newest!.id, 'RW-2');
  });
}
