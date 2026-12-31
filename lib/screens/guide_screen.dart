// Walks the rider to a bus stop on the map, the way a map app does.
import 'dart:math';
import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import '../data.dart';
import '../main.dart';
import '../planner.dart';
import '../simulator.dart';
import '../theme.dart';
import '../street_path.dart';
import '../walking.dart';
import 'city_map.dart';
import 'map_parts.dart';

/// [from] is where the rider got off, when the walk does not begin at the start of the trip.
void openGuide(BuildContext context, AppModel app, Place to, {BusRoute? route, LatLng? from}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => GuideScreen(app, to, route: route, from: from)));

class GuideScreen extends StatefulWidget {
  final AppModel app;
  final Place to;
  final BusRoute? route; // the bus to catch there, if one was chosen
  final LatLng? from;
  const GuideScreen(this.app, this.to, {super.key, this.route, this.from});

  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> with TickerProviderStateMixin {
  static const _margin = EdgeInsets.fromLTRB(60, 180, 60, 330); // left free by the cards
  final camera = CityCamera();
  late LatLng at = widget.from ?? app.start;
  StreetPath? walk;
  double walked = 0; // metres of the path already done
  bool started = false, finding = false, _panPaused = false, _arrivalVibrated = false;

  // Acts out the walk when there is no GPS to follow.
  late final AnimationController _demo;
  late final AnimationController _coming; // and then the bus driving up to the stop

  // GPS jumps from place to place, so the marker glides from the last position to the new one.
  late final AnimationController _glide;
  late ({LatLng at, double walked}) _from, _to;

  AppModel get app => widget.app;

  /// With no position to follow, the walk is acted out from the demo home.
  bool get pretend => app.agent.from == null;

  double get left => walk == null ? 0 : (walk!.length - walked).clamp(0.0, double.infinity);

  /// How many minutes ahead of now the bus is shown. The acted-out walk takes seconds, so the bus moves
  /// on by the minutes the walk would take, and then drives the rest of the way to the stop.
  double get _ahead {
    if (!pretend || !started) return 0;
    final walking = walked / walkSpeed, t = _target;
    final wait = t == null ? 0.0 : app.sim.arrival(t.bus.$1, t.bus.$2, t.stop) - app.sim.now - walking;
    return walking + max(0.0, wait) * _coming.value;
  }

  bool get arrived => started && (left < 15 || metresBetween(at, widget.to.at) < 30);

  /// Where the rider faces: the phone's compass, or else along the path.
  double? get _facing => (pretend ? null : app.heading.value) ?? walk?.headingAt(walked);

  @override
  void initState() {
    super.initState();
    _demo = AnimationController(vsync: this, duration: const Duration(seconds: 15))..addListener(_demoStep);
    _glide = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))..addListener(_glideStep);
    _coming = AnimationController(vsync: this, duration: const Duration(seconds: 12))..addListener(() => setState(() {}));
    app.phone.addListener(_phoneMoved);
    app.heading.addListener(_turned);
    _find();
  }

  @override
  void dispose() {
    _demo.dispose();
    _glide.dispose();
    _coming.dispose();
    app.phone.removeListener(_phoneMoved);
    app.heading.removeListener(_turned);
    super.dispose();
  }

  void _turned() => setState(() {});

  /// Shows the whole way, and the bus, before setting off.
  void _fitWalk(StreetPath found) {
    if (!started) camera.fit([...found.points, ?_busAt], margin: _margin, maxZoom: 17);
  }

  /// The bus to show on the way: the rider's own, or else the first one they can still catch.
  ({BusTrip bus, int stop, bool own})? get _target {
    final route = widget.route;
    if (route == null || app.sim.isStopped(route)) return null;
    final stop = route.stops.indexWhere((s) => s.name == widget.to.name);
    if (stop < 0) return null;
    if (app.myBus case final mine? when mine.bus.$1 == route) return (bus: mine.bus, stop: stop, own: true);
    final toWalk = walk == null ? 0.0 : pretend ? walk!.length : arrived ? 0.0 : left;
    final minutes = (toWalk / walkSpeed).ceil();
    for (final next in app.sim.nextBuses(route, count: 60, stop: stop)) {
      if (app.sim.arrival(route, next, stop) - app.sim.now >= minutes) return (bus: (route, next), stop: stop, own: false);
    }
    return null;
  }

  LatLng? get _busAt => switch (_target) {
        final t? => whereIs(app.sim, t.bus, _ahead),
        null => null,
      };

  /// Turns the camera from the walker to the bus. "Re-center" brings it back.
  void _seeBus() {
    setState(() => _panPaused = true);
    camera.fit([at, widget.to.at, ?_busAt], margin: _margin, maxZoom: 17);
  }

  Future<void> _find() async {
    finding = true;
    final found = await findWalk(at, widget.to.at);
    finding = false;
    if (!mounted) return;
    setState(() {
      walk = found;
      walked = 0;
    });
    _fitWalk(found);
  }

  void _start() {
    setState(() {
      started = true;
      _panPaused = false;
    });
    _moveTo(at, walked);
    if (pretend) _demo.forward(from: 0);
  }

  void _demoStep() {
    final done = walk!.length * _demo.value;
    _moveTo(walk!.pointAt(done), done);
  }

  void _phoneMoved() {
    final here = app.phone.value;
    if (!started || pretend || here == null) return;
    final spot = walk!.locate(here);
    _from = (at: at, walked: walked);
    _to = (at: here, walked: spot.walked);
    _glide.forward(from: 0);
    if (spot.off > 60 && !finding && !arrived) _find(); // wandered off: find a new way
  }

  void _glideStep() {
    final t = Curves.easeOut.transform(_glide.value);
    _moveTo(
      LatLng(
        lerpDouble(_from.at.latitude, _to.at.latitude, t)!,
        lerpDouble(_from.at.longitude, _to.at.longitude, t)!,
      ),
      lerpDouble(_from.walked, _to.walked, t)!,
    );
  }

  void _moveTo(LatLng here, double done) {
    setState(() {
      at = here;
      walked = done;
    });
    _follow();
    if (arrived) {
      _demo.stop();
      _glide.stop();
      if (!_arrivalVibrated) {
        HapticFeedback.vibrate();
        if (pretend && _busAt != null) {
          _seeBus(); // watch it come
          _coming.forward();
        }
      }
      _arrivalVibrated = true;
    }
  }

  void _recenter() {
    setState(() => _panPaused = false);
    _follow();
  }

  void _follow() {
    if (!_panPaused) camera.follow(at, walk!.headingAt(walked), ahead: 25);
  }

  String _distanceText(double metres) => metres < 1000 ? '${metres.round()} m' : '${(metres / 1000).toStringAsFixed(2)} km';

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListenableBuilder(
          listenable: app.sim,
          builder: (context, _) => Stack(children: [
            _map(),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  _instruction(),
                  const Spacer(),
                  if (_panPaused && started)
                    Align(
                      alignment: Alignment.centerRight,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: FilledButton.tonalIcon(
                          onPressed: _recenter,
                          icon: const Icon(Icons.my_location),
                          label: const Text('Re-center'),
                        ),
                      ),
                    ),
                  _summary(),
                ]),
              ),
            ),
          ]),
        ),
      );

  Widget _map() {
    final w = walk;
    final t = _target;
    return CityMap(
      real: app.mapTiles,
      camera: camera,
      places: [at, widget.to.at],
      margin: _margin,
      maxZoom: 17,
      turns: true,
      onReady: () {
        if (w != null) _fitWalk(w);
      },
      onMoved: () {
        if (started && !_panPaused) setState(() => _panPaused = true);
      },
      moving: app.sim.motion,
      lines: [
        // The way the bus comes to the stop, in its own colour.
        if (t != null && t.stop > 0) MapLine(roadAlong(t.bus.$1.stops.sublist(0, t.stop + 1)), t.bus.$1.color, width: 4),
        if (w != null) ...[
          MapLine(w.before(walked), muted, width: 5),
          MapLine(w.after(walked), way, width: 10),
        ],
      ],
      markers: () => [
        if (w != null) mark(w.points.first, 14, 14, mapDot(Colors.white, muted)),
        if (widget.to is Stop)
          mark(widget.to.at, 64, 64, Image.asset('assets/map/stop.png'))
        else
          mark(widget.to.at, 34, 34, pin(Icons.place)),
        mark(widget.to.at, 200, 48, Column(children: [const SizedBox(height: 26), mapLabel(widget.to.name)]),
            anchor: Alignment.topCenter),
        mark(at, 56, 56, UserPointer(heading: _facing)),
        if (_target case final t?) ...yourBus(app.sim, t.bus, t.stop, own: t.own, ahead: _ahead),
      ],
    );
  }

  Widget _instruction() {
    final (title, detail) = arrived
        ? ('You are there', widget.to.name)
        : walk == null
            ? ('Finding the way…', widget.to.name)
            : started
                ? (walk!.next(walked), 'To ${widget.to.name}')
                : (widget.to is Stop ? 'Your ${widget.route?.kind ?? 'bus'} stop: ${widget.to.name}' : widget.to.name, 'The blue line is the way there');
    return Card(
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 16, 10),
        child: Row(children: [
          IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.pop(context)),
          const SizedBox(width: 4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              Text(detail, style: const TextStyle(color: muted)),
            ]),
          ),
          Icon(arrived ? Icons.check_circle : Icons.directions_walk, color: arrived ? good : ink, size: 30),
        ]),
      ),
    );
  }

  /// When the bus on the map gets to the stop.
  String _bus() {
    final route = widget.route;
    if (route == null) return '';
    if (app.sim.isStopped(route)) return '${route.label} has stopped';
    final t = _target;
    if (t == null) return 'No more ${route.name} ${route.van ? 'vans' : 'buses'} today';
    final wait = (app.sim.arrival(route, t.bus.$2, t.stop) - app.sim.now - _ahead).round();
    final when = wait <= 0 ? 'here now' : 'in $wait min';
    if (!t.own) return '${route.label} you can catch: $when';
    return wait < 0 ? 'Your ${route.kind} has left this stop' : 'Your ${route.label}: $when';
  }

  Widget _summary() {
    final bus = _bus();
    return Card(
      elevation: 3,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (walk != null) ...[
            Text(
              arrived ? 'Arrived' : '${(left / walkSpeed).ceil()} min  ·  ${_distanceText(left)}',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: arrived ? 1 : walked / max(walk!.length, 1),
                minHeight: 7,
                backgroundColor: canvas,
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (bus.isNotEmpty)
            Row(children: [
              Expanded(child: Text(bus, style: const TextStyle(fontWeight: FontWeight.w600))),
              if (_busAt != null) TextButton(onPressed: _seeBus, child: const Text('See it')),
            ]),
          if (pretend)
            const Text('A demo walk, sped up.', style: TextStyle(fontSize: 12, color: muted)),
          const SizedBox(height: 10),
          if (!started)
            FilledButton.icon(
                onPressed: walk == null ? null : _start, icon: const Icon(Icons.navigation), label: const Text('Start'))
          else
            FilledButton(onPressed: () => Navigator.pop(context), child: Text(arrived ? 'Done' : 'Stop guiding')),
        ]),
      ),
    );
  }
}
