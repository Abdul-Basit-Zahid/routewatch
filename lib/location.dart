// Follows the phone's GPS and compass heading. Without it the app uses the demo home.
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'main.dart';

const _compass = EventChannel('com.abdulbasit.routewatch/compass');

Future<void> followPhone(AppModel app) async {
  var hasCompass = false;
  _compass.receiveBroadcastStream().listen((radians) {
    hasCompass = true;
    app.turnPhone(radians);
  }, onError: (_) {});

  try {
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return;
    void move(Position p) {
      app.movePhone(LatLng(p.latitude, p.longitude));
      if (!hasCompass && p.speed > 0.5 && p.heading >= 0) {
        app.turnPhone(p.heading * pi / 180);
      }
    }

    final last = await Geolocator.getLastKnownPosition();
    if (last != null) move(last);
    Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 2),
    ).listen(move, onError: (_) {});
  } catch (_) {
    // No location on this device.
  }
}
