// A pretend GPS feed: it moves the buses along the timetable, at the real time of day. An operator can say that a line is late or has stopped.
import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'data.dart';
import 'online.dart';
import 'street_path.dart';

/// One bus on one trip along its route.
typedef BusTrip = (BusRoute, int);

/// Observer pattern: screens and the trip listen to this and react to each tick.
class Simulator extends ChangeNotifier {
  static const endTime = 29 * 60.0; // 5:00, when the next day of the timetable begins
  String day = islamabadTime().$1;
  double now = 8 * 60; // only until start() follows the real clock: the tests move the time themselves

  /// Changes 10 times a second, for the buses gliding over the map. Everything else
  /// listens to the simulator itself, which speaks up every two seconds or when something happens.
  final motion = ValueNotifier(0.0);
  bool raining = false;
  final _delays = <String, ({int fromBus, int minutes})>{};
  final _stopped = <String, double>{}; // route name -> when it stopped
  Timer? _timer;
  Share? share; // tells the other phones
  void Function()? onNewDay;

  /// Follows the real clock.
  void start() {
    _follow();
    _timer ??= Timer.periodic(const Duration(milliseconds: 100), (_) => _follow());
  }

  void _follow() {
    final (today, minutes) = islamabadTime();
    if (today != day) {
      day = today;
      clearTrouble();
      onNewDay?.call();
    }
    tick(minutes - now);
  }

  void tick(double minutes) {
    final before = now;
    now = min(now + minutes, endTime);
    motion.value = now;
    if ((now * 30).floor() != (before * 30).floor()) notifyListeners(); // every 2 seconds
  }

  int _planned(BusRoute r, int bus, int stop) =>
      r.firstBus + bus * r.every + r.minutesTo(stop) - r.minutesTo(r.homeStop);

  /// When bus number [bus] of a route reaches stop [stop].
  int arrival(BusRoute r, int bus, int stop) {
    final late = _delays[r.name];
    return _planned(r, bus, stop) + (late != null && bus >= late.fromBus ? late.minutes : 0);
  }

  int delayOf(BusRoute r, int bus) => arrival(r, bus, r.stops.length - 1) - _planned(r, bus, r.stops.length - 1);

  /// The next [count] buses that have not yet passed [stop] (by default the one near home).
  List<int> nextBuses(BusRoute r, {int count = 4, int? stop}) {
    int at(int bus) => arrival(r, bus, stop ?? r.homeStop);
    final coming = [
      for (var bus = 0; bus < 200; bus++)
        if (at(bus) >= now) bus,
    ]..sort((a, b) => at(a) - at(b)); // a late bus can be overtaken
    return coming.take(count).toList();
  }

  /// The buses of a stopped line stay where they were, as if their clock had stopped.
  double _clockOf(BusRoute r) => _stopped[r.name] ?? now;

  /// The stop a bus reaches next, or null once it has finished its route.
  int? nextStop(BusRoute r, int bus) {
    final time = _clockOf(r);
    for (var i = 0; i < r.stops.length; i++) {
      if (arrival(r, bus, i) >= time) return i;
    }
    return null;
  }

  /// The road a bus is on right now and how many metres it has driven along it,
  /// or null if it is not on the road.
  (StreetPath, double)? _onRoad(BusRoute r, int bus, [double ahead = 0]) {
    final time = _stopped[r.name] ?? now + ahead;
    for (var i = 0; i < r.stops.length - 1; i++) {
      final from = arrival(r, bus, i), to = arrival(r, bus, i + 1);
      if (time < from || time >= to) continue;
      final road = roadBetween(r.stops[i], r.stops[i + 1]);
      return (road, road.length * (time - from) / (to - from));
    }
    return null;
  }

  /// [ahead] is how many minutes from now.
  LatLng? position(BusRoute r, int bus, [double ahead = 0]) {
    final place = _onRoad(r, bus, ahead);
    return place?.$1.pointAt(place.$2);
  }

  /// Which way a bus is driving, in radians clockwise from north.
  double heading(BusRoute r, int bus) {
    final (road, metres) = _onRoad(r, bus) ?? (roadBetween(r.stops[0], r.stops[1]), 0.0);
    return road.headingAt(metres);
  }

  /// Positions of every bus that is on the road right now. The map asks 10 times a second,
  /// so this first works out which buses can be out, instead of trying all of them.
  List<({BusRoute route, int bus, LatLng at})> buses() {
    final result = <({BusRoute route, int bus, LatLng at})>[];
    for (final r in allRoutes) {
      final sinceFirst = _clockOf(r) - _planned(r, 0, 0); // minutes since the first bus left
      final longest = r.minutesTo(r.stops.length - 1) + (_delays[r.name]?.minutes ?? 0);
      for (var bus = max(0, (sinceFirst - longest) ~/ r.every); bus * r.every <= sinceFirst; bus++) {
        if (position(r, bus) case final at?) result.add((route: r, bus: bus, at: at));
      }
    }
    return result;
  }

  /// True if the line is not moving, or its operator closed it.
  bool isStopped(BusRoute r) => _stopped.containsKey(r.name) || !routes.any((x) => x.name == r.name);

  /// The next bus and all after it are late.
  void delay(BusRoute r, int minutes, {int? fromBus}) {
    _stopped.remove(r.name);
    _delays[r.name] = (fromBus: fromBus ?? nextBuses(r).first, minutes: minutes);
    _shareLine(r);
  }

  void breakDown(BusRoute r) {
    _stopped.putIfAbsent(r.name, () => now);
    _shareLine(r);
  }

  void onTime(BusRoute r) {
    _delays.remove(r.name);
    _stopped.remove(r.name);
    _shareLine(r);
  }

  bool isLate(BusRoute r) => _delays.containsKey(r.name);

  void _shareLine(BusRoute r) {
    final late = _delays[r.name];
    share?.call('trouble', 'line ${r.name}', late == null && _stopped[r.name] == null ? null : {
      if (late != null) 'delay': [late.fromBus, late.minutes],
      'stopped': _stopped[r.name],
    });
    notifyListeners();
  }

  /// Trouble that somebody reported on another phone. Null means it is over.
  void receive(Map<String, Map<String, dynamic>?> changed) {
    for (final MapEntry(key: id, value: trouble) in changed.entries) {
      if (id == 'rain') raining = trouble != null;
      if (id.startsWith('line ')) {
        final name = id.substring(5);
        _delays.remove(name);
        _stopped.remove(name);
        if (trouble?['delay'] case [final int from, final int minutes]) _delays[name] = (fromBus: from, minutes: minutes);
        if (trouble?['stopped'] case final num at) _stopped[name] = at.toDouble();
      }
    }
    notifyListeners();
  }

  /// Disruption agent: what is wrong right now, and what to take instead.
  List<String> alerts() => [
        for (final r in routes)
          if (_stopped.containsKey(r.name))
            '${capital(r.theLabel)} has stopped. ${_alternativeTo(r)}',
        for (final r in routes)
          if (_delays[r.name] case final d?) '${capital(r.theLabel)} is running ${d.minutes} min late.',
      ];

  String _alternativeTo(BusRoute broken) {
    for (final r in routes) {
      final shared = r.stops.where(broken.stops.contains);
      if (r != broken && !isStopped(r) && shared.isNotEmpty) {
        final stop = shared.contains(r.stops[1]) ? r.stops[1] : shared.first; // prefer the stop near home
        return 'Take ${r.theLabel} from ${stop.name}.';
      }
    }
    return 'Please wait for updates.';
  }

  void setRain(bool value) {
    raining = value;
    share?.call('trouble', 'rain', value ? {} : null);
    notifyListeners();
  }

  void clearTrouble() {
    raining = false;
    _delays.clear();
    _stopped.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    motion.dispose();
    super.dispose();
  }
}
