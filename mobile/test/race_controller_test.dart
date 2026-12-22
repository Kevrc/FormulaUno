import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/data/lap_store.dart';
import 'package:formula_uno/data/local_database.dart';
import 'package:formula_uno/data/race_api.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/models.dart';
import 'package:formula_uno/logic/race_controller.dart';
import 'package:formula_uno/logic/sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test('recordLap guarda la vuelta del juego como pending en SQLite', () async {
    final db = await openLocalDatabase(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    final store = LapStore(db);
    final controller = RaceController(
      store: store,
      syncService: SyncService(
        store,
        RaceApi(http.Client(), Uri.parse('http://127.0.0.1:9')),
      ),
      clock: () => DateTime.utc(2026, 12, 22, 10),
    );

    await controller.recordLap(
      driver: drivers[4],
      track: tracks[1],
      lapMs: 61234,
    );

    final lap = (await store.pendingLaps()).single;
    expect(
      (lap.driverId, lap.trackId, lap.lapMs, lap.status, lap.recordedAt),
      (
        drivers[4].id,
        tracks[1].id,
        61234,
        SyncStatus.pending,
        '2026-12-22T10:00:00.000Z',
      ),
    );
    expect(controller.pendingCount, 1);
    expect(controller.message, contains('1:01.234'));
    await db.close();
  });
}
