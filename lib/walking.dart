// Ways along real streets, on foot and by bus, from OpenStreetMap's free route service.
import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'data.dart';
import 'planner.dart';
import 'street_path.dart';

/// The way to walk, along real streets. With no internet it is a straight line.
Future<StreetPath> findWalk(LatLng from, LatLng to) async {
  try {
    final url = Uri.https(
        'routing.openstreetmap.de',
        '/routed-foot/route/v1/foot/${from.longitude},${from.latitude};${to.longitude},${to.latitude}',
        {'overview': 'full', 'geometries': 'geojson', 'steps': 'true'});
    final reply = await http.get(url, headers: {'User-Agent': 'RouteWatch'}).timeout(const Duration(seconds: 8));
    final route = jsonDecode(utf8.decode(reply.bodyBytes))['routes'][0];
    var metres = 0.0;
    final turns = <(double, String)>[];
    for (final step in route['legs'][0]['steps']) {
      final move = step['maneuver'];
      if (move['modifier'] case final String way when move['type'] != 'depart' && move['type'] != 'arrive') {
        // Street names written only in Urdu are left out.
        final street = '${step['name']}';
        turns.add((metres, '${_turn(way)}${RegExp('[A-Za-z]').hasMatch(street) ? ' onto $street' : ''}'));
      }
      metres += step['distance'];
    }
    return StreetPath([
      from,
      for (final c in route['geometry']['coordinates']) LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
      to,
    ], turns);
  } catch (_) {
    return StreetPath([from, to]);
  }
}

/// Minutes on foot along real streets from [from] to each stop nearby, by name.
/// With no internet it is empty, and the planner estimates instead.
Future<Map<String, int>> findWalks(LatLng from) async {
  final near = [for (final s in allStops) if (metresBetween(from, s.at) <= maxWalk) s];
  if (near.isEmpty) return {};
  try {
    final points = [from, for (final s in near) s.at].map((p) => '${p.longitude},${p.latitude}').join(';');
    final url = Uri.https('routing.openstreetmap.de', '/routed-foot/table/v1/foot/$points',
        {'sources': '0', 'annotations': 'distance'});
    final reply = await http.get(url, headers: {'User-Agent': 'RouteWatch'}).timeout(const Duration(seconds: 8));
    final metres = jsonDecode(reply.body)['distances'][0];
    return {
      for (final (i, s) in near.indexed)
        if (metres[i + 1] case final num m) s.name: max(1, (m / walkSpeed).ceil()),
    };
  } catch (_) {
    return {};
  }
}

String _turn(String way) => switch (way) {
      'straight' => 'go straight',
      'uturn' => 'turn back',
      _ => way.startsWith('slight') ? 'bear ${way.substring(7)}' : 'turn $way',
    };

/// The road along all [stops], one part for each leg, and the minutes a bus needs for each.
/// With no internet the parts are straight lines.
Future<({List<List<num>> roads, List<int> minutes})> findRoads(List<LatLng> stops) async {
  try {
    final points = stops.map((p) => '${p.longitude},${p.latitude}').join(';');
    final url = Uri.https('routing.openstreetmap.de', '/routed-car/route/v1/driving/$points',
        {'overview': 'false', 'geometries': 'geojson', 'steps': 'true'});
    final reply = await http.get(url, headers: {'User-Agent': 'RouteWatch'}).timeout(const Duration(seconds: 10));
    final legs = jsonDecode(utf8.decode(reply.bodyBytes))['routes'][0]['legs'];
    return (
      roads: [
        for (final leg in legs)
          [
            for (final step in leg['steps'])
              for (final [num lng, num lat] in step['geometry']['coordinates']) ...[lat, lng],
          ],
      ],
      // A bus is slower than a car, and waits a minute at each stop.
      minutes: [for (final leg in legs) ((leg['duration'] as num) / 60 * 1.3).ceil() + 1],
    );
  } catch (_) {
    return straightRoads(stops);
  }
}

({List<List<num>> roads, List<int> minutes}) straightRoads(List<LatLng> stops) => (
      roads: [
        for (var i = 1; i < stops.length; i++)
          [for (final p in [stops[i - 1], stops[i]]) ...[p.latitude, p.longitude]],
      ],
      minutes: [for (var i = 1; i < stops.length; i++) (metresBetween(stops[i - 1], stops[i]) / 300).ceil() + 1],
    );
