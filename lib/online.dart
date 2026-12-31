// Shares bookings, routes, delays and wallet money with other phones, through the booking server
// (server/booking_server.dart). Without a server everything stays on this phone.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'accounts.dart';
import 'bookings.dart';
import 'data.dart';
import 'planner.dart';
import 'route_book.dart';
import 'simulator.dart';
import 'wallet.dart';

/// Sends one change to the other phones: what kind of thing, which one, and its new values.
typedef Share = void Function(String kind, String id, DbRow? change);

typedef Json = Map<String, dynamic>;

/// The server said no, and why.
class Refusal implements Exception {
  final int status;
  final String reason;
  const Refusal(this.status, this.reason);
}

class Online extends ChangeNotifier {
  /// "adb reverse tcp:8090 tcp:8090" makes the computer's server look as if it were on the phone.
  static const defaultUrl = String.fromEnvironment('SERVER_URL', defaultValue: 'http://127.0.0.1:8090');

  final String url;
  final Accounts accounts;
  final Simulator sim;
  final RouteBook routeBook;
  final Bookings bookings;

  bool connected = false; // the last message got through
  bool joined = false; // the server keeps the bookings, even while the connection is down
  String? _token, _tokenOf; // proves to the server who is signed in
  int _version = 0; // the newest change this phone knows
  String? problem; // why the server does not accept this account
  Timer? _timer;
  Future<void>? _running;
  bool _closed = false;
  Future<void> _queue = Future.value(); // changes are sent one after the other
  int _waiting = 0; // how many are still on their way

  Online(this.accounts, this.sim, this.routeBook, this.bookings, {this.url = defaultUrl}) {
    sim.share = routeBook.share = _share;
    bookings.online = bookings.wallet.online = this;
  }

  /// Looks for news every second.
  void start() => _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => sync());

  /// Fetches what other phones changed. Asking again while it is busy waits for the same answer.
  Future<void> sync() => _running ??= _sync().whenComplete(() => _running = null);

  /// The same for somebody who has just signed in.
  Future<void> refresh() async {
    await _running;
    if (joined) await sync();
  }

  Future<void> _sync() async {
    final me = accounts.current;
    if (me == null) return;
    try {
      if (_tokenOf != me.email) await _join(me);
      final news = await _send('/changes?since=$_version');
      // Something changed here meanwhile: this news may be older than that, so ask again later.
      if (_waiting == 0 && accounts.current == me) await _apply(news, me);
      _setConnected(true);
    } on Refusal catch (e) {
      if (e.status == 401) _tokenOf = null; // the server was restarted: sign in again
      problem = e.reason;
      _setConnected(false);
    } catch (_) {
      problem = null;
      _setConnected(false); // no server, or no way to reach it
    }
  }

  void _setConnected(bool value) {
    if (_closed || connected == value) return;
    connected = value;
    notifyListeners();
  }

  Future<void> _join(Account me) async {
    final reply = await _send('/join', {
      'email': me.email,
      'name': me.name,
      'role': me.role.name,
      // Only the scrambled password leaves the phone. Demo accounts are the same on every phone.
      'secret': demoEmails.containsValue(me.email) ? 'routewatch-demo-account' : '${me.salt}${me.hash}',
    });
    _token = reply['token'];
    _tokenOf = me.email;
    _version = 0; // everybody may see different things
  }

  Future<Json> _send(String path, [Json? body, String? token]) async {
    final headers = {'authorization': 'Bearer ${token ?? _token}'};
    final address = Uri.parse('$url$path');
    final reply = await (body == null
            ? http.get(address, headers: headers)
            : http.post(address, headers: headers, body: jsonEncode(body)))
        .timeout(const Duration(seconds: 4));
    final answer = jsonDecode(utf8.decode(reply.bodyBytes)) as Json;
    if (reply.statusCode != 200) throw Refusal(reply.statusCode, answer['error']);
    return answer;
  }

  Future<void> _apply(Map<String, dynamic> news, Account me) async {
    final everything = _version == 0;
    if (!joined) {
      sim.clearTrouble();
      await bookings.joinServer(me.email);
      joined = true;
    }
    final records = {for (final kind in ['route', 'vehicle', 'trouble', 'topup', 'booking']) kind: <String, Json?>{}};
    for (final r in news['records']) {
      records[r['kind']]?[r['id']] = r['data'];
    }
    if (records['route']!.isNotEmpty) await routeBook.receive(records['route']!); // first: the bookings are about them
    if (records['vehicle']!.isNotEmpty) await routeBook.receiveVehicles(records['vehicle']!);
    if (records['trouble']!.isNotEmpty) sim.receive(records['trouble']!);
    if (records['topup']!.isNotEmpty) await bookings.wallet.receive(records['topup']!);
    if (records['booking']!.isNotEmpty) await bookings.receive(records['booking']!, announce: !everything);
    _version = news['version'];
    if (everything) {
      _introduce(records['route']!.keys.toSet(), records['topup']!.keys.toSet(), me);
      if (routeBook.vehicles[me.email] case final own? when records['vehicle']![me.email] == null) {
        _share('vehicle', me.email, own);
      }
    }
  }

  /// Tells the server about this phone's routes and wallet money that it does not know yet.
  void _introduce(Set<String> knownRoutes, Set<String> knownMoney, Account me) {
    for (final t in bookings.wallet.of(me.email)) {
      // Only Polar's payments, and what a demo account starts with.
      if (t.status == PaymentStatus.paid && !knownMoney.contains(t.id) && RegExp('^(polar_c_|start-)').hasMatch(t.id)) addMoney(t);
    }
    for (final r in madeRoutes.values.where((r) => r.owner == me.email && !knownRoutes.contains(r.name))) {
      _share('route', r.name, r.toRow());
    }
  }

  void _share(String kind, String id, DbRow? change) => _later('/share', {'kind': kind, 'id': id, 'data': change});

  /// Sends something in the background, and keeps trying while there is no connection.
  void _later(String path, Json body) {
    if (!joined || _tokenOf != accounts.current?.email) return;
    final token = _token;
    _waiting++;
    _queue = _queue.then((_) async {
      while (!_closed) {
        try {
          await _send(path, body, token);
          break;
        } on Refusal {
          _version = 0; // take over what the server has instead
          break;
        } catch (_) {
          _setConnected(false);
          await Future.delayed(const Duration(seconds: 1));
        }
      }
      _waiting--;
    });
  }

  /// Asks the server for seats. Returns the booking, or why there is none.
  Future<({Booking? booking, String? error})> book(
      TripOption trip, int board, int arrive, int seats, Booking? instead, String? partOf) async {
    try {
      if (_tokenOf != accounts.current?.email) await _join(accounts.current!);
      final reply = await _send('/book', {
        'routeName': trip.route.name,
        'back': trip.route.back ? 1 : 0,
        'bus': trip.bus,
        'fromStop': trip.fromStop,
        'toStop': trip.toStop,
        'boardTime': board,
        'arriveTime': arrive,
        'seats': seats,
        'instead': instead?.id,
        'trip': partOf,
      });
      return (booking: Booking.fromRow(reply['booking']), error: null);
    } on Refusal catch (e) {
      return (booking: null, error: e.reason);
    } catch (_) {
      return (booking: null, error: 'No connection to the booking server, so nothing was booked. Try again.');
    }
  }

  /// Takes a seat on the server for a cash passenger. Null if it could not.
  Future<Booking?> cash(BusRoute r, int bus, int board, int arrive) async {
    try {
      if (_tokenOf != accounts.current?.email) await _join(accounts.current!);
      final reply = await _send(
          '/cash', {'routeName': r.name, 'back': r.back ? 1 : 0, 'bus': bus, 'boardTime': board, 'arriveTime': arrive});
      return Booking.fromRow(reply['booking']);
    } catch (_) {
      return null;
    }
  }

  /// Every phone sees by itself that a ride is over. Only the rider's and the operator's tell the server.
  void setStatus(Booking b) {
    final me = accounts.current;
    final theirs = b.riderEmail == me?.email || b.route.owner == me?.email || b.cash && me?.role == Role.conductor;
    if (me == null || !theirs) return;
    _later('/status', {'id': b.id, 'status': b.status.name});
  }

  void addMoney(TopUp money) => _later('/topup', {'id': money.id});

  /// Removes everything the server keeps about the signed-in user.
  Future<void> forget() async {
    if (_tokenOf != accounts.current?.email) return;
    try {
      await _send('/forget', {});
    } catch (_) {
      _setConnected(false);
    }
    _tokenOf = null;
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }
}
