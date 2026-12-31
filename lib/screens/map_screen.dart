import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre/maplibre.dart' show Marker;

import '../data.dart';
import '../main.dart';
import '../planner.dart';
import '../simulator.dart';
import '../street_path.dart';
import '../theme.dart';
import '../trip.dart';
import 'bus_badge.dart';
import 'bus_sheet.dart';
import 'city_map.dart';
import 'guide_screen.dart';
import 'map_parts.dart';
import 'place_picker.dart';
import 'place_sheet.dart';
import 'stop_sheet.dart';

const sheetStart = 0.27; // how much of the screen the bus list takes at first

class MapScreen extends StatefulWidget {
  final AppModel app;
  final VoidCallback onAsk;
  const MapScreen(this.app, {super.key, required this.onAsk});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final camera = CityCamera();
  bool ready = false;
  String fitted = ''; // what the camera was last fitted to
  double height = 600; // of the area the map covers
  BusTrip? picked; // the bus tapped to look at
  LatLng? dropped; // the place tapped on the map

  AppModel get app => widget.app;

  /// Is this route on the map? A picked bus has the map to its own line.
  bool _shown(BusRoute r) => picked == null || r.name == picked!.$1.name;

  /// What should be visible: the trip if there is one, otherwise the rider's own streets.
  List<LatLng> _places() {
    final o = app.shown;
    final mine = app.myBus;
    final bus = mine == null ? null : whereIs(app.sim, mine.bus);
    if (o != null) return [app.start, for (final ride in o.rides) ...roadAlong(ride.ride), o.goal.at, ?bus];
    // Near the rider, or wide enough to also show the bus they hold a seat on and where they get on.
    return [app.you, if (bus != null) ...[bus, mine!.bus.$1.stops[mine.stop].at]];
  }

  /// Room for the search card above, the bus list below and, with a trip, the
  /// destination's name at the sides.
  EdgeInsets _margin() {
    final trip = app.shown != null;
    return EdgeInsets.fromLTRB(trip ? 80 : 20, trip ? 170 : 110, trip ? 80 : 20, height * sheetStart + 24);
  }

  /// Moves the camera when the trip changes, not on every bus tick.
  void _refit() {
    final o = app.shown;
    // Not on every step the rider takes: that would pull the map away from under their fingers.
    final now = '${o?.from.name} ${o?.goal.name} ${app.myBus?.bus.$2} ${app.chosen.value?.name} ${app.agent.from != null}';
    if (!ready || now == fitted) return;
    fitted = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) camera.fit(_places(), margin: _margin());
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      app.sim,
      app.routeBook,
      app.trip,
      app.phone,
      app.planned,
      app.demoHome,
      app.chosen,
      app.accounts,
      app.bookings,
    ]),
    builder: (context, _) {
      _refit();
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: lightBars,
        child: Scaffold(
          body: LayoutBuilder(
            builder: (context, box) {
              height = box.maxHeight;
              return Stack(
                children: [
                  Positioned.fill(child: _map()),
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 0,
                    child: SafeArea(
                      child: ConstrainedBox(
                        // Long alerts scroll, so they never hide the whole map.
                        constraints: BoxConstraints(maxHeight: box.maxHeight * 0.34),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.only(top: 10),
                          child: Column(
                            children: [
                              _destination(),
                              if (app.sim.alerts().isNotEmpty) _alerts(app.sim.alerts()),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  DraggableScrollableSheet(
                    initialChildSize: sheetStart,
                    minChildSize: 0.12,
                    maxChildSize: 0.75,
                    snap: true,
                    snapSizes: const [sheetStart],
                    builder: (context, controller) => Material(
                      color: canvas,
                      elevation: 12,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
                      clipBehavior: Clip.antiAlias,
                      child: SingleChildScrollView(controller: controller, child: _nextBuses(context)),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );
    },
  );

  Widget _floating(Widget child, {Color color = Colors.white}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: color,
      elevation: 3,
      shadowColor: Colors.black26,
      borderRadius: BorderRadius.circular(32),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );

  /// Everything that is wrong right now, in one card.
  Widget _alerts(List<String> alerts) => _floating(
    color: const Color(0xFFFDECEA),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: bad),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              alerts.join('\n'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: bad, fontSize: 13),
            ),
          ),
        ],
      ),
    ),
  );

  /// Where the rider is going, or a way to say so, with the time in the app.
  Widget _destination() {
    final o = app.shown;
    return _floating(
      InkWell(
        onTap: o == null ? _pickPlace : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Icon(o == null ? Icons.search : Icons.place),
              const SizedBox(width: 12),
              Expanded(
                child: o == null
                    ? const Text('Where to?', style: TextStyle(color: muted, fontSize: 16))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('To ${o.goal.name}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text(
                            '${o.label} at ${clock(o.board)} · arrive ${clock(o.arrive)}',
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 6),
              if (app.planned.value == null)
                Text(clock(app.sim.now), style: const TextStyle(fontWeight: FontWeight.w700))
              else
                InkWell(
                  onTap: () => app.planned.value = null,
                  child: const Tooltip(message: 'Hide', child: Icon(Icons.close)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _map() {
    final o = app.shown;
    final faint = o != null && picked == null; // with a trip on screen, the routes fade into the background
    return CityMap(
      real: app.mapTiles,
      camera: camera,
      places: _places(),
      margin: _margin(),
      onReady: () => ready = true,
      onTap: _drop,
      lines: [
        for (final r in routes.where(_shown))
          MapLine(roadAlong(r.stops), r.color.withValues(alpha: faint ? 0.3 : 1), width: picked == null ? 4 : 6),
        if (o != null) ...[
          // Walks are dotted, rides are solid blue.
          MapLine([app.start, o.from.at], way, dotted: true),
          for (final ride in o.rides) ...[
            ridePath(ride),
            MapLine([ride.to.at, ride.then?.from.at ?? o.goal.at], way, dotted: true),
          ],
        ],
      ],
      moving: Listenable.merge([app.sim.motion, app.heading]),
      stops: {for (final r in routes.where(_shown)) ...r.stops},
      stopNames: o == null,
      onStop: (s) => showStopSheet(context, app, s, onGo: () => _goTo(s)),
      // The one that was tapped, or the one of the trip, is drawn larger.
      // While the rider is looking for their own bus, the others are left out. [yourBus] draws it.
      vehicles: () => picked == null && app.myBus != null && app.planned.value == null
          ? const []
          : vehiclesOf(app,
              where: (bus) => _shown(bus.$1) && (picked != null || bus != app.myBus?.bus),
              big: picked ?? (o == null ? null : (o.route, o.bus))),
      onVehicle: _showBus,
      markers: () => [
        if (o != null) ..._tripLabels(o) else ..._boardHere(),
        if (dropped case final at?) mark(at, 40, 40, pin(Icons.place), anchor: Alignment.bottomCenter),
        ..._people(),
        if (picked == null)
          if (app.myBus case final mine?) ...yourBus(app.sim, mine.bus, mine.stop),
      ],
    );
  }

  /// Where to board, change and get off.
  List<Marker> _tripLabels(TripOption o) => [
    // Once on board there is nothing left to say about the first stop.
    for (final ride in o.rides)
      if (ride != o || app.trip.state is! Onboard || app.planned.value != null)
        _below(ride.from, ride == o ? 'Board here' : 'Change to ${ride.route.label}'),
    if (o.goal is Spot) _below(o.rides.last.to, 'Get off here'),
    mark(
      o.goal.at,
      180,
      60,
      Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          mapLabel(o.goal.name),
          const SizedBox(height: 2),
          SizedBox(width: 30, height: 30, child: pin(Icons.place)),
        ],
      ),
      anchor: Alignment.bottomCenter,
    ),
  ];

  Marker _below(Stop s, String text) => mark(
    s.at,
    130,
    40,
    Column(children: [const SizedBox(height: 10), mapLabel(text)]),
    anchor: Alignment.topCenter,
  );

  /// The stop where the rider can board the bus they tapped.
  List<Marker> _boardHere() {
    final route = picked?.$1;
    final board = route == null ? null : boardingPlace(app, route);
    if (route == null || board == null) return const [];
    return [
      mark(
        route.stops[board.stop].at,
        140,
        80,
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            mapLabel('Board here'),
            SizedBox(width: 30, height: 30, child: pin(Icons.directions_walk)),
            const SizedBox(height: 17),
          ],
        ),
      ),
    ];
  }

  /// The rider, and their phone and home when the demo rider is somewhere else.
  List<Marker> _people() {
    final you = app.you;
    final demo = app.agent.from == null;
    final phone = app.phone.value;
    return [
      if (demo && you != home) mark(home, 30, 30, const Icon(Icons.home, color: Colors.red, size: 26)),
      if (demo && phone != null) ..._person(phone, 'Phone'),
      ..._person(you, demo && phone != null ? 'You (demo)' : 'You'),
    ];
  }

  /// Asks RouteWatch for a way to [place].
  void _goTo(Place place, [int? arriveBy]) {
    widget.onAsk();
    app.goTo(place, arriveBy);
  }

  Future<void> _pickPlace() async {
    final place = await pickPlace(context, app);
    if (place != null && mounted) _goTo(place);
  }

  /// Puts a pin on the tapped place and offers a trip there.
  Future<void> _drop(LatLng at) async {
    setState(() => dropped = at);
    await showPlaceSheet(context, app, at, onGo: _goTo);
    if (mounted) setState(() => dropped = null);
  }

  /// Shows one bus on the map, with its details below.
  Future<void> _showBus(BusTrip bus) async {
    setState(() => picked = bus);
    // Its whole route, in the part of the map the panel leaves free. (The middle of the map has to stay free.)
    if (ready) camera.fit(roadAlong(bus.$1.stops), margin: EdgeInsets.fromLTRB(40, 120, 40, height * 0.48));
    await showBusSheet(context, app, bus);
    if (!mounted) return;
    setState(() {
      picked = null;
      fitted = ''; // back to the whole city
    });
  }

  /// A directional user pointer or dot with a name above it.
  List<Marker> _person(LatLng at, String name) => [
    mark(
      at,
      44,
      44,
      name.startsWith('You')
          ? UserPointer(heading: app.heading.value)
          : Center(child: SizedBox(width: 22, height: 22, child: mapDot(ink, yellow))),
    ),
    mark(at, 100, 34, Column(children: [mapLabel(name)]), anchor: Alignment.bottomCenter),
  ];

  void _toMe() => camera.fit([app.phone.value ?? app.you], margin: _margin());

  Widget _nextBuses(BuildContext context) {
    final near = [
      for (final r in allRoutes.where(_shown))
        if (boardingPlace(app, r) case final b? when !app.sim.isStopped(r))
          // The first one the rider can still walk to.
          if (app.sim.nextBuses(r, count: 20, stop: b.stop).where((bus) => app.sim.arrival(r, bus, b.stop) >= app.sim.now + b.walk).firstOrNull
              case final bus?)
            (route: r, bus: bus, at: b),
    ]..sort((a, b) => app.sim.arrival(a.route, a.bus, a.at.stop) - app.sim.arrival(b.route, b.bus, b.at.stop));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          // Nobody needs the way to the stop once they are on the bus.
          if (app.shown case final o? when app.planned.value != null || app.trip.state is! Onboard)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: FilledButton.icon(
                onPressed: () => openGuide(context, app, o.from, route: o.route),
                icon: const Icon(Icons.directions_walk),
                label: Text('Take me to ${o.from.name}'),
              ),
            ),
          Row(
            children: [
              const Expanded(
                child: Text('Near you', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              IconButton(tooltip: 'My position', icon: const Icon(Icons.my_location, color: ink), onPressed: _toMe),
            ],
          ),
          if (app.chosen.value case final place?)
            _note('From ${place.name}', 'Undo', () => app.startAt(null))
          else if (app.agent.from == null)
            _note('Your location is not in use, so trips start in G-9.', null, null),
          for (final next in near.take(8)) _busRow(next.route, next.bus, next.at.stop, next.at.walk),
        ],
      ),
    );
  }

  /// One bus or van that is on its way to a stop near the rider.
  Widget _busRow(BusRoute r, int bus, int stop, int walk) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: SizedBox(width: 40, height: 40, child: BusBadge(r)),
      title: Text(r.label, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text('$walk min walk · to ${r.stops.last.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 130),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(eta(app.sim, r, stop, of: bus), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
      ),
      onTap: () => _showBus((r, bus)),
    ),
  );

  /// Where trips start from, with a button to change it.
  Widget _note(String text, String? action, VoidCallback? onPressed) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: const TextStyle(fontSize: 12, color: muted)),
        ),
        if (action != null)
          Flexible(
            child: TextButton(onPressed: onPressed, child: Text(action)),
          ),
      ],
    ),
  );
}
