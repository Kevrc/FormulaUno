import 'package:formula_uno/domain/models.dart';

// Puntos por posición. El servidor es la autoridad; la app los repite SOLO para la
// tabla provisional que se ve sin conexión. Al sincronizar se reemplaza por la del servidor.
const _points = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

int pointsFor(int position) =>
    position >= 1 && position <= _points.length ? _points[position - 1] : 0;

/// Une la última clasificación descargada con las vueltas locales no rechazadas:
/// la mejor vuelta de cada piloto gana. Se incluyen también las ya sincronizadas
/// para que no "desaparezcan" si el envío salió bien pero la descarga falló.
/// Tomar el mínimo es idempotente: cuando el servidor ya las incluye, no cambia nada.
List<BoardRow> mergeLeaderboard(List<BoardEntry> cached, List<LocalLap> local) {
  final best = <String, ({int ms, bool provisional, int order})>{};
  for (final entry in cached) {
    best[entry.driverId] = (
      ms: entry.bestLapMs,
      provisional: false,
      order: entry.position,
    );
  }
  for (final lap in local) {
    if (lap.status == SyncStatus.rejected) continue;
    final current = best[lap.driverId];
    if (current == null || lap.lapMs < current.ms) {
      best[lap.driverId] = (
        ms: lap.lapMs,
        provisional: lap.status == SyncStatus.pending,
        order:
            1 <<
            30, // sin posición del servidor: detrás de los empates conocidos
      );
    }
  }
  final ordered = best.entries.toList()
    ..sort((a, b) {
      final byTime = a.value.ms.compareTo(b.value.ms);
      if (byTime != 0) return byTime;
      final byServer = a.value.order.compareTo(b.value.order);
      return byServer != 0 ? byServer : a.key.compareTo(b.key);
    });
  return [
    for (var i = 0; i < ordered.length; i++)
      BoardRow(
        position: i + 1,
        driverId: ordered[i].key,
        bestLapMs: ordered[i].value.ms,
        points: pointsFor(i + 1),
        provisional: ordered[i].value.provisional,
      ),
  ];
}

/// 71234 → "1:11.234"
String formatLapMs(int ms) {
  final minutes = ms ~/ 60000;
  final seconds = (ms % 60000) ~/ 1000;
  final millis = ms % 1000;
  return '$minutes:${seconds.toString().padLeft(2, '0')}.${millis.toString().padLeft(3, '0')}';
}
