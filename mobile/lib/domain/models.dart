// Tipos del dominio de la app. No conocen SQLite, HTTP ni Flutter: la lógica y las
// pruebas trabajan con ellos sin depender de cómo se guardan o se transmiten.

enum SyncStatus { pending, synced, rejected }

/// Vuelta registrada en el teléfono. `recordedAt` se guarda como el texto RFC 3339
/// exacto que se envía: un reintento manda los mismos bytes y el servidor lo
/// reconoce como `duplicate` en vez de como un conflicto.
class LocalLap {
  const LocalLap({
    required this.id,
    required this.driverId,
    required this.trackId,
    required this.lapMs,
    required this.recordedAt,
    this.status = SyncStatus.pending,
    this.rejectReason,
  });

  final String id;
  final String driverId;
  final String trackId;
  final int lapMs;
  final String recordedAt;
  final SyncStatus status;
  final String? rejectReason;

  Map<String, Object> toJson() => {
    'id': id,
    'driver_id': driverId,
    'track_id': trackId,
    'lap_ms': lapMs,
    'recorded_at': recordedAt,
  };
}

/// Fila de la clasificación tal como la manda el servidor.
class BoardEntry {
  const BoardEntry({
    required this.position,
    required this.driverId,
    required this.bestLapMs,
    required this.points,
  });

  final int position;
  final String driverId;
  final int bestLapMs;
  final int points;
}

class RemoteLeaderboard {
  const RemoteLeaderboard({
    required this.trackId,
    required this.changed,
    required this.serverTime,
    required this.entries,
  });

  final String trackId;
  final bool changed;
  final String serverTime;
  final List<BoardEntry> entries;
}

/// Resultado de una vuelta dentro de `/sync/batch`.
class BatchResult {
  const BatchResult(this.id, this.status, [this.reason]);

  final String id;
  final String status; // accepted | duplicate | rejected
  final String? reason;
}

/// Fila que se pinta: si viene de una vuelta aún no confirmada, es provisional.
class BoardRow {
  const BoardRow({
    required this.position,
    required this.driverId,
    required this.bestLapMs,
    required this.points,
    required this.provisional,
  });

  final int position;
  final String driverId;
  final int bestLapMs;
  final int points;
  final bool provisional;
}
