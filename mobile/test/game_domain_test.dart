import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/damage.dart';
import 'package:formula_uno/domain/lap_rules.dart';
import 'package:formula_uno/domain/race_standings.dart';
import 'package:formula_uno/domain/track_data.dart';

const _radius = 100.0;
const _step = 2.0;

/// Óvalo de prueba: círculo antihorario de 100 m de radio (n = 314 muestras).
/// En sentido antihorario la izquierda apunta al centro.
Map<String, dynamic> _circleJson({int? dropSpeed}) {
  final n = (2 * pi * _radius / _step).floor();
  final pts = [
    for (var i = 0; i < n; i++)
      [_radius * cos(2 * pi * i / n), _radius * sin(2 * pi * i / n)],
  ];
  return {
    'id': 'trk-test',
    'step': _step,
    'length': n * _step,
    'road_half': 7.0,
    'kerb_width': 1.5,
    'car': {'v_max': 80, 'a_lat': 29.4, 'a_brake': 39.2, 'a_traction': 10},
    'pts': pts,
    'kappa': List.filled(n, 1 / _radius),
    'speed': List.filled(n - (dropSpeed ?? 0), 40.0),
    'wall_left': List.filled(n, 11.0),
    'wall_right': List.filled(n, 12.0),
    'kerb': [for (var i = 0; i < n; i++) i < 20 ? 1 : 0],
    'gravel': [for (var i = 0; i < n; i++) i < 20 ? -1 : 0],
    'checkpoints': [0, 78, 157, 235],
    'grid': [
      for (var k = 1; k <= 12; k++) [_radius, -8.0 * k, pi / 2],
    ],
  };
}

final _track = TrackData.fromJson(_circleJson());
final _rules = LapRules.forTrack(_track);

/// Avanza muestra a muestra de [from] a [to] (hacia delante, dando la vuelta
/// por la meta si hace falta; [from] == [to] es una vuelta entera), un paso de
/// simulación por muestra.
({LapState state, List<LapCompleted> laps, int step}) _drive(
  LapState state,
  int from,
  int to,
  int step, {
  double lateral = 0,
}) {
  final n = _track.sampleCount;
  final laps = <LapCompleted>[];
  var index = from;
  do {
    index = (index + 1) % n;
    step++;
    final result = _rules.advance(
      state,
      index: index,
      lateral: lateral,
      step: step,
    );
    state = result.state;
    if (result.lap != null) laps.add(result.lap!);
  } while (index != to);
  return (state: state, laps: laps, step: step);
}

void main() {
  group('TrackData', () {
    test('lee el JSON del circuito', () {
      expect(_track.id, 'trk-test');
      expect(_track.sampleCount, 314);
      expect(_track.grid, hasLength(12));
      expect(_track.car.vMax, 80);
      expect(_track.idealLapSeconds(), closeTo(314 * _step / 40, 1e-9));
    });

    test('rechaza un JSON con listas de distinto largo', () {
      expect(
        () => TrackData.fromJson(_circleJson(dropSpeed: 1)),
        throwsA(isA<FormatException>()),
      );
    });

    test('encuentra la muestra más cercana con y sin pista', () {
      final p = _track.pts[100];
      expect(_track.nearestIndex(p.x + 0.3, p.y), 100);
      expect(_track.nearestIndex(p.x, p.y, hint: 95), 100);
      expect(
        _track.nearestIndex(_track.pts[0].x, _track.pts[0].y, hint: 313),
        0,
      );
    });

    test(
      'desplazamiento lateral positivo a la izquierda (hacia el centro)',
      () {
        final p = _track.pts[50];
        expect(
          _track.lateralOffset(p.x * 0.95, p.y * 0.95, 50),
          closeTo(5, 0.01),
        );
        expect(
          _track.lateralOffset(p.x * 1.05, p.y * 1.05, 50),
          closeTo(-5, 0.01),
        );
      },
    );

    test('superficie según la distancia al centro', () {
      expect(_track.surfaceAt(5, 3), Surface.asphalt);
      expect(_track.surfaceAt(5, -7.8), Surface.kerb);
      expect(_track.surfaceAt(5, -9), Surface.gravel);
      expect(_track.surfaceAt(5, 9), Surface.grass);
      expect(_track.surfaceAt(100, -7.8), Surface.grass);
      expect(_track.wallAt(5, 1), 11);
      expect(_track.wallAt(5, -1), 12);
    });

    test('los circuitos exportados por Blender son jugables y válidos', () {
      for (final track in tracks) {
        final file = File('assets/game/tracks/${track.id}.json');
        final data = TrackData.fromJson(
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
        );
        expect(data.id, track.id);
        expect(data.grid, hasLength(drivers.length));
        // La regla de 40 s del backend no debe poder romperse con una vuelta honesta.
        expect(data.idealLapSeconds(), greaterThanOrEqualTo(45));
      }
    });
  });

  group('LapRules', () {
    test('cuenta la vuelta tras pasar todos los checkpoints, en pasos exactos', () {
      // Sale 10 muestras detrás de la meta: la primera vez que la cruza no es vuelta.
      final toLine = _drive(_rules.start(step: 0), 304, 0, 0);
      expect(toLine.laps, isEmpty);
      final run = _drive(toLine.state, 0, 0, toLine.step);
      expect(run.laps, hasLength(1));
      final lap = run.laps.single;
      expect(lap.lapNumber, 1);
      expect(lap.valid, isTrue);
      // De la salida (paso 0) a cruzar la meta por segunda vez: 10 + 314 pasos.
      expect(lap.lapMs, (324 * 1000 / simStepsPerSecond).round());
      expect(run.state.lapsCompleted, 1);
    });

    test('saltarse un checkpoint no cuenta la vuelta', () {
      var run = _drive(_rules.start(step: 0), 304, 100, 0);
      // salto de 100 a 200: se come el checkpoint 157 (como atajar)
      final jump = _rules.advance(
        run.state,
        index: 200,
        lateral: 0,
        step: run.step + 1,
      );
      run = _drive(jump.state, 200, 20, run.step + 1);
      expect(run.laps, isEmpty);
      expect(run.state.lapsCompleted, 0);
    });

    test(
      'salirse de los límites invalida esa vuelta y la siguiente vuelve a valer',
      () {
        var run = _drive(_rules.start(step: 0), 304, 120, 0);
        final out = _rules.advance(
          run.state,
          index: 121,
          lateral: _track.roadHalf + trackLimitsMargin + 0.1,
          step: run.step + 1,
        );
        run = _drive(out.state, 121, 0, run.step + 1);
        expect(run.laps.single.valid, isFalse);
        run = _drive(run.state, 0, 0, run.step);
        expect(run.laps.single.valid, isTrue);
        expect(run.laps.single.lapNumber, 2);
      },
    );

    test('cruzar la meta marcha atrás no cuenta', () {
      var state = _rules.start(step: 0);
      var step = 0;
      for (final index in [3, 2, 1, 0, 313, 312, 313, 0, 1, 2]) {
        final r = _rules.advance(state, index: index, lateral: 0, step: ++step);
        expect(r.lap, isNull);
        state = r.state;
      }
    });

    test('el progreso crece de forma continua al cruzar la meta', () {
      final start = _rules.start(step: 0);
      final before = _rules.advance(start, index: 313, lateral: 0, step: 1);
      final after = _rules.advance(before.state, index: 1, lateral: 0, step: 2);
      expect(_rules.progress(before.state), -1);
      expect(_rules.progress(after.state), 1);
    });
  });

  group('standings', () {
    test('ordena por meta, luego por progreso', () {
      final order = standings([
        const RaceEntry(carId: 'a', progress: 500),
        const RaceEntry(carId: 'b', progress: 900, finishedAtStep: 400),
        const RaceEntry(carId: 'c', progress: 700),
        const RaceEntry(carId: 'd', progress: 905, finishedAtStep: 390),
        const RaceEntry(carId: 'e', progress: 500),
      ]);
      expect(order, ['d', 'b', 'c', 'a', 'e']);
    });
  });

  group('DamageState', () {
    test('un toque suave no hace daño', () {
      final d = DamageState.none.applyImpact(
        damageThreshold * 0.9,
        frontal: true,
      );
      expect(d, DamageState.none);
      expect(d.gripFactor, 1);
      expect(d.powerFactor, 1);
    });

    test('un golpe frontal fuerte rompe el alerón y quita agarre', () {
      final d = DamageState.none.applyImpact(
        damageThreshold + 30000,
        frontal: true,
      );
      expect(d.wingBroken, isTrue);
      expect(d.gripFactor, lessThan(1));
      expect(d.retired, isFalse);
    });

    test('los golpes se acumulan hasta el abandono', () {
      var d = DamageState.none;
      for (var i = 0; i < 6 && !d.retired; i++) {
        d = d.applyImpact(damageThreshold + 25000, frontal: false);
      }
      expect(d.retired, isTrue);
      expect(d.powerFactor, greaterThanOrEqualTo(minPowerFactor));
    });
  });
}
