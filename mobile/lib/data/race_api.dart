import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:formula_uno/domain/models.dart';
import 'package:http/http.dart' as http;

/// No hubo respuesta del servidor (sin red, servidor apagado, tiempo agotado).
class NetworkException implements Exception {
  const NetworkException(this.cause);

  final Object cause;

  @override
  String toString() => 'NetworkException: $cause';
}

/// El servidor respondió, pero con un error (`{ "error": { "code", "message" } }`).
class ApiException implements Exception {
  const ApiException(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;

  @override
  String toString() => 'ApiException($status, $code): $message';
}

/// Único sitio de la app que hace HTTP. Traduce JSON ⇄ tipos del dominio.
class RaceApi {
  RaceApi(
    this._client,
    this._baseUrl, {
    this.timeout = const Duration(seconds: 10),
  });

  final http.Client _client;
  final Uri _baseUrl;

  /// `http` no trae tiempo límite: sin él, una red caída dejaría el botón bloqueado.
  final Duration timeout;

  Future<List<BatchResult>> syncBatch(List<LocalLap> laps) async {
    final body = await _send(
      () => _client.post(
        _baseUrl.resolve('/sync/batch'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({
          'laps': [for (final lap in laps) lap.toJson()],
        }),
      ),
    );
    return [
      for (final r in body['results'] as List)
        BatchResult(
          r['id'] as String,
          r['status'] as String,
          r['reason'] as String?,
        ),
    ];
  }

  Future<RemoteLeaderboard> leaderboard(
    String trackId, {
    String? updatedAfter,
  }) async {
    final uri = _baseUrl
        .resolve('/leaderboard')
        .replace(
          queryParameters: {
            'track_id': trackId,
            'updated_after': ?updatedAfter,
          },
        );
    final body = await _send(() => _client.get(uri));
    return RemoteLeaderboard(
      trackId: body['track_id'] as String,
      changed: body['changed'] as bool,
      serverTime: body['server_time'] as String,
      entries: [
        for (final e in body['entries'] as List)
          BoardEntry(
            position: e['position'] as int,
            driverId: e['driver_id'] as String,
            bestLapMs: e['best_lap_ms'] as int,
            points: e['points'] as int,
          ),
      ],
    );
  }

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException catch (e) {
      throw NetworkException(e);
    } on SocketException catch (e) {
      throw NetworkException(e);
    } on http.ClientException catch (e) {
      throw NetworkException(e);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw ApiException(
        response.statusCode,
        'invalid_response',
        'respuesta no es JSON',
      );
    }
    if (response.statusCode != 200) {
      final error = decoded is Map ? decoded['error'] : null;
      throw ApiException(
        response.statusCode,
        error is Map ? '${error['code']}' : 'http_${response.statusCode}',
        error is Map ? '${error['message']}' : 'error del servidor',
      );
    }
    return decoded as Map<String, dynamic>;
  }
}
