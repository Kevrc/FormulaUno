// Circuito del juego tal como lo exporta Blender (assets/game/tracks/<id>.json).
//
// Vive en el dominio porque las reglas del juego (límites de pista, superficies,
// checkpoints, parrilla) se definen sobre esta geometría. Ni la física ni el
// render deciden dónde acaba la pista: los dos la leen de aquí.

import 'dart:math';

typedef Point2 = ({double x, double y});

enum Surface { asphalt, kerb, gravel, grass }

/// Límites del coche con los que Blender calculó el perfil de velocidad.
/// La simulación usa estos mismos números: una sola fuente de verdad.
class CarLimits {
  const CarLimits({
    required this.vMax,
    required this.aLat,
    required this.aBrake,
    required this.aTraction,
  });

  final double vMax;
  final double aLat;
  final double aBrake;
  final double aTraction;
}

class GridSlot {
  const GridSlot(this.x, this.y, this.yaw);

  final double x;
  final double y;
  final double yaw;
}

class TrackData {
  TrackData._({
    required this.id,
    required this.step,
    required this.roadHalf,
    required this.kerbWidth,
    required this.car,
    required this.pts,
    required this.kappa,
    required this.speed,
    required this.wallLeft,
    required this.wallRight,
    required this.kerb,
    required this.gravel,
    required this.checkpoints,
    required this.grid,
  });

  /// Muestras a cada lado que mira [nearestIndex] con pista: a 80 m/s un coche
  /// avanza 1,3 m por paso, así que 60 m de ventana sobran.
  static const searchWindow = 30;

  final String id;
  final double step;
  final double roadHalf;
  final double kerbWidth;
  final CarLimits car;
  final List<Point2> pts;
  final List<double> kappa;
  final List<double> speed;
  final List<double> wallLeft;
  final List<double> wallRight;
  final List<bool> kerb;
  final List<int> gravel;
  final List<int> checkpoints;
  final List<GridSlot> grid;

  int get sampleCount => pts.length;
  double get length => sampleCount * step;

  /// Valida el archivo al cargarlo: un JSON roto debe fallar aquí con un
  /// mensaje claro, no a mitad de carrera con un índice fuera de rango.
  factory TrackData.fromJson(Map<String, dynamic> json) {
    final pts = [
      for (final p in _list(json, 'pts'))
        if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
          (x: (p[0] as num).toDouble(), y: (p[1] as num).toDouble())
        else
          throw const FormatException('pts: cada punto debe ser [x, y]'),
    ];
    final n = pts.length;
    List<double> perSample(String key) {
      final values = _numbers(json, key);
      if (values.length != n) {
        throw FormatException(
          '$key: ${values.length} valores para $n muestras',
        );
      }
      return values;
    }

    final checkpoints = _numbers(
      json,
      'checkpoints',
    ).map((v) => v.toInt()).toList();
    final ordered = [
      for (var i = 1; i < checkpoints.length; i++)
        checkpoints[i] > checkpoints[i - 1],
    ];
    if (checkpoints.length < 2 ||
        checkpoints.first != 0 ||
        ordered.contains(false) ||
        checkpoints.last >= n) {
      throw const FormatException(
        'checkpoints: al menos 2, empezando en la meta (0) y crecientes',
      );
    }
    final car = json['car'];
    if (car is! Map<String, dynamic>) {
      throw const FormatException('car: faltan los límites del coche');
    }
    return TrackData._(
      id: _string(json, 'id'),
      step: _number(json, 'step'),
      roadHalf: _number(json, 'road_half'),
      kerbWidth: _number(json, 'kerb_width'),
      car: CarLimits(
        vMax: _number(car, 'v_max'),
        aLat: _number(car, 'a_lat'),
        aBrake: _number(car, 'a_brake'),
        aTraction: _number(car, 'a_traction'),
      ),
      pts: List.unmodifiable(pts),
      kappa: List.unmodifiable(perSample('kappa')),
      speed: List.unmodifiable(perSample('speed')),
      wallLeft: List.unmodifiable(perSample('wall_left')),
      wallRight: List.unmodifiable(perSample('wall_right')),
      kerb: List.unmodifiable(perSample('kerb').map((v) => v != 0)),
      gravel: List.unmodifiable(perSample('gravel').map((v) => v.sign.toInt())),
      checkpoints: List.unmodifiable(checkpoints),
      grid: List.unmodifiable([
        for (final g in _list(json, 'grid'))
          if (g is List && g.length == 3 && g.every((v) => v is num))
            GridSlot(
              (g[0] as num).toDouble(),
              (g[1] as num).toDouble(),
              (g[2] as num).toDouble(),
            )
          else
            throw const FormatException(
              'grid: cada hueco debe ser [x, y, yaw]',
            ),
      ]),
    );
  }

  /// Muestra de la línea central más cercana a (x, y). Con [hint] (la del paso
  /// anterior) solo busca alrededor: así cuesta lo mismo en un circuito de 4 km.
  int nearestIndex(double x, double y, {int? hint}) {
    final n = sampleCount;
    var best = hint ?? 0;
    var bestD = double.infinity;
    final from = hint == null ? 0 : hint - searchWindow;
    final to = hint == null ? n - 1 : hint + searchWindow;
    for (var k = from; k <= to; k++) {
      final i = k % n;
      final dx = pts[i].x - x, dy = pts[i].y - y;
      final d = dx * dx + dy * dy;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  Point2 tangentAt(int i) {
    final n = sampleCount;
    final a = pts[(i - 1) % n], b = pts[(i + 1) % n];
    final dx = b.x - a.x, dy = b.y - a.y;
    final len = sqrt(dx * dx + dy * dy);
    return (x: dx / len, y: dy / len);
  }

  /// Distancia con signo a la línea central en la muestra [i]: + a la izquierda.
  double lateralOffset(double x, double y, int i) {
    final t = tangentAt(i);
    return (x - pts[i].x) * -t.y + (y - pts[i].y) * t.x;
  }

  double wallAt(int i, int side) => side > 0 ? wallLeft[i] : wallRight[i];

  /// Misma regla con la que Blender pinta pianos y grava (circuit.py).
  Surface surfaceAt(int i, double lateral) {
    final away = lateral.abs();
    if (away <= roadHalf) return Surface.asphalt;
    if (away <= roadHalf + kerbWidth && kerb[i]) return Surface.kerb;
    return gravel[i] == lateral.sign.toInt() ? Surface.gravel : Surface.grass;
  }

  /// Vuelta perfecta siguiendo el perfil de velocidad: el límite que ni la IA
  /// ni el jugador pueden batir por mucho.
  double idealLapSeconds() {
    var total = 0.0;
    for (var i = 0; i < sampleCount; i++) {
      total += step / ((speed[i] + speed[(i + 1) % sampleCount]) / 2);
    }
    return total;
  }
}

List<Object?> _list(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) throw FormatException('$key: se esperaba una lista');
  return value;
}

List<double> _numbers(Map<String, dynamic> json, String key) => [
  for (final v in _list(json, key))
    if (v is num)
      v.toDouble()
    else
      throw FormatException('$key: valor no numérico'),
];

double _number(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num) throw FormatException('$key: se esperaba un número');
  return value.toDouble();
}

String _string(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) throw FormatException('$key: se esperaba un texto');
  return value;
}
