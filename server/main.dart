// Starts the booking server:   dart run server/main.dart
// On this computer it answers on http://127.0.0.1:8090, and phones on a cable reach it after
// "adb reverse tcp:8090 tcp:8090". A hosting service sets PORT, and then it answers the internet:
// the service puts https in front of it.
import 'dart:io';

import 'booking_server.dart';

Future<void> main() async {
  final hosted = int.tryParse(Platform.environment['PORT'] ?? '');
  await BookingServer(file: 'server/bookings.db').listen(hosted ?? 8090, address: hosted == null ? null : InternetAddress.anyIPv4);
  stdout.writeln('RouteWatch booking server is running on port ${hosted ?? 8090}. Press Ctrl+C to stop.');
}
