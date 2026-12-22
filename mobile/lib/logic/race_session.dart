// Una carrera completa: semáforo, 3 vueltas, 12 coches, posiciones y resultados.
//
// Vive en `logic`: orquesta la física (RaceSimulation), las reglas del dominio
// (vueltas, posiciones, daño) y la IA. No sabe de SQLite ni de pantallas:
// devuelve las vueltas del jugador y la UI se las pasa a RaceController, que
// las guarda exactamente igual que antes guardaba la vuelta simulada.

import 'dart:math';

import 'package:forge2d/forge2d.dart' show initializeForge2D;
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/damage.dart';
import 'package:formula_uno/domain/lap_rules.dart';
import 'package:formula_uno/domain/race_standings.dart';
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/ai_driver.dart';
import 'package:formula_uno/logic/race_simulation.dart';

enum RacePhase { lights, racing, finished }

const raceLaps = 3;
const lightCount = 5;
const playerGridSlot = 9; // el jugador sale P10: la gracia es remontar

const _lightSteps = simStepsPerSecond; // una luz roja por segundo
const _minHoldSteps = 12; // 0,2 s
const _maxHoldSteps = 180; // 3 s con las cinco encendidas, como en la F1
const _stuckSpeed = 2.0;
const _stuckSteps = 4 * simStepsPerSecond;
const _wrongWaySteps = 3 * simStepsPerSecond;
const _towSpeed =
    1.0; // un coche abandonado se retira cuando ya casi está parado
const _minReaction = 12; // pasos (0,2 s) desde que se apagan las luces
const _maxReaction = 30; // 0,5 s: unos salen mejor que otros
const _maxRaceSteps = 15 * 60 * simStepsPerSecond; // red de seguridad: 15 min

/// Habilidad por equipo (orden del catálogo): ninguno llega a la vuelta perfecta.
double _skillFor(int catalogIndex, Random rng) =>
    0.955 - 0.01 * (catalogIndex ~/ 2) + rng.nextDouble() * 0.006;

/// Arranca el motor de física nativo una sola vez por proceso.
final Future<void> physicsReady = initializeForge2D();

class CarSnapshot {
  const CarSnapshot({
    required this.id,
    required this.x,
    required this.y,
    required this.yaw,
    required this.steer,
    required this.wheelSpin,
    required this.speed,
    required this.slip,
    required this.wingBroken,
    required this.visible,
    this.surface = Surface.asphalt,
  });

  final String id;
  final double x;
  final double y;
  final double yaw;
  final double steer;
  final double wheelSpin;
  final double speed;
  final double slip;
  final bool wingBroken;
  final bool visible;

  /// Sobre qué va: el render apoya el coche a la altura de esa superficie.
  final Surface surface;
}

class PlayerHud {
  const PlayerHud({
    required this.position,
    required this.lap,
    required this.currentLapMs,
    required this.currentLapValid,
    required this.bestLapMs,
    required this.lastLap,
    required this.speedKmh,
    required this.damage,
    required this.retired,
  });

  final int position;
  final int lap;
  final int currentLapMs;
  final bool currentLapValid;
  final int? bestLapMs;
  final LapCompleted? lastLap;
  final int speedKmh;
  final DamageState damage;
  final bool retired;
}

class RaceSnapshot {
  const RaceSnapshot({
    required this.phase,
    required this.lightsOn,
    required this.cars,
    required this.player,
    required this.order,
  });

  final RacePhase phase;
  final int lightsOn;
  final List<CarSnapshot> cars;
  final PlayerHud player;

  /// Ids de coche de P1 a P12.
  final List<String> order;
}

/// Una fila de la tabla de resultados.
class CarResult {
  const CarResult({
    required this.id,
    required this.lapsCompleted,
    required this.progress,
    required this.bestLapMs,
    required this.finished,
    required this.retired,
  });

  final String id;
  final int lapsCompleted;

  /// Muestras de pista recorridas desde la salida.
  final int progress;
  final int? bestLapMs;
  final bool finished;
  final bool retired;
}

class TickResult {
  const TickResult({this.playerLaps = const [], this.crashes = const []});

  final List<LapCompleted> playerLaps;
  final List<CrashEvent> crashes;
}

class RaceSession {
  RaceSession({
    required this.track,
    required this.playerId,
    int seed = 1,
    this.laps = raceLaps,
    this.autopilot = false,
    bool rivals = true,
  }) : _rng = Random(seed),
       _rules = LapRules.forTrack(track) {
    // parrilla barajada: si los rápidos salieran delante, nadie adelantaría
    final others = [
      for (final d in drivers)
        if (rivals && d.id != playerId) d.id,
    ]..shuffle(_rng);
    gridOrder = [...others]
      ..insert(min(playerGridSlot, others.length), playerId);
    _sim = RaceSimulation(track, gridOrder);
    for (final (index, d) in drivers.indexed) {
      final skill = _skillFor(index, _rng);
      _reaction[d.id] =
          _minReaction + _rng.nextInt(_maxReaction - _minReaction);
      if (!gridOrder.contains(d.id)) continue;
      _drivers[d.id] = AiDriver(
        skill: skill,
        rng: Random(_rng.nextInt(1 << 31)),
      );
    }
    _holdSteps = _minHoldSteps + _rng.nextInt(_maxHoldSteps - _minHoldSteps);
  }

  final TrackData track;
  final String playerId;
  final int laps;

  /// Solo para pruebas y demos: el coche del jugador lo lleva la IA.
  /// `rivals: false` deja la pista vacía (también solo para pruebas).
  final bool autopilot;
  late final List<String> gridOrder;

  final Random _rng;
  final LapRules _rules;
  late final RaceSimulation _sim;
  final _drivers = <String, AiDriver>{};
  final _lapStates = <String, LapState>{};
  final _bestLaps = <String, int>{};
  final _finishedAt = <String, int>{};
  final _stuck = <String, int>{};
  final _wrongWay = <String, int>{};
  final _reaction = <String, int>{};
  late final int _holdSteps;
  RacePhase phase = RacePhase.lights;
  int _step = 0;
  int? _goStep;
  LapCompleted? _lastPlayerLap;
  List<String> _order = const [];

  int get _goAt => lightCount * _lightSteps + _holdSteps;

  /// Avanza 1/60 s con los mandos del jugador.
  TickResult tick(CarControls player) {
    if (phase == RacePhase.finished) return const TickResult();
    _step++;
    if (phase == RacePhase.lights) {
      if (_step >= _goAt) _go();
      return const TickResult();
    }
    final crashes = _sim.step(_controls(player));
    final playerLaps = <LapCompleted>[];
    for (final car in _sim.cars.where((c) => !c.removed)) {
      final lap = _advanceLaps(car);
      if (lap != null && car.id == playerId) {
        playerLaps.add(lap);
        _lastPlayerLap = lap;
      }
      _recover(car, player);
    }
    _order = standings([
      for (final id in gridOrder)
        RaceEntry(
          carId: id,
          progress: _rules.progress(_lapStates[id]!),
          finishedAtStep: _finishedAt[id],
        ),
    ]);
    final me = _sim.car(playerId);
    if (_finishedAt.containsKey(playerId) ||
        me.removed ||
        _step - _goStep! > _maxRaceSteps) {
      phase = RacePhase.finished;
    }
    return TickResult(playerLaps: playerLaps, crashes: crashes);
  }

  RaceSnapshot snapshot() {
    final me = _sim.car(playerId);
    final lapState = _lapStates[playerId];
    final running = _goStep != null && lapState != null;
    return RaceSnapshot(
      phase: phase,
      lightsOn: _goStep != null ? 0 : min(lightCount, _step ~/ _lightSteps + 1),
      cars: [
        for (final c in _sim.cars)
          CarSnapshot(
            id: c.id,
            x: c.x,
            y: c.y,
            yaw: c.yaw,
            steer: c.steerAngle,
            wheelSpin: c.wheelSpin,
            speed: c.speed,
            slip: c.slip,
            wingBroken: c.damage.wingBroken,
            visible: !c.removed,
            surface: c.surface,
          ),
      ],
      player: PlayerHud(
        position: _order.isEmpty
            ? gridOrder.indexOf(playerId) + 1
            : _order.indexOf(playerId) + 1,
        lap: min(laps, (lapState?.lapsCompleted ?? 0) + 1),
        currentLapMs: running
            ? ((_step - lapState.lapStartStep) * 1000 / simStepsPerSecond)
                  .round()
            : 0,
        currentLapValid: lapState?.valid ?? true,
        bestLapMs: _bestLaps[playerId],
        lastLap: _lastPlayerLap,
        speedKmh: (me.speed * 3.6).round(),
        damage: me.damage,
        retired: me.damage.retired,
      ),
      order: _order.isEmpty ? gridOrder : _order,
    );
  }

  /// Clasificación de P1 a P12 con lo que hizo cada coche.
  List<CarResult> results() => [
    for (final id in _order.isEmpty ? gridOrder : _order)
      CarResult(
        id: id,
        lapsCompleted: _lapStates[id]?.lapsCompleted ?? 0,
        progress: _lapStates[id] == null ? 0 : _rules.progress(_lapStates[id]!),
        bestLapMs: _bestLaps[id],
        finished: _finishedAt.containsKey(id),
        retired: _sim.car(id).damage.retired,
      ),
  ];

  void dispose() => _sim.dispose();

  void _go() {
    phase = RacePhase.racing;
    _goStep = _step;
    for (final id in gridOrder) {
      _lapStates[id] = _rules.start(step: _step);
    }
  }

  Map<String, CarControls> _controls(CarControls player) => {
    for (final car in _sim.cars)
      if (!car.removed)
        car.id: car.damage.retired
            ? const CarControls(brake: 1)
            : car.id == playerId && !autopilot
            ? player
            : _step - _goStep! < _reaction[car.id]!
            ? const CarControls(brake: 1) // aún no reacciona al semáforo
            : _drivers[car.id]!.drive(car, _sim.cars, _sim),
  };

  LapCompleted? _advanceLaps(SimCar car) {
    final r = _rules.advance(
      _lapStates[car.id]!,
      index: car.trackIndex,
      lateral: car.lateral,
      step: _step,
    );
    _lapStates[car.id] = r.state;
    final lap = r.lap;
    if (lap == null) return null;
    final best = _bestLaps[car.id];
    if (lap.valid && (best == null || lap.lapMs < best)) {
      _bestLaps[car.id] = lap.lapMs;
    }
    if (lap.lapNumber >= laps) _finishedAt.putIfAbsent(car.id, () => _step);
    return lap;
  }

  /// Atascado o en sentido contrario demasiado rato → vuelve a la pista.
  /// Abandonado y casi parado → se lo lleva la grúa.
  void _recover(SimCar car, CarControls player) {
    if (car.damage.retired) {
      if (car.speed < _towSpeed) _sim.remove(car);
      return;
    }
    final trying =
        car.id != playerId ||
        autopilot ||
        player.throttle > 0 ||
        player.brake > 0;
    _stuck[car.id] = trying && car.speed < _stuckSpeed
        ? (_stuck[car.id] ?? 0) + 1
        : 0;
    final t = track.tangentAt(car.trackIndex);
    final backwards =
        cos(car.yaw) * t.x + sin(car.yaw) * t.y < -0.3 && car.speed > 1;
    _wrongWay[car.id] = backwards ? (_wrongWay[car.id] ?? 0) + 1 : 0;
    if (_stuck[car.id]! > _stuckSteps || _wrongWay[car.id]! > _wrongWaySteps) {
      _sim.respawn(car);
      _stuck[car.id] = 0;
      _wrongWay[car.id] = 0;
    }
  }
}
