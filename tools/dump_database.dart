// Writes the sample database to docs/database/, as a .db file and as readable SQL.
//
//   flutter test tools/dump_database.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:routewatch/database.dart';
import 'package:routewatch/sample_data.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String sqlValue(Object? value) => switch (value) {
  null => 'NULL',
  num() => '$value',
  _ => "'${'$value'.replaceAll("'", "''")}'",
};

void main() {
  test('dump the sample database', () async {
    databaseFactory = databaseFactoryFfiNoIsolate;
    final folder = Directory('docs/database')..createSync(recursive: true);
    final file = File('${folder.absolute.path}/routewatch_sample.db');
    if (file.existsSync()) file.deleteSync();
    final db = await AppDatabase.open(path: file.path, sample: sampleData);

    final sql = StringBuffer('-- RouteWatch sample database. Everyone in it is made up.\n');
    for (final MapEntry(key: table, value: columns) in schema.entries) {
      sql.writeln('\nCREATE TABLE $table ($columns);');
    }
    for (final table in schema.keys) {
      final rows = db.loaded(table);
      sql.writeln('\n-- $table: ${rows.length} rows');
      for (final row in rows) {
        sql.writeln('INSERT INTO $table (${row.keys.join(', ')}) VALUES (${row.values.map(sqlValue).join(', ')});');
      }
    }
    File('${folder.path}/routewatch_sample.sql').writeAsStringSync('$sql');
    await db.close();
  });
}
