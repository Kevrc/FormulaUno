import 'dart:math';

/// La vuelta simulada dura 8 s reales; el cronómetro va acelerado para llegar al
/// tiempo final justo al terminar.
const simulatedLapDuration = Duration(seconds: 8);
const minSimulatedLapMs = 60000;
const maxSimulatedLapMs = 95000;

/// Tiempo aleatorio entre 60 000 y 95 000 ms, ambos incluidos.
int randomLapMs(Random random) =>
    minSimulatedLapMs +
    random.nextInt(maxSimulatedLapMs - minSimulatedLapMs + 1);

/// Lo que marca el cronómetro acelerado tras `elapsed` de tiempo real.
int displayedLapMs(Duration elapsed, int lapMs) {
  final progress = elapsed.inMicroseconds / simulatedLapDuration.inMicroseconds;
  return (lapMs * progress.clamp(0.0, 1.0)).round();
}
