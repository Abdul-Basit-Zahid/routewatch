// The app's SQLite database, kept on the phone in routewatch.db.
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'data.dart';

const schema = {
  'users': '''
    email TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('rider', 'staff', 'conductor')),
    salt TEXT NOT NULL,
    hash TEXT NOT NULL,
    homeStop TEXT NOT NULL,
    premium INTEGER NOT NULL DEFAULT 0''',
  'commutes': '''
    email TEXT NOT NULL REFERENCES users (email) ON DELETE CASCADE,
    stop TEXT NOT NULL,
    arriveBy INTEGER,
    latitude REAL,
    longitude REAL''',
  'routes': '''
    name TEXT PRIMARY KEY,
    owner TEXT NOT NULL,
    van INTEGER NOT NULL,
    seats INTEGER NOT NULL CHECK (seats BETWEEN 4 AND 100),
    firstBus INTEGER NOT NULL,
    every INTEGER NOT NULL,
    paint INTEGER NOT NULL,
    closed INTEGER NOT NULL DEFAULT 0,
    stops TEXT NOT NULL,
    legs TEXT NOT NULL,
    roads TEXT NOT NULL''',
  'vehicles': '''
    owner TEXT PRIMARY KEY,
    route TEXT NOT NULL,
    plate TEXT NOT NULL,
    seats INTEGER NOT NULL CHECK (seats BETWEEN 4 AND 100)''',
  'bookings': '''
    id TEXT PRIMARY KEY,
    riderEmail TEXT NOT NULL,
    riderName TEXT NOT NULL,
    routeName TEXT NOT NULL,
    back INTEGER NOT NULL,
    bus INTEGER NOT NULL,
    fromStop INTEGER NOT NULL,
    toStop INTEGER NOT NULL,
    boardTime INTEGER NOT NULL,
    arriveTime INTEGER NOT NULL,
    seats INTEGER NOT NULL CHECK (seats BETWEEN 1 AND 6),
    farePerSeat INTEGER NOT NULL,
    day TEXT NOT NULL,
    trip TEXT NOT NULL,
    status TEXT NOT NULL''',
  'top_ups': '''
    id TEXT PRIMARY KEY,
    email TEXT NOT NULL,
    amount INTEGER NOT NULL,
    at TEXT NOT NULL,
    status TEXT NOT NULL''',
  'past_trips': '''
    route TEXT NOT NULL,
    hour INTEGER NOT NULL,
    delay INTEGER NOT NULL,
    rain INTEGER NOT NULL''',
  'settings': '''
    name TEXT PRIMARY KEY,
    value TEXT NOT NULL''',
};

class AppDatabase {
  final Database _sql;
  final Map<String, List<DbRow>> _loaded;
  AppDatabase._(this._sql, this._loaded);

  /// Opens the database. The first time, it makes the tables and fills them with [sample].
  static Future<AppDatabase> open({String? path, Map<String, List<DbRow>> Function()? sample}) async {
    final file = path ?? join(await getDatabasesPath(), 'routewatch.db');
    try {
      return await _open(file, sample);
    } on DatabaseException {
      // Damaged file: start again rather than never opening.
      await deleteDatabase(file);
      return _open(file, sample);
    }
  }

  static Future<AppDatabase> _open(String file, Map<String, List<DbRow>> Function()? sample) async {
    final sql = await openDatabase(
      file,
      version: 7,
      // Switched on only after an update, which makes the users table again.
      onOpen: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        for (final MapEntry(key: table, value: columns) in schema.entries) {
          await db.execute('CREATE TABLE $table ($columns)');
        }
        if (sample != null) await _write(db, sample());
      },
      onUpgrade: (db, from, _) => _upgrade(db, from, sample?.call()),
    );
    return AppDatabase._(sql, {for (final table in schema.keys) table: await sql.query(table, orderBy: 'rowid')});
  }

  /// Accounts and bookings already on the phone stay as they are.
  static Future<void> _upgrade(Database db, int from, Map<String, List<DbRow>>? sample) async {
    final batch = db.batch();
    void add(String table, [bool Function(DbRow)? which]) {
      for (final row in sample?[table]?.where(which ?? (_) => true) ?? const <DbRow>[]) {
        batch.insert(table, row, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }

    if (from < 2 && sample != null) {
      batch.delete('past_trips'); // version 2 added the vans
      ['users', 'past_trips'].forEach(add);
    }
    // Version 4 lets a commute go to any place.
    if (from < 4) {
      for (final column in ['latitude', 'longitude']) {
        batch.execute('ALTER TABLE commutes ADD COLUMN $column REAL');
      }
    }
    // Version 3 added wallets. Older rides were paid in cash, so that money counts as added and spent.
    if (from < 3) {
      batch
        ..execute('CREATE TABLE top_ups (${schema['top_ups']})')
        ..execute(
          "INSERT INTO top_ups SELECT 'before-' || riderEmail, riderEmail, SUM(seats * farePerSeat), "
          "datetime('now'), 'paid' FROM bookings WHERE status != 'cancelled' GROUP BY riderEmail",
        );
      add('top_ups', (row) => '${row['id']}'.startsWith('start-'));
    }
    // Version 5 has one operator instead of drivers and conductors, and operators make routes.
    if (from < 5) {
      for (final job in ['driver', 'conductor']) {
        batch
          ..delete('users', where: "role = ? AND email LIKE '%.demo'", whereArgs: [job]) // made-up people
          ..update('users', {'role': 'staff'}, where: 'role = ?', whereArgs: [job]);
      }
      for (final table in ['votes', 'crowd_reports', 'buses']) {
        batch.execute('DROP TABLE IF EXISTS $table');
      }
      batch.execute('CREATE TABLE routes (${schema['routes']})');
    }
    // Version 6 knows the day of a booking, and how each payment went.
    if (from < 6) {
      batch
        ..execute("ALTER TABLE bookings ADD COLUMN day TEXT NOT NULL DEFAULT ''")
        ..execute("ALTER TABLE bookings ADD COLUMN trip TEXT NOT NULL DEFAULT ''")
        ..execute('UPDATE bookings SET trip = id');
      if (from >= 3) batch.execute("ALTER TABLE top_ups ADD COLUMN status TEXT NOT NULL DEFAULT 'paid'");
    }
    // Version 7 has conductors and their vehicles. The users table is made again to allow the new role.
    batch
      ..execute('CREATE TABLE vehicles (${schema['vehicles']})')
      ..execute('CREATE TABLE new_users (${schema['users']})')
      ..execute('INSERT INTO new_users SELECT email, name, role, salt, hash, homeStop, premium FROM users')
      ..execute('DROP TABLE users')
      ..execute('ALTER TABLE new_users RENAME TO users');
    await batch.commit(noResult: true);
  }

  /// The rows that were in [table] when the app opened.
  List<DbRow> loaded(String table) => _loaded[table]!;

  /// Replaces everything in these tables. Either all of it is saved or none of it.
  Future<void> save(Map<String, List<DbRow>> tables) => _sql.transaction((t) => _write(t, tables));

  static Future<void> _write(DatabaseExecutor db, Map<String, List<DbRow>> tables) async {
    final batch = db.batch();
    for (final MapEntry(key: table, value: rows) in tables.entries) {
      batch.delete(table);
      for (final row in rows) {
        batch.insert(table, row);
      }
    }
    await batch.commit(noResult: true);
  }

  Future<void> close() => _sql.close();
}
