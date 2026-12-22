import 'package:flutter/foundation.dart';
import 'package:formula_uno/data/lap_store.dart';
import 'package:formula_uno/data/race_api.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/leaderboard_merge.dart';
import 'package:formula_uno/domain/models.dart';
import 'package:formula_uno/logic/sync_service.dart';
import 'package:uuid/uuid.dart';

/// Estado de la pantalla y sus acciones. Los widgets leen de aquí y llaman a estos
/// métodos; nunca tocan SQLite ni HTTP directamente.
class RaceController extends ChangeNotifier {
  RaceController({
    required this._store,
    required SyncService syncService,
    this._clock = DateTime.now,
  }) : _sync = syncService;

  final LapStore _store;
  final SyncService _sync;
  final DateTime Function() _clock;
  bool _disposed = false;

  Driver driver = drivers.first;
  Track track = tracks.first;
  bool syncing = false;
  String? message;
  List<BoardRow> board = const [];
  List<LocalLap> laps = const [];
  int pendingCount = 0;
  DateTime? lastSync;

  /// Relee todo de SQLite: la clasificación SIEMPRE sale de la base local.
  Future<void> refresh() async {
    final cached = await _store.cachedLeaderboard(track.id);
    final trackLaps = await _store.lapsForTrack(track.id);
    board = mergeLeaderboard(cached, trackLaps);
    laps = trackLaps;
    pendingCount = await _store.pendingCount();
    lastSync = await _store.lastSyncAt();
    _notify();
  }

  void selectDriver(Driver value) {
    driver = value;
    _notify();
  }

  Future<void> selectTrack(Track value) async {
    track = value;
    await refresh();
  }

  /// Una vuelta válida del juego: se guarda al instante como `pending`, igual
  /// que cualquier vuelta. Si la app se cierra a mitad de carrera, ya está en SQLite.
  Future<void> recordLap({
    required Driver driver,
    required Track track,
    required int lapMs,
  }) async {
    await _store.insertLap(
      LocalLap(
        id: const Uuid().v4(),
        driverId: driver.id,
        trackId: track.id,
        lapMs: lapMs,
        recordedAt: _clock().toUtc().toIso8601String(),
      ),
    );
    message =
        'Vuelta guardada en el teléfono: ${formatLapMs(lapMs)} (pendiente de sincronizar)';
    await refresh();
  }

  Future<void> sync() async {
    if (syncing) return;
    syncing = true;
    message = null;
    _notify();
    try {
      final report = await _sync.sync();
      message = report.rejected == 0
          ? 'Sincronizado: ${report.sent} vueltas enviadas.'
          : 'Sincronizado: ${report.sent} enviadas, ${report.rejected} rechazadas.';
    } on NetworkException {
      message =
          'Sin conexión con el servidor. Tus vueltas siguen pendientes; '
          'puedes reintentar sin crear duplicados.';
    } on ApiException catch (e) {
      message = 'El servidor respondió con un error (${e.code}): ${e.message}';
    } finally {
      syncing = false;
      await refresh();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
