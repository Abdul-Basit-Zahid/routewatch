// User accounts and saved commutes, kept in the phone's database.
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'data.dart';
import 'database.dart';

enum Role {
  rider('Rider'),
  staff('Operator'), // runs routes with buses or vans
  conductor('Conductor'); // rides along in one bus or van and counts its seats

  final String label;
  const Role(this.label);
}

/// Ready-made accounts for showing the app. They hold no real data.
const demoEmails = {
  Role.rider: 'rider@routewatch.demo',
  Role.staff: demoOperator,
  Role.conductor: 'conductor@routewatch.demo',
};
const demoPassword = 'demo1234';

/// A trip the rider makes often.
class Commute {
  final Place place; // a stop, or any other spot
  final int? arriveBy; // minutes since midnight
  const Commute(this.place, [this.arriveBy]);

  @override
  String toString() => arriveBy == null ? place.name : '${place.name} by ${clock(arriveBy!)}';
}

class Account {
  final String name, email, salt, hash;
  final Role role;
  String homeStop; // empty until the rider chooses one
  bool premium; // bought through Polar
  final List<Commute> commutes;

  Account(this.name, this.email, this.role, this.salt, this.hash,
      {this.homeStop = '', this.premium = false, List<Commute>? commutes})
      : commutes = commutes ?? [];

  DbRow toRow() => {
        'email': email,
        'name': name,
        'role': role.name,
        'salt': salt,
        'hash': hash,
        'homeStop': homeStop,
        'premium': premium ? 1 : 0,
      };

  List<DbRow> commuteRows() => [
        for (final c in commutes) {
            'email': email,
            'stop': c.place.name,
            'arriveBy': c.arriveBy,
            // Only a spot needs its position: the stops are known.
            'latitude': c.place is Spot ? c.place.at.latitude : null,
            'longitude': c.place is Spot ? c.place.at.longitude : null,
          },
      ];

  factory Account.fromRow(Map<String, dynamic> r) => Account(
      r['name'], r['email'], Role.values.byName(r['role']), r['salt'], r['hash'],
      homeStop: r['homeStop'], premium: r['premium'] == 1);
}

/// The password itself is never stored, only this scrambled form of it. The salt
/// makes equal passwords look different, and repeating makes guessing slow.
String hashPassword(String password, String salt) {
  List<int> bytes = utf8.encode('$salt$password');
  for (var i = 0; i < 10000; i++) {
    bytes = sha256.convert(bytes).bytes;
  }
  return base64Encode(bytes);
}

class Accounts extends ChangeNotifier {
  static const maxTries = 5, lockTime = Duration(seconds: 30);
  final AppDatabase? db; // null in tests: nothing is kept
  final _users = <String, Account>{};
  final _wrongTries = <String, int>{}; // email -> wrong passwords in a row
  final _lockedUntil = <String, DateTime>{};
  Account? current;

  Accounts([this.db]) {
    if (db == null) return;
    for (final row in db!.loaded('users')) {
      final user = Account.fromRow(row);
      _users[user.email] = user;
    }
    for (final row in db!.loaded('commutes')) {
      final name = row['stop'] as String;
      final place = row['latitude'] == null
          ? allStops.where((s) => s.name == name).firstOrNull
          : Spot(name, LatLng(row['latitude'] as double, row['longitude'] as double));
      if (place != null) _users[row['email']]?.commutes.add(Commute(place, row['arriveBy'] as int?));
    }
    current = _users[db!.loaded('settings').where((s) => s['name'] == 'signedIn').firstOrNull?['value']];
  }

  int get count => _users.length;

  static String? checkName(String value) => value.trim().length < 2 ? 'Enter your name' : null;

  static String? checkEmail(String value) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]{2,}$').hasMatch(value.trim()) ? null : 'Enter a valid email address';

  static String? checkPassword(String value) =>
      value.length >= 8 && value.contains(RegExp('[A-Za-z]')) && value.contains(RegExp(r'\d'))
          ? null
          : 'Use 8 or more characters, with a letter and a number';

  /// Returns what went wrong, or null after signing the new user in.
  Future<String?> register(String name, String email, String password,
      {Role role = Role.rider}) async {
    final problem = checkName(name) ?? checkEmail(email) ?? checkPassword(password);
    if (problem != null) return problem;
    final key = email.trim().toLowerCase();
    if (_users.containsKey(key)) return 'An account with this email already exists';
    final random = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => random.nextInt(256)));
    _users[key] = current = Account(name.trim(), key, role, salt, hashPassword(password, salt));
    await _save();
    return null;
  }

  Future<String?> signIn(String email, String password) async {
    final key = email.trim().toLowerCase();
    if (_lockedUntil[key]?.isAfter(DateTime.now()) ?? false) return 'Too many wrong tries. Wait 30 seconds.';
    final user = _users[key];
    // One message for both, so nobody can find out which emails are registered.
    if (user == null || user.hash != hashPassword(password, user.salt)) {
      final tries = _wrongTries[key] = (_wrongTries[key] ?? 0) + 1;
      if (tries >= maxTries) {
        _wrongTries.remove(key);
        _lockedUntil[key] = DateTime.now().add(lockTime);
      }
      return 'Wrong email or password';
    }
    _wrongTries.remove(key);
    current = user;
    await _save();
    return null;
  }

  /// Signs in to a demo account, creating it the first time.
  Future<void> useDemo(Role role) async {
    final email = demoEmails[role]!;
    if (await signIn(email, demoPassword) == null) return;
    await register('Demo ${role.label}', email, demoPassword, role: role);
  }

  Future<void> signOut() async {
    current = null;
    await _save();
  }

  Future<void> deleteAccount() async {
    _users.remove(current?.email);
    await signOut();
  }

  /// Changes something about the signed-in user and saves it.
  Future<void> update(void Function(Account user) change) async {
    final user = current;
    if (user == null) return;
    change(user);
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    await db?.save({
      'users': [for (final u in _users.values) u.toRow()],
      'commutes': [for (final u in _users.values) ...u.commuteRows()],
      'settings': [
        if (current case final user?) {'name': 'signedIn', 'value': user.email},
      ],
    });
  }
}
