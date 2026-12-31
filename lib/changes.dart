// Trips that need more than one ride: which line to take, and where to change.
// The way is worked out backwards from the goal: first the lines that reach it, then the lines that meet those.
import 'data.dart';
import 'planner.dart';

const _maxRides = 4;
const _changeWalk = 1000; // metres between the two stops of a change
const _changeCost = 10; // minutes: a change is a nuisance, so nobody changes to save a moment

/// A stop of a line, by its number.
typedef LineStop = (BusRoute, int);

/// Ride on to stop [off] and walk [walk] minutes: to the next line, or to the goal if [next] is null.
typedef Way = ({int minutes, int off, int walk, LineStop? next});

/// Minutes on foot from every stop to the stops close by. Zero means the same stop.
Map<String, Map<String, int>> _closeBy(Set<Stop> stops) {
  if (!identical(stops, _worked.stops)) {
    _worked = (stops: stops, minutes: {
      for (final a in stops)
        a.name: {
          for (final b in stops)
            if (a == b) b.name: 0 else if (metresBetween(a.at, b.at) <= _changeWalk) b.name: walkMinutes(a.at, b, const {}),
        },
    });
  }
  return _worked.minutes;
}

({Set<Stop> stops, Map<String, Map<String, int>> minutes}) _worked = (stops: {}, minutes: {}); // kept until a stop is added

/// The best way on from every stop of every line. [goals] holds the stops to get off at, by name,
/// with the minutes on foot from there.
Map<LineStop, Way> waysTo(Map<String, int> goals, bool Function(BusRoute) allowed) {
  final lines = allRoutes.where(allowed).toList();
  var ways = <LineStop, Way>{};
  for (var ride = 0; ride < _maxRides; ride++) {
    final known = ways;
    ways = {...known};
    for (final line in lines) {
      for (var off = 1; off < line.stops.length; off++) {
        final after = _after(line, off, goals, known);
        if (after == null) continue;
        for (var on = 0; on < off; on++) {
          final minutes = line.minutesTo(off) - line.minutesTo(on) + after.minutes;
          if (minutes < (ways[(line, on)]?.minutes ?? 1 << 30)) {
            ways[(line, on)] = (minutes: minutes, off: off, walk: after.walk, next: after.next);
          }
        }
      }
    }
  }
  return ways;
}

/// What to do after getting off [line] at stop [off]: walk to the goal, or change.
Way? _after(BusRoute line, int off, Map<String, int> goals, Map<LineStop, Way> known) {
  final stop = line.stops[off].name;
  final walk = goals[stop], closeBy = _closeBy(allStops)[stop]!;
  Way? best = walk == null ? null : (minutes: walk, off: off, walk: walk, next: null);
  for (final MapEntry(key: (other, on), value: way) in known.entries) {
    final between = closeBy[other.stops[on].name];
    if (between == null || other.name == line.name) continue;
    final minutes = between + _changeCost + other.every ~/ 2 + way.minutes;
    if (best == null || minutes < best.minutes) best = (minutes: minutes, off: off, walk: between, next: (other, on));
  }
  return best;
}
