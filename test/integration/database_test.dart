// The database together with accounts, routes and bookings: what is still there after a restart.
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/bookings.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/database.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/sample_data.dart';
import 'package:routewatch/walking.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../helpers.dart';

void main() {
  late String file;
  setUp(() => file = newDatabaseFile());

  /// Opens the same database again, as if the app had been closed.
  Future<AppModel> restart({bool sample = false}) async =>
      newApp(db: await openTestDatabase(file, sample: sample));

  test('an account and its commutes survive a restart', () async {
    var app = await restart();
    await app.accounts.register('Sana', ' Sana@Example.com ', 'secret123');
    await app.accounts.update((u) => u
      ..homeStop = 'H-8'
      ..premium = true
      ..commutes.addAll([
        Commute(allStops.firstWhere((s) => s.name == 'Blue Area'), 570),
        const Commute(Spot('Street 53, G-9/1', LatLng(33.69, 73.03))),
      ]));

    app = await restart();
    final sana = app.accounts.current!; // still signed in
    expect((sana.name, sana.email, sana.homeStop, sana.premium), ('Sana', 'sana@example.com', 'H-8', true));
    expect('${sana.commutes.first}', 'Blue Area by 9:30');
    expect((sana.commutes.last.place.name, sana.commutes.last.place.at), ('Street 53, G-9/1', const LatLng(33.69, 73.03)));

    await app.accounts.signOut();
    app = await restart();
    expect(app.accounts.current, isNull);
    expect(await app.accounts.signIn('sana@example.com', 'secret123'), isNull);
  });

  test('a route that an operator made survives a restart, also when it was closed', () async {
    var app = await restart();
    final stops = [allStops.first, const Stop('Lake View Park', LatLng(33.7167, 73.1333), 'Park')];
    final (:roads, :minutes) = straightRoads([for (final s in stops) s.at]);
    await app.routeBook.add(BusRoute('Lake Van', 0xFF00838F, stops, minutes,
        firstBus: 420, every: 15, van: true, owner: 'omar@test.com', roads: roads));
    madeRoutes.clear();
    app = await restart();
    final kept = app.routeBook.of('omar@test.com').single;
    expect((kept.name, kept.stops.last.name, kept.seats, kept.problem), ('Lake Van', 'Lake View Park', 14, null));
    expect(kept.stops.first, same(allStops.first)); // still the same stop as on the other lines
    await app.closeRoute(kept);
    madeRoutes.clear();
    app = await restart();
    expect(app.routeBook.of('omar@test.com'), isEmpty);
    expect(routeNamed('Lake Van').closed, isTrue);
  });

  test('a booking survives a restart, still holds its seats, and numbering goes on', () async {
    var app = await restart();
    final rider = signedIn().current!;
    final trip = findOptions(app.sim, 'COMSATS University').firstWhere((o) => o.route == routes[0]);
    await app.bookings.book(rider, trip, seats: 2);

    app = await restart();
    final kept = app.bookings.forRider(rider.email).single;
    expect((kept.id, kept.seats, kept.totalFare, kept.status), ('RW-1001', 2, 160, BookingStatus.confirmed));
    expect(app.bookings.remainingSeats(trip.route, trip.bus), 38);
    expect((await app.bookings.book(rider, trip)).error, oneTripOnly);
    final other = Account('Bilal', 'b@example.com', Role.rider, '', '');
    giveMoney(app.bookings.wallet, other.email);
    expect((await app.bookings.book(other, trip)).booking!.id, 'RW-1002');
  });

  test('a new install is filled with sample data', () async {
    final db = await openTestDatabase(file, sample: true);
    final counts = {for (final table in schema.keys) table: db.loaded(table).length};
    expect(counts, {
      'users': 10,
      'commutes': 2,
      'routes': 0,
      'vehicles': 0,
      'bookings': 45,
      'top_ups': 18,
      'past_trips': 2016,
      'settings': 0,
    });
  });

  test('sample data is only added once', () async {
    await restart(sample: true);
    final app = await restart(sample: true);
    await app.useDemo(Role.rider);
    await app.deleteAccount();
    expect((await restart(sample: true)).accounts.count, 9);
  });

  test('the sample day gives the operator passengers, once', () async {
    final app = await restart(sample: true);
    await startSampleDay(app);
    expect(app.bookings.forOperator(demoOperator), hasLength(8));
    await startSampleDay(app); // opening the app twice does not book twice
    expect(app.bookings.forOperator(demoOperator), hasLength(8));
  });

  test('every demo account can be opened from the sample data', () async {
    final app = await restart(sample: true);
    for (final role in Role.values) {
      await app.useDemo(role);
      expect(app.accounts.current!.role, role);
    }
    expect(app.accounts.count, 11); // only the conductor's, which the sample data does not have, was made
  });

  test('a new day clears the trip and closes the bookings of the day before', () async {
    final app = await restart(sample: true);
    await app.useDemo(Role.rider);
    final plan = await app.agent.plan('COMSATS University by 9');
    app.trip.start(plan, 'COMSATS University by 9');
    final ticket = (await app.bookings.book(app.accounts.current!, plan.option!)).booking!;
    app.sim.delay(ticket.route, 10);
    app.sim
      ..day = 'yesterday'
      ..start();
    app.sim.dispose();
    expect(app.trip.option, isNull);
    expect(app.sim.alerts(), isEmpty);
  });

  for (final version in [1, 2, 4, 5, 6]) {
    test('updating from version $version keeps accounts, bookings and wallets, and crews become operators', () async {
      databaseFactory = databaseFactoryFfiNoIsolate;
      final rows = sampleData();
      final users = schema['users']!.replaceFirst(
          "('rider', 'staff', 'conductor')", version < 5 ? "('rider', 'driver', 'conductor', 'staff')" : "('rider', 'staff')");
      final old = await openDatabase(file, version: version, onCreate: (db, _) async {
        for (final MapEntry(key: table, value: columns) in {...schema, 'users': users}.entries) {
          final notYet = [
            if (version < 4) ...['latitude', 'longitude'],
            if (version < 6 && table == 'bookings') ...['day', 'trip'],
            if (version < 6 && table == 'top_ups') 'status',
          ];
          if (table == 'vehicles' || version < 5 && table == 'routes' || version < 3 && table == 'top_ups') continue;
          await db.execute('CREATE TABLE $table ('
              '${columns.replaceAll(RegExp(notYet.map((c) => ',\\s+$c (REAL|TEXT NOT NULL)(?=,|\$)').join('|')), '')})');
          if (version == 1 && table == 'past_trips') continue; // no vans yet
          for (final row in rows[table] ?? const <DbRow>[]) {
            await db.insert(table, {...row}..removeWhere((column, _) => notYet.contains(column)));
          }
        }
        await db.execute('CREATE TABLE buses (plate TEXT PRIMARY KEY)');
        for (final (email, role) in [
          ('dan@home.com', version < 5 ? 'driver' : 'staff'),
          if (version < 5) ...[('driver@routewatch.demo', 'driver'), ('asad@sample.demo', 'conductor')],
        ]) {
          await db.insert('users', {'email': email, 'name': 'Dan', 'role': role, 'salt': '', 'hash': '', 'homeStop': 'H-8', 'premium': 0});
        }
      });
      await old.close();

      final app = await restart(sample: true);
      expect((app.accounts.count, app.bookings.all.length), (11, 45)); // the made-up crews are gone
      expect(await app.accounts.signIn('dan@home.com', ''), isNotNull);
      final db = await openTestDatabase(file);
      expect(db.loaded('users').firstWhere((u) => u['email'] == 'dan@home.com')['role'], 'staff');
      await app.useDemo(Role.rider);
      expect(app.bookings.balance(app.accounts.current!.email), 1500); // rides from before cost nothing now
      final trip = findOptions(app.sim, 'COMSATS University').first;
      expect((await app.bookings.book(app.accounts.current!, trip)).error, isNull);
      // The new role is allowed, and a conductor's vehicle is kept.
      await app.useDemo(Role.conductor);
      await app.routeBook.register(app.accounts.current!.email, 'Van 1', 'lea-1234', 12);
      vehicleSeats.clear();
      final again = await restart();
      expect(again.accounts.current!.role, Role.conductor);
      expect(again.routeBook.vehicles.values.single['plate'], 'LEA-1234');
      expect(routeNamed('Van 1').seats, 12);
      vehicleSeats.clear();
    });
  }
}
