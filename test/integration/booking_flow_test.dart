// One booking, followed across the screens of the rider and the operator.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/bookings.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/planner.dart';
import '../helpers.dart';

void main() {
  setUpAll(useCityPlaces);
  testWidgets('a rider books, and the operator sees the seats, the stops and for how long', (tester) async {
    final polar = FakePolar(status: 'succeeded');
    late void Function(String) goTo;
    final app = AppModel(
      llm: FakeLlm(),
      mapTiles: false,
      polar: polar.polar,
      checkout: (_, onAddress) {
        goTo = onAddress;
        return const SizedBox();
      },
    );
    final accounts = app.accounts;
    await accounts.register('Sana', 'sana@test.com', 'pass1234');
    await showApp(tester, app);

    // The rider books a seat from an answer.
    await tapOn(tester, find.byTooltip('Ask'));
    await tapOn(tester, find.text('Get me to university by 9:00'));
    await tapOn(tester, find.text('COMSATS University')); // the agent asked which one
    // A new wallet is empty, so money comes first.
    await tapOn(tester, find.text('Add money · Rs 80 short'));
    await tapOn(tester, find.text('Pay'));
    goTo('https://sandbox.polar.sh/checkout/polar_c_abc123456789');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tapOn(tester, find.text('Book · Rs 80'));
    expect(find.text('RW-1001 · Confirmed'), findsOneWidget);
    await tapOn(tester, find.text('Start trip'));
    expect(find.text('RW-1001 · Confirmed'), findsOneWidget); // the same ticket on My trip
    await tapOn(tester, find.byTooltip('Profile'));
    expect(find.text('G-9 Markaz → COMSATS University'), findsOneWidget);
    expect(find.text('Rs 420'), findsOneWidget); // Rs 80 of the 500 is put aside
    final trip = app.bookings.all.single;

    await accounts.signOut();
    await app.useDemo(Role.staff);
    await tester.pumpAndSettle();
    expect(find.text('Blue bus · 1 of 40 seats'), findsOneWidget);
    expect(find.text('G-9 Markaz → COMSATS University'), findsOneWidget);
    expect(find.text('8:22 – 8:50 · 28 min · Sana'), findsOneWidget);
    expect(find.text('Rs 0'), findsOneWidget);

    // The fare arrives when the rider gets on, and the booking ends at the rider's stop.
    await app.bookings.board(trip);
    await tester.pumpAndSettle();
    expect(find.text('Rs 80'), findsOneWidget);
    app.sim.tick(trip.arriveTime - app.sim.now + 1);
    await tester.pumpAndSettle();
    expect(trip.status, BookingStatus.completed);
    expect(find.text('Blue bus · 1 of 40 seats'), findsNothing);
    expect(find.text('Rs 80'), findsOneWidget);
  });

  testWidgets('an operator makes a route, a rider books it, and closing it gives the money back', (tester) async {
    final app = newApp();
    await app.accounts.register('Omar', 'omar@test.com', 'pass1234', role: Role.staff);
    await showApp(tester, app);
    expect(find.text('0'), findsOneWidget);
    await tapOn(tester, find.text('Make your first route'));
    await tapOn(tester, find.text('Make a route'));
    for (final (typed, stop) in [('G9 markaz', 'G-9 Markaz'), ('I8', 'I-8 Markaz'), ('quaid', 'Quaid-e-Azam University')]) {
      await tapOn(tester, find.text('Add a stop, or tap the map'));
      await tester.enterText(find.byType(TextField).last, typed);
      await tester.pumpAndSettle();
      await tapOn(tester, find.widgetWithText(ListTile, stop).first);
    }
    await tapOn(tester, find.text('Save route'));
    expect(find.text('Use 2 to 24 letters or numbers'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Name of the route'), 'Campus Van');
    await tapOn(tester, find.text('Save route'));
    expect(find.text('G-9 Markaz → Quaid-e-Azam University'), findsOneWidget);

    final route = routeNamed('Campus Van');
    expect((route.owner, route.seats, route.stops.length, route.kind), ('omar@test.com', 14, 3, 'van'));
    expect(app.sim.buses().where((b) => b.route.name == 'Campus Van'), isNotEmpty); // on the road at once

    // A rider finds it, because it goes where no other line does.
    final rider = Account('Rida', 'rida@test.com', Role.rider, '', '');
    giveMoney(app.bookings.wallet, rider.email, 500);
    final option = findOptions(app.sim, 'Quaid-e-Azam University').first;
    expect(option.route, route);
    expect((await app.bookings.book(rider, option)).error, isNull);
    expect(app.bookings.forOperator('omar@test.com').single.to, 'Quaid-e-Azam University');

    await tapOn(tester, find.text('Campus Van'));
    await tapOn(tester, find.text('Stopped'));
    expect(app.sim.isStopped(route), isTrue);
    await tapOn(tester, find.text('Remove this route'));
    await tapOn(tester, find.text('Remove'));
    expect(find.text('Campus Van'), findsNothing);
    expect(app.bookings.balance(rider.email), 500);
    expect(app.bookings.forRider(rider.email).single.to, 'Quaid-e-Azam University'); // the old ticket still reads well
  });

  testWidgets('a booking can be cancelled from Profile, until the bus has left', (tester) async {
    final app = newApp(role: Role.rider);
    final me = app.accounts.current!;
    final plan = await app.agent.plan('COMSATS University by 9');
    await app.bookings.book(me, plan.option!);
    await showApp(tester, app);
    await tapOn(tester, find.byTooltip('Profile'));
    expect(find.text('Cancel'), findsOneWidget);
    await tapOn(tester, find.text('Cancel'));
    expect(find.text('Cancelled'), findsOneWidget);
    await app.bookings.book(me, plan.option!); // now there is room for another trip
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsOneWidget);
    app.sim.tick(plan.option!.board - app.sim.now + 30);
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);
  });

  test('booked seats follow the rider to the bus they switch to', () async {
    final app = newApp(role: Role.rider);
    final me = app.accounts.current!;
    final plan = await app.agent.plan('COMSATS University by 9');
    app.trip.start(plan, 'COMSATS University by 9');
    await app.bookings.book(me, plan.option!, seats: 2);
    app.sim.delay(plan.option!.route, 16, fromBus: plan.option!.bus);
    await Future.delayed(Duration.zero);
    app.trip.switchBus();
    await Future.delayed(Duration.zero); // the new seats are booked before the old ones are given up
    final now = app.trip.option!;
    expect(now.sameBus(plan.option!), isFalse);
    expect(app.bookings.activeFor(me.email, now.route, now.bus)!.seats, 2);
    expect(app.bookings.activeFor(me.email, plan.option!.route, plan.option!.bus), isNull);
  });
}
