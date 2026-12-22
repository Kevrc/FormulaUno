import 'package:sqflite/sqflite.dart';

import 'package:formula_uno/domain/models.dart';

/// Único sitio de la app que escribe SQL. La UI y la lógica solo ven tipos del dominio.
class LapStore {
  LapStore(this._db);

  final Database _db;

  Future<void> insertLap(LocalLap lap) => _db.insert('laps', {
    ...lap.toJson(),
    'sync_status': lap.status.name,
    'reject_reason': lap.rejectReason,
  });

  Future<List<LocalLap>> pendingLaps() async => _toLaps(
    await _db.query('laps', where: 'sync_status = ?', whereArgs: ['pending']),
  );

  Future<List<LocalLap>> lapsForTrack(String trackId) async => _toLaps(
    await _db.query(
      'laps',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'recorded_at DESC',
    ),
  );

  Future<int> pendingCount() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery(
          "SELECT COUNT(*) FROM laps WHERE sync_status = 'pending'",
        ),
      ) ??
      0;

  /// accepted y duplicate → synced (el servidor ya la tiene); rejected → rejected con motivo.
  /// En una transacción: o se marca todo el lote o nada.
  Future<void> applyResults(List<BatchResult> results) {
    return _db.transaction((txn) async {
      for (final result in results) {
        final rejected = result.status == 'rejected';
        await txn.update(
          'laps',
          {
            'sync_status': rejected
                ? SyncStatus.rejected.name
                : SyncStatus.synced.name,
            'reject_reason': rejected ? result.reason : null,
          },
          where: 'id = ? AND sync_status = ?',
          whereArgs: [result.id, SyncStatus.pending.name],
        );
      }
    });
  }

  Future<String?> serverTime(String trackId) async {
    final rows = await _db.query(
      'track_sync',
      where: 'track_id = ?',
      whereArgs: [trackId],
    );
    return rows.isEmpty ? null : rows.first['server_time'] as String;
  }

  Future<DateTime?> lastSyncAt() async {
    final rows = await _db.rawQuery(
      'SELECT MAX(synced_at) AS last FROM track_sync',
    );
    final last = rows.first['last'] as String?;
    return last == null ? null : DateTime.parse(last);
  }

  /// Guarda la clasificación y su server_time en UNA transacción: si la app muere a
  /// medias, nunca queda una tabla nueva con un cursor viejo (o al revés).
  Future<void> saveLeaderboard(RemoteLeaderboard board, DateTime syncedAt) {
    return _db.transaction((txn) async {
      if (board.changed) {
        await txn.delete(
          'leaderboard_entries',
          where: 'track_id = ?',
          whereArgs: [board.trackId],
        );
        for (final entry in board.entries) {
          await txn.insert('leaderboard_entries', {
            'track_id': board.trackId,
            'position': entry.position,
            'driver_id': entry.driverId,
            'best_lap_ms': entry.bestLapMs,
            'points': entry.points,
          });
        }
      }
      await txn.insert('track_sync', {
        'track_id': board.trackId,
        'server_time': board.serverTime,
        'synced_at': syncedAt.toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<List<BoardEntry>> cachedLeaderboard(String trackId) async {
    final rows = await _db.query(
      'leaderboard_entries',
      where: 'track_id = ?',
      whereArgs: [trackId],
      orderBy: 'position',
    );
    return [
      for (final row in rows)
        BoardEntry(
          position: row['position'] as int,
          driverId: row['driver_id'] as String,
          bestLapMs: row['best_lap_ms'] as int,
          points: row['points'] as int,
        ),
    ];
  }

  List<LocalLap> _toLaps(List<Map<String, Object?>> rows) => [
    for (final row in rows)
      LocalLap(
        id: row['id'] as String,
        driverId: row['driver_id'] as String,
        trackId: row['track_id'] as String,
        lapMs: row['lap_ms'] as int,
        recordedAt: row['recorded_at'] as String,
        status: SyncStatus.values.byName(row['sync_status'] as String),
        rejectReason: row['reject_reason'] as String?,
      ),
  ];
}
