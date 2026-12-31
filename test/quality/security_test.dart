// Security: passwords, sign-in, roles, what is stored, and what may leave the phone.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/accounts.dart';
import 'package:routewatch/data.dart';
import 'package:routewatch/polar.dart';
import 'package:routewatch/planner.dart';
import 'package:routewatch/sample_data.dart';
import '../helpers.dart';

void main() {
  const email = 'sana@example.com', password = 'secret123';

  test('the database file never holds the password', () async {
    final file = newDatabaseFile();
    final db = await openTestDatabase(file);
    await Accounts(db).register('Sana', email, password);
    await db.close();
    expect(String.fromCharCodes(File(file).readAsBytesSync()), isNot(contains(password)));
  });

  test('equal passwords are stored differently', () async {
    final db = await openTestDatabase(newDatabaseFile());
    final accounts = Accounts(db);
    await accounts.register('Sana', email, password);
    final first = accounts.current!;
    await accounts.register('Ali', 'ali@example.com', password);
    expect(accounts.current!.salt, isNot(first.salt));
    expect(accounts.current!.hash, isNot(first.hash));
  });

  test('guessing a password is stopped after five tries', () async {
    final accounts = Accounts();
    await accounts.register('Sana', email, password);
    await accounts.signOut();
    for (var i = 0; i < Accounts.maxTries; i++) {
      expect(await accounts.signIn(email, 'guess$i'), 'Wrong email or password');
    }
    expect(await accounts.signIn(email, password), startsWith('Too many wrong tries')); // even the right one
    expect(accounts.current, isNull);
  });

  test('the error does not reveal which emails are registered', () async {
    final accounts = Accounts();
    await accounts.register('Sana', email, password);
    expect(await accounts.signIn(email, 'wrong'), await accounts.signIn('nobody@example.com', 'wrong'));
  });

  test('an operator sees only the passengers of their own routes', () async {
    final app = newApp(role: Role.rider);
    await app.bookings.book(app.accounts.current!, findOptions(app.sim, 'COMSATS University').first);
    expect(app.bookings.forOperator(demoOperator), hasLength(1));
    expect(app.bookings.forOperator('other@company.com'), isEmpty);
  });

  test('text that looks like SQL is stored as plain text', () async {
    final file = newDatabaseFile();
    const name = "Robert'); DROP TABLE users;--";
    await Accounts(await openTestDatabase(file)).register(name, email, password);
    expect(Accounts(await openTestDatabase(file)).current!.name, name);
  });

  test('sample people cannot be signed in to', () async {
    final accounts = Accounts(await openTestDatabase(newDatabaseFile(), sample: true));
    for (final guess in ['', 'demo1234', 'password1']) {
      expect(await accounts.signIn('ayesha.khan@sample.demo', guess), isNotNull);
    }
  });

  test('deleting an account removes everything about it', () async {
    final file = newDatabaseFile();
    final app = newApp(db: await openTestDatabase(file, sample: true));
    await app.useDemo(Role.rider);
    final me = app.accounts.current!;
    final trip = findOptions(app.sim, 'COMSATS University').first;
    await app.bookings.book(me, trip);
    await app.deleteAccount();

    final db = await openTestDatabase(file);
    expect(db.loaded('users').where((u) => u['email'] == me.email), isEmpty);
    expect(db.loaded('commutes'), isEmpty);
    expect(db.loaded('bookings').where((b) => b['riderEmail'] == me.email), isEmpty);
    expect(db.loaded('top_ups').where((t) => t['email'] == me.email), isEmpty);
  });

  test('a rider cannot take more than six seats, or book twice', () async {
    final app = newApp(role: Role.rider);
    final trip = findOptions(app.sim, 'COMSATS University').first;
    expect((await app.bookings.book(app.accounts.current!, trip, seats: maxSeats + 1)).error, contains('Choose between'));
    expect((await app.bookings.book(app.accounts.current!, trip, seats: maxSeats)).error, isNull);
    expect((await app.bookings.book(app.accounts.current!, trip)).error, oneTripOnly);
  });

  test('no real money can move, and a made-up payment number never reaches Polar', () async {
    expect(const Polar(wallet: 'https://buy.polar.sh/abc').takesMoney, isFalse);
    expect(await FakePolar(status: 'succeeded').polar.find('../../orders'), isNull);
    expect(await FakePolar(status: 'succeeded').polar.find('polar_c_1/../2'), isNull);
  });

  test('Android: no backup of app data, and plain http only to the phone itself', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final network = File('android/app/src/main/res/xml/network_security_config.xml').readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(RegExp('uses-permission').allMatches(manifest), hasLength(3)); // internet and location only
    expect(RegExp(r'<domain [^>]*>([^<]*)<').allMatches(network).map((m) => m[1]), ['127.0.0.1']);
  });

  test('sample data has no real looking email addresses', () {
    for (final user in sampleData()['users']!) {
      expect(user['email'], endsWith('.demo'));
    }
  });
}
