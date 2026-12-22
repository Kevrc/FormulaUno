// Reglas de una vuelta: cuándo cuenta, cuánto duró y si es válida.
//
// Viven en el dominio y no en la física porque son las reglas del campeonato,
// igual que la regla de 40 s vive en `business` del backend: la simulación solo
// informa dónde está cada coche y estas reglas deciden. El tiempo se mide en
// pasos de simulación, nunca con el reloj del teléfono: así es exacto,
// reproducible en los tests y no cuenta las pausas.

import 'package:formula_uno/domain/track_data.dart';

/// Pasos de simulación por segundo (paso fijo de 1/60 s).
const simStepsPerSecond = 60;

/// Metros más allá de la línea blanca a partir de los cuales las cuatro ruedas
/// están fuera: como en la F1, salirse ahí invalida la vuelta.
const trackLimitsMargin = 1.0;

/// Avance máximo (en muestras) que se acepta como conducción normal en un paso.
/// Un salto mayor es una reaparición o un atajo: no pasa checkpoints ni la meta.
const maxForwardJump = 30;

class LapCompleted {
  const LapCompleted({
    required this.lapNumber,
    required this.lapMs,
    required this.valid,
  });

  final int lapNumber;
  final int lapMs;
  final bool valid;
}

/// Estado inmutable de las vueltas de un coche.
class LapState {
  const LapState({
    required this.index,
    required this.distance,
    required this.lapsCompleted,
    required this.nextCheckpoint,
    required this.valid,
    required this.lapStartStep,
  });

  /// Última muestra de la pista donde estaba el coche (null antes del primer paso).
  final int? index;

  /// Muestras recorridas desde la meta (negativo detrás de ella, en la parrilla).
  final int distance;
  final int lapsCompleted;

  /// Posición en `checkpoints` del próximo que hay que pasar.
  final int nextCheckpoint;
  final bool valid;
  final int lapStartStep;

  LapState copyWith({
    int? index,
    int? distance,
    int? lapsCompleted,
    int? nextCheckpoint,
    bool? valid,
    int? lapStartStep,
  }) => LapState(
    index: index ?? this.index,
    distance: distance ?? this.distance,
    lapsCompleted: lapsCompleted ?? this.lapsCompleted,
    nextCheckpoint: nextCheckpoint ?? this.nextCheckpoint,
    valid: valid ?? this.valid,
    lapStartStep: lapStartStep ?? this.lapStartStep,
  );
}

class LapRules {
  const LapRules({
    required this.checkpoints,
    required this.sampleCount,
    required this.trackLimit,
  });

  factory LapRules.forTrack(TrackData track) => LapRules(
    checkpoints: track.checkpoints,
    sampleCount: track.sampleCount,
    trackLimit: track.roadHalf + trackLimitsMargin,
  );

  final List<int> checkpoints;
  final int sampleCount;
  final double trackLimit;

  /// La vuelta 1 empieza al apagarse el semáforo ([step]), con el coche en la parrilla.
  LapState start({required int step}) => LapState(
    index: null,
    distance: 0,
    lapsCompleted: 0,
    nextCheckpoint: 1,
    valid: true,
    lapStartStep: step,
  );

  /// Avance del coche en el paso [step]: nuevo estado y, si cruzó la meta con
  /// todos los checkpoints en orden, la vuelta completada.
  ({LapState state, LapCompleted? lap}) advance(
    LapState s, {
    required int index,
    required double lateral,
    required int step,
  }) {
    final valid = s.valid && lateral.abs() <= trackLimit;
    final prev = s.index;
    if (prev == null) {
      final distance = index > sampleCount ~/ 2 ? index - sampleCount : index;
      return (
        state: s.copyWith(index: index, distance: distance, valid: valid),
        lap: null,
      );
    }
    final forward = (index - prev) % sampleCount;
    final delta = forward <= sampleCount ~/ 2 ? forward : forward - sampleCount;
    var next = s.nextCheckpoint;
    var crossedLine = false;
    if (delta > 0 && delta <= maxForwardJump) {
      while (next < checkpoints.length &&
          _passed(checkpoints[next], prev, delta)) {
        next++;
      }
      crossedLine = _passed(0, prev, delta);
    }
    final moved = s.copyWith(
      index: index,
      distance: s.distance + delta,
      nextCheckpoint: next,
      valid: valid,
    );
    if (!crossedLine || next < checkpoints.length) {
      return (state: moved, lap: null);
    }
    final lap = LapCompleted(
      lapNumber: s.lapsCompleted + 1,
      lapMs: ((step - s.lapStartStep) * 1000 / simStepsPerSecond).round(),
      valid: valid,
    );
    return (
      state: moved.copyWith(
        lapsCompleted: lap.lapNumber,
        nextCheckpoint: 1,
        valid: true,
        lapStartStep: step,
      ),
      lap: lap,
    );
  }

  /// Muestras recorridas desde la salida: lo que ordena la carrera.
  int progress(LapState s) => s.distance;

  bool _passed(int sample, int prev, int delta) {
    final ahead = (sample - prev) % sampleCount;
    return ahead >= 1 && ahead <= delta;
  }
}
