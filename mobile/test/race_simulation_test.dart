import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:forge2d/forge2d.dart' show Rot, Vector2;
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/damage.dart';
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/race_session.dart';
import 'package:formula_uno/logic/race_simulation.dart';

TrackData _load(String id) => TrackData.fromJson(
  jsonDecode(File('assets/game/tracks/$id.json').readAsStringSync())
      as Map<String, dynamic>,
);

/// Coloca [car] sobre la muestra [i] de la pista, con [yaw] y velocidad [v] hacia delante.
void _place(
  SimCar car,
  TrackData t,
  int i, {
  double lateral = 0,
  double yawOffset = 0,
  double v = 0,
}) {
  final p = t.pts[i], tan = t.tangentAt(i);
  final yaw = atan2(tan.y, tan.x) + yawOffset;
  car.body
    ..setTransform(
      Vector2(p.x - tan.y * lateral, p.y + tan.x * lateral),
      Rot.fromAngle(yaw),
    )
    ..linearVelocity = Vector2(cos(yaw) * v, sin(yaw) * v)
    ..angularVelocity = 0;
  car.trackIndex = i;
}

void main() {
  late TrackData andino;

  setUpAll(() async {
    await physicsReady;
    andino = _load('trk-andino');
  });

  test('a fondo en la recta acelera hasta una velocidad razonable', () {
    final sim = RaceSimulation(andino, ['a']);
    for (var i = 0; i < 6 * 60; i++) {
      sim.step({'a': const CarControls(throttle: 1)});
    }
    final car = sim.car('a');
    expect(car.speed, greaterThan(40));
    expect(car.speed, lessThanOrEqualTo(andino.car.vMax + 0.5));
    expect(car.lateral.abs(), lessThan(andino.roadHalf));
    sim.dispose();
  });

  for (final side in [1, -1]) {
    test(
      'un choque contra la barrera ${side > 0 ? 'izquierda' : 'derecha'} daña y no la atraviesa',
      () {
        final sim = RaceSimulation(andino, ['a']);
        final car = sim.car('a');
        _place(car, andino, 600, yawOffset: side * pi / 2, v: 35);
        final crashes = <CrashEvent>[];
        for (var i = 0; i < 120; i++) {
          crashes.addAll(sim.step({'a': CarControls.idle}));
        }
        expect(crashes, isNotEmpty);
        expect(car.damage, isNot(DamageState.none));
        expect(
          car.lateral * side,
          lessThan(andino.wallAt(car.trackIndex, side)),
        );
        expect(car.speed, lessThan(20));
        sim.dispose();
      },
    );
  }

  test('dos coches que chocan se separan y ambos se dañan', () {
    final sim = RaceSimulation(andino, ['a', 'b']);
    final a = sim.car('a'), b = sim.car('b');
    _place(a, andino, 400);
    _place(b, andino, 385, v: 30); // 30 m detrás a 108 km/h
    for (var i = 0; i < 120; i++) {
      sim.step({});
    }
    expect(a.damage, isNot(DamageState.none));
    expect(b.damage, isNot(DamageState.none));
    final gap = sqrt(pow(a.x - b.x, 2) + pow(a.y - b.y, 2));
    expect(gap, greaterThan(2 * carHalfLength - 0.1));
    expect(a.forwardSpeed, greaterThan(3)); // el de delante salió empujado
    sim.dispose();
  });

  for (final track in tracks) {
    test('la IA sola da una vuelta limpia en ${track.id}', () {
      final data = _load(track.id);
      final session = RaceSession(
        track: data,
        playerId: drivers.first.id,
        laps: 1,
        autopilot: true,
        rivals: false,
      );
      var steps = 0;
      while (session.phase != RacePhase.finished && steps < 3 * 60 * 60) {
        session.tick(CarControls.idle);
        steps++;
      }
      final me = session.results().single;
      expect(me.finished, isTrue);
      expect(
        me.bestLapMs,
        isNotNull,
        reason: 'vuelta inválida: se salió de los límites',
      );
      expect(me.bestLapMs, inInclusiveRange(40001, 120000));
      session.dispose();
    });

    test('carrera de 1 vuelta solo con IA en ${track.id}', () {
      final data = _load(track.id);
      final session = RaceSession(
        track: data,
        playerId: drivers.first.id,
        laps: 1,
        seed: 7,
        autopilot: true,
      );
      var maxOutside = 0.0;
      var steps = 0;
      while (session.phase != RacePhase.finished && steps < 4 * 60 * 60) {
        session.tick(CarControls.idle);
        steps++;
        for (final c in session.snapshot().cars.where((c) => c.visible)) {
          final i = data.nearestIndex(c.x, c.y);
          final lateral = data.lateralOffset(c.x, c.y, i);
          final wall = data.wallAt(i, lateral >= 0 ? 1 : -1);
          maxOutside = max(maxOutside, lateral.abs() - wall);
        }
      }
      final results = session.results();
      final finished = results.where((r) => r.finished).toList();
      final laps = [
        for (final r in finished)
          if (r.bestLapMs != null) r.bestLapMs!,
      ];
      // ignore: avoid_print
      print(
        '${track.id}: ${finished.length} terminaron (${laps.length} con vuelta válida), '
        'vueltas ${laps.reduce(min)}-${laps.reduce(max)} ms, '
        'abandonos ${results.where((r) => r.retired).length}, '
        'margen ${maxOutside.toStringAsFixed(2)} m, ${(steps / 60).toStringAsFixed(0)} s',
      );
      // La carrera acaba cuando el jugador (aquí con piloto automático, sale P10) cruza la meta.
      expect(session.phase, RacePhase.finished);
      expect(finished, isNotEmpty);
      // En tráfico hay toques que sacan a alguno de los límites (por eso existen
      // los choques), pero la mayoría de vueltas son limpias y todas pasan de 40 s.
      expect(laps.length, greaterThanOrEqualTo(finished.length ~/ 2));
      for (final ms in laps) {
        expect(ms, inInclusiveRange(40001, 120000));
      }
      // Los que no terminaron siguen en carrera, no atascados ni perdidos.
      final lapSamples = data.sampleCount;
      for (final r in results.where((r) => !r.finished && !r.retired)) {
        expect(r.progress, greaterThan(lapSamples * 0.75), reason: r.id);
      }
      expect(maxOutside, lessThan(1.0)); // nadie atraviesa una barrera
      session.dispose();
    });
  }
}
