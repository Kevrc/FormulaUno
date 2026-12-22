// Física de la carrera: forge2d (Box2D v3 nativo) sobre el plano del circuito.
//
// Vive en `logic`: mueve coches y detecta choques, pero no decide nada del
// campeonato (eso es `domain`) ni dibuja (eso es el WebView). Corre con paso
// fijo de 1/60 s, así que los tests reproducen exactamente la misma carrera.
//
// Por qué 2D: el circuito es plano. Box2D da choques, rebotes y trompos reales
// entre coches y contra las barreras; un motor 3D solo añadiría vuelcos.

import 'dart:math';

import 'package:forge2d/forge2d.dart';
import 'package:formula_uno/domain/damage.dart';
import 'package:formula_uno/domain/lap_rules.dart';
import 'package:formula_uno/domain/track_data.dart';

const simDt = 1 / simStepsPerSecond;

// Monoplaza a escala real (mismas medidas que el modelo de Blender).
const carHalfLength = 2.8;
const carHalfWidth = 1.0;
const carMass = 800.0;
const wheelbase = 3.6;
const tireRadius = 0.36;

const _carRestitution = 0.2;
const _wallRestitution = 0.25;
const _maxSteerLow = 0.32; // rad a baja velocidad
const _steerFalloff = 20.0; // m/s: el volante se "endurece" con la velocidad
const _yawRate = 12.0; // 1/s: qué tan rápido el coche obedece al volante
const _slideThreshold =
    3.0; // m/s de deslizamiento lateral: ahí se pierde el control
const _slideYawControl = 0.15;
const _reverseAccel = 4.0;
const _reverseMax = 10.0;
const _crashEventSpeed =
    3.0; // m/s de aproximación a partir de los cuales hay chispas

/// Agarre y frenado extra por superficie: la grava frena como arena, el pasto patina.
const _surfaceGrip = {
  Surface.asphalt: 1.0,
  Surface.kerb: 0.95,
  Surface.grass: 0.55,
  Surface.gravel: 0.6,
};
const _surfaceDrag = {
  Surface.asphalt: 0.2,
  Surface.kerb: 0.5,
  Surface.grass: 2.0,
  Surface.gravel: 9.0,
};

/// Ángulo máximo de las ruedas a [speed] m/s.
double maxSteerAngle(double speed) =>
    _maxSteerLow / (1 + speed / _steerFalloff);

class CarControls {
  const CarControls({this.steer = 0, this.throttle = 0, this.brake = 0});

  static const idle = CarControls();

  /// -1 (derecha) .. +1 (izquierda).
  final double steer;
  final double throttle;
  final double brake;
}

class CrashEvent {
  const CrashEvent({
    required this.x,
    required this.y,
    required this.impulse,
    required this.carIds,
  });

  final double x;
  final double y;
  final double impulse;
  final List<String> carIds;
}

/// Un coche de la carrera. Estado mutable a propósito: es una simulación
/// física que avanza 60 veces por segundo; el resto de la app solo ve
/// instantáneas (`RaceSnapshot`).
class SimCar {
  SimCar._(this.id, this.body, this.trackIndex);

  final String id;
  final Body body;
  DamageState damage = DamageState.none;
  int trackIndex;
  double lateral = 0;
  Surface surface = Surface.asphalt;
  double steerAngle = 0;
  double wheelSpin = 0;
  double slip = 0;
  bool removed = false;

  double get x => body.position.x;
  double get y => body.position.y;
  double get yaw => body.angle;
  double get speed => body.linearVelocity.length;
  double get forwardSpeed {
    final v = body.linearVelocity;
    return v.x * cos(yaw) + v.y * sin(yaw);
  }
}

class RaceSimulation {
  RaceSimulation(this.track, List<String> carIds)
    : _world = World(gravity: Vector2.zero()) {
    _buildWalls();
    for (final (slot, id) in carIds.indexed) {
      final g = track.grid[slot];
      final body =
          _world.createBody(
            BodyDef(
              type: BodyType.dynamic,
              position: Vector2(g.x, g.y),
              rotation: Rot.fromAngle(g.yaw),
              angularDamping: 1.5,
              enableSleep: false,
            ),
          )..createShape(
            Polygon.box(carHalfLength, carHalfWidth),
            ShapeDef(
              density: carMass / (4 * carHalfLength * carHalfWidth),
              material: SurfaceMaterial(
                friction: 0.3,
                restitution: _carRestitution,
              ),
              enableHitEvents: true,
            ),
          );
      final car = SimCar._(id, body, track.nearestIndex(g.x, g.y));
      body.userData = car;
      cars.add(car);
    }
  }

  final TrackData track;
  final World _world;
  final cars = <SimCar>[];

  SimCar car(String id) => cars.firstWhere((c) => c.id == id);

  /// Un paso de 1/60 s. Devuelve los choques de este paso (ya aplicados como daño).
  List<CrashEvent> step(Map<String, CarControls> controls) {
    for (final car in cars) {
      if (!car.removed) _drive(car, controls[car.id] ?? CarControls.idle);
    }
    _world.step(simDt);
    final crashes = _crashes();
    for (final car in cars) {
      if (car.removed) continue;
      car.trackIndex = track.nearestIndex(car.x, car.y, hint: car.trackIndex);
      car.lateral = track.lateralOffset(car.x, car.y, car.trackIndex);
      car.surface = track.surfaceAt(car.trackIndex, car.lateral);
      car.wheelSpin =
          (car.wheelSpin + car.forwardSpeed * simDt / tireRadius) % (2 * pi);
    }
    return crashes;
  }

  /// Devuelve el coche a la pista, unos metros por detrás, parado y alineado.
  void respawn(SimCar car) {
    final n = track.sampleCount;
    final i = (car.trackIndex - 5) % n;
    final t = track.tangentAt(i);
    final p = track.pts[i];
    final busy = cars.any(
      (o) => o != car && !o.removed && _dist(o.x, o.y, p.x, p.y) < 8,
    );
    final side = busy ? 4.0 : 0.0;
    car.body
      ..setTransform(
        Vector2(p.x - t.y * side, p.y + t.x * side),
        Rot.fromAngle(atan2(t.y, t.x)),
      )
      ..linearVelocity = Vector2.zero()
      ..angularVelocity = 0;
    car.trackIndex = i;
  }

  /// Coche abandonado: la grúa se lo lleva (deja de chocar y de dibujarse).
  void remove(SimCar car) {
    car.removed = true;
    car.body.isEnabled = false;
  }

  void dispose() => _world.destroy();

  /// Modelo de neumático clásico de vista cenital: el agarre anula la
  /// velocidad lateral hasta su límite; si te pasas, el coche desliza.
  void _drive(SimCar car, CarControls c) {
    final limits = track.car;
    final body = car.body;
    final yaw = body.angle;
    final f = Vector2(cos(yaw), sin(yaw)), l = Vector2(-sin(yaw), cos(yaw));
    final v = body.linearVelocity;
    final vf = v.dot(f), vl = v.dot(l), speed = v.length;
    final surfaceGrip = _surfaceGrip[car.surface]!;
    // más carga aerodinámica a más velocidad: un F1 agarra más rápido que lento
    final grip =
        limits.aLat *
        (0.9 + 0.2 * min(1, speed / limits.vMax)) *
        car.damage.gripFactor *
        surfaceGrip;

    final maxDv = grip * simDt;
    body.applyLinearImpulse(l * (carMass * (-vl).clamp(-maxDv, maxDv)));
    car.slip = vl.abs();

    var dv = 0.0;
    final topSpeed = limits.vMax * car.damage.powerFactor;
    if (c.throttle > 0 && vf > -0.5) {
      final fade = max(0.0, 1 - (vf / topSpeed) * (vf / topSpeed));
      dv +=
          min(
            limits.aTraction * c.throttle * car.damage.powerFactor * fade,
            grip,
          ) *
          simDt;
    }
    if (c.brake > 0 && vf > 0.5) {
      dv -= min(limits.aBrake * c.brake * surfaceGrip * simDt, vf);
    } else if (c.brake > 0 && vf > -_reverseMax) {
      dv -=
          _reverseAccel *
          c.brake *
          simDt; // marcha atrás para salir de un atasco
    }
    dv -= vf.sign * min(vf.abs(), _surfaceDrag[car.surface]! * simDt);
    body.applyLinearImpulse(f * (carMass * dv));

    car.steerAngle = c.steer.clamp(-1.0, 1.0) * maxSteerAngle(speed);
    final omegaMax = grip / max(vf.abs(), 1);
    final omegaTarget = (vf * tan(car.steerAngle) / wheelbase).clamp(
      -omegaMax,
      omegaMax,
    );
    final control = car.slip > _slideThreshold ? _slideYawControl : 1.0;
    final w = body.angularVelocity;
    body.angularVelocity =
        w + (omegaTarget - w) * min(1, _yawRate * simDt) * control;
  }

  List<CrashEvent> _crashes() {
    final events = <CrashEvent>[];
    for (final hit in _world.contactEvents.hit) {
      final a = hit.shapeA.body.userData, b = hit.shapeB.body.userData;
      final involved = [a, b].whereType<SimCar>().toList();
      if (involved.isEmpty) continue;
      // impulso ≈ masa reducida × velocidad de choque × (1 + rebote)
      final impulse = involved.length == 2
          ? carMass / 2 * hit.approachSpeed * (1 + _carRestitution)
          : carMass * hit.approachSpeed * (1 + _wallRestitution);
      for (final car in involved) {
        final ahead =
            (hit.point.x - car.x) * cos(car.yaw) +
            (hit.point.y - car.y) * sin(car.yaw);
        car.damage = car.damage.applyImpact(
          impulse,
          frontal: ahead > carHalfLength / 2,
        );
      }
      if (hit.approachSpeed >= _crashEventSpeed) {
        events.add(
          CrashEvent(
            x: hit.point.x,
            y: hit.point.y,
            impulse: impulse,
            carIds: [for (final c in involved) c.id],
          ),
        );
      }
    }
    return events;
  }

  /// Barreras como cadenas de un solo lado (Box2D v3 choca por la derecha de
  /// cada segmento): la izquierda va en el sentido de la pista y la derecha al revés.
  void _buildWalls() {
    final n = track.sampleCount;
    Vector2 wall(int i, int side) {
      final p = track.pts[i],
          t = track.tangentAt(i),
          d = track.wallAt(i, side) * side;
      return Vector2(p.x - t.y * d, p.y + t.x * d);
    }

    final walls = _world.createBody();
    final material = SurfaceMaterial(
      friction: 0.3,
      restitution: _wallRestitution,
    );
    walls.createChain(
      ChainDef(
        points: [for (var i = 0; i < n; i++) wall(i, 1)],
        isLoop: true,
        materials: [material],
      ),
    );
    walls.createChain(
      ChainDef(
        points: [for (var i = n - 1; i >= 0; i--) wall(i, -1)],
        isLoop: true,
        materials: [material],
      ),
    );
  }
}

double _dist(double ax, double ay, double bx, double by) =>
    sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by));
