// Asks OpenStreetMap's route service for the road between every two neighbouring stops
// and saves the answers in lib/roads.dart. Run it again after changing a stop or a route:
//   dart run tools/get_roads.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:routewatch/data.dart';

Future<void> main() async {
  final out = StringBuffer(
    '// The real roads between neighbouring stops, as latitude, longitude, latitude, …\n'
    '// Made by tools/get_roads.dart from OpenStreetMap. Do not edit it by hand.\n'
    'const roads = {\n',
  );
  final done = <String>{};
  for (final route in routes) {
    for (var i = 1; i < route.stops.length; i++) {
      final from = route.stops[i - 1], to = route.stops[i];
      if (!done.add('${from.name} > ${to.name}')) continue;
      // On a road with two halves, one direction can need a long way round. Buses there and back share the shorter one.
      final there = await _road(from.at, to.at), back = await _road(to.at, from.at);
      final points = there.metres <= back.metres ? there.points : back.points.reversed;
      final road = [
        for (final [lng, lat] in points) ...[lat, lng],
      ];
      out.writeln("  '${from.name} > ${to.name}': [${road.join(', ')}],");
      stdout.writeln('${from.name} > ${to.name}: ${road.length ~/ 2} points, ${min(there.metres, back.metres)} m');
    }
  }
  out.writeln('};');
  File('lib/roads.dart').writeAsStringSync(out.toString());
}

Future<({num metres, List<dynamic> points})> _road(LatLng a, LatLng b) async {
  await Future<void>.delayed(const Duration(milliseconds: 250)); // the service is free, so go easy on it
  final reply = await http.get(
    Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${a.longitude},${a.latitude};${b.longitude},${b.latitude}?overview=full&geometries=geojson',
    ),
  );
  final route = (jsonDecode(reply.body) as Map)['routes'][0];
  return (metres: route['distance'] as num, points: route['geometry']['coordinates'] as List);
}
