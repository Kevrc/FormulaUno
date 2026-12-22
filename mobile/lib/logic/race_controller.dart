import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:formula_uno/data/lap_store.dart';
import 'package:formula_uno/data/race_api.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/lap_simulator.dart';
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
    Random? random,
    this._clock = DateTime.now,
  }) : _sync = syncService,
       _random = random ?? Random();

  static const _tick = Duration(milliseconds: 50);

  final LapStore _store;
  final SyncService _sync;
  final Random _random;
  final DateTime Function() _clock;
  final _stopwatch = Stopwatch();
  Timer? _ticker;
  bool _disposed = false;

  Driver driver = drivers.first;
  Track track = tracks.first;
  bool running = false;
  int displayMs = 0;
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

  /// Vuelta simulada de 8 s; al terminar se guarda al instante como `pending`.
  void startLap() {
    if (running) return;
    final lapMs = randomLapMs(_random);
    final lapDriver = driver;
    final lapTrack = track;
    running = true;
    message = null;
    _stopwatch
      ..reset()
      ..start();
    _ticker = Timer.periodic(_tick, (_) {
      displayMs = displayedLapMs(_stopwatch.elapsed, lapMs);
      if (_stopwatch.elapsed >= simulatedLapDuration) {
        unawaited(_finishLap(lapDriver, lapTrack, lapMs));
      }
      _notify();
    });
    _notify();
  }

  Future<void> _finishLap(Driver lapDriver, Track lapTrack, int lapMs) async {
    _ticker?.cancel();
    _stopwatch.stop();
    await _store.insertLap(
      LocalLap(
        id: const Uuid().v4(),
        driverId: lapDriver.id,
        trackId: lapTrack.id,
        lapMs: lapMs,
        recordedAt: _clock().toUtc().toIso8601String(),
      ),
    );
    running = false;
    displayMs = lapMs;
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
    _ticker?.cancel();
    super.dispose();
  }
}
