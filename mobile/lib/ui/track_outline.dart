import 'dart:math';
import 'dart:ui';

import 'package:formula_uno/domain/track_data.dart';

/// El circuito escalado a una caja de pantalla. Lo usan el minimapa del HUD y
/// las tarjetas de circuito del menú.
class TrackProjection {
  factory TrackProjection(TrackData track, Size size) {
    var (minX, minY, maxX, maxY) = (
      double.infinity,
      double.infinity,
      -double.infinity,
      -double.infinity,
    );
    for (final p in track.pts) {
      minX = min(minX, p.x);
      maxX = max(maxX, p.x);
      minY = min(minY, p.y);
      maxY = max(maxY, p.y);
    }
    final scale = min(size.width / (maxX - minX), size.height / (maxY - minY));
    return TrackProjection._(
      track,
      minX,
      minY,
      scale,
      (size.width - (maxX - minX) * scale) / 2,
      (size.height - (maxY - minY) * scale) / 2,
      size.height,
    );
  }

  TrackProjection._(
    this.track,
    this._minX,
    this._minY,
    this._scale,
    this._dx,
    this._dy,
    this._height,
  );

  final TrackData track;
  final double _minX, _minY, _scale, _dx, _dy, _height;

  /// La simulación tiene la Y hacia arriba; la pantalla, hacia abajo.
  Offset at(double x, double y) =>
      Offset(_dx + (x - _minX) * _scale, _height - _dy - (y - _minY) * _scale);

  /// Trazado cerrado (una de cada 4 muestras basta para dibujarlo).
  Path outline() {
    final first = at(track.pts.first.x, track.pts.first.y);
    final path = Path()..moveTo(first.dx, first.dy);
    for (var i = 4; i < track.pts.length; i += 4) {
      final o = at(track.pts[i].x, track.pts[i].y);
      path.lineTo(o.dx, o.dy);
    }
    return path..close();
  }
}
