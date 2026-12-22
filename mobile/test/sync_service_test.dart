import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/data/lap_store.dart';
import 'package:formula_uno/data/local_database.dart';
import 'package:formula_uno/data/race_api.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/models.dart';
import 'package:formula_uno/logic/sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _serverTime = '2026-12-21T10:00:00.000000Z';

LocalLap _lap(String id, {int ms = 70000, String driver = 'drv-01'}) =>
    LocalLap(
      id: id,
      driverId: driver,
      trackId: 'trk-costa',
      lapMs: ms,
      recordedAt: '2026-12-21T09:00:00.123456Z',
    );

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

/// Servidor falso: responde al lote con `statusFor(id)` y a la clasificación con
/// una tabla fija. Guarda todas las peticiones para poder revisarlas.
class FakeServer {
  FakeServer({this.statusFor = _acceptAll});

  static (String, String?) _acceptAll(String id) => ('accepted', null);

  final (String, String?) Function(String id) statusFor;
  final requests = <http.Request>[];

  late final client = MockClient((request) async {
    requests.add(request);
    if (request.url.path == '/sync/batch') {
      final laps = (jsonDecode(request.body) as Map)['laps'] as List;
      return _json({
        'results': [
          for (final lap in laps)
            {
              'id': lap['id'],
              'status': statusFor(lap['id'] as String).$1,
              'reason': ?statusFor(lap['id'] as String).$2,
            },
        ],
      });
    }
    final trackId = request.url.queryParameters['track_id'];
    return _json({
      'track_id': trackId,
      'changed': true,
      'server_time': _serverTime,
      'entries': [
        if (trackId == 'trk-costa')
          {
            'position': 1,
            'driver_id': 'drv-01',
            'best_lap_ms': 70000,
            'points': 25,
          },
      ],
    });
  });

  List<List<String>> batchIds() => [
    for (final r in requests.where((r) => r.url.path == '/sync/batch'))
      [
        for (final lap in (jsonDecode(r.body) as Map)['laps'] as List)
          lap['id'] as String,
      ],
  ];
}

void main() {
  late Database db;
  late LapStore store;

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    db = await openLocalDatabase(databaseFactoryFfi, inMemoryDatabasePath);
    store = LapStore(db);
  });
  tearDown(() => db.close());

  SyncService serviceWith(http.Client client, {Duration? timeout}) =>
      SyncService(
        store,
        RaceApi(
          client,
          Uri.parse('http://api.test'),
          timeout: timeout ?? const Duration(seconds: 5),
        ),
      );

  test(
    'éxito: las pendientes quedan synced y se guarda la clasificación',
    () async {
      for (final id in ['a', 'b', 'c']) {
        await store.insertLap(_lap(id));
      }
      final server = FakeServer();

      final report = await serviceWith(server.client).sync();

      expect(report.sent, 3);
      expect(await store.pendingCount(), 0);
      final laps = await store.lapsForTrack('trk-costa');
      expect(laps.map((l) => l.status), everyElement(SyncStatus.synced));
      final board = await store.cachedLeaderboard('trk-costa');
      expect(board.single.driverId, 'drv-01');
      expect(await store.serverTime('trk-costa'), _serverTime);
      expect(await store.lastSyncAt(), isNotNull);
      final boardRequests = server.requests.where(
        (r) => r.url.path == '/leaderboard',
      );
      expect(boardRequests, hasLength(tracks.length));
    },
  );

  test(
    'el siguiente sync manda el server_time guardado como updated_after',
    () async {
      final server = FakeServer();
      final service = serviceWith(server.client);

      await service.sync();
      server.requests.clear();
      await service.sync();

      final sent = server.requests.map(
        (r) => r.url.queryParameters['updated_after'],
      );
      expect(sent, everyElement(_serverTime));
      expect(server.batchIds(), isEmpty, reason: 'sin pendientes no hay lote');
    },
  );

  test(
    'rechazo parcial: accepted/duplicate → synced, rejected → con motivo',
    () async {
      await store.insertLap(_lap('ok'));
      await store.insertLap(_lap('dup'));
      await store.insertLap(_lap('fast', ms: 39000));
      final server = FakeServer(
        statusFor: (id) => switch (id) {
          'dup' => ('duplicate', null),
          'fast' => ('rejected', 'lap_too_fast'),
          _ => ('accepted', null),
        },
      );

      final report = await serviceWith(server.client).sync();

      expect(report.rejected, 1);
      final byId = {
        for (final l in await store.lapsForTrack('trk-costa')) l.id: l,
      };
      expect(byId['ok']!.status, SyncStatus.synced);
      expect(byId['dup']!.status, SyncStatus.synced);
      expect(byId['fast']!.status, SyncStatus.rejected);
      expect(byId['fast']!.rejectReason, 'lap_too_fast');
      expect(await store.pendingCount(), 0);
    },
  );

  test(
    'fallo de red: siguen pendientes y el reintento no crea duplicados',
    () async {
      for (final id in ['a', 'b', 'c']) {
        await store.insertLap(_lap(id));
      }
      final offline = MockClient(
        (_) async => throw http.ClientException('sin red'),
      );

      await expectLater(
        serviceWith(offline).sync(),
        throwsA(isA<NetworkException>()),
      );
      expect(await store.pendingCount(), 3);
      expect(await store.serverTime('trk-costa'), isNull);

      final server = FakeServer();
      await serviceWith(server.client).sync();

      expect(server.batchIds(), [
        ['a', 'b', 'c'],
      ]);
      expect(await store.lapsForTrack('trk-costa'), hasLength(3));
      expect(await store.pendingCount(), 0);
    },
  );

  test(
    'un servidor que no responde se trata como fallo de red (timeout)',
    () async {
      await store.insertLap(_lap('a'));
      final hanging = MockClient((_) => Completer<http.Response>().future);

      await expectLater(
        serviceWith(hanging, timeout: const Duration(milliseconds: 50)).sync(),
        throwsA(isA<NetworkException>()),
      );
      expect(await store.pendingCount(), 1);
    },
  );

  test('un error del servidor (503) no marca ninguna vuelta', () async {
    await store.insertLap(_lap('a'));
    final failing = MockClient(
      (_) async => _json({
        'error': {'code': 'storage_unavailable', 'message': 'reintenta'},
      }, 503),
    );

    await expectLater(
      serviceWith(failing).sync(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.code,
          'code',
          'storage_unavailable',
        ),
      ),
    );
    expect(await store.pendingCount(), 1);
  });

  test('más de 500 pendientes se envían en lotes de 500 como máximo', () async {
    await db.transaction((txn) async {
      for (var i = 0; i < 501; i++) {
        await txn.insert('laps', {
          ..._lap('lap-$i').toJson(),
          'sync_status': 'pending',
        });
      }
    });
    final server = FakeServer();

    await serviceWith(server.client).sync();

    expect(server.batchIds().map((ids) => ids.length), [500, 1]);
    expect(await store.pendingCount(), 0);
  });
}
