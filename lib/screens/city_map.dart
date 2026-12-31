// The 3D map of Islamabad, used by every screen that shows a map.
// The streets and buildings are in assets/map/islamabad.pmtiles, so the map works without internet.
// assets/map/style.json says how they look.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre/maplibre.dart';

import '../data.dart';
import '../main.dart';
import '../simulator.dart';
import '../theme.dart';
import 'bus_badge.dart';
import 'map_parts.dart';

const _tilt = 52.0, _turn = -20.0; // how the camera looks at the city, in degrees
const _lowTilt = 64.0; // when following somebody along a street
const nearby = 15.5; // zoom at which buildings, trees and bus shelters stand up
final _city = GeoBox(west: 72.80, south: 33.38, east: 73.30, north: 33.82);

Geographic _geo(LatLng p) => Geographic(lon: p.longitude, lat: p.latitude);

/// Where somebody facing [heading] looks on the screen, for a widget on the map: 0 is up, pi / 2 is right.
double onScreen(BuildContext context, double heading) =>
    (heading - (CameraPosition.maybeOf(context)?.bearing ?? 0) * pi / 180) % (2 * pi);

/// A line lying on the streets.
class MapLine {
  final List<LatLng> points;
  final Color color;
  final double width;
  final bool dotted;
  const MapLine(this.points, this.color, {this.width = 5, this.dotted = false});
}

/// A bus or van on the map. A [big] one stands out.
typedef Vehicle = ({BusTrip trip, LatLng at, bool goesRight, bool big});

/// The vehicles on the road right now.
List<Vehicle> vehiclesOf(AppModel app, {bool Function(BusTrip)? where, BusTrip? big}) => [
  for (final (:route, :bus, :at) in app.sim.buses())
    if (where == null || where((route, bus)))
      (
        trip: (route, bus),
        at: at,
        goesRight: (app.sim.heading(route, bus) - _turn * pi / 180) % (2 * pi) < pi,
        big: big == (route, bus),
      ),
];

/// A widget standing on the map. [anchor] is the part of [child] that touches the ground.
Marker mark(LatLng at, double width, double height, Widget child, {Alignment anchor = Alignment.center}) =>
    Marker(point: _geo(at), size: Size(width, height), alignment: anchor, child: child);

/// Moves the camera of one [CityMap].
class CityCamera {
  MapController? _map;
  double? _facing; // degrees: turns slowly, also where the street bends at once

  /// Shows all these places inside the [margin].
  void fit(List<LatLng> places, {EdgeInsets margin = EdgeInsets.zero, double maxZoom = nearby}) {
    _facing = null;
    _map?.animateCamera(_fit(places, margin, maxZoom));
  }

  /// Looks along the street from behind somebody who is moving. [ahead] is how many metres of it to show first.
  void follow(LatLng at, double heading, {double ahead = 50}) {
    final target = heading * 180 / pi, facing = _facing ?? target;
    final turn = (target - facing + 540) % 360 - 180; // the short way round
    _facing = facing + turn * 0.1;
    final center = const Distance().offset(at, ahead, (_facing! + 540) % 360 - 180);
    _map?.moveCamera(CameraUpdate.position(center: _geo(center), zoom: 17.2, pitch: _lowTilt, bearing: _facing!));
  }
}

CameraUpdate _fit(List<LatLng> places, EdgeInsets margin, double maxZoom) =>
    CameraUpdate.points([for (final p in places) _geo(p)], margin: margin, maxZoom: maxZoom, pitch: _tilt, bearing: _turn);

class CityMap extends StatelessWidget {
  final bool real; // false in tests, which have no map engine
  final List<LatLng> places; // what the camera shows at first
  final EdgeInsets margin;
  final double maxZoom;
  final bool turns; // false: the camera always looks the same way
  final MapGestures gestures;
  final CityCamera? camera;
  final VoidCallback? onReady, onMoved; // onMoved: the user dragged or zoomed the map
  final void Function(LatLng)? onTap; // anywhere that has no marker
  final List<MapLine> lines;
  final Iterable<Stop> stops;
  final bool stopNames;
  final void Function(Stop)? onStop;
  final List<Vehicle> Function()? vehicles;
  final void Function(BusTrip)? onVehicle;
  final List<Marker> Function()? markers; // everything else
  final Listenable? moving; // vehicles and markers are placed again when this changes

  const CityMap({
    super.key,
    required this.real,
    required this.places,
    this.margin = EdgeInsets.zero,
    this.maxZoom = nearby,
    this.turns = false,
    this.gestures = const MapGestures(),
    this.camera,
    this.onReady,
    this.onMoved,
    this.onTap,
    this.lines = const [],
    this.stops = const [],
    this.stopNames = true,
    this.onStop,
    this.vehicles,
    this.onVehicle,
    this.markers,
    this.moving,
  });

  @override
  Widget build(BuildContext context) {
    if (!real) return _PlainMap(this);
    final visible = TickerMode.valuesOf(context).enabled;
    // These stay the same while the vehicles move, so the map keeps them as they are.
    final still = [
      for (final line in lines) ...[
        _line(line, Colors.white.withValues(alpha: line.color.a), line.width + 3),
        _line(line, line.color, line.width),
      ],
      ..._stopLayers(),
    ];
    final screen = MediaQuery.of(context);
    return MediaQuery(
      // Drawing at most two dots per pixel looks the same on a phone and is much faster.
      data: screen.copyWith(devicePixelRatio: min(2, screen.devicePixelRatio)),
      child: ListenableBuilder(
        listenable: Listenable.merge([if (visible) moving]),
        builder: (context, _) => MapLibreMap(
          paused: !visible, // a map on a hidden tab rests
          options: MapOptions(
            style: const MapStyle.asset('assets/map/style.json'),
            initCamera: _fit(places, margin, maxZoom),
            minZoom: 10,
            maxZoom: 18,
            maxPitch: const PitchLimit.curve(
              lowZoom: 10,
              highZoom: 14.5,
              lowPitch: 30,
              highPitch: _lowTilt,
            ), // flatter from far away
            bearingLimit: turns ? const BearingLimit.free() : const BearingLimit.locked(_turn),
            maxBounds: _city,
            gestures: gestures,
          ),
          onMapCreated: (map) => camera?._map = map,
          onStyleLoaded: (_) => onReady?.call(),
          onClick: (tap) => onTap?.call(LatLng(tap.point.lat, tap.point.lon)),
          onCameraMoveStart: (move) {
            if (move.reason == CameraChangeReason.gesture) onMoved?.call();
          },
          // The map names its pictures after their files.
          resolveStyleImage: (style, name) => style.addImageFromAssets(id: name, asset: 'assets/map/$name.png', pixelRatio: 2),
          layers: [...still, if (vehicles != null) ..._vehicleLayers(vehicles!())],
          children: [
            if (markers != null) WidgetLayer(markers: markers!()),
            Positioned(
              right: 8,
              bottom: max(4, margin.bottom - 24), // just above whatever covers the map
              child: const Text('© OpenStreetMap · Overture Maps', style: TextStyle(fontSize: 9, color: muted)),
            ),
          ],
        ),
      ),
    );
  }

  /// A dot for each stop from far away, a clay bus shelter with its name from close by.
  List<Layer> _stopLayers() {
    final points = [
      for (final s in stops) Feature(geometry: Point(_geo(s.at)), properties: {'name': stopNames ? s.name : ''}),
    ];
    void tapped(LayerFeatureEvent tap) {
      tap.stopPropagation(); // not also a tap on the street below
      onStop?.call(stops.elementAt(tap.index));
    }

    return [
      CircleLayer(
        id: 'stop-dots',
        points: points,
        maxZoom: 14,
        radius: const Expression.literal(3.5),
        color: const Expression.literal(Colors.white),
        strokeWidth: const Expression.literal(2.5),
        strokeColor: const Expression.literal(muted),
        onClick: tapped,
      ),
      MarkerLayer(
        id: 'stop-shelters',
        points: points,
        minZoom: 14,
        icon: const MarkerIcon.named('stop'),
        iconSize: const Expression.literal(0.5),
        iconAnchor: const Expression.literal(IconAnchor.bottom),
        iconAllowOverlap: const Expression.literal(true),
        textField: const Expression.raw(['get', 'name']),
        textFont: const Expression.literal(['NotoBold']),
        textSize: const Expression.literal(12),
        textOffset: const Expression.literal(Offset(0, -3.8)),
        textColor: const Expression.literal(ink),
        textHaloColor: const Expression.literal(Colors.white),
        textHaloWidth: const Expression.literal(2),
        textOptional: const Expression.literal(true),
        onClick: tapped,
      ),
    ];
  }

  /// A clay bus or van on a disc in the colour of its line. They are small when the whole city is on
  /// screen. The map engine draws them, so they move with the streets when the rider drags the map.
  List<Layer> _vehicleLayers(List<Vehicle> vehicles) {
    final points = [
      for (final v in vehicles)
        Feature(
          geometry: Point(_geo(v.at)),
          properties: {
            'picture': '${v.trip.$1.kind}_${v.goesRight ? 'right' : 'left'}',
            'color': '#${(v.trip.$1.paint & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
            'size': v.big ? 1.6 : 1.0,
          },
        ),
    ];
    Expression<num> grows(double far, double near) => Expression.raw([
      'interpolate',
      ['linear'],
      ['zoom'],
      10,
      [
        '*',
        ['get', 'size'],
        far,
      ],
      14,
      [
        '*',
        ['get', 'size'],
        near,
      ],
    ]);
    return [
      CircleLayer(
        id: 'vehicle-discs',
        points: points,
        radius: grows(8, 19),
        color: const Expression.raw([
          'to-color',
          ['get', 'color'],
        ]),
        strokeWidth: const Expression.literal(2.5),
        strokeColor: const Expression.literal(Colors.white),
      ),
      MarkerLayer(
        id: 'vehicles',
        points: points,
        icon: const MarkerIcon.expression(Expression.raw(['get', 'picture'])),
        iconSize: grows(0.18, 0.4),
        iconAllowOverlap: const Expression.literal(true),
        iconIgnorePlacement: const Expression.literal(true),
        onClick: (tap) {
          tap.stopPropagation();
          onVehicle?.call(vehicles[tap.index].trip);
        },
      ),
    ];
  }

  /// Under the buildings, so a tall one hides the street behind it.
  PolylineLayer _line(MapLine line, Color color, double width) => PolylineLayer(
    polylines: [
      Feature(geometry: LineString.from([for (final p in line.points) _geo(p)])),
    ],
    color: Expression.literal(color),
    width: Expression.literal(width),
    dashArray: line.dotted ? const Expression.literal([1, 1]) : null,
    anchor: const LayerAnchor.below('buildings'),
  );
}

/// The same things as simple widgets on a flat background: the map in tests.
class _PlainMap extends StatelessWidget {
  final CityMap map;
  const _PlainMap(this.map);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = map.margin.deflateSize(box.biggest);
      final area = GeoBox.from([for (final p in map.places) _geo(p)]);
      // At least 0.03 degrees, about 3 km, also around a single place.
      double part(double x, double low, double high) => 0.5 + (x - (low + high) / 2) / max(0.03, high - low);
      Offset spot(Geographic p) => Offset(
        map.margin.left + room.width * part(p.lon, area.west, area.east),
        map.margin.top + room.height * (1 - part(p.lat, area.south, area.north)),
      );
      LatLng placeAt(Offset at) => LatLng(
        (area.south + area.north) / 2 + (0.5 - (at.dy - map.margin.top) / room.height) * max(0.03, area.north - area.south),
        (area.west + area.east) / 2 + ((at.dx - map.margin.left) / room.width - 0.5) * max(0.03, area.east - area.west),
      );
      return GestureDetector(
        onTapUp: (tap) => map.onTap?.call(placeAt(tap.localPosition)),
        onPanUpdate: (_) => map.onMoved?.call(),
        child: ColoredBox(
          color: canvas,
          child: ListenableBuilder(
            listenable: Listenable.merge([map.moving]),
            builder: (_, _) => Stack(
              children: [
                for (final m in [
                  for (final s in map.stops)
                    mark(s.at, 40, 40, GestureDetector(onTap: () => map.onStop?.call(s), child: mapDot(Colors.white, ink))),
                  for (final v in map.vehicles?.call() ?? const <Vehicle>[])
                    mark(
                      v.at,
                      40,
                      40,
                      GestureDetector(
                        onTap: () => map.onVehicle?.call(v.trip),
                        child: BusBadge(v.trip.$1),
                      ),
                    ),
                  ...?map.markers?.call(),
                ])
                  Positioned.fromRect(rect: spot(m.point) - m.alignment.alongSize(m.size) & m.size, child: m.child),
              ],
            ),
          ),
        ),
      );
    },
  );
}
