import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../data.dart';
import '../main.dart';
import '../places.dart';
import '../planner.dart';
import '../theme.dart';
import '../widgets.dart';

/// What the rider can do with the place they tapped on the map.
Future<void> showPlaceSheet(BuildContext context, AppModel app, LatLng at, {required void Function(Place) onGo}) {
  final found = app.mapTiles ? spotAt(at) : Future.value(Spot('Near ${closestStop(at).name}', at));
  return showSheet<void>(context, (sheet) {
    void close(VoidCallback then) {
      Navigator.pop(sheet);
      then();
    }

    return FutureBuilder(
      future: found,
      builder: (_, answer) {
        final spot = answer.data;
        final place = spot ?? Spot('', at);
        final stop = place.nearest;
        final minutes = place.minutesTo(stop);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                spot?.name ?? 'Finding the name…',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text('Closest stop: ${stop.name}, $minutes min on foot', style: const TextStyle(color: muted)),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: spot == null ? null : () => close(() => onGo(spot)),
                child: const Text('Go here'),
              ),
              TextButton(
                onPressed: spot == null ? null : () => close(() => app.startAt(spot)),
                child: const Text('Start from here'),
              ),
            ],
          ),
        );
      },
    );
  });
}
