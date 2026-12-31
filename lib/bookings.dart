// Seat bookings: how many seats are free on a bus, who has reserved them, and who has paid whom.
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'accounts.dart';
import 'data.dart';
import 'database.dart';
import 'online.dart';
import 'planner.dart';
import 'simulator.dart';
import 'wallet.dart';

enum BookingStatus {
  confirmed('Confirmed'), // the fare is put aside in the rider's wallet
  boarded('Boarded'), // the fare has gone to the operator
  completed('Completed'), // the ride is over
  missed('Missed'), // the rider never got on: the fare is back in the wallet
  cancelled('Cancelled'); // the same

  final String label;
  const BookingStatus(this.label);
}

class Booking {
  final String id, riderEmail, riderName;
  final BusRoute route;
  final int bus, fromStop, toStop;
  final int boardTime, arriveTime; // as promised when booking
  final int seats, farePerSeat;
  final String day; // "2026-12-30"
  final String trip; // the rides of one trip share the number of the first ticket
  BookingStatus status;

  Booking(this.id, this.riderEmail, this.riderName, this.route, this.bus, this.fromStop, this.toStop, this.boardTime,
      this.arriveTime, this.seats, this.farePerSeat,
      {required this.day, String? trip, this.status = BookingStatus.confirmed})
      : trip = trip ?? id;

  String get from => route.stops[fromStop].name;
  String get to => route.stops[toStop].name;
  int get totalFare => seats * farePerSeat;
  String get seatsText => plural(seats, 'seat');
  bool get cash => farePerSeat == 0; // pays the conductor, not the app
  int get minutes => arriveTime - boardTime;

  /// Still holding seats on the bus.
  bool get active => status == BookingStatus.confirmed || status == BookingStatus.boarded;

  /// The fare has gone to the operator.
  bool get paid => status == BookingStatus.boarded || status == BookingStatus.completed;
  bool isOn(BusRoute r, int number) => route == r && bus == number;

  DbRow toRow() => {
        'id': id,
        'riderEmail': riderEmail,
        'riderName': riderName,
        'routeName': route.name,
        'back': route.back ? 1 : 0,
        'bus': bus,
        'fromStop': fromStop,
        'toStop': toStop,
        'boardTime': boardTime,
        'arriveTime': arriveTime,
        'seats': seats,
        'farePerSeat': farePerSeat,
        'day': day,
        'trip': trip,
        'status': status.name,
      };

  factory Booking.fromRow(Map<String, dynamic> r) => Booking(
      r['id'],
      r['riderEmail'],
      r['riderName'],
      routeNamed(r['routeName'], back: r['back'] == 1),
      r['bus'],
      r['fromStop'],
      r['toStop'],
      r['boardTime'],
      r['arriveTime'],
      r['seats'],
      r['farePerSeat'],
      day: r['day'] ?? '',
      trip: r['trip'],
      status: BookingStatus.values.byName(r['status']));
}

class Bookings extends ChangeNotifier {
  final Simulator sim;
  final AppDatabase? db; // null in tests: nothing is kept
  final Wallet wallet;
  final all = <Booking>[]; // oldest first
  Online? online; // null in tests: bookings stay on this phone
  Booking? newest; // just made on another phone

  Bookings(this.sim, [this.db]) : wallet = Wallet(db) {
    wallet.addListener(notifyListeners);
    all.addAll((db?.loaded('bookings') ?? const []).map(Booking.fromRow));
    sim.addListener(_complete);
  }

  int _seats(Iterable<Booking> bookings) => bookings.fold(0, (sum, b) => sum + b.seats);

  /// The bookings that hold seats on one bus.
  List<Booking> forBus(BusRoute r, int bus) => [
        for (final b in all)
          if (b.active && b.isOn(r, bus)) b,
      ];

  int reservedSeats(BusRoute r, int bus) => _seats(forBus(r, bus));

  int remainingSeats(BusRoute r, int bus) => max(0, r.seats - reservedSeats(r, bus));

  // ---- money

  /// What a rider can still spend. Money put aside for a booked seat is already taken off.
  int balance(String email) =>
      wallet.added(email) - _fares(all.where((b) => b.riderEmail == email && (b.active || b.paid)));

  // ---- for operators

  /// Seats booked on an operator's own routes, for rides that are not over. The next bus comes first.
  List<Booking> forOperator(String email) =>
      all.where((b) => b.active && b.route.owner == email).toList()..sort((a, b) => a.boardTime - b.boardTime);

  /// What the riders who got on have paid.
  int earned(String email) => _fares(all.where((b) => b.paid && b.route.owner == email));

  int _fares(Iterable<Booking> bookings) => bookings.fold(0, (sum, b) => sum + b.totalFare);

  // ---- booking

  /// Reserves seats and puts the fare aside. With [instead], an older booking is given up for it.
  /// [partOf] is the number of the trip, for the next ride of a trip with changes.
  Future<({Booking? booking, String? error})> book(Account rider, TripOption trip,
      {int seats = 1, Booking? instead, String? partOf}) async {
    partOf ??= instead?.trip;
    final error = problem(rider, trip, seats, instead: instead, partOf: partOf);
    if (error != null) return (booking: null, error: error);
    final board = sim.arrival(trip.route, trip.bus, trip.fromStop), arrive = sim.arrival(trip.route, trip.bus, trip.toStop);
    if (shared) {
      final reply = await online!.book(trip, board, arrive, seats, instead, partOf);
      if (reply.booking case final booked? when !all.any((b) => b.id == booked.id)) {
        all.add(booked);
        instead?.status = BookingStatus.cancelled; // the server has done the same
        await _save();
      }
      return reply;
    }
    final booking = Booking(_nextId(), rider.email, rider.name, trip.route, trip.bus, trip.fromStop, trip.toStop, board,
        arrive, seats, trip.fareAmount, day: sim.day, trip: partOf);
    all.add(booking);
    instead?.status = BookingStatus.cancelled;
    await _save();
    return (booking: booking, error: null);
  }

  /// True while the server can be reached. It then gives out the seats, so that other phones see them.
  /// Without it a booking is made and kept on this phone.
  bool get shared => online?.connected ?? false;

  /// Why these seats cannot be booked, or null.
  String? problem(Account rider, TripOption trip, int seats, {Booking? instead, String? partOf}) {
    if (seats < 1 || seats > maxSeats) return 'Choose between 1 and $maxSeats seats.';
    if (sim.isStopped(trip.route)) return '${trip.route.label} has stopped and cannot be booked.';
    if (sim.arrival(trip.route, trip.bus, trip.fromStop) < sim.now) {
      return 'That ${trip.route.kind} has already departed ${trip.from.name}.';
    }
    final other = held(rider.email);
    if (other != null && other != instead && (other.trip != partOf || activeFor(rider.email, trip.route, trip.bus) != null)) return oneTripOnly;
    final left = remainingSeats(trip.route, trip.bus);
    if (left == 0) return 'No seats left on this ${trip.route.kind}.';
    if (seats > left) return 'Only ${plural(left, 'seat')} left on this ${trip.route.kind}.';
    final missing = seats * trip.fareAmount - balance(rider.email) - (instead?.totalFare ?? 0);
    if (missing > 0) return walletShort(missing);
    return null;
  }

  /// The booking a rider has now. Everybody can hold one trip at a time.
  Booking? held(String email) => all.where((b) => b.active && b.riderEmail == email).firstOrNull;

  /// Numbers above 5000 are given out by the server.
  String _nextId() {
    final numbers = [for (final b in all) int.parse(b.id.substring(3))].where((n) => n <= 5000);
    return 'RW-${numbers.fold(1000, max) + 1}';
  }

  /// A booking can be cancelled until its bus has left the stop, and always when the line has stopped.
  bool canCancel(Booking b) =>
      b.status == BookingStatus.confirmed && (sim.isStopped(b.route) || sim.arrival(b.route, b.bus, b.fromStop) >= sim.now);

  Future<void> cancel(Booking b) async {
    if (canCancel(b)) await _change([b], BookingStatus.cancelled);
  }

  /// Takes the rider's seats along when they change buses, if the new bus has room.
  Future<void> move(Account rider, TripOption from, TripOption to) async {
    final old = activeFor(rider.email, from.route, from.bus);
    if (old == null || old.status != BookingStatus.confirmed) return;
    await book(rider, to, seats: old.seats, instead: old);
  }

  /// The rider got on, so the fare goes to the operator.
  Future<void> board(Booking b) async {
    if (b.status == BookingStatus.confirmed) await _change([b], BookingStatus.boarded);
  }

  /// The rider ended the trip: somebody on board is done, somebody still waiting gives up the seat.
  Future<void> finish(Booking b) async {
    if (b.status == BookingStatus.boarded) await _change([b], BookingStatus.completed);
    await cancel(b);
  }

  /// Takes a free seat for somebody who pays the conductor in cash, so that the app does not sell it too.
  Future<void> addCash(BusRoute r, int bus) async {
    if (remainingSeats(r, bus) == 0) return;
    final board = sim.arrival(r, bus, 0), arrive = sim.arrival(r, bus, r.stops.length - 1);
    if (shared) {
      final booked = await online!.cash(r, bus, board, arrive);
      if (booked == null || all.any((b) => b.id == booked.id)) return;
      all.add(booked);
    } else {
      all.add(Booking(_nextId(), '', 'Cash', r, bus, 0, r.stops.length - 1, board, arrive, 1, 0,
          day: sim.day, status: BookingStatus.boarded));
    }
    await _save();
  }

  /// A cash passenger's seat is free again.
  Future<void> removeCash(BusRoute r, int bus) async {
    final last = forBus(r, bus).where((b) => b.cash).lastOrNull;
    if (last != null) await _change([last], BookingStatus.cancelled);
  }

  Future<void> _change(List<Booking> bookings, BookingStatus status) async {
    for (final b in bookings) {
      b.status = status;
      online?.setStatus(b); // sent later if the server is out of reach
    }
    await _save();
  }

  /// Bookings that changed on another phone. Null means there is nothing left to see.
  Future<void> receive(Map<String, Map<String, dynamic>?> changed, {bool announce = false}) async {
    for (final MapEntry(key: id, value: row) in changed.entries) {
      final at = all.indexWhere((b) => b.id == id);
      if (row == null) {
        if (at >= 0) all.removeAt(at);
      } else if (at >= 0) {
        all[at] = Booking.fromRow(row);
      } else {
        all.add(Booking.fromRow(row));
        if (announce && all.last.active) newest = all.last;
      }
    }
    await _save();
  }

  /// Closes the bookings of earlier days, and those whose bus has reached the rider's stop. Who never got on has not paid.
  void _complete() {
    final over = [
      for (final b in all)
        if (b.active && (b.day != sim.day || !sim.isStopped(b.route) && sim.arrival(b.route, b.bus, b.toStop) < sim.now)) b,
    ];
    if (over.isEmpty) return;
    _change(over.where((b) => b.status == BookingStatus.boarded).toList(), BookingStatus.completed);
    _change(over.where((b) => b.status == BookingStatus.confirmed).toList(), BookingStatus.missed);
  }

  /// The operator stopped this route for good: everybody still booked gets the money back.
  Future<void> routeClosed(BusRoute r) =>
      _change([for (final b in all) if (b.status == BookingStatus.confirmed && b.route.name == r.name) b], BookingStatus.cancelled);

  /// From now on the server keeps the bookings. It sends its own again, and does not know those made without it.
  Future<void> joinServer(String email) async {
    all.removeWhere((b) => b.active && (b.riderEmail != email || int.parse(b.id.substring(3)) > 5000));
    for (final b in all.where((b) => b.active)) {
      b.status = BookingStatus.cancelled;
    }
    await _save();
  }

  /// Removes everything booked by somebody who deletes their account.
  Future<void> forget(String email) async {
    all.removeWhere((b) => b.riderEmail == email);
    await wallet.forget(email);
    await _save();
  }

  /// Newest first.
  List<Booking> forRider(String email) => all.where((b) => b.riderEmail == email).toList().reversed.toList();

  Booking? activeFor(String email, BusRoute r, int bus) =>
      forBus(r, bus).where((b) => b.riderEmail == email).firstOrNull;

  Future<void> _save() async {
    notifyListeners();
    await db?.save({
      'bookings': [for (final b in all) b.toRow()],
    });
  }

  @override
  void dispose() {
    sim.removeListener(_complete);
    wallet.dispose();
    super.dispose();
  }
}
