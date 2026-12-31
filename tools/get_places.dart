// Collects the named places of Islamabad and Rawalpindi from OpenStreetMap into assets/places.json,
// so that the app can search them without internet. The last number is 1 for places that Wikipedia knows.
// Run it again for newer places:
//   dart run tools/get_places.dart
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

/// What the app calls each kind of place, and the OpenStreetMap tags that mean it.
const kinds = {
  'Area': 'place=suburb|neighbourhood|quarter|village|town|city|hamlet|locality|square;landuse=residential|industrial',
  'University': 'amenity=university',
  'College': 'amenity=college',
  'School': 'amenity=school',
  'Hospital': 'amenity=hospital|clinic|doctors|dentist;healthcare=laboratory',
  'Pharmacy': 'amenity=pharmacy',
  'Mall': 'shop=mall|department_store',
  'Market': 'amenity=marketplace;landuse=retail|commercial',
  'Supermarket': 'shop=supermarket',
  'Restaurant': 'amenity=restaurant|fast_food',
  'Cafe': 'amenity=cafe',
  'Place of worship': 'amenity=place_of_worship',
  'Airport': 'aeroway=aerodrome',
  'Station': 'railway=station;amenity=bus_station',
  'Hotel': 'tourism=hotel|guest_house',
  'Park': 'leisure=park|garden|playground|golf_course|stadium|sports_centre',
  'Sight': 'tourism=attraction|museum|viewpoint|zoo|picnic_site',
  'Office': 'office=government|company|it;amenity=townhall|courthouse|post_office|police|fire_station',
  'Embassy': 'office=diplomatic',
  'Bank': 'amenity=bank',
  'Petrol station': 'amenity=fuel',
  'Public place': 'amenity=library|cinema|community_centre;landuse=cemetery',
  'Road': 'highway=motorway|trunk|primary|secondary|tertiary',
};

Future<void> main() async {
  final tags = [for (final (i, k) in kinds.values.indexed) for (final rule in k.split(';')) (i, rule.split('='))];
  final query = [
    '[out:json][timeout:120][bbox:33.52,72.80,33.82,73.30];(',
    for (final (_, [key, values]) in tags) 'nwr[name][$key~"^($values)\$"];',
    ');out center tags;',
  ].join();
  final reply = await http.post(Uri.parse('https://overpass-api.de/api/interpreter'),
      headers: {'User-Agent': 'place-list-script'}, body: {'data': query});
  if (reply.statusCode != 200) throw Exception('OpenStreetMap answered ${reply.statusCode}');

  final places = <({String name, int kind, LatLng at, bool known})>[];
  for (final e in jsonDecode(utf8.decode(reply.bodyBytes))['elements']) {
    final t = e['tags'] as Map;
    final name = '${t['name:en'] ?? t['name']}'.trim();
    if (name.length < 2 || !RegExp('^[\x20-\x7E’–é]+\$').hasMatch(name) || !name.contains(RegExp('[A-Za-z]'))) continue;
    final kind = tags.where((x) => x.$2[1].split('|').contains(t[x.$2[0]])).firstOrNull?.$1;
    final at = e['center'] ?? e;
    if (kind != null) {
      final known = t.containsKey('wikidata') || t.containsKey('wikipedia');
      places.add((name: name, kind: kind, at: LatLng(at['lat'] * 1.0, at['lon'] * 1.0), known: known));
    }
  }
  places.sort((a, b) => a.kind != b.kind ? a.kind - b.kind : a.known != b.known ? (a.known ? -1 : 1) : a.name.compareTo(b.name));

  double metres(LatLng a, LatLng b) => const Distance(roundResult: false).distance(a, b);
  final road = kinds.length - 1;
  final areas = places.where((p) => p.kind == 0).toList();
  final kept = <({String name, int kind, LatLng at, bool known})>[];
  final rows = <String>[];
  for (final p in places) {
    // The same place is often drawn twice, and a long road in many pieces.
    final again = kept.any((k) =>
        k.name.toLowerCase() == p.name.toLowerCase() && (p.kind == road && k.kind == road || metres(k.at, p.at) < 700));
    if (again) continue;
    kept.add(p);
    final near = areas.where((a) => a.name != p.name).reduce((a, b) => metres(a.at, p.at) < metres(b.at, p.at) ? a : b);
    rows.add(jsonEncode([
      p.name,
      kinds.keys.elementAt(p.kind),
      metres(near.at, p.at) < 1500 ? near.name : '',
      double.parse(p.at.latitude.toStringAsFixed(5)),
      double.parse(p.at.longitude.toStringAsFixed(5)),
      p.known ? 1 : 0,
    ]));
  }
  File('assets/places.json').writeAsStringSync('[\n${rows.join(',\n')}\n]\n');
  stdout.writeln('${rows.length} places');
}
