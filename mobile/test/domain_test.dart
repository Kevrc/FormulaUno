import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/lap_simulator.dart';
import 'package:formula_uno/domain/leaderboard_merge.dart';
import 'package:formula_uno/domain/models.dart';

LocalLap _lap(
  String driver,
  int ms, [
  SyncStatus status = SyncStatus.pending,
]) => LocalLap(
  id: '$driver-$ms',
  driverId: driver,
  trackId: 'trk-costa',
  lapMs: ms,
  recordedAt: '2026-12-21T09:00:00Z',
  status: status,
);

BoardEntry _entry(int position, String driver, int ms) => BoardEntry(
  position: position,
  driverId: driver,
  bestLapMs: ms,
  points: pointsFor(position),
);

void main() {
  group('mergeLeaderboard', () {
    test('una vuelta pendiente mejor que la descargada es provisional', () {
      final rows = mergeLeaderboard(
        [_entry(1, 'drv-01', 70000), _entry(2, 'drv-02', 71000)],
        [_lap('drv-02', 69000)],
      );

      expect(rows.map((r) => (r.driverId, r.bestLapMs, r.provisional)), [
        ('drv-02', 69000, true),
        ('drv-01', 70000, false),
      ]);
      expect(rows.map((r) => r.points), [25, 18]);
    });

    test('una pendiente peor no cambia la fila del servidor', () {
      final rows = mergeLeaderboard(
        [_entry(1, 'drv-01', 70000)],
        [_lap('drv-01', 80000)],
      );

      expect(rows.single.bestLapMs, 70000);
      expect(rows.single.provisional, isFalse);
    });

    test('ignora rechazadas e incluye synced sin marcarlas provisionales', () {
      final rows = mergeLeaderboard([], [
        _lap('drv-01', 65000, SyncStatus.rejected),
        _lap('drv-02', 72000, SyncStatus.synced),
      ]);

      expect(rows.single.driverId, 'drv-02');
      expect(rows.single.provisional, isFalse);
    });

    test('con 12 pilotos, del 11.º en adelante suman 0 puntos', () {
      final rows = mergeLeaderboard([], [
        for (var i = 0; i < drivers.length; i++)
          _lap(drivers[i].id, 60000 + i * 100),
      ]);

      expect(rows.map((r) => r.points), [
        25,
        18,
        15,
        12,
        10,
        8,
        6,
        4,
        2,
        1,
        0,
        0,
      ]);
    });
  });

  group('simulación de vuelta', () {
    test('el tiempo aleatorio queda entre 60 000 y 95 000 ms', () {
      final random = Random(7);
      final times = List.generate(5000, (_) => randomLapMs(random));

      expect(times.every((t) => t >= 60000 && t <= 95000), isTrue);
    });

    test('el cronómetro acelerado llega al tiempo final a los 8 s', () {
      expect(displayedLapMs(Duration.zero, 80000), 0);
      expect(displayedLapMs(const Duration(seconds: 4), 80000), 40000);
      expect(displayedLapMs(const Duration(seconds: 9), 80000), 80000);
    });

    test('formatea milisegundos como m:ss.mmm', () {
      expect(formatLapMs(71234), '1:11.234');
      expect(formatLapMs(60005), '1:00.005');
    });
  });

  test(
    'los ids del catálogo son idénticos a los de la migración del backend',
    () {
      // flutter test se ejecuta desde mobile/: la migración está en el backend hermano.
      final sql = File(
        '../backend/migrations/0001_catalogo_y_vueltas.sql',
      ).readAsStringSync();
      Set<String> idsIn(String pattern) => RegExp(
        "'($pattern)'",
      ).allMatches(sql).map((m) => m.group(1)!).toSet();

      expect(drivers.map((d) => d.id).toSet(), idsIn(r'drv-\d+'));
      expect(tracks.map((t) => t.id).toSet(), idsIn(r'trk-[a-z]+'));
      expect(drivers, hasLength(12));
      expect(tracks, hasLength(3));
    },
  );
}
