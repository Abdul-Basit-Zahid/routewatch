// Several phones and one booking server: what one person does, the others see.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:routewatch/accounts.dart';
import 'package:routewatch/bookings.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/walking.dart';
import '../../server/booking_server.dart';
import 'package:routewatch/wallet.dart';
import '../helpers.dart';

void main() {
  late HttpServer server;
  var open = false, port = 0;
  var today = islamabadTime().$1;
  final polar = FakePolar(status: 'succeeded', rupees: 2000);
  setUp(() async {
    server = await BookingServer(time: () => (today, 480), polar: polar.polar).listen(0);
    open = true;
    port = server.port;
  });
  Future<void> stopServer() async {
    if (open) await server.close(force: true);
    open = false;
  }

  tearDown(stopServer);

  String url() => 'http://127.0.0.1:$port';

  /// A phone with somebody signed in, connected to the server.
  Future<AppModel> phone(String name, Role role) async {
    final app = AppModel(llm: FakeLlm(), mapTiles: false, serverUrl: url());
    await app.accounts.register(name, '$name@routewatch.demo', 'pass1234', role: role);
    await app.online.sync();
    addTearDown(app.online.dispose);
    if (role == Role.rider) {
      await app.bookings.wallet.check(polar.polar, app.accounts.current!.email, 'polar_c_$name');
    }
    return app;
  }

  /// Lets changes travel to the server and back to every phone.
  Future<void> settle(List<AppModel> phones) async {
    for (var i = 0; i < 3; i++) {
      await Future.delayed(const Duration(milliseconds: 60));
      for (final app in phones) {
        await app.online.sync();
      }
    }
  }

  /// An operator who has just put a van on the road.
  Future<AppModel> operatorWithVan(String name) async {
    final app = await phone('Omar', Role.staff);
    final stops = [for (final stop in ['G-9 Markaz', 'H-8', 'Faizabad', 'Khanna Pul', 'Tarlai']) stopNamed(stop)!];
    final (:roads, :minutes) = straightRoads([for (final s in stops) s.at]);
    await app.routeBook.add(BusRoute(name, 0xFF00838F, stops, minutes,
        firstBus: 480, every: 15, van: true, owner: app.accounts.current!.email, roads: roads));
    await settle([app]);
    return app;
  }

  TripOption tripOn(AppModel app, String route) =>
      TripOption(routeNamed(route), 1, 0, routeNamed(route).stops.length - 1, 5, 0, 0).refresh(app.sim);

  test('a conductor on another phone sees the seats, and the vehicle limits how many there are', () async {
    final conductor = await phone('Cara', Role.conductor), rider = await phone('Rida', Role.rider);
    await conductor.routeBook.register(conductor.accounts.current!.email, 'Van 1', 'LEA 7', 4);
    await settle([conductor]);
    vehicleSeats.clear(); // the other phone knows it only from the server
    await settle([rider]);
    final van = routeNamed('Van 1');
    final trip = TripOption(van, rider.sim.nextBuses(van, count: 1, stop: 0).first, 0, van.stops.length - 1, 0, 0, 0);
    expect(rider.bookings.remainingSeats(trip.route, trip.bus), 4);
    expect((await rider.bookings.book(rider.accounts.current!, trip, seats: 5)).error, 'Only 4 seats left on this van.');
    expect((await rider.bookings.book(rider.accounts.current!, trip, seats: 3)).error, isNull);
    await settle([conductor]);
    final seen = conductor.bookings.forBus(trip.route, trip.bus).single;
    expect((seen.seats, seen.riderName), (3, '')); // seats, not who

    // A cash passenger takes the last seat for everybody.
    await conductor.bookings.addCash(trip.route, trip.bus);
    await settle([rider]);
    expect(rider.bookings.remainingSeats(trip.route, trip.bus), 0);
    await conductor.bookings.removeCash(trip.route, trip.bus);
    await settle([conductor, rider]);
    expect(rider.bookings.remainingSeats(trip.route, trip.bus), 1);
    vehicleSeats.clear();
  });

  test('a made route reaches the riders, and their bookings reach only its operator', () async {
    final operator = await operatorWithVan('Omar One');
    madeRoutes.clear(); // the other phones know it only from the server
    addRoutes(const []);
    final rider = await phone('Rida', Role.rider), stranger = await phone('Sam', Role.rider);
    final rival = await phone('Rex', Role.staff);
    await settle([rider, stranger, rival]);
    final trip = tripOn(rider, 'Omar One');

    final booked = await rider.bookings.book(rider.accounts.current!, trip, seats: 2);
    expect(booked.error, isNull);
    expect(booked.booking!.farePerSeat, 100);
    await settle([operator, stranger, rival]);

    final seen = operator.bookings.forOperator('omar@routewatch.demo').single;
    expect((seen.riderName, seen.seats, seen.from, seen.to), ('Rida', 2, 'G-9 Markaz', 'Tarlai'));
    expect(operator.bookings.newest!.id, seen.id);
    // The others see that the seats are gone, but not who took them.
    for (final other in [stranger, rival]) {
      final hidden = other.bookings.forBus(trip.route, trip.bus).single;
      expect((hidden.riderName, hidden.riderEmail), ('', ''));
      expect(other.bookings.remainingSeats(trip.route, trip.bus), 12);
    }

    // Rida's phone notices that she is on board. The fare goes to the operator.
    await rider.bookings.board(rider.bookings.all.single);
    await settle([rider, operator]);
    expect(rider.bookings.balance('rida@routewatch.demo'), 1800);
    expect(operator.bookings.earned('omar@routewatch.demo'), 200);
  });

  test('a closed route is gone from every phone, and the money is back', () async {
    final operator = await operatorWithVan('Omar Two');
    final rider = await phone('Rida', Role.rider);
    await rider.bookings.book(rider.accounts.current!, tripOn(rider, 'Omar Two'));
    await settle([rider, operator]);
    await operator.closeRoute(routeNamed('Omar Two'));
    await settle([operator, rider]);
    expect(routes.any((r) => r.name == 'Omar Two'), isFalse);
    expect(rider.bookings.all.single.status, BookingStatus.cancelled);
    expect(rider.bookings.balance('rida@routewatch.demo'), 2000);
  });

  test('a missed ride costs nothing', () async {
    final operator = await operatorWithVan('Omar Three');
    final rider = await phone('Lena', Role.rider);
    final trip = tripOn(rider, 'Omar Three');
    await rider.bookings.book(rider.accounts.current!, trip);
    await settle([rider, operator]);
    for (final app in [rider, operator]) {
      app.sim.tick(trip.arrive - app.sim.now + 1);
    }
    await settle([rider, operator]);
    expect(rider.bookings.all.single.status, BookingStatus.missed);
    expect(rider.bookings.balance('lena@routewatch.demo'), 2000);
  });

  test('the demo accounts work on several phones at once', () async {
    AppModel demoPhone() {
      final app = AppModel(llm: FakeLlm(), mapTiles: false, serverUrl: url());
      addTearDown(app.online.dispose);
      return app;
    }

    final one = demoPhone(), two = demoPhone(), three = demoPhone();
    await one.useDemo(Role.staff);
    await two.useDemo(Role.staff);
    await three.useDemo(Role.rider);
    await settle([one, two, three]);
    expect([one, two, three].every((app) => app.online.connected), isTrue);
  });

  test('two phones cannot both get the last seats', () async {
    await operatorWithVan('Omar Four');
    final riders = [for (final name in ['Ann', 'Ben', 'Cat', 'Dee']) await phone(name, Role.rider)];
    await settle(riders);
    final trip = tripOn(riders.first, 'Omar Four');
    // 14 seats, and four people ask for 5 each at the same moment.
    final replies = await Future.wait([for (final r in riders) r.bookings.book(r.accounts.current!, trip, seats: 5)]);
    expect(replies.where((r) => r.booking != null), hasLength(2));
    expect(replies.where((r) => r.error == 'Only 4 seats left on this van.'), hasLength(2));
  });

  test('delays and cancelled seats reach the other phones, and a new day clears them', () async {
    final operator = await operatorWithVan('Omar Five');
    final rider = await phone('Rida', Role.rider);
    final trip = tripOn(rider, 'Omar Five');
    await rider.bookings.book(rider.accounts.current!, trip);
    operator.sim.delay(trip.route, 10, fromBus: 0);
    await settle([operator, rider]);
    expect(rider.sim.delayOf(trip.route, trip.bus), 10);
    await rider.bookings.cancel(rider.bookings.all.single);
    await settle([rider, operator]);
    expect(operator.bookings.forBus(trip.route, trip.bus), isEmpty);

    today = '2099-01-01';
    await settle([rider, operator]);
    expect(operator.sim.delayOf(trip.route, trip.bus), 0);
  });

  test('the server also holds everybody to one trip', () async {
    await operatorWithVan('Omar Six');
    final rider = await phone('Rida', Role.rider);
    final me = rider.accounts.current!, trip = tripOn(rider, 'Omar Six');
    await settle([rider]);
    // Two taps at the same moment: this phone does not know about the first booking yet.
    final replies = await Future.wait([rider.bookings.book(me, trip), rider.bookings.book(me, trip)]);
    expect([for (final r in replies) ?r.error], [oneTripOnly]);
  });

  test('the server believes Polar about a payment, not the phone', () async {
    final rider = await phone('Mina', Role.rider);
    await settle([rider]);
    polar.status = 'open';
    addTearDown(() => polar.status = 'succeeded');
    rider.online.addMoney(TopUp('polar_c_fake', rider.accounts.current!.email, 9999, DateTime.now()));
    await settle([rider]);
    expect(rider.bookings.wallet.of(rider.accounts.current!.email).map((t) => t.amount), [2000]);
  });

  test('without the server a booking is soon made on this phone instead', () async {
    final rider = await phone('Rida', Role.rider);
    final trip = findOptions(rider.sim, 'Saddar').first;
    await stopServer();
    final reply = await rider.bookings.book(rider.accounts.current!, trip);
    expect(reply.booking, isNull);
    expect(reply.error, contains('nothing was booked'));
    expect(rider.bookings.all, isEmpty);
    await rider.online.sync(); // the app does this every second, and sees that the server is gone
    final again = await rider.bookings.book(rider.accounts.current!, trip);
    expect(again.booking!.id, 'RW-1001');
  });

  test('without a server the app keeps working on this phone only', () async {
    await stopServer();
    final rider = await phone('Rida', Role.rider);
    expect(rider.online.connected, isFalse);
    final reply = await rider.bookings.book(rider.accounts.current!, findOptions(rider.sim, 'Saddar').first);
    expect(reply.booking!.id, 'RW-1001');
  });

  test('the server refuses what somebody may not do', () async {
    await operatorWithVan('Omar Six');
    final rider = await phone('Rida', Role.rider);
    final trip = tripOn(rider, 'Omar Six');
    final ticket = (await rider.bookings.book(rider.accounts.current!, trip)).booking!;

    Future<(int, dynamic)> send(String path, Object body, [String? token]) async {
      final reply = await http.post(Uri.parse('${url()}$path'),
          headers: {if (token != null) 'authorization': 'Bearer $token'}, body: body is String ? body : jsonEncode(body));
      return (reply.statusCode, jsonDecode(reply.body));
    }

    Future<String> join(String name, String role) async =>
        (await send('/join', {'email': '$name@routewatch.demo', 'name': name, 'role': role, 'secret': 'a-long-secret-value'})).$2['token'];

    expect((await send('/book', {})).$1, 401);
    // Somebody else cannot sign in with Rida's email.
    expect((await send('/join', {'email': 'rida@routewatch.demo', 'name': 'Rida', 'role': 'rider', 'secret': 'a-long-secret-value'})).$1, 403);

    final mallory = await join('mallory', 'rider');
    // No money, no seat, and nobody can print their own.
    expect((await send('/book', ticket.toRow(), mallory)).$2['error'], 'Your wallet is Rs 100 short.');
    expect((await send('/topup', {'id': 'made-up'}, mallory)).$1, 402);
    expect((await send('/topup', {'id': 'start-rida@routewatch.demo'}, mallory)).$1, 402);
    expect((await send('/topup', {'id': 'polar_c_mallory'}, mallory)).$1, 200);
    expect((await send('/topup', {'id': 'polar_c_mallory'}, mallory)).$1, 200); // again, but it counts once
    expect((await send('/changes?since=0', '', mallory)).$2['records'].where((r) => r['kind'] == 'topup' && r['data'] != null), hasLength(1));
    expect((await send('/status', {'id': ticket.id, 'status': 'cancelled'}, mallory)).$1, 403);
    expect((await send('/status', {'id': ticket.id, 'status': 'boarded'}, mallory)).$1, 403);
    // Only an operator makes routes, and only their own.
    final row = trip.route.toRow(), rex = await join('rex', 'staff');
    Future<int> share(Object data, String token, [String id = 'Omar Six']) async =>
        (await send('/share', {'kind': 'route', 'id': id, 'data': data}, token)).$1;
    expect(await share({...row, 'owner': 'mallory@routewatch.demo'}, mallory), 403);
    expect(await share({...row, 'closed': 1}, rex), 403);
    expect(await share({...row, 'owner': 'rex@routewatch.demo'}, rex), 403); // taking over somebody else's
    expect(await share({...row, 'name': 'Blue', 'owner': 'rex@routewatch.demo'}, rex, 'Blue'), 409);
    expect(await share({...row, 'name': 'Rex', 'owner': 'rex@routewatch.demo', 'seats': 5000}, rex, 'Rex'), 409);
    expect((await send('/status', {'id': ticket.id, 'status': 'completed'}, rex)).$1, 403);
    expect((await send('/book', {...ticket.toRow(), 'seats': 7}, mallory)).$1, 409);
    expect((await send('/book', {...ticket.toRow(), 'seats': -1}, mallory)).$1, 409);
    expect((await send('/book', {...ticket.toRow(), 'fromStop': 4, 'toStop': 2}, mallory)).$1, 400);
    expect((await send('/book', 'not json', mallory)).$1, 400);
    // A phone cannot set its own price.
    expect((await send('/book', {...ticket.toRow(), 'farePerSeat': 1}, mallory)).$2['booking']['farePerSeat'], 100);
  });
}
