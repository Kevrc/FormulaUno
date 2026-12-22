import 'dart:convert';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:formula_uno/domain/track_data.dart';

/// Lee `assets/game/tracks/<id>.json` (lo exporta Blender con `--game`).
Future<TrackData> loadTrackAsset(String trackId) async {
  final String raw;
  try {
    raw = await rootBundle.loadString('assets/game/tracks/$trackId.json');
  } on FlutterError {
    throw FormatException('La app no trae el circuito $trackId');
  }
  return TrackData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}
