// The city: stops, bus and van routes, fares and past delay records. The first routes are sample data
// at real places. Operators add their own.
// Nothing here needs Flutter, because the booking server uses this file too.
import 'dart:convert';

import 'package:latlong2/latlong.dart';

typedef DbRow = Map<String, Object?>;

/// Times are stored as minutes since midnight: 8:05 is 485.
String clock(num minutes) {
  final m = minutes.floor() % (24 * 60);
  return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
}

/// The real date and time in Islamabad. A day of the timetable runs from 5:00 to 5:00, so that a ride
/// around midnight belongs to one day: half past midnight is minute 1470 of the day before.
(String day, double minutes) islamabadTime() {
  final utc = DateTime.now().toUtc(); // 5 hours behind, so at midnight there it is 5:00 in Islamabad
  final sinceMidnight = utc.difference(DateTime.utc(utc.year, utc.month, utc.day));
  return (dayText(utc), 5 * 60 + sinceMidnight.inMilliseconds / 60000);
}

/// "2026-12-30"
String dayText(DateTime day) => day.toIso8601String().substring(0, 10);

/// "1 seat", "2 seats".
String plural(int count, String what) => '$count $what${count == 1 ? '' : 's'}';

/// Somewhere in the city.
class Place {
  final String name, address;
  final LatLng at;
  const Place(this.name, this.at, [this.address = '']);
}

class Stop extends Place {
  const Stop(super.name, super.at, [super.address]);
}

/// A place the rider chose that is not a stop. [walks] holds the minutes on foot along
/// real streets to the stops around it, by name.
class Spot extends Place {
  final Map<String, int> walks;
  const Spot(super.name, super.at, [this.walks = const {}, super.address]);
}

/// A line of buses, or of Toyota HiAce vans.
class BusRoute {
  final String name; // riders know a bus by its colour and a van by its number
  final int paint; // its colour on the map
  final List<Stop> stops; // in the order the bus visits them
  final List<int> legs; // minutes from each stop to the next
  final int firstBus; // time the first bus reaches the stop near home
  final int every; // minutes between buses
  final int walk; // minutes from home to that stop
  final int crowd; // 1 = quiet, 3 = packed
  final bool van; // a small HiAce instead of a bus
  final int ownSeats; // what the line was made for
  int get seats => vehicleSeats[name] ?? ownSeats; // a conductor's own vehicle decides
  final String owner; // the email of the operator who runs it
  final List<List<num>> roads; // the road of each leg, for a route that an operator made
  final bool closed; // the operator stopped it for good
  final bool back; // the return direction

  const BusRoute(this.name, this.paint, this.stops, this.legs,
      {required this.firstBus, required this.every, this.walk = 0, this.crowd = 1, this.van = false, int? seats,
      this.owner = demoOperator, this.roads = const [], this.closed = false, this.back = false})
      : ownSeats = seats ?? (van ? 14 : 40);

  String get label => van ? name : '$name bus';

  /// The same inside a sentence: "take the Blue bus", "take Van 1".
  String get theLabel => van ? name : 'the $name bus';
  String get kind => van ? 'van' : 'bus';

  bool get made => roads.isNotEmpty;

  /// Why this route cannot run, or null.
  String? get problem => stops.length < 2
      ? 'Add at least two stops.'
      : legs.length != stops.length - 1 || roads.length != legs.length || legs.any((m) => m < 1)
          ? 'The road between the stops is missing.'
          : ownSeats < 4 || ownSeats > 100
              ? 'Enter 4 to 100 seats.'
              : every < 5 || firstBus < 5 * 60 || firstBus > 21 * 60
                  ? 'Check the times.'
                  : null;

  /// The stop [firstBus] is about: the one near the demo home, or the first one of a made route.
  int get homeStop => made ? 0 : (back ? stops.length - 2 : 1);

  /// The same line going the other way.
  BusRoute get reversed => BusRoute(name, paint, stops.reversed.toList(), legs.reversed.toList(),
      firstBus: firstBus + every ~/ 2, every: every, walk: walk, crowd: crowd, van: van, seats: ownSeats, owner: owner,
      roads: roads, closed: closed, back: true);

  /// Minutes of driving from the first stop to stop [i].
  int minutesTo(int i) => legs.take(i).fold(0, (a, b) => a + b);

  @override
  bool operator ==(Object other) => other is BusRoute && other.name == name && other.back == back;
  @override
  int get hashCode => Object.hash(name, back);

  /// One row of the database, and one message to the booking server.
  DbRow toRow() => {
        'name': name,
        'owner': owner,
        'van': van ? 1 : 0,
        'seats': ownSeats,
        'firstBus': firstBus,
        'every': every,
        'paint': paint,
        'closed': closed ? 1 : 0,
        'stops': jsonEncode([for (final s in stops) [s.name, s.at.latitude, s.at.longitude, s.address]]),
        'legs': jsonEncode(legs),
        'roads': jsonEncode(roads),
      };

  factory BusRoute.fromRow(Map<String, dynamic> r) => BusRoute(
      r['name'],
      r['paint'],
      [for (final [name, lat, lng, address] in jsonDecode(r['stops'])) stopNamed(name) ?? Stop(name, LatLng(lat, lng), address)],
      List<int>.from(jsonDecode(r['legs'])),
      firstBus: r['firstBus'],
      every: r['every'],
      van: r['van'] == 1,
      seats: r['seats'],
      owner: r['owner'],
      roads: [for (final road in jsonDecode(r['roads'])) List<num>.from(road)],
      closed: r['closed'] == 1);
}

const fare = 50; // rupees for a short ride, a sample figure
const vanLongFare = 100; // rupees in a van for more than 3 stops

/// Runs the sample routes.
const demoOperator = 'staff@routewatch.demo';

const maxSeats = 6; // for one rider on one bus or van

/// Why a rider without enough money cannot book.
String walletShort(int missing) => 'Your wallet is Rs $missing short.';

const demoMoney = 1500; // rupees in the wallet of a new demo rider
const oneTripOnly = 'You already have a booking. Cancel it or finish that trip first.';

/// Why this amount cannot be added to a wallet, or null.
String? topUpProblem(int rupees) =>
    rupees < 200 || rupees > 10000 ? 'Add between Rs 200 and Rs 10,000.' : null; // Polar takes no less

String capital(String text) => text[0].toUpperCase() + text.substring(1);

/// Fare in rupees for one seat. A bus adds Rs 10 for each stop after the first.
/// A van has two prices, as HiAce vans do: a short ride and a long one.
int fareFor(BusRoute route, int fromStop, int toStop) {
  final stops = (toStop - fromStop).abs();
  if (route.van) return stops <= 3 ? fare : vanLongFare;
  return fare + (stops > 1 ? (stops - 1) * 10 : 0);
}

const home = LatLng(33.6867, 73.0340);

const _f10 = Stop('F-10 Markaz', LatLng(33.6953, 73.0143), 'Sadiqabad / Double Road, Sector F-10 Markaz, Islamabad');
const _g9 = Stop('G-9 Markaz', LatLng(33.6895, 73.0302), 'Karachi Company Road, Sector G-9 Markaz, Islamabad');
const _h8 = Stop('H-8', LatLng(33.68, 73.05935), 'Pitras Bukhari Road, Sector H-8/4, Islamabad');
const _faizabad = Stop('Faizabad', LatLng(33.66346, 73.0845), 'Faizabad Interchange, Murree Road & Islamabad Expressway, Islamabad');
const _shehzad = Stop('Shehzad Town', LatLng(33.6725, 73.1411), 'Park Road, Shehzad Town, Islamabad');
const _comsats = Stop('COMSATS University', LatLng(33.65256, 73.15568), 'Park Road, Tarlai Kalan, Chak Shahzad, Islamabad');
const _karachi = Stop('Karachi Company', LatLng(33.6893, 73.0344), 'Rohtas Road, Sector G-9 Markaz (Karachi Company), Islamabad');
const _g9Road = Stop('G-9 Main Road', LatLng(33.6875, 73.033), 'Ibn-e-Sina Road, Sector G-9, Islamabad');
const _blueArea = Stop('Blue Area', LatLng(33.71226, 73.063), 'Jinnah Avenue, Sectors F-6/G-6 (Blue Area), Islamabad');
const _aabpara = Stop('Aabpara', LatLng(33.70826, 73.08942), 'Suhrawardy Road, Sector G-6/1 (Aabpara Market), Islamabad');
const _rawal = Stop('Rawal Chowk', LatLng(33.689, 73.11105), 'Murree Road & Park Road Junction, Rawal Chowk, Islamabad');

// Northern & Diplomatic Loop (Red)
const _d12 = Stop('D-12 Markaz', LatLng(33.7016, 72.9495), 'Main Double Road, Sector D-12 Markaz, Islamabad');
const _e11 = Stop('E-11 Markaz', LatLng(33.69974, 72.97742), 'Main Margalla Road, Sector E-11 Markaz, Islamabad');
const _f11 = Stop('F-11 Markaz', LatLng(33.68374, 72.98808), 'Hilal Road, Sector F-11 Markaz, Islamabad');
const _f8 = Stop('F-8 Markaz', LatLng(33.7115, 73.03785), 'Ayub Market Road, Sector F-8 Markaz, Islamabad');
const _f7 = Stop('F-7 Jinnah Super', LatLng(33.72042, 73.05634), 'Bhittai Road, Sector F-7 Markaz (Jinnah Super), Islamabad');
const _f6 = Stop('F-6 Super Market', LatLng(33.72896, 73.0745), 'School Road, Sector F-6 Markaz (Super Market), Islamabad');
const _secretariat = Stop('Secretariat & Diplomatic Enclave', LatLng(33.73416, 73.0926), 'Constitution Avenue, Sector G-5 (Secretariat), Islamabad');

// Central Spine & Medical/Park (Purple)
const _e7 = Stop('E-7 Hillside', LatLng(33.72454, 73.04448), 'Hillside Road, Sector E-7, Islamabad');
const _centaurus = Stop('Centaurus / F-8', LatLng(33.70704, 73.05092), 'Jinnah Avenue & Faisal Avenue, Sector F-8/4, Islamabad');
const _pims = Stop('PIMS Hospital (G-8)', LatLng(33.70176, 73.05442), 'Ibn-e-Sina Road, Sector G-8/3 (PIMS), Islamabad');
const _g7 = Stop('G-7 Sitara Market', LatLng(33.706, 73.0671), 'Service Road South, Sector G-7 Markaz (Sitara Market), Islamabad');
const _g6 = Stop('G-6 Melody', LatLng(33.71394, 73.08542), 'Civic Centre Road, Sector G-6 Markaz (Melody), Islamabad');
const _zeroPoint = Stop('Zero Point', LatLng(33.6915, 73.0637), 'Srinagar Highway & Islamabad Expressway, Zero Point, Islamabad');
const _i8 = Stop('I-8 Markaz', LatLng(33.66958, 73.0735), 'Allama Iqbal Road, Sector I-8 Markaz, Islamabad');

// Western Sectors & Universities (Teal)
const _g13 = Stop('G-13 Markaz', LatLng(33.65312, 72.96146), 'Main Double Road, Sector G-13 Markaz, Islamabad');
const _g12 = Stop('G-12', LatLng(33.6605, 72.9785), 'Srinagar Highway Service Road, Sector G-12, Islamabad');
const _g11 = Stop('G-11 Markaz', LatLng(33.66988, 72.99854), 'Ibn-e-Sina Road, Sector G-11 Markaz, Islamabad');
const _g10 = Stop('G-10 Markaz', LatLng(33.67586, 73.01508), 'Sawan Road, Sector G-10 Markaz, Islamabad');
const _g94 = Stop('G-9/4', LatLng(33.68778, 73.0404), 'Mauve Area / Service Road, Sector G-9/4, Islamabad');
const _h11 = Stop('H-11 (IIUI)', LatLng(33.6636, 73.02595), 'Sector H-10/H-11 (International Islamic University), Islamabad');
const _nust = Stop('NUST (H-12)', LatLng(33.64358, 72.991), 'Scholars Avenue, Sector H-12 (NUST), Islamabad');

// Industrial & Southern Sectors (Amber)
const _i14 = Stop('I-14', LatLng(33.61268, 72.9674), 'Main Double Road, Sector I-14, Islamabad');
const _i11 = Stop('I-11 Mandi', LatLng(33.644, 73.0178), 'IJP Road, Sector I-11 (Sabzi Mandi), Islamabad');
const _i10 = Stop('I-10 Markaz', LatLng(33.64846, 73.03992), 'Main Service Road, Sector I-10 Markaz, Islamabad');
const _i9 = Stop('I-9 Industrial', LatLng(33.6575, 73.05495), 'Industrial Area Road, Sector I-9/2, Islamabad');
const _h9 = Stop('H-9', LatLng(33.669, 73.0545), 'Sector H-9/4 (NUML & AIOU), Islamabad');

// Eastern Expressway & Suburbs (Indigo)
const _baraKahu = Stop('Bara Kahu', LatLng(33.73886, 73.18458), 'Murree Road, Bhara Kahu Bazaar, Islamabad');
const _chakShahzad = Stop('Chak Shahzad', LatLng(33.66538, 73.14), 'Park Road, Chak Shahzad, Islamabad');

// Rawalpindi and the south, reached by van
const _khanna = Stop('Khanna Pul', LatLng(33.62968, 73.11314), 'Islamabad Expressway, Khanna Pul, Islamabad');
const _tarlai = Stop('Tarlai', LatLng(33.6412, 73.1535), 'Lehtrar Road, Tarlai Kalan, Islamabad');
const _pirwadhai = Stop('Pirwadhai', LatLng(33.6322, 73.04005), 'Pirwadhai Bus Terminal, Rawalpindi');
const _rajaBazaar = Stop('Raja Bazaar', LatLng(33.6123, 73.0563), 'Raja Bazaar, Rawalpindi');
const _committee = Stop('Committee Chowk', LatLng(33.61276, 73.06348), 'Murree Road, Committee Chowk, Rawalpindi');
const _saddar = Stop('Saddar', LatLng(33.59616, 73.05212), 'Saddar, Rawalpindi');

const sampleRoutes = [
  BusRoute('Blue', 0xFF2E5597, [_f10, _g9, _h8, _faizabad, _shehzad, _comsats], [6, 7, 7, 10, 4],
      firstBus: 430, every: 12, walk: 6, crowd: 1),
  BusRoute('Orange', 0xFFE07B2A, [_karachi, _g9Road, _blueArea, _aabpara, _rawal, _comsats], [4, 9, 8, 10, 10],
      firstBus: 435, every: 20, walk: 4, crowd: 3),
  BusRoute('Green', 0xFF2E7D32, [_faizabad, _g9, _f10, _blueArea, _aabpara], [12, 6, 10, 8],
      firstBus: 426, every: 15, walk: 6, crowd: 2),
  BusRoute('Red', 0xFFC62828, [_d12, _e11, _f11, _f8, _f7, _f6, _secretariat], [6, 6, 9, 6, 6, 7],
      firstBus: 432, every: 16, walk: 8, crowd: 2),
  BusRoute('Purple', 0xFF6A1B9A, [_e7, _centaurus, _pims, _g7, _g6, _zeroPoint, _i8], [7, 4, 5, 5, 6, 7],
      firstBus: 436, every: 15, walk: 8, crowd: 2),
  BusRoute('Teal', 0xFF00796B, [_g13, _g12, _g11, _g10, _g94, _h11, _nust], [5, 6, 5, 7, 8, 9],
      firstBus: 428, every: 18, walk: 8, crowd: 1),
  BusRoute('Amber', 0xFFF57F17, [_i14, _i11, _i10, _i9, _h9, _h8, _zeroPoint], [14, 6, 6, 4, 5, 5],
      firstBus: 434, every: 18, walk: 8, crowd: 2),
  BusRoute('Indigo', 0xFF283593, [_baraKahu, _chakShahzad, _rawal, _aabpara, _g6], [22, 8, 9, 4],
      firstBus: 438, every: 20, walk: 8, crowd: 2),
  BusRoute('Van 1', 0xFFAD1457, [_karachi, _g9, _h8, _faizabad, _khanna, _tarlai, _comsats], [4, 8, 8, 9, 8, 5],
      firstBus: 436, every: 15, walk: 6, crowd: 3, van: true),
  BusRoute('Van 2', 0xFF5D4037, [_karachi, _g9, _i10, _pirwadhai, _rajaBazaar, _saddar], [4, 9, 7, 11, 7],
      firstBus: 431, every: 10, walk: 6, crowd: 3, van: true),
  BusRoute('Van 3', 0xFF455A64, [_secretariat, _aabpara, _zeroPoint, _faizabad, _committee, _saddar], [8, 7, 8, 12, 8],
      firstBus: 433, every: 12, walk: 8, crowd: 2, van: true),
  BusRoute('Van 4', 0xFF558B2F, [_baraKahu, _rawal, _faizabad, _committee, _rajaBazaar], [20, 9, 12, 5],
      firstBus: 435, every: 12, walk: 8, crowd: 2, van: true),
];

/// The lines that operators made, by name. A closed one stays here, because old bookings are about it.
final madeRoutes = <String, BusRoute>{};
final madeRoads = <String, List<num>>{}; // 'stop > next stop' -> the road between them
final vehicleSeats = <String, int>{}; // line -> seats of the vehicle a conductor registered on it

/// Takes the seats of the registered vehicles. Each is a row with its 'route' and 'seats'. With several
/// on one line the smallest counts, so that nobody is sold a seat that may not be there.
void useVehicles(Iterable<Map<String, dynamic>> vehicles) {
  vehicleSeats.clear();
  for (final {'route': String line, 'seats': int seats} in vehicles) {
    vehicleSeats.update(line, (least) => seats < least ? seats : least, ifAbsent: () => seats);
  }
}

/// Every line that runs, once.
List<BusRoute> routes = sampleRoutes;

/// Every line in both directions.
List<BusRoute> allRoutes = _bothWays(routes);
Set<Stop> allStops = _stopsOf(routes);

List<BusRoute> _bothWays(List<BusRoute> lines) => [...lines, for (final r in lines) r.reversed];
Set<Stop> _stopsOf(List<BusRoute> lines) => {for (final r in lines) ...r.stops};

/// Puts lines that operators made on the road, or takes closed ones off it.
void addRoutes(Iterable<BusRoute> made) {
  for (final r in made) {
    madeRoutes[r.name] = r;
    for (final (i, road) in r.roads.indexed) {
      madeRoads['${r.stops[i].name} > ${r.stops[i + 1].name}'] = road;
    }
  }
  routes = [...sampleRoutes, ...madeRoutes.values.where((r) => !r.closed)];
  allRoutes = _bothWays(routes);
  allStops = _stopsOf(routes);
}

BusRoute routeNamed(String name, {bool back = false}) =>
    [...allRoutes, ..._bothWays(madeRoutes.values.toList())].firstWhere((r) => r.name == name && r.back == back);

Stop? stopNamed(String name) => allStops.where((s) => s.name == name).firstOrNull;

/// One past trip, used by the delay predictor.
class PastTrip {
  final String route;
  final int hour, delay;
  final bool rain;
  const PastTrip(this.route, this.hour, this.delay, this.rain);

  DbRow toRow() => {'route': route, 'hour': hour, 'delay': delay, 'rain': rain ? 1 : 0};
  factory PastTrip.fromRow(Map<String, dynamic> r) => PastTrip(r['route'], r['hour'], r['delay'], r['rain'] == 1);
}

/// The past trips that predictions use. The app loads them from its database.
List<PastTrip> history = sampleHistory();

/// Two weeks of made-up history: rush hours and rain cause longer delays.
List<PastTrip> sampleHistory() => [
  for (var day = 0; day < 14; day++)
    for (final (route, usual) in [
      ('Blue', 1),
      ('Orange', 4),
      ('Green', 2),
      ('Red', 2),
      ('Purple', 2),
      ('Teal', 1),
      ('Amber', 2),
      ('Indigo', 2),
      ('Van 1', 3),
      ('Van 2', 3),
      ('Van 3', 2),
      ('Van 4', 2),
    ])
      for (var hour = 7; hour <= 18; hour++)
        PastTrip(route, hour, usual + ([8, 9, 17].contains(hour) ? 3 : 0) + (day % 5 == 0 ? 5 : 0) + (day * hour) % 3,
            day % 5 == 0),
];
