import 'package:sqflite/sqflite.dart';

const _schemaVersion = 1;

/// Abre (o crea) la base SQLite local. Recibe la fábrica para que las pruebas usen
/// SQLite en memoria (sqflite_common_ffi) con el mismo esquema que el teléfono.
Future<Database> openLocalDatabase(DatabaseFactory factory, String path) {
  return factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: _schemaVersion,
      onCreate: _createSchema,
    ),
  );
}

Future<void> _createSchema(Database db, int version) async {
  final batch = db.batch()
    ..execute('''
      CREATE TABLE laps (
        id            TEXT PRIMARY KEY,
        driver_id     TEXT NOT NULL,
        track_id      TEXT NOT NULL,
        lap_ms        INTEGER NOT NULL,
        recorded_at   TEXT NOT NULL,
        sync_status   TEXT NOT NULL DEFAULT 'pending'
                      CHECK (sync_status IN ('pending', 'synced', 'rejected')),
        reject_reason TEXT
      )''')
    ..execute('CREATE INDEX laps_status ON laps (sync_status)')
    // Última clasificación descargada de cada circuito.
    ..execute('''
      CREATE TABLE leaderboard_entries (
        track_id    TEXT NOT NULL,
        position    INTEGER NOT NULL,
        driver_id   TEXT NOT NULL,
        best_lap_ms INTEGER NOT NULL,
        points      INTEGER NOT NULL,
        PRIMARY KEY (track_id, driver_id)
      )''')
    // server_time = cursor para el próximo updated_after; synced_at = hora local del último sync.
    ..execute('''
      CREATE TABLE track_sync (
        track_id    TEXT PRIMARY KEY,
        server_time TEXT NOT NULL,
        synced_at   TEXT NOT NULL
      )''');
  await batch.commit(noResult: true);
}
