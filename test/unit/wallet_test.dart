// The wallet: adding money, paying by getting on, and getting it back.
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/bookings.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/simulator.dart';
import 'package:routewatch/wallet.dart';
import '../helpers.dart';

void main() {
  late AppModel app;
  late Account rider;
  late TripOption trip;
  int balance() => app.bookings.balance(rider.email);

  setUp(() async {
    app = AppModel(llm: FakeLlm(), mapTiles: false, accounts: signedIn());
    rider = app.accounts.current!;
    final plan = await app.agent.plan('COMSATS University by 9');
    trip = plan.option!;
    app.trip.start(plan, 'COMSATS University by 9');
  });

  test('only sensible amounts can be added', () {
    expect([-100, 0, 199, 10001].map(topUpProblem), everyElement(isNotNull));
    expect([200, 550, 10000].map(topUpProblem), everyElement(isNull));
  });

  test('money arrives only when Polar says it was paid, and once', () async {
    final polar = FakePolar();
    final wallet = app.bookings.wallet;
    await wallet.check(polar.polar, rider.email, 'polar_c_1');
    expect((balance(), wallet.all.single.status), (0, PaymentStatus.pending));
    polar.status = 'confirmed'; // the rider pressed Pay, but the bank has not answered
    await wallet.check(polar.polar, rider.email, 'polar_c_1');
    expect(balance(), 0);
    polar.status = 'succeeded';
    for (var i = 0; i < 3; i++) {
      await wallet.check(polar.polar, rider.email, 'polar_c_1');
    }
    expect((balance(), wallet.all.single.status), (500, PaymentStatus.paid));
  });

  test('a payment that was left or failed adds nothing', () async {
    final polar = FakePolar();
    final wallet = app.bookings.wallet;
    await wallet.check(polar.polar, rider.email, 'polar_c_1');
    await wallet.checkUnfinished(polar.polar, rider.email);
    polar.status = 'failed';
    await wallet.check(polar.polar, rider.email, 'polar_c_2');
    expect([for (final t in wallet.of(rider.email)) t.status], [PaymentStatus.cancelled, PaymentStatus.cancelled]);
    expect(balance(), 0);
  });

  test('a rider can hold one trip at a time', () async {
    giveMoney(app.bookings.wallet, rider.email);
    final first = (await app.bookings.book(rider, trip)).booking!;
    final other = findOptions(app.sim, 'Saddar').first;
    expect((await app.bookings.book(rider, other)).error, oneTripOnly);
    expect((await app.bookings.book(rider, trip)).error, oneTripOnly); // not even the same bus again
    await app.bookings.cancel(first);
    expect((await app.bookings.book(rider, other)).error, isNull);
  });

  test('no money, no seat', () async {
    expect((await app.bookings.book(rider, trip)).error, 'Your wallet is Rs ${trip.fareAmount} short.');
    giveMoney(app.bookings.wallet, rider.email, 100);
    expect((await app.bookings.book(rider, trip, seats: 2)).error, 'Your wallet is Rs ${2 * trip.fareAmount - 100} short.');
    expect((await app.bookings.book(rider, trip)).error, isNull);
  });

  test('getting on pays the operator, and arriving ends the booking, without a tap', () async {
    giveMoney(app.bookings.wallet, rider.email, 500);
    final ticket = (await app.bookings.book(rider, trip)).booking!;
    expect(balance(), 500 - trip.fareAmount);
    expect(app.bookings.earned(demoOperator), 0);

    app.sim.tick(app.trip.option!.board - app.sim.now + 0.5);
    expect(ticket.status, BookingStatus.boarded);
    expect(app.bookings.earned(demoOperator), trip.fareAmount);

    app.sim.tick(app.trip.option!.arrive - app.sim.now + 0.5);
    expect(ticket.status, BookingStatus.completed);
    expect(balance(), 500 - trip.fareAmount);
  });

  test('ending the trip early ends the booking too', () async {
    giveMoney(app.bookings.wallet, rider.email, 500);
    final first = (await app.bookings.book(rider, trip)).booking!;
    await app.endTrip(); // still waiting: the seat and the money come back
    expect((first.status, balance()), (BookingStatus.cancelled, 500));

    app.trip.start(await app.agent.plan('COMSATS University by 9'), 'COMSATS University by 9');
    final second = (await app.bookings.book(rider, app.trip.option!)).booking!;
    app.sim.tick(app.trip.option!.board - app.sim.now + 1);
    await app.endTrip(); // already on board: the ride is paid
    expect((second.status, app.trip.option), (BookingStatus.completed, null));
    expect(balance(), 500 - second.totalFare);
  });

  test('a rider who never gets on gets the money back', () async {
    giveMoney(app.bookings.wallet, rider.email, 500);
    final ticket = (await app.bookings.book(rider, trip)).booking!;
    app.trip.end(); // the app no longer follows this rider
    app.sim.tick(Simulator.endTime - app.sim.now);
    expect((ticket.status, balance()), (BookingStatus.missed, 500));
  });
}
