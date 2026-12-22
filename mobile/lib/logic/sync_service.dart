import 'dart:math';

import 'package:formula_uno/data/lap_store.dart';
import 'package:formula_uno/data/race_api.dart';
import 'package:formula_uno/domain/catalog.dart';

class SyncReport {
  const SyncReport({required this.sent, required this.rejected});

  final int sent;
  final int rejected;
}

/// Sincronización manual: sube las vueltas pendientes y baja la clasificación.
/// Si falla la red se lanza `NetworkException` y las vueltas no enviadas siguen
/// `pending`; reintentar es seguro porque el servidor deduplica por `id`.
class SyncService {
  SyncService(this._store, this._api, {this._clock = DateTime.now});

  /// Mismo límite que el servidor (`MAX_BATCH`): más vueltas se parten en varios envíos.
  static const maxBatch = 500;

  final LapStore _store;
  final RaceApi _api;
  final DateTime Function() _clock;

  Future<SyncReport> sync() async {
    final pending = await _store.pendingLaps();
    var rejected = 0;
    for (var start = 0; start < pending.length; start += maxBatch) {
      final chunk = pending.sublist(
        start,
        min(start + maxBatch, pending.length),
      );
      final results = await _api.syncBatch(chunk);
      // Se marca cada lote en cuanto el servidor lo confirma: si el siguiente falla,
      // estos ya no se reenvían (y si se reenviaran, volverían como duplicate).
      await _store.applyResults(results);
      rejected += results.where((r) => r.status == 'rejected').length;
    }
    for (final track in tracks) {
      final since = await _store.serverTime(track.id);
      final board = await _api.leaderboard(track.id, updatedAfter: since);
      await _store.saveLeaderboard(board, _clock());
    }
    return SyncReport(sent: pending.length, rejected: rejected);
  }
}
