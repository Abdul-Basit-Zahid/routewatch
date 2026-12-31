// What the tests share: a pretend AI model, a phone-sized screen and a throwaway database.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/agent.dart';
import 'package:routewatch/database.dart';
import 'package:routewatch/main.dart';
import 'package:routewatch/places.dart';
import 'package:routewatch/polar.dart';
import 'package:routewatch/sample_data.dart';
import 'package:routewatch/wallet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Somebody already signed in, so screen tests start on the map.
Accounts signedIn({Role role = Role.rider}) =>
    Accounts()..current = Account('Test User', 'test@routewatch.demo', role, '', '', homeStop: 'G-9 Markaz');

/// The places of the city, as the app loads them when it starts.
void useCityPlaces() => loadPlaces(File('assets/places.json').readAsStringSync());

/// A pretend model for tests: it always gives the same answers, instantly.
/// With no replies it behaves like a model that is switched off.
class FakeLlm implements Llm {
  final List<Map<String, dynamic>> replies;
  int calls = 0;
  FakeLlm([this.replies = const []]);

  @override
  Future<Map<String, dynamic>> next(List<Map<String, String>> messages, List<String> tools) async {
    if (replies.isEmpty) throw Exception('model is off');
    return replies[calls++ % replies.length];
  }
}

/// A model that looks for routes and then picks [bus].
FakeLlm picks(String bus) => FakeLlm([
      {'tool': 'findRoutes', 'args': {'destination': 'COMSATS University'}},
      {'tool': 'finish', 'args': {'bus': bus}},
    ]);

/// A new app with nobody signed in, no map pictures and no AI model.
AppModel newApp({Role? role, AppDatabase? db}) {
  final app = AppModel(llm: FakeLlm(), mapTiles: false, db: db, accounts: role == null ? null : signedIn(role: role));
  giveMoney(app.bookings.wallet, 'test@routewatch.demo');
  return app;
}

/// Money to book seats with.
void giveMoney(Wallet wallet, String email, [int amount = 9000]) {
  if (wallet.of(email).isEmpty) wallet.all.add(TopUp('test-$email', email, amount, DateTime(2026)));
}

/// A pretend Polar. The test decides how the payment is going.
class FakePolar {
  String status;
  int rupees;
  FakePolar({this.status = 'open', this.rupees = 500});

  late final polar = Polar(
    wallet: 'https://sandbox-api.polar.sh/wallet',
    premium: 'https://sandbox-api.polar.sh/premium',
    client: MockClient((_) async =>
        http.Response(jsonEncode({'currency': 'pkr', 'amount': rupees * 100, 'status': status}), 200)),
  );
}

/// Shows the app on a screen the size of a usual phone.
Future<void> showApp(WidgetTester tester, AppModel app) async {
  usePhone(tester);
  await tester.pumpWidget(RouteWatchApp(app));
  await tester.pumpAndSettle();
}

void usePhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
}

/// Scrolls to something, taps it and waits for the screen to settle.
Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

/// Opens a real SQLite file that is thrown away after the test.
/// Opening the same [file] again is like restarting the app.
Future<AppDatabase> openTestDatabase(String file, {bool sample = false}) async {
  databaseFactory = databaseFactoryFfiNoIsolate;
  final db = await AppDatabase.open(path: file, sample: sample ? sampleData : null);
  addTearDown(db.close);
  return db;
}

String newDatabaseFile() {
  final folder = Directory.systemTemp.createTempSync('routewatch');
  addTearDown(() => folder.deleteSync(recursive: true));
  return '${folder.path}/test.db';
}
