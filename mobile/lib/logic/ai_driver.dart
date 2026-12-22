// Piloto automático de los rivales.
//
// Persecución pura sobre la línea central y la velocidad objetivo del perfil
// que calculó Blender (frena antes de las curvas), multiplicada por la
// habilidad del piloto. Adelanta abriéndose a un lado si el de delante va más
// lento y a veces comete errores (frenar tarde), que es lo que provoca choques
// "naturales". Todo con un Random con semilla: la carrera es reproducible.

import 'dart:math';

import 'package:formula_uno/logic/race_simulation.dart';

const _lookaheadBase = 6.0; // m
const _lookaheadPerSpeed = 0.35; // s
const _overtakeOffset = 3.0; // m al lado del coche que adelanta
const _overtakeMargin = 1.0; // m/s más rápido que el de delante para intentarlo
const _towSamples = 20; // 40 m
const _towLane = 4.5; // m: el rebufo sigue mientras sale a su lado
const _towBoost = 1.035;
const _overtakeMaxKappa = 0.003; // solo adelanta donde el radio pasa de ~330 m
const _edgeMargin = 2.5; // m que deja hasta la línea blanca
const _overtakeHoldSteps =
    300; // 5 s abierto: le da para completar el adelantamiento
const _aheadSamples = 15; // 30 m: coche "delante" que puede estorbar
// m: más cerca que esto lateralmente, están en la misma línea
const _laneWidth = 2.6;
const _alongsideSamples = 2; // ±4 m entre centros: las carrocerías se solapan
const _sideGap = 3.2; // m entre centros para no tocarse (2 m de ancho + aire)
const _sideStep = 0.06; // m por paso al apartarse del de al lado
const _followSamples = 25; // 50 m: a quién mira para guardar distancia
const _followMinGap = 3.0; // m entre alerón y difusor, parado
const _followTime = 0.25; // s de separación a velocidad
const _followGain = 0.6; // 1/s: m/s más lento por cada metro que le falta
const _offsetReturn = 0.03; // m por paso al volver a la línea
const _offsetReturnCorner = 0.08;
const _mistakeChance = 0.0002; // por paso en curva: ~1 error cada 3 vueltas
const _mistakeOverspeed = 1.18; // se pasa de frenada: se va largo o a la grava
const _mistakeSteps = 90; // 1,5 s pasado de frenada

class AiDriver {
  AiDriver({required this.skill, required this._rng, this.mistakes = true});

  /// Fracción de la velocidad ideal a la que va (0,90–0,96).
  final double skill;
  final bool mistakes;
  final Random _rng;

  double _offset = 0;
  int _holdSteps = 0;
  int _mistakeLeft = 0;

  CarControls drive(SimCar me, List<SimCar> others, RaceSimulation sim) {
    final track = sim.track;
    final n = track.sampleCount;
    final i = me.trackIndex;
    final speed = me.speed;

    _updateOffset(me, others, sim);
    final ahead = ((_lookaheadBase + _lookaheadPerSpeed * speed) / track.step)
        .round();
    final t = (i + ahead) % n;
    final tan = track.tangentAt(t);
    final tx = track.pts[t].x - tan.y * _offset,
        ty = track.pts[t].y + tan.x * _offset;
    final dx = tx - me.x, dy = ty - me.y;
    final localX = dx * cos(me.yaw) + dy * sin(me.yaw);
    final localY = -dx * sin(me.yaw) + dy * cos(me.yaw);
    final dist = max(1.0, sqrt(dx * dx + dy * dy));
    final alpha = atan2(localY, localX);
    final wheel = atan(2 * wheelbase * sin(alpha) / dist);
    final steer = (wheel / maxSteerAngle(speed)).clamp(-1.0, 1.0);

    if (_mistakeLeft > 0) {
      _mistakeLeft--;
    } else if (mistakes &&
        track.kappa[i].abs() > 0.004 &&
        _rng.nextDouble() < _mistakeChance) {
      _mistakeLeft = _mistakeSteps;
    }
    final overspeed = _mistakeLeft > 0 ? _mistakeOverspeed : 1.0;
    // rebufo: detrás de otro (en su línea o saliendo a adelantarlo) va algo más rápido
    final tow = _carAhead(me, others, n, samples: _towSamples, lane: _towLane);
    final target = min(
      track.speed[(i + 2) % n] *
          skill *
          overspeed *
          (tow == null ? 1 : _towBoost),
      _followSpeed(me, others, track.step, n),
    );
    final err = target - me.forwardSpeed;
    return CarControls(
      steer: steer,
      throttle: (err * 0.6).clamp(0.0, 1.0),
      brake: (-err * 0.25).clamp(0.0, 1.0),
    );
  }

  /// Si hay un coche más lento delante en la misma línea, se abre al lado con
  /// más sitio; en curva no lo intenta (ahí se tocarían y saldrían los dos).
  /// Con un coche a la par, deja sitio en vez de volver a la línea encima de él.
  void _updateOffset(SimCar me, List<SimCar> others, RaceSimulation sim) {
    final track = sim.track;
    final room = track.roadHalf - _edgeMargin;
    final beside = _alongside(me, others, track.sampleCount);
    if (beside != null) {
      final away = me.lateral >= beside.lateral ? 1 : -1;
      final want = (beside.lateral + away * _sideGap).clamp(-room, room);
      _offset += (want - _offset).clamp(-_sideStep, _sideStep);
      return;
    }
    final blocker = _carAhead(me, others, track.sampleCount);
    final straight = track.kappa[me.trackIndex].abs() < _overtakeMaxKappa;
    // le pasa si, libre, iría más rápido que él (pegado detrás va a su ritmo)
    final freeSpeed = track.speed[me.trackIndex] * skill * _towBoost;
    if (blocker != null &&
        straight &&
        freeSpeed > blocker.forwardSpeed + _overtakeMargin) {
      final side = blocker.lateral > 0 ? -1 : 1;
      _offset = (blocker.lateral + side * _overtakeOffset).clamp(-room, room);
      _holdSteps = _overtakeHoldSteps;
    } else if (_holdSteps > 0 && straight) {
      _holdSteps--;
    } else {
      // en curva vuelve a la línea más rápido: abierto ahí se sale de pista
      final rate = straight ? _offsetReturn : _offsetReturnCorner;
      _offset -= _offset.sign * min(_offset.abs(), rate);
    }
  }

  /// Detrás de otro en su misma línea guarda distancia en vez de empujarlo:
  /// pegados, la fricción los une y ninguno de los dos puede girar.
  double _followSpeed(SimCar me, List<SimCar> others, double step, int n) {
    final leader = _carAhead(me, others, n, samples: _followSamples);
    if (leader == null) return double.infinity;
    final gap =
        ((leader.trackIndex - me.trackIndex) % n) * step - 2 * carHalfLength;
    final wanted = _followMinGap + _followTime * me.forwardSpeed;
    return leader.forwardSpeed + (gap - wanted) * _followGain;
  }

  /// Un coche rueda con rueda (las carrocerías se solapan): los dos se apartan.
  /// Uno que solo viene pegado detrás no cuenta; ese lo resuelve [_blocked].
  SimCar? _alongside(SimCar me, List<SimCar> others, int n) {
    for (final o in others) {
      if (o == me || o.removed) continue;
      final gap = (o.trackIndex - me.trackIndex) % n;
      final level = gap <= _alongsideSamples || gap >= n - _alongsideSamples;
      if (level && (o.lateral - me.lateral).abs() < _sideGap) return o;
    }
    return null;
  }

  SimCar? _carAhead(
    SimCar me,
    List<SimCar> others,
    int n, {
    int samples = _aheadSamples,
    double lane = _laneWidth,
  }) {
    SimCar? nearest;
    var best = samples + 1;
    for (final o in others) {
      if (o == me || o.removed) continue;
      final gap = (o.trackIndex - me.trackIndex) % n;
      if (gap > 0 && gap < best && (o.lateral - me.lateral).abs() < lane) {
        best = gap;
        nearest = o;
      }
    }
    return nearest;
  }
}
