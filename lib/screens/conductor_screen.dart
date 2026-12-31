// What a conductor sees: their own bus or van, and which of its seats are taken.
import 'package:flutter/material.dart';

import '../bookings.dart';
import '../data.dart';
import '../main.dart';
import '../route_book.dart';
import '../theme.dart';
import 'bus_badge.dart';

class ConductorScreen extends StatefulWidget {
  final AppModel app;
  const ConductorScreen(this.app, {super.key});

  @override
  State<ConductorScreen> createState() => _ConductorScreenState();
}

class _ConductorScreenState extends State<ConductorScreen> {
  final form = GlobalKey<FormState>();
  final plate = TextEditingController(), seats = TextEditingController();
  String? line; // chosen in the form
  bool changing = false; // the form is open although a vehicle is registered
  bool back = false; // driving the line the other way
  int? picked; // the departure looked at, if not the current one

  AppModel get app => widget.app;
  String get me => app.accounts.current?.email ?? '';

  @override
  void dispose() {
    plate.dispose();
    seats.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([app.routeBook, app.bookings, app.sim, app.accounts]),
        builder: (context, _) {
          final vehicle = app.routeBook.vehicles[me];
          final route = allRoutes.where((r) => r.name == vehicle?['route'] && r.back == back).firstOrNull;
          if (vehicle == null || route == null || changing) return _form();
          return Scaffold(
            appBar: AppBar(title: Text('Seats  ·  ${clock(app.sim.now)}')),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                child: ListTile(
                  leading: SizedBox(width: 40, height: 40, child: BusBadge(route)),
                  title: Text('${vehicle['plate']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text('${route.label} · to ${route.stops.last.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    tooltip: 'Other direction',
                    icon: const Icon(Icons.swap_horiz, color: ink),
                    onPressed: () => setState(() {
                      back = !back;
                      picked = null;
                    }),
                  ),
                ),
              ),
              _departure(route),
              TextButton(onPressed: () => _change(vehicle), child: const Text('Change vehicle')),
            ]),
          );
        },
      );

  void _change(Map<String, dynamic> vehicle) => setState(() {
        line = vehicle['route'];
        plate.text = vehicle['plate'];
        seats.text = '${vehicle['seats']}';
        changing = true;
      });

  /// One departure: when it leaves, how many seats are taken, and the seats themselves.
  Widget _departure(BusRoute r) {
    // Those that have not reached the end of the line yet, the next one first.
    final coming = app.sim.nextBuses(r, count: 200, stop: r.stops.length - 1);
    if (coming.isEmpty) return const Padding(padding: EdgeInsets.all(24), child: Text('No more trips today.'));
    // By default the first with a booking, or else the next to leave.
    final bus = coming.contains(picked)
        ? picked!
        : coming.where((b) => app.bookings.reservedSeats(r, b) > 0).firstOrNull ??
            app.sim.nextBuses(r, count: 1, stop: 0).firstOrNull ??
            coming.first;
    final at = coming.indexOf(bus), leaves = app.sim.arrival(r, bus, 0);
    final booked = app.bookings.forBus(r, bus);
    final taken = app.bookings.reservedSeats(r, bus);
    final cash = booked.where((b) => b.cash).fold(0, (sum, b) => sum + b.seats);
    final onBoard = booked.where((b) => !b.cash && b.status == BookingStatus.boarded).fold(0, (sum, b) => sum + b.seats);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
        child: Column(children: [
          Row(children: [
            IconButton(
                tooltip: 'Earlier trip',
                icon: const Icon(Icons.chevron_left),
                onPressed: at == 0 ? null : () => setState(() => picked = coming[at - 1])),
            Expanded(
              child: Text('${leaves <= app.sim.now ? 'Left' : 'Leaves'} ${r.stops.first.name} at ${clock(leaves)}',
                  textAlign: TextAlign.center, style: const TextStyle(color: muted)),
            ),
            IconButton(
                tooltip: 'Later trip',
                icon: const Icon(Icons.chevron_right),
                onPressed: at == coming.length - 1 ? null : () => setState(() => picked = coming[at + 1])),
          ]),
          Text('$taken of ${r.seats} booked', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
          Text('${app.bookings.remainingSeats(r, bus)} free · $onBoard on board · $cash cash', style: const TextStyle(color: muted)),
          const SizedBox(height: 16),
          _seats(r, bus, onBoard, taken - cash, taken),
          const SizedBox(height: 12),
          Wrap(spacing: 16, children: [
            _key(good, 'On board'),
            _key(yellow, 'Booked'),
            _key(ink, 'Cash'),
            _key(Colors.white, 'Free'),
          ]),
          const SizedBox(height: 8),
          const Text('Tap a free seat for a cash passenger.', style: TextStyle(fontSize: 12, color: muted)),
        ]),
      ),
    );
  }

  /// Rows as in the vehicle: two and two in a bus, two and one in a van. Seats are filled from the front:
  /// those on board, then those booked in the app, then the cash passengers.
  Widget _seats(BusRoute r, int bus, int onBoard, int booked, int taken) {
    final across = r.van ? 3 : 4;
    Widget seat(int i) {
      final (color, icon) = i < onBoard
          ? (good, Colors.white)
          : i < booked
              ? (yellow, ink)
              : i < taken
                  ? (ink, Colors.white)
                  : (Colors.white, Colors.black26);
      return GestureDetector(
        onTap: i < booked
            ? null
            : () => i < taken ? app.bookings.removeCash(r, bus) : app.bookings.addCash(r, bus),
        child: Container(
          width: 44,
          height: 44,
          margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: i < taken ? Colors.transparent : const Color(0xFFD5D5D5)),
          ),
          child: Icon(Icons.event_seat, color: icon),
        ),
      );
    }

    return Column(children: [
      for (var row = 0; row < r.seats; row += across)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = row; i < row + across; i++) ...[
            if (i - row == 2) const SizedBox(width: 24), // the aisle
            i < r.seats ? seat(i) : const SizedBox(width: 52),
          ],
        ]),
    ]);
  }

  Widget _key(Color color, String words) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: const Color(0xFFD5D5D5)))),
        const SizedBox(width: 6),
        Text(words, style: const TextStyle(fontSize: 12, color: muted)),
      ]);

  /// Which vehicle this is, on which line, and how many seats it has.
  Widget _form() => Scaffold(
        appBar: AppBar(title: const Text('Your vehicle')),
        body: Form(
          key: form,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            TextFormField(
              controller: plate,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Number plate'),
              validator: (v) => RouteBook.checkPlate(v ?? ''),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: routes.any((r) => r.name == line) ? line : null,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Line'),
              items: [for (final r in routes) DropdownMenuItem(value: r.name, child: Text(r.label))],
              onChanged: (name) => setState(() {
                line = name;
                seats.text = '${routes.firstWhere((r) => r.name == name).ownSeats}';
              }),
              validator: (v) => v == null ? 'Choose the line' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: seats,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Seats'),
              validator: (v) => RouteBook.checkSeats(v ?? ''),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _register, child: const Text('Register')),
            if (changing) TextButton(onPressed: () => setState(() => changing = false), child: const Text('Cancel')),
          ]),
        ),
      );

  Future<void> _register() async {
    if (!form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    changing = false;
    picked = null;
    back = false;
    await app.routeBook.register(me, line!, plate.text, int.parse(seats.text.trim()));
  }
}
