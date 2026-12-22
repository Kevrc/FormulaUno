import 'dart:io';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';

/// Sirve `assets/game/` (three.js, render.js, GLB y JSON) al WebView del juego,
/// solo en 127.0.0.1 y solo GET de archivos del paquete de la app.
///
/// Por qué un servidor y no `file://`: los módulos ES de three.js no cargan desde
/// `file://` en los WebView de iOS y Android, y los assets de Flutter no tienen
/// ruta en disco. Todo sigue dentro de la app: funciona en modo avión.
class GameAssetServer {
  GameAssetServer._(this._server);

  final HttpServer _server;

  static Future<GameAssetServer>? _shared;

  static const _types = {
    '.html': 'text/html; charset=utf-8',
    // sin este tipo el WebView rechaza los módulos ES
    '.js': 'text/javascript; charset=utf-8',
    '.json': 'application/json',
    '.glb': 'model/gltf-binary',
  };

  /// Uno por proceso: se arranca la primera vez que se abre una carrera.
  static Future<GameAssetServer> shared() => _shared ??= start(rootBundle);

  static Future<GameAssetServer> start(AssetBundle bundle) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => _serve(request, bundle));
    return GameAssetServer._(server);
  }

  Uri uri(String file, [Map<String, String>? query]) => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: _server.port,
    path: file,
    queryParameters: query,
  );

  Future<void> close() => _server.close(force: true);

  static Future<void> _serve(HttpRequest request, AssetBundle bundle) async {
    final response = request.response;
    final path = request.uri.path;
    final dot = path.lastIndexOf('.');
    final type = dot < 0 ? null : _types[path.substring(dot)];
    if (request.method != 'GET' || type == null || path.contains('..')) {
      response.statusCode = HttpStatus.notFound;
      return response.close();
    }
    try {
      final data = await bundle.load('assets/game$path');
      response.headers.set(HttpHeaders.contentTypeHeader, type);
      response.add(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } on FlutterError {
      response.statusCode = HttpStatus.notFound; // no está en el paquete
    }
    return response.close();
  }
}
