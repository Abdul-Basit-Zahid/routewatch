// Every place in the city: a search that works without internet, and names for spots on the map.
// The 5,900 places in assets/places.json come from OpenStreetMap (tools/get_places.dart). What is
// not among them is looked up with Nominatim, OpenStreetMap's free search service.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'data.dart';
import 'planner.dart';
import 'walking.dart';

typedef _Entry = ({Place place, String kind, bool known, String name, String all});

var _city = <_Entry>[];

/// Reads assets/places.json. Every row is: name, kind, area, latitude, longitude, well known.
void loadPlaces(String json) {
  final rows = jsonDecode(json) as List;
  final names = <String, int>{};
  for (final row in rows) {
    names[row[0]] = (names[row[0]] ?? 0) + 1;
  }
  _city = [
    for (final [name, kind, area, lat, lng, known] in rows)
      (
        // Two places of one name are told apart by their area.
        place: _spot(names[name]! > 1 && area != '' ? '$name, $area' : name, LatLng(lat, lng), area == '' ? kind : '$kind · $area'),
        kind: kind,
        known: known == 1,
        name: plain(name),
        all: plain('$name $kind $area'),
      ),
  ];
}

const _sameWord = {'masjid': 'mosque', 'uni': 'university', 'universities': 'university'};

/// "I-8 Markaz", "i 8 markaz" and "I8 Markaz" are all "i8 markaz".
String plain(String text) => text
    .toLowerCase()
    .replaceAll(RegExp("['’]"), '')
    .replaceAll('é', 'e')
    .replaceAllMapped(RegExp(r'\b([a-i])[\s-]*(\d{1,2})\b'), (m) => '${m[1]}${m[2]}')
    .split(RegExp('[^a-z0-9]+'))
    .where((word) => word.isNotEmpty)
    .map((word) => _sameWord[word] ?? word)
    .join(' ');

/// Everything called [words], the best match first and then the closest to [near].
List<Place> searchPlaces(String words, {required LatLng near, int limit = 30}) {
  final asked = plain(words);
  if (asked.isEmpty) return const [];
  final entries = [
    for (final s in allStops) (place: s as Place, kind: 'Stop', known: true, name: plain(s.name), all: plain('${s.name} ${s.address}')),
    ..._city,
  ];
  final parts = asked.split(' ');
  bool fits(String text) => parts.every((part) => ' $text'.contains(' $part'));
  bool almost(String text) => parts.every((part) => text.split(' ').any((word) => part == word || part.length > 3 && _oneMistake(part, word)));
  int rank(_Entry e) =>
      (e.name == asked ? 0 : e.name.startsWith(asked) ? 4 : fits(e.name) ? 8 : 12) + (e.kind == 'Stop' ? 0 : e.kind == 'Area' ? 1 : e.known ? 2 : 3);

  var found = entries.where((e) => fits(e.all));
  if (found.isEmpty) found = entries.where((e) => almost(e.name)); // a typing mistake
  final sorted = [for (final e in found) (e.place, rank(e), metresBetween(near, e.place.at))]
    ..sort((a, b) => a.$2 != b.$2 ? a.$2 - b.$2 : a.$3.compareTo(b.$3));
  return [for (final (place, _, _) in sorted.take(limit)) place];
}

/// One letter wrong, missing or too many, or two letters swapped.
bool _oneMistake(String a, String b) {
  var start = 0, endA = a.length, endB = b.length;
  while (start < endA && start < endB && a[start] == b[start]) {
    start++;
  }
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final x = a.substring(start, endA), y = b.substring(start, endB);
  return x.length <= 1 && y.length <= 1 || x.length == 2 && y.length == 2 && x[0] == y[1] && x[1] == y[0];
}

/// "university" and "hospitals" are kinds of places, not places. Null for anything else.
String? kindCalled(String words) =>
    _city.map((e) => e.kind).toSet().where((k) => [plain(k), '${plain(k)}s'].contains(plain(words))).firstOrNull;

/// Places for one narrow need: somebody with a fever is not looking for an eye hospital.
final _narrow = RegExp(r'\b(eye|skin|heart|kidney|dent|cardio|rehab|handicap|institute of health)', caseSensitive: false);

/// The well-known places of one kind first, then the closest. The narrow ones come last.
List<Place> placesOf(String kind, {required LatLng near}) {
  int rank(_Entry e) => _narrow.hasMatch(e.place.name) ? 2 : e.known ? 0 : 1;
  final all = _city.where((e) => e.kind == kind).toList()
    ..sort((a, b) => rank(a) != rank(b)
        ? rank(a) - rank(b)
        : metresBetween(near, a.place.at).compareTo(metresBetween(near, b.place.at)));
  // A place with a stop of its own at the door is that stop.
  Place door(_Entry e) =>
      allStops.where((s) => e.name.startsWith(plain(s.name)) && metresBetween(s.at, e.place.at) < 600).firstOrNull ?? e.place;
  return [for (final e in all.take(10)) door(e)];
}

/// What a rider can mean by [words]. More than one place: they have to say which.
List<Place> placesCalled(String words, {required LatLng near}) {
  if (kindCalled(words) case final kind?) return placesOf(kind, near: near);
  final found = searchPlaces(words, near: near), asked = plain(words);
  final stops = found.whereType<Stop>().where((s) => '${plain(s.name)} '.startsWith('$asked ')).toList();
  if (stops.length == 1) return stops;
  final same = found.where((p) => plain(p.name) == asked).toList();
  return same.length == 1 ? same : found.take(6).toList();
}

Future<dynamic> _ask(String path, Map<String, String> query) async {
  final url = Uri.https('nominatim.openstreetmap.org', path, {...query, 'format': 'jsonv2', 'accept-language': 'en'});
  final reply = await http.get(url, headers: {'User-Agent': 'RouteWatch'}).timeout(const Duration(seconds: 8));
  return jsonDecode(utf8.decode(reply.bodyBytes));
}

/// The place at [at], with its name and the real walks to the stops around it.
Future<Spot> spotAt(LatLng at) async {
  final (name, walks) = await (_nameOf(at), findWalks(at)).wait;
  return _spot(name, at, '', walks);
}

/// "Street 53, G-9/1". Without internet: "Near G-9 Markaz".
Future<String> _nameOf(LatLng at) async {
  final near = 'Near ${closestStop(at).name}';
  try {
    final found = await _ask('/reverse', {'lat': '${at.latitude}', 'lon': '${at.longitude}', 'zoom': '18'});
    return placeName(found) ?? near;
  } catch (_) {
    return near;
  }
}

/// A place in a sector that has a stop of the same name is not that stop, so it needs a name of its own.
Spot _spot(String name, LatLng at, [String address = '', Map<String, int> walks = const {}]) =>
    Spot(stopNamed(name) != null ? 'A place in $name' : name, at, walks, address);

/// The name of one search result, with its street or sector to tell it from others.
String? placeName(dynamic found) {
  final address = found['address'] ?? const {};
  final own = '${found['name'] ?? ''}';
  final parts = {
    own.isEmpty ? address['road'] : own,
    address['neighbourhood'] ?? address['suburb'] ?? address['quarter'] ?? address['village'],
  }.nonNulls.where((part) => RegExp('[A-Za-z0-9]').hasMatch('$part')); // Urdu-only names are left out
  return parts.isEmpty ? null : parts.join(', ');
}

/// The same search over the internet, for what is not in the app. Null means it did not work.
Future<List<Spot>?> searchCity(String words) async {
  try {
    final found = await _ask('/search', {
      'q': words,
      'viewbox': '72.80,33.82,73.30,33.52', // Islamabad and Rawalpindi
      'bounded': '1',
      'limit': '8',
      'addressdetails': '1',
    });
    final byName = <String, Spot>{}; // the best match comes first, so it keeps the name
    for (final f in found) {
      final name = placeName(f);
      if (name != null) byName[name] ??= _spot(name, LatLng(double.parse(f['lat']), double.parse(f['lon'])));
    }
    return byName.values.toList();
  } catch (_) {
    return null;
  }
}

/// The same place with the real walks to its stops.
Future<Spot> withWalks(Spot spot) async => Spot(spot.name, spot.at, await findWalks(spot.at), spot.address);
