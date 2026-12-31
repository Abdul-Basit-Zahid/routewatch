// The live map of one ride: the whole way from above, or down the street behind the bus.
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre/maplibre.dart' show MapGestures;
import '../data.dart';
import '../main.dart';
import '../simulator.dart';
import '../street_path.dart';
import '../theme.dart';
import 'city_map.dart';
import 'map_parts.dart';

class RideMap extends StatefulWidget {
  final AppModel app;
  final BusTrip bus;
  final List<Stop> ride; // the stops the map is about
  final bool following; // start behind the bus
  const RideMap(this.app, this.bus, this.ride, {super.key, this.following = false});

  @override
  State<RideMap> createState() => _RideMapState();
}

class _RideMapState extends State<RideMap> {
  static const _margin = EdgeInsets.fromLTRB(40, 90, 40, 40); // the name of the bus stands above it
  final camera = CityCamera();
  late bool following = widget.following;

  AppModel get app => widget.app;
  LatLng? get _at => app.sim.position(widget.bus.$1, widget.bus.$2); // null before it sets off
  double get _heading => app.sim.heading(widget.bus.$1, widget.bus.$2);
  List<LatLng> get _places => [for (final s in widget.ride) s.at, ?whereIs(app.sim, widget.bus)];
  int get _board => widget.bus.$1.stops.indexOf(widget.ride.first);

  @override
  void initState() {
    super.initState();
    app.sim.motion.addListener(_follow);
  }

  @override
  void didUpdateWidget(RideMap old) {
    super.didUpdateWidget(old);
    if (widget.following && !old.following) setState(() => following = true); // just got on
  }

  @override
  void dispose() {
    app.sim.motion.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    if (!following || !TickerMode.valuesOf(context).enabled) return;
    if (_at case final at?) camera.follow(at, _heading);
  }

  void _switch() {
    setState(() => following = !following);
    following ? _follow() : camera.fit(_places, margin: _margin);
  }

  @override
  Widget build(BuildContext context) {
    final (route, _) = widget.bus;
    final following = this.following && _at != null; // it cannot be followed before it sets off
    return Card(
      clipBehavior: Clip.antiAlias,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        height: following ? 300 : 230,
        child: Stack(children: [
          CityMap(
            real: app.mapTiles,
            camera: camera,
            places: _places,
            margin: _margin,
            turns: true,
            gestures: const MapGestures.none(),
            lines: [
              // The way the bus still has to come to the rider's stop.
              if (!following && _board > 0)
                MapLine(roadAlong(route.stops.sublist(0, _board + 1)), route.color, width: 4),
              MapLine(roadAlong(widget.ride), way, width: following ? 16 : 8),
            ],
            stops: widget.ride,
            moving: app.sim.motion,
            markers: () => [
              if (!following) ...[
                mark(widget.ride.first.at, 30, 30, pin(Icons.trip_origin)),
                mark(widget.ride.last.at, 30, 30, pin(Icons.place)),
                ...yourBus(app.sim, widget.bus, _board),
              ],
              if (_at case final at? when following) mark(at, 96, 96, UserPointer(heading: _heading)),
            ],
          ),
          if (following) const _Haze(),
          if (_at != null)
            Positioned(
              right: 10,
              top: 10,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: ink),
                onPressed: _switch,
                icon: Icon(following ? Icons.map_outlined : Icons.navigation),
                label: Text(following ? 'Whole way' : 'Follow ${route.kind}'),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The far end of the street fades into the morning sky.
class _Haze extends StatelessWidget {
  const _Haze();

  @override
  Widget build(BuildContext context) => const IgnorePointer(
        child: SizedBox(
          height: 90,
          width: double.infinity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xE6F3D9DC), Color(0x00F3D9DC)],
              ),
            ),
          ),
        ),
      );
}
