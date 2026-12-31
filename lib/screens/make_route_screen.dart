import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

import '../data.dart';
import '../main.dart';
import '../places.dart';
import '../planner.dart';
import '../route_book.dart';
import '../theme.dart';
import '../walking.dart';
import 'city_map.dart';
import 'map_parts.dart';
import 'place_picker.dart';

/// An operator makes a route: the stops first, then the vehicle and the times.
class MakeRouteScreen extends StatefulWidget {
  final AppModel app;
  const MakeRouteScreen(this.app, {super.key});

  @override
  State<MakeRouteScreen> createState() => _MakeRouteScreenState();
}

class _MakeRouteScreenState extends State<MakeRouteScreen> {
  static const paints = [0xFF00838F, 0xFFD81B60, 0xFF6D4C41, 0xFF3949AB, 0xFF7CB342, 0xFFF4511E];
  final form = GlobalKey<FormState>();
  final name = TextEditingController(), seats = TextEditingController(text: '14');
  final camera = CityCamera();
  final stops = <Stop>[];
  bool van = true;
  TimeOfDay first = const TimeOfDay(hour: 7, minute: 0);
  int every = 15;
  bool saving = false;
  String? problem;

  AppModel get app => widget.app;

  @override
  void dispose() {
    name.dispose();
    seats.dispose();
    super.dispose();
  }

  void _add(Place place) {
    final stop = RouteBook.stopAt(place);
    if (stops.contains(stop)) return;
    setState(() {
      stops.add(stop);
      problem = null;
    });
    camera.fit([for (final s in stops) s.at], margin: const EdgeInsets.all(50));
  }

  Future<void> _tapped(LatLng at) async {
    final place = app.mapTiles ? await spotAt(at) : Spot('Near ${closestStop(at).name}', at);
    if (mounted) _add(place);
  }

  Future<void> _search() async {
    final place = await pickPlace(context, app, title: 'Add a stop');
    if (place != null && mounted) _add(place);
  }

  Future<void> _save() async {
    if (!form.currentState!.validate()) return;
    if (stops.length < 2) return setState(() => problem = 'Add at least two stops.');
    setState(() => saving = true);
    final points = [for (final s in stops) s.at];
    // Tests have no internet.
    final (:roads, :minutes) = app.mapTiles ? await findRoads(points) : straightRoads(points);
    final route = BusRoute(name.text.trim(), paints[madeRoutes.length % paints.length], stops, minutes,
        firstBus: first.hour * 60 + first.minute,
        every: every,
        van: van,
        seats: int.parse(seats.text),
        owner: app.accounts.current!.email,
        roads: roads);
    if (!mounted) return;
    if (route.problem != null) {
      return setState(() {
        saving = false;
        problem = route.problem;
      });
    }
    await app.routeBook.add(route);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Make a route')),
    body: Column(
      children: [
        Expanded(
          flex: 2,
          child: CityMap(
            real: app.mapTiles,
            camera: camera,
            places: const [home],
            maxZoom: 13,
            onTap: _tapped,
            stops: allStops,
            onStop: _add,
            lines: [if (stops.length > 1) MapLine([for (final s in stops) s.at], way)],
            markers: () => [
              for (final (i, s) in stops.indexed)
                mark(s.at, 160, 50, Column(children: [
                  mapLabel('${i + 1}  ${s.name}'),
                  Expanded(child: pin(Icons.place)),
                ]), anchor: Alignment.bottomCenter),
            ],
          ),
        ),
        Expanded(
          flex: 3,
          child: Form(
            key: form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final (i, s) in stops.indexed)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(radius: 14, backgroundColor: yellow, foregroundColor: ink, child: Text('${i + 1}')),
                    title: Text(s.name, style: const TextStyle(fontSize: 15)),
                    trailing: IconButton(
                      tooltip: 'Remove ${s.name}',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => stops.removeAt(i)),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _search,
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: const Text('Add a stop, or tap the map'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name of the route'),
                  textCapitalization: TextCapitalization.words,
                  validator: (v) => RouteBook.checkName(v ?? ''),
                ),
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('Van'), icon: Icon(Icons.airport_shuttle)),
                    ButtonSegment(value: false, label: Text('Bus'), icon: Icon(Icons.directions_bus)),
                  ],
                  selected: {van},
                  showSelectedIcon: false,
                  onSelectionChanged: (choice) => setState(() {
                    van = choice.first;
                    seats.text = van ? '14' : '40';
                  }),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: seats,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
                        decoration: const InputDecoration(labelText: 'Seats'),
                        validator: (v) => switch (int.tryParse(v ?? '') ?? 0) { >= 4 && <= 100 => null, _ => '4 to 100' },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: every,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Every'),
                        items: [for (final m in [5, 10, 15, 20, 30, 60]) DropdownMenuItem(value: m, child: Text('$m min'))],
                        onChanged: (m) => every = m!,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () async {
                    final time = await showTimePicker(context: context, initialTime: first);
                    if (time != null) setState(() => first = time);
                  },
                  child: Text('First one leaves at ${clock(first.hour * 60 + first.minute)}'),
                ),
                const SizedBox(height: 16),
                if (problem case final why?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(why, textAlign: TextAlign.center, style: const TextStyle(color: bad)),
                  ),
                FilledButton(onPressed: saving ? null : _save, child: Text(saving ? 'Finding the road…' : 'Save route')),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
