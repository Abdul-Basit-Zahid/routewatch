// Made-up people and bookings, so that a new install is not empty.
// Nobody here is real. Only the two demo accounts can sign in.
import 'accounts.dart';
import 'bookings.dart';
import 'data.dart';
import 'main.dart';
import 'planner.dart';
import 'wallet.dart';

const _riders = ['Ayesha Khan', 'Bilal Ahmed', 'Hina Malik', 'Usman Tariq', 'Sana Iqbal', 'Hamza Yousaf', 'Zainab Noor', 'Omar Farooq'];

/// An empty hash matches no password, so these people cannot sign in.
Account _rider(String name) => Account(name, '${name.toLowerCase().replaceAll(' ', '.')}@sample.demo', Role.rider, '', '');

Account _demo(Role role) => Account(
    'Demo ${role.label}', demoEmails[role]!, role, 'demo', hashPassword(demoPassword, 'demo'),
    homeStop: 'G-9 Markaz',
    commutes: role == Role.rider ? [Commute(stopNamed('COMSATS University')!, 9 * 60), Commute(stopNamed('Blue Area')!, 9 * 60 + 30)] : null);

/// The rows a new database starts with.
Map<String, List<DbRow>> sampleData() {
  final riders = [_demo(Role.rider), for (final name in _riders) _rider(name)];
  final people = [...riders, _demo(Role.staff)];
  final past = _pastBookings(riders);
  return {
    'users': [for (final p in people) p.toRow()],
    'commutes': [for (final p in people) ...p.commuteRows()],
    'bookings': [for (final b in past) b.toRow()],
    'top_ups': [
      for (final rider in riders) ...[
        _topUp('before', rider, past.fold(0, (sum, b) => b.riderEmail == rider.email && b.paid ? sum + b.totalFare : sum)).toRow(),
        _topUp('start', rider, demoMoney).toRow(),
      ],
    ],
    'past_trips': [for (final t in sampleHistory()) t.toRow()],
  };
}

TopUp _topUp(String name, Account rider, int amount) => TopUp('$name-${rider.email}', rider.email, amount, DateTime.now());

/// Five old bookings for each rider. Every fifth one was cancelled.
List<Booking> _pastBookings(List<Account> riders) => [
      for (var i = 0; i < riders.length * 5; i++)
        () {
          final rider = riders[i % riders.length];
          final route = allRoutes[i * 5 % allRoutes.length];
          final from = i % 3, to = route.stops.length - 1;
          final board = 9 * 60 + i * 11 % 600;
          return Booking('RW-${1001 + i}', rider.email, rider.name, route, i, from, to, board,
              board + route.minutesTo(to) - route.minutesTo(from), 1 + i % 3, fareFor(route, from, to),
              day: dayText(DateTime.now().subtract(Duration(days: 5 - i ~/ riders.length))),
              status: i % 5 == 4 ? BookingStatus.cancelled : BookingStatus.completed);
        }(),
    ];

/// Gives the next buses and vans some bookings, so that the demo operator has passengers.
Future<void> startSampleDay(AppModel app) async {
  for (final (i, name) in _riders.indexed) {
    final rider = _rider(name), route = routeNamed(['Blue', 'Van 1', 'Orange'][i % 3]);
    final from = i % 2, to = route.stops.length - 1 - i % 3;
    final bus = app.sim.nextBuses(route, count: 1, stop: from).first;
    await app.bookings.book(rider, TripOption(route, bus, from, to, 0, 0, 0), seats: 1 + i % 3);
  }
}
