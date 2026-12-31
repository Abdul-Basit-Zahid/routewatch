// Finding trips, choosing the best one, and predicting delays.
import 'dart:math';

import 'package:latlong2/latlong.dart';

import 'changes.dart';
import 'data.dart';
import 'simulator.dart';

const walkSpeed = 80; // metres per minute
const detour = 1.5; // streets bend: used when the real walking distance is not known
const maxWalk = 2000; // metres: farther than this and a stop is no use, unless all are farther
const crowdWords = ['Not crowded', 'Slightly crowded', 'Very crowded', 'Extremely crowded'];
const cityEdge = 10000; // metres to the closest stop: somebody farther away is not in the city

double metresBetween(LatLng a, LatLng b) => const Distance(roundResult: false).distance(a, b);

/// Minutes on foot between a place and a stop. Without the [real] ones it is an estimate.
int walkMinutes(LatLng at, Stop stop, Map<String, int> real) =>
    real[stop.name] ?? max(1, (metresBetween(at, stop.at) * detour / walkSpeed).ceil());

extension SpotWalks on Spot {
  int minutesTo(Stop stop) => walkMinutes(at, stop, walks);

  /// The stop with the shortest walk.
  Stop get nearest => allStops.reduce((a, b) => minutesTo(a) <= minutesTo(b) ? a : b);
}

Stop closestStop(LatLng at) => allStops.reduce((a, b) => metresBetween(at, a.at) <= metresBetween(at, b.at) ? a : b);

/// How far a rider would walk from [at]: [maxWalk], or a little past the closest stop if that is farther.
double _reach(LatLng at) => max(maxWalk.toDouble(), metresBetween(at, closestStop(at).at) + 500);

/// The stop to board at when riding route [r] to stop [to], and the minutes to walk
/// there. [from] is the rider's position; null means the demo home. [walks] holds
/// the minutes along real streets to the stops nearby, by name.
({int stop, int walk})? boarding(BusRoute r, int to, LatLng? from, [Map<String, int> walks = const {}]) {
  if (from == null && !r.made) {
    return to > r.homeStop && metresBetween(home, r.stops[r.homeStop].at) <= maxWalk
        ? (stop: r.homeStop, walk: r.walk)
        : null;
  }
  from ??= home;
  final reach = _reach(from);
  ({int stop, int walk})? best;
  for (var i = 0; i < to; i++) {
    if (metresBetween(from, r.stops[i].at) > reach) continue;
    final walk = walkMinutes(from, r.stops[i], walks);
    if (best == null || walk < best.walk) best = (stop: i, walk: walk);
  }
  return best;
}

/// True if [at] is in the city, so that trips can start there.
bool inCity(LatLng at) => metresBetween(at, closestStop(at).at) <= cityEdge;

/// One way to make a trip: a particular bus to a destination, and the next ride if the rider must change.
class TripOption {
  final BusRoute route;
  final int bus, fromStop, toStop, walk, board;
  final int off; // when the bus reaches the stop to get off at
  final int crowd; // 0 (not crowded) to 3 (extremely)
  final int usualDelay; // how many minutes late this line normally is at that hour
  final Spot? spot; // where the rider walks from the last stop, if that is not the goal itself
  final TripOption? then; // the next ride; its [walk] is from this ride's last stop
  const TripOption(
    this.route,
    this.bus,
    this.fromStop,
    this.toStop,
    this.walk,
    this.board,
    this.off, {
    this.crowd = 0,
    this.usualDelay = 0,
    this.spot,
    this.then,
  });

  int get leave => board - walk - 2; // 2 spare minutes
  int get fareAmount => fareFor(route, fromStop, toStop);
  Stop get from => route.stops[fromStop];
  Stop get to => route.stops[toStop];
  List<Stop> get ride => route.stops.sublist(fromStop, toStop + 1);
  bool sameBus(TripOption other) => other.route == route && other.bus == bus;

  // The whole trip, with every ride that follows.
  List<TripOption> get rides => [this, ...?then?.rides];
  Place get goal => then?.goal ?? spot ?? to;
  int get arrive => then?.arrive ?? off + walkOn;
  int get walkOn => spot?.minutesTo(to) ?? 0; // from the last stop to the goal
  int get onFoot => walk + (then?.onFoot ?? walkOn);
  int get totalFare => rides.fold(0, (sum, r) => sum + r.fareAmount);
  String get label => rides.map((r) => r.route.label).join(', then ');

  /// In time for [deadline], even if it is as late as it normally is.
  bool safelyBy(int deadline) => arrive + usualDelay <= deadline;

  /// The same bus with its latest times. If the next ride would be missed, the one after it is taken.
  TripOption refresh(Simulator sim) {
    final board = sim.arrival(route, bus, fromStop), off = sim.arrival(route, bus, toStop);
    var next = then?.refresh(sim);
    if (next != null && (next.board < off + next.walk || sim.isStopped(next.route))) {
      final later = _firstBus(sim, next.route, next.fromStop, off + next.walk);
      if (later != null) next = next._on(later).refresh(sim);
    }
    return TripOption(
      route,
      bus,
      fromStop,
      toStop,
      walk,
      board,
      off,
      crowd: route.crowd - 1,
      usualDelay: predictDelay(route.name, board ~/ 60, sim.raining),
      spot: spot,
      then: next,
    );
  }

  TripOption _on(int bus) => TripOption(route, bus, fromStop, toStop, walk, 0, 0, spot: spot, then: then);
}

/// The first bus of [r] that reaches [stop] at [time] or later.
int? _firstBus(Simulator sim, BusRoute r, int stop, int time) {
  for (var bus = 0; bus < 200; bus++) {
    if (sim.arrival(r, bus, stop) >= time && !sim.isStopped(r)) return bus;
  }
  return null;
}

/// The ways to the stop called [destination], or to [spot]. Changes are only made when no single ride goes there.
List<TripOption> findOptions(
  Simulator sim,
  String destination, {
  Spot? spot,
  LatLng? from,
  Map<String, int> walks = const {},
  bool Function(BusRoute)? allowed,
}) {
  bool usable(BusRoute r) => !sim.isStopped(r) && (allowed == null || allowed(r));

  // The stops to get off at, with the minutes on foot from there.
  final reach = spot == null ? 0 : _reach(spot.at);
  final goals = spot == null
      ? {destination: 0}
      : {
          for (final s in allStops)
            if (metresBetween(spot.at, s.at) <= reach) s.name: spot.minutesTo(s),
        };

  final found = [
    for (final r in allRoutes.where(usable))
      if (_direct(r, goals, from, walks) case (final b, final to))
        for (final bus in _catchable(sim, r, b)) TripOption(r, bus, b.stop, to, b.walk, 0, 0, spot: spot).refresh(sim),
  ];
  if (found.isEmpty) {
    final ways = waysTo(goals, usable);
    TripOption trip(LineStop at, int bus, int walk) {
      final (line, on) = at;
      final way = ways[at]!;
      final next = way.next;
      return TripOption(
        line,
        bus,
        on,
        way.off,
        walk,
        0,
        0,
        spot: next == null ? spot : null,
        then: next == null ? null : trip(next, 0, way.walk),
      );
    }

    for (final r in allRoutes.where(usable)) {
      final b = boarding(r, r.stops.length - 1, from, walks);
      if (b == null || !ways.containsKey((r, b.stop))) continue;
      for (final bus in _catchable(sim, r, b)) {
        found.add(trip((r, b.stop), bus, b.walk).refresh(sim));
      }
    }
  }
  // A stop no line can take the rider to may still be a short walk from one that can.
  if (found.isEmpty && spot == null) {
    final stop = allStops.where((s) => s.name == destination).firstOrNull;
    if (stop != null) {
      return findOptions(sim, destination, spot: Spot(stop.name, stop.at), from: from, walks: walks, allowed: allowed);
    }
  }
  // Every ride must be caught, and be over before the next day begins.
  bool works(TripOption o) =>
      o.off <= Simulator.endTime && (o.then == null || (o.then!.board >= o.off + o.then!.walk && works(o.then!)));
  return found.where(works).toList();
}

/// Where to get on and off [r] to reach one of the [goals] in a single ride, with the least walking at the end.
(({int stop, int walk}), int)? _direct(BusRoute r, Map<String, int> goals, LatLng? from, Map<String, int> walks) {
  final stops = [
    for (var i = 1; i < r.stops.length; i++)
      if (goals.containsKey(r.stops[i].name)) i,
  ]..sort((a, b) => goals[r.stops[a].name]! - goals[r.stops[b].name]!);
  for (final to in stops) {
    if (boarding(r, to, from, walks) case final b?) return (b, to);
  }
  return null;
}

/// The buses there is still time to walk to.
Iterable<int> _catchable(Simulator sim, BusRoute r, ({int stop, int walk}) b) =>
    sim.nextBuses(r, count: 60, stop: b.stop).where((bus) => sim.arrival(r, bus, b.stop) - b.walk >= sim.now);

/// Strategy pattern: each class is one way of saying which trip is "best".
abstract class RouteStrategy {
  /// Extra cost of a trip. Lower is better.
  int penalty(TripOption o);

  /// With a deadline: among trips that arrive safely in time, leave as late as possible.
  /// Without one (or if nothing is safely in time): arrive as early as possible.
  /// Either way a minute of walking counts for half a minute extra, so nobody is
  /// sent on a long walk just to save a few minutes.
  TripOption? choose(List<TripOption> options, int? arriveBy) {
    final safe = options.where((o) => arriveBy != null && o.safelyBy(arriveBy)).toList();
    final inTime = options.where((o) => arriveBy != null && o.arrive <= arriveBy).toList();
    final list = safe.isNotEmpty
        ? safe
        : inTime.isNotEmpty
        ? inTime
        : options.toList();
    list.sort((a, b) {
      final extra = penalty(a) - penalty(b);
      if (extra != 0) return extra;
      // Lower is better.
      double score(TripOption o) => (safe.isEmpty ? o.arrive : -o.leave) + o.onFoot / 2;
      final time = score(a).compareTo(score(b));
      return time != 0 ? time : a.arrive - b.arrive;
    });
    return list.firstOrNull;
  }
}

class Fastest extends RouteStrategy {
  @override
  int penalty(TripOption o) => 0;
}

class LeastWalking extends RouteStrategy {
  @override
  int penalty(TripOption o) => o.onFoot;
}

class LeastCrowded extends RouteStrategy {
  @override
  int penalty(TripOption o) => o.crowd;
}

class Cheapest extends RouteStrategy {
  @override
  int penalty(TripOption o) => o.totalFare;
}

/// Delay predictor: the average delay of past trips in the same conditions.
int predictDelay(String route, int hour, bool rain) => _predicted[(route, hour, rain)] ??= () {
  final similar = history.where((t) => t.route == route && t.hour == hour % 24 && t.rain == rain);
  if (similar.isEmpty) return 0;
  return (similar.fold(0, (sum, t) => sum + t.delay) / similar.length).round();
}();

final _predicted = <(String, int, bool), int>{}; // worked out once, because the planner asks very often
