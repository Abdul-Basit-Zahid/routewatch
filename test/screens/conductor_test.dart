// The conductor's seats, and the rider's own bus on the maps.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/screens/bus_sheet.dart';
import 'package:routewatch/screens/guide_screen.dart';

import '../helpers.dart';

void main() {
  setUp(vehicleSeats.clear);

  testWidgets('a conductor registers a vehicle and sees its seats fill', (tester) async {
    final app = newApp(role: Role.conductor);
    await showApp(tester, app);

    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the number plate'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'lea-1234');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Van 1').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '12');
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();

    expect(find.text('LEA-1234'), findsOneWidget);
    expect(find.text('0 of 12 booked'), findsOneWidget);
    expect(find.byIcon(Icons.event_seat), findsNWidgets(12));

    final van = routeNamed('Van 1'), bus = app.sim.nextBuses(van, count: 1, stop: 0).first;
    final rider = Account('Rida', 'rida@example.com', Role.rider, '', '');
    giveMoney(app.bookings.wallet, rider.email);
    final trip = TripOption(van, bus, 0, 3, 0, 0, 0);
    expect((await app.bookings.book(rider, trip, seats: 3)).error, isNull);
    await tester.pumpAndSettle();
    expect(find.text('3 of 12 booked'), findsOneWidget);
    expect(find.text('9 free · 0 on board · 0 cash'), findsOneWidget);

    // A cash passenger takes the next free seat, and gives it back with a second tap.
    final seats = find.descendant(of: find.byType(Card), matching: find.byIcon(Icons.event_seat));
    await tester.ensureVisible(seats.at(3));
    await tester.tap(seats.at(3));
    await tester.pumpAndSettle();
    expect(find.text('8 free · 0 on board · 1 cash'), findsOneWidget);
    expect(app.bookings.remainingSeats(van, bus), 8);
    await tester.tap(seats.at(3));
    await tester.pumpAndSettle();
    expect(find.text('9 free · 0 on board · 0 cash'), findsOneWidget);
  });

  test('the registered vehicle decides how many seats can be booked', () async {
    final app = newApp(role: Role.rider);
    await app.routeBook.register('c@example.com', 'Van 1', 'ICT 77', 4);
    expect(routeNamed('Van 1').seats, 4);
    expect(app.bookings.remainingSeats(routeNamed('Van 1'), 90), 4);
    // A smaller van on the same line: nobody is sold a seat it does not have.
    await app.routeBook.register('d@example.com', 'Van 1', 'ICT 78', 12);
    expect(routeNamed('Van 1').seats, 4);
    await app.routeBook.register('c@example.com', 'Van 1', 'ICT 77', 15);
    expect(routeNamed('Van 1').seats, 12);
    await app.routeBook.receiveVehicles({'c@example.com': null, 'd@example.com': null});
    expect(routeNamed('Van 1').seats, 14);
  });

  testWidgets('the map and the walk to the stop show the booked bus as yours', (tester) async {
    final app = newApp(role: Role.rider);
    await showApp(tester, app);
    final option = findOptions(app.sim, 'COMSATS University').first;
    expect((await app.bookings.book(app.accounts.current!, option)).error, isNull);
    await tester.pumpAndSettle();
    final yours = find.textContaining('Your ${option.route.kind} ·');
    expect(yours, findsOneWidget);
    expect(app.myBus, (bus: (option.route, option.bus), stop: option.fromStop));

    openGuide(tester.element(find.byType(Navigator).first), app, option.from, route: option.route);
    await tester.pumpAndSettle();
    expect(find.textContaining('Your ${option.route.label}: '), findsOneWidget);
    expect(yours, findsWidgets);
    expect(find.text('See it'), findsOneWidget);
  });

  testWidgets('a seat booked from a bus sheet shows under My trip until it is cancelled', (tester) async {
    final app = newApp(role: Role.rider);
    await showApp(tester, app);
    final option = findOptions(app.sim, 'COMSATS University').first;
    showBusSheet(tester.element(find.byType(Navigator).first), app, (option.route, option.bus));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Book · Rs'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 100)); // close the sheet
    await tester.pumpAndSettle();

    await tester.tap(find.text('My trip'));
    await tester.pumpAndSettle();
    expect(find.text('No trip yet'), findsNothing);
    expect(app.trip.option!.bus, option.bus);
    expect(find.textContaining('Confirmed'), findsOneWidget);

    await app.bookings.cancel(app.bookings.held(app.accounts.current!.email)!);
    await tester.pumpAndSettle();
    expect(find.text('No trip yet'), findsOneWidget);
  });
}
