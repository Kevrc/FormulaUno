// Posiciones en carrera. Regla del dominio: quien ya cruzó la meta final va
// delante (por orden de llegada); el resto, por lo que ha recorrido.
// Son posiciones solo del juego: el backend no las conoce (su clasificación es
// por mejor vuelta y la calcula `business` en el servidor).

class RaceEntry {
  const RaceEntry({
    required this.carId,
    required this.progress,
    this.finishedAtStep,
  });

  final String carId;

  /// Muestras de pista recorridas desde la salida.
  final int progress;

  /// Paso de simulación en que terminó la carrera (null si sigue corriendo).
  final int? finishedAtStep;
}

/// Ids de coche de P1 a PN. Un empate respeta el orden de entrada (la parrilla).
List<String> standings(List<RaceEntry> entries) {
  final ordered = entries.indexed.toList()
    ..sort((a, b) {
      final fa = a.$2.finishedAtStep, fb = b.$2.finishedAtStep;
      if (fa != null || fb != null) {
        if (fa == null) return 1;
        if (fb == null) return -1;
        if (fa != fb) return fa.compareTo(fb);
      }
      final byProgress = b.$2.progress.compareTo(a.$2.progress);
      return byProgress != 0 ? byProgress : a.$1.compareTo(b.$1);
    });
  return [for (final (_, e) in ordered) e.carId];
}
