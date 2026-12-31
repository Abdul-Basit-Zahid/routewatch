// The routes that operators make and the vehicles that conductors register: kept in the phone's database
// and shared with the other phones.
import 'package:flutter/foundation.dart';

import 'data.dart';
import 'database.dart';
import 'online.dart';
import 'planner.dart';

class RouteBook extends ChangeNotifier {
  final AppDatabase? db; // null in tests: nothing is kept
  Share? share; // tells the other phones

  /// The bus or van of each conductor, by their email: its line, number plate and seats.
  final vehicles = <String, DbRow>{};

  RouteBook([this.db]) {
    addRoutes((db?.loaded('routes') ?? const []).map(BusRoute.fromRow));
    for (final row in db?.loaded('vehicles') ?? const <DbRow>[]) {
      vehicles[row['owner'] as String] = row;
    }
    useVehicles(vehicles.values);
  }

  static String? checkPlate(String plate) =>
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9 -]{2,11}$').hasMatch(plate.trim()) ? null : 'Enter the number plate';

  static String? checkSeats(String seats) {
    final n = int.tryParse(seats.trim());
    return n == null || n < 4 || n > 100 ? 'Enter 4 to 100 seats' : null;
  }

  /// A conductor's vehicle takes its place on a line. Riders can book as many seats as it has.
  Future<void> register(String email, String route, String plate, int seats) async {
    final row = {'owner': email, 'route': route, 'plate': plate.trim().toUpperCase(), 'seats': seats};
    share?.call('vehicle', email, row);
    await receiveVehicles({email: row});
  }

  /// Vehicles registered here or on another phone. Null means it was taken away.
  Future<void> receiveVehicles(Map<String, Map<String, dynamic>?> changed) async {
    for (final MapEntry(key: email, value: row) in changed.entries) {
      row == null ? vehicles.remove(email) : vehicles[email] = row;
    }
    useVehicles(vehicles.values);
    await _save();
  }

  /// The routes of one operator, their own ones first.
  List<BusRoute> of(String operator) =>
      [for (final r in routes) if (r.owner == operator) r]..sort((a, b) => (a.made ? 0 : 1) - (b.made ? 0 : 1));

  static String? checkName(String name) {
    final text = name.trim();
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9 -]{1,23}$').hasMatch(text)) return 'Use 2 to 24 letters or numbers';
    final taken = {...sampleRoutes.map((r) => r.name), ...madeRoutes.keys};
    return taken.any((n) => n.toLowerCase() == text.toLowerCase()) ? 'This name is already used' : null;
  }

  /// A picked place as a stop. Close to a stop that exists it is that stop, so that riders can change there.
  static Stop stopAt(Place place) {
    if (place is Stop) return place;
    final near = closestStop(place.at);
    if (metresBetween(near.at, place.at) < 80) return near;
    return Stop(stopNamed(place.name) == null ? place.name : '${place.name} (2)', place.at, place.address);
  }

  Future<void> add(BusRoute route) => _change(route);

  /// Takes a route off the road for good. Old bookings still know it.
  Future<void> close(BusRoute route) => _change(BusRoute.fromRow({...route.toRow(), 'closed': 1}));

  Future<void> _change(BusRoute route) async {
    addRoutes([route]);
    share?.call('route', route.name, route.toRow());
    await _save();
  }

  /// Routes made or closed on another phone.
  Future<void> receive(Map<String, Map<String, dynamic>?> changed) async {
    addRoutes(changed.values.nonNulls.map(BusRoute.fromRow));
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    await db?.save({
      'routes': [for (final r in madeRoutes.values) r.toRow()],
      'vehicles': vehicles.values.toList(),
    });
  }
}
