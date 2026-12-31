// The booking server: what riders and operators share between phones.
// It alone decides whether a seat is free.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/polar.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Json = Map<String, dynamic>;
typedef Person = ({String email, String name, String role});

/// A request that is refused, with the HTTP status and the reason.
class Refused implements Exception {
  final int status;
  final String reason;
  const Refused(this.status, this.reason);
}

class BookingServer {
  final Database _db;
  final _sessions = <String, Person>{}; // token -> who holds it
  final _records = <(String, String), ({int version, Json? data})>{}; // (kind, id) -> its newest state
  int _version = 0;

  final (String, double) Function() time; // the day and the time in Islamabad. Tests choose their own.
  final Polar polar;
  String _day = '';

  BookingServer({String? file, this.time = islamabadTime, this.polar = const Polar()})
      : _db = file == null ? sqlite3.openInMemory() : sqlite3.open(file) {
    _db.execute('CREATE TABLE IF NOT EXISTS people (email TEXT PRIMARY KEY, name TEXT, role TEXT, secret TEXT)');
    _db.execute('CREATE TABLE IF NOT EXISTS records (kind TEXT, id TEXT, data TEXT, PRIMARY KEY (kind, id))');
    for (final row in _db.select('SELECT * FROM records')) {
      _records[(row['kind'], row['id'])] = (version: ++_version, data: jsonDecode(row['data']));
    }
    addRoutes([for (final (_, route) in _all('route')) BusRoute.fromRow(route)]);
    _useVehicles();
  }

  /// Answers phones until it is closed. Only this computer can reach it unless [address] says otherwise.
  Future<HttpServer> listen(int port, {InternetAddress? address}) async {
    final server = await HttpServer.bind(address ?? InternetAddress.loopbackIPv4, port);
    server.listen(_answer);
    return server;
  }

  Future<void> _answer(HttpRequest request) async {
    var status = 200;
    Json reply;
    try {
      _checkDay();
      if (request.contentLength > 500000) throw const Refused(413, 'Too much data');
      final text = await utf8.decodeStream(request);
      final body = text.isEmpty ? <String, dynamic>{} : jsonDecode(text) as Json;
      final path = request.uri.path;
      if (path == '/join') {
        reply = _join(body);
      } else {
        final token = request.headers.value('authorization')?.replaceFirst('Bearer ', '');
        final me = _sessions[token] ?? (throw const Refused(401, 'Sign in first'));
        reply = switch (path) {
          '/changes' => _changes(me, int.parse(request.uri.queryParameters['since'] ?? '0')),
          '/book' => _book(me, body),
          '/cash' => _cash(me, body),
          '/topup' => await _topUp(me, body['id']),
          '/status' => _setStatus(me, body['id'], body['status']),
          '/share' => _share(me, body['kind'], body['id'], body['data']),
          '/forget' => _forget(me),
          _ => throw const Refused(404, 'No such page'),
        };
      }
    } on Refused catch (e) {
      (status, reply) = (e.status, {'error': e.reason});
    } catch (_) {
      (status, reply) = (400, {'error': 'That request makes no sense'}); // broken or hostile input
    }
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(reply));
    await request.response.close();
  }

  // ---- people

  /// The first phone to use an email owns it: later it must show the same secret.
  Json _join(Json body) {
    final email = '${body['email']}'.trim().toLowerCase(), name = '${body['name']}', role = '${body['role']}';
    if (!email.contains('@') || name.length < 2 || '${body['secret']}'.length < 16) {
      throw const Refused(400, 'Incomplete account');
    }
    if (!['rider', 'staff', 'conductor'].contains(role)) throw const Refused(400, 'Unknown role');
    final secret = '${sha256.convert(utf8.encode('$email ${body['secret']}'))}';
    final known = _db.select('SELECT * FROM people WHERE email = ?', [email]).firstOrNull;
    if (known != null && (known['secret'] != secret || known['role'] != role)) {
      throw const Refused(403, 'This email belongs to an account on another phone');
    }
    if (known == null) _db.execute('INSERT INTO people VALUES (?, ?, ?, ?)', [email, name, role, secret]);
    final random = Random.secure();
    final token = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    _sessions[token] = (email: email, name: name, role: role);
    return {'token': token};
  }

  /// Deletes an account with its bookings and its money. An operator's routes stop running.
  Json _forget(Person me) {
    _db.execute('DELETE FROM people WHERE email = ?', [me.email]);
    _sessions.removeWhere((_, person) => person.email == me.email);
    for (final kind in ['booking', 'topup']) {
      for (final (id, data) in _all(kind).toList()) {
        if (data[kind == 'booking' ? 'riderEmail' : 'email'] == me.email) _save(kind, id, null);
      }
    }
    for (final (name, route) in _all('route').toList()) {
      if (route['owner'] == me.email) _saveRoute(name, {...route, 'closed': 1});
    }
    if (_records[('vehicle', me.email)] != null) _save('vehicle', me.email, null);
    _useVehicles();
    return {};
  }

  // ---- records

  Iterable<(String, Json)> _all(String kind) sync* {
    for (final MapEntry(key: (k, id), value: (version: _, :data)) in _records.entries.toList()) {
      if (k == kind && data != null) yield (id, data);
    }
  }

  void _save(String kind, String id, Json? data) {
    _records[(kind, id)] = (version: ++_version, data: data);
    if (data == null) {
      _db.execute('DELETE FROM records WHERE kind = ? AND id = ?', [kind, id]);
    } else {
      _db.execute('INSERT OR REPLACE INTO records VALUES (?, ?, ?)', [kind, id, jsonEncode(data)]);
    }
  }

  /// Everything that changed after version [since], as far as [me] may see it.
  Json _changes(Person me, int since) => {
    'version': _version,
    'records': [
      for (final MapEntry(key: (kind, id), value: (:version, :data)) in _records.entries)
        if (version > since) {'kind': kind, 'id': id, 'data': data == null ? null : _visible(me, kind, data)},
    ],
  };

  /// Riders never see who else is on a bus. Operators see the names of their own passengers.
  Json? _visible(Person me, String kind, Json data) => switch (kind) {
    'booking' when data['riderEmail'] == me.email || _runs(me, data['routeName']) => data,
    'booking' => _active(data) ? {...data, 'riderEmail': '', 'riderName': ''} : null, // the seats are taken
    'topup' => data['email'] == me.email ? data : null,
    _ => data,
  };

  /// Is this the operator of that route?
  bool _runs(Person me, String route) => me.role == 'staff' && routeNamed(route).owner == me.email;

  // ---- bookings

  bool _active(Json booking) => booking['status'] == 'confirmed' || booking['status'] == 'boarded';

  String _tripOf(Json b) => jsonEncode([b['routeName'], b['back'], b['bus']]);

  // ---- money

  /// Puts a payment into the wallet, once. The phone sends only its number: Polar says whether it was paid, and how much.
  Future<Json> _topUp(Person me, String id) async {
    final demo = me.email.endsWith('.demo') && id == 'start-${me.email}'; // what a demo account starts with
    final payment = demo ? (rupees: demoMoney, status: 'succeeded') : await polar.find(id);
    if (payment?.status != 'succeeded') throw const Refused(402, 'Polar has not received this payment');
    if (_records[('topup', id)] == null) {
      _save('topup', id, {'id': id, 'email': me.email, 'amount': payment!.rupees, 'at': DateTime.now().toIso8601String()});
    }
    return {};
  }

  /// What a rider can still spend. Booked seats count until the booking is cancelled or missed.
  int _balance(Person me) {
    final added = _all('topup').where((t) => t.$2['email'] == me.email).fold(0, (sum, t) => sum + (t.$2['amount'] as int));
    final spent = _all('booking')
        .where((b) => b.$2['riderEmail'] == me.email && !['cancelled', 'missed'].contains(b.$2['status']));
    return added - spent.fold(0, (sum, b) => sum + _fareOf(b.$2));
  }

  int _fareOf(Json booking) => (booking['seats'] as int) * (booking['farePerSeat'] as int);

  /// One request is handled at a time, so two riders can never get the same last seat.
  Json _book(Person me, Json b) {
    final route = routeNamed(b['routeName'], back: b['back'] == 1);
    final int from = b['fromStop'], to = b['toStop'], seats = b['seats'], bus = b['bus'], board = b['boardTime'];
    if (from < 0 || to <= from || to >= route.stops.length || bus < 0) throw const Refused(400, 'No such trip');
    if (seats < 1 || seats > maxSeats) throw const Refused(409, 'Choose between 1 and $maxSeats seats.');
    if (board < time().$2.floor()) throw Refused(409, 'That ${route.kind} has already left.');
    final trip = _tripOf(b);
    if (route.closed || _records[('trouble', 'line ${route.name}')]?.data?['stopped'] != null) {
      throw Refused(409, '${route.label} has stopped and cannot be booked.');
    }

    // A rider who changes buses gives up this booking, but only once the new one is certain.
    final old = _records[('booking', b['instead'])]?.data;
    if (old != null && (old['riderEmail'] != me.email || old['status'] != 'confirmed')) {
      throw const Refused(403, 'You cannot change this booking');
    }

    final part = old?['trip'] ?? b['trip'];
    final held = [for (final (_, x) in _all('booking')) if (_active(x) && x['riderEmail'] == me.email && x['id'] != old?['id']) x];
    if (held.length >= 4 || held.any((x) => x['trip'] != part || _tripOf(x) == trip)) throw const Refused(409, oneTripOnly);
    final left = max(0, route.seats - _taken(trip));
    if (seats > left) {
      throw Refused(
        409,
        left == 0 ? 'No seats left on this ${route.kind}.' : 'Only ${plural(left, 'seat')} left on this ${route.kind}.',
      );
    }
    final price = fareFor(route, from, to); // the phone does not choose its own price
    final missing = seats * price - _balance(me) - (old == null ? 0 : _fareOf(old));
    if (missing > 0) throw Refused(409, walletShort(missing));
    final id = _nextId();
    final booking = {
      'id': id,
      'day': _day,
      'trip': part ?? id,
      'riderEmail': me.email,
      'riderName': me.name,
      'routeName': route.name,
      'back': route.back ? 1 : 0,
      'bus': bus,
      'fromStop': from,
      'toStop': to,
      'boardTime': board,
      'arriveTime': b['arriveTime'] as int,
      'seats': seats,
      'farePerSeat': price,
      'status': 'confirmed',
    };
    _save('booking', booking['id'] as String, booking);
    if (old != null) _save('booking', old['id'], {...old, 'status': 'cancelled'});
    return {'booking': booking};
  }

  /// Somebody paying the conductor in cash takes a seat, so that no phone sells it again.
  Json _cash(Person me, Json b) {
    final route = routeNamed(b['routeName'], back: b['back'] == 1);
    if (me.role != 'conductor' || _records[('vehicle', me.email)]?.data?['route'] != route.name) {
      throw const Refused(403, 'This is not your line');
    }
    if (_taken(_tripOf(b)) >= route.seats) throw Refused(409, 'No seats left on this ${route.kind}.');
    final id = _nextId();
    final booking = {
      'id': id,
      'day': _day,
      'trip': id,
      'riderEmail': '',
      'riderName': 'Cash',
      'routeName': route.name,
      'back': route.back ? 1 : 0,
      'bus': b['bus'] as int,
      'fromStop': 0,
      'toStop': route.stops.length - 1,
      'boardTime': b['boardTime'] as int,
      'arriveTime': b['arriveTime'] as int,
      'seats': 1,
      'farePerSeat': 0,
      'status': 'boarded',
    };
    _save('booking', id, booking);
    return {'booking': booking};
  }

  /// The seats that are gone on one bus.
  int _taken(String trip) => _all('booking')
      .where((b) => _active(b.$2) && _tripOf(b.$2) == trip)
      .fold(0, (sum, b) => sum + (b.$2['seats'] as int));

  String _nextId() => 'RW-${_all('booking').fold(5000, (top, x) => max(top, int.parse(x.$1.substring(3)))) + 1}';

  /// The rider cancels, gets on, which pays the fare, and gets off. The operator's phone may say it first.
  Json _setStatus(Person me, String id, String status) {
    final b = _records[('booking', id)]?.data ?? (throw const Refused(404, 'No such booking'));
    final mine = b['riderEmail'] == me.email, operator = _runs(me, b['routeName']);
    final cash = me.role == 'conductor' && b['farePerSeat'] == 0; // a seat the conductor counted
    if (b['status'] == status && (mine || operator || cash)) return {}; // the other phone was faster
    final allowed = switch (status) {
      'cancelled' => mine && b['status'] == 'confirmed' || cash && b['status'] == 'boarded',
      'boarded' => mine && b['status'] == 'confirmed',
      'missed' => (mine || operator) && b['status'] == 'confirmed',
      'completed' => (mine || operator || cash) && b['status'] == 'boarded',
      _ => false,
    };
    if (!allowed) throw const Refused(403, 'You cannot change this booking');
    _save('booking', id, {...b, 'status': status});
    return {};
  }

  // ---- routes and trouble

  Json _share(Person me, String kind, String id, Json? change) {
    switch (kind) {
      case 'route':
        final old = madeRoutes[id];
        if (me.role != 'staff' || change!['name'] != id || change['owner'] != me.email || (old != null && old.owner != me.email)) {
          throw const Refused(403, 'This is not your route');
        }
        final route = BusRoute.fromRow(change);
        if (sampleRoutes.any((r) => r.name == id) || route.problem != null) throw Refused(409, route.problem ?? 'This name is already used');
        _saveRoute(id, route.toRow());
      case 'vehicle':
        if (me.role != 'conductor' || id != me.email || change!['owner'] != me.email) {
          throw const Refused(403, 'This is not your vehicle');
        }
        final String line = change['route'], plate = change['plate'];
        final int seats = change['seats'];
        if (!routes.any((r) => r.name == line) || plate.length > 12 || seats < 4 || seats > 100) {
          throw const Refused(409, 'Check the vehicle');
        }
        _save(kind, id, {'owner': id, 'route': line, 'plate': plate, 'seats': seats});
        _useVehicles();
      case 'trouble':
        _save(kind, id, change); // anybody can hold up a line: riders do it with the demo tools
      default:
        throw const Refused(400, 'Unknown kind');
    }
    return {};
  }

  void _useVehicles() => useVehicles([for (final (_, vehicle) in _all('vehicle')) vehicle]);

  /// A closed route gives everybody who is still waiting their money back.
  void _saveRoute(String name, Json route) {
    _save('route', name, route);
    addRoutes([BusRoute.fromRow(route)]);
    if (route['closed'] != 1) return;
    for (final (id, b) in _all('booking').toList()) {
      if (b['routeName'] == name && b['status'] == 'confirmed') _save('booking', id, {...b, 'status': 'cancelled'});
    }
  }

  /// A new day begins with every line on time, and yesterday's rides are over.
  void _checkDay() {
    final (today, _) = time();
    if (today == _day) return;
    _day = today;
    for (final (id, b) in _all('booking').toList()) {
      if (_active(b) && b['day'] != today) {
        _save('booking', id, {...b, 'status': b['status'] == 'boarded' ? 'completed' : 'missed'});
      }
    }
    for (final (id, _) in _all('trouble').toList()) {
      _save('trouble', id, null);
    }
  }
}
