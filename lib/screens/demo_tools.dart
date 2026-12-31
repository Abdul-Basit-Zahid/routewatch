import 'package:flutter/material.dart';
import '../data.dart';
import '../main.dart';
import '../widgets.dart';

/// For showing the app in class: a late bus, a stopped line and rain, without waiting for them.
/// A real service would not have this page.
class DemoTools extends StatelessWidget {
  final AppModel app;
  const DemoTools(this.app, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([app.sim, app.trip, app.online, app.demoHome]),
        builder: (context, _) => Scaffold(
          appBar: AppBar(title: const Text('Demo tools')),
          body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
            Section('Try a problem', children: [
              Wrap(spacing: 12, runSpacing: 12, children: [
                // The rider's own line if they are on a trip, so the class sees it plan again.
                FilledButton.tonal(
                    onPressed: () => app.sim.delay(_line(0), 16, fromBus: app.trip.option?.bus),
                    child: Text('Delay ${_line(0).label}')),
                FilledButton.tonal(
                    onPressed: () => app.sim.breakDown(_line(2)), child: Text('Stop ${_line(2).label}')),
              ]),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Raining'),
                  value: app.sim.raining,
                  onChanged: app.sim.setRain),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Start in G-9, not at my location'),
                  value: app.demoHome.value,
                  onChanged: app.useDemoHome),
            ]),
            Section('Booking server', children: [
              Text(app.online.connected
                  ? 'Connected. Other phones see the same bookings and routes.'
                  : app.online.problem ?? 'Not connected. Everything stays on this phone.'),
            ]),
          ])),
        ),
      );

  BusRoute _line(int other) => app.trip.option?.route ?? routes[other];
}
