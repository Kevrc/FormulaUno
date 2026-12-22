import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/data/game_asset_server.dart';
import 'package:formula_uno/domain/damage.dart';
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/race_session.dart';
import 'package:formula_uno/logic/race_simulation.dart';
import 'package:formula_uno/ui/race_view_3d.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async {
    final text = files[key];
    if (text == null) throw FlutterError('no existe $key');
    return ByteData.sublistView(utf8.encode(text));
  }
}

Future<(int, String?, String)> _get(Uri uri) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(uri)).close();
    final body = await response.transform(utf8.decoder).join();
    return (response.statusCode, response.headers.contentType?.mimeType, body);
  } finally {
    client.close();
  }
}

RaceSnapshot _snapshot({Surface surface = Surface.asphalt}) => RaceSnapshot(
  phase: RacePhase.racing,
  lightsOn: 0,
  order: const ['a'],
  cars: [
    CarSnapshot(
      id: 'a',
      x: 1.234,
      y: -5,
      yaw: 0.5,
      steer: -0.1,
      wheelSpin: 0,
      speed: 42.25,
      slip: 3,
      wingBroken: true,
      visible: true,
      surface: surface,
    ),
  ],
  player: const PlayerHud(
    position: 1,
    lap: 1,
    currentLapMs: 0,
    currentLapValid: true,
    bestLapMs: null,
    lastLap: null,
    speedKmh: 152,
    damage: DamageState.none,
    retired: false,
  ),
);

void main() {
  group('GameAssetServer', () {
    late GameAssetServer server;

    setUp(() async {
      server = await GameAssetServer.start(
        _Bundle({
          'assets/game/index.html': '<html></html>',
          'assets/game/vendor/three.module.js': 'export {}',
        }),
      );
    });
    tearDown(() => server.close());

    test('sirve los archivos del juego con su tipo', () async {
      expect(await _get(server.uri('/index.html')), (
        200,
        'text/html',
        '<html></html>',
      ));
      final (status, type, _) = await _get(
        server.uri('/vendor/three.module.js'),
      );
      expect((status, type), (200, 'text/javascript'));
    });

    test('solo en 127.0.0.1', () {
      expect(server.uri('/index.html').host, '127.0.0.1');
    });

    test('404 a lo que no es del juego', () async {
      expect((await _get(server.uri('/falta.js'))).$1, 404);
      expect((await _get(server.uri('/secreto.txt'))).$1, 404);
      final escape = server
          .uri('/index.html')
          .replace(path: '/../pubspec.json');
      expect((await _get(escape)).$1, 404);
    });
  });

  group('RaceViewController', () {
    late List<String> sent;
    late RaceViewController view;

    setUp(() {
      sent = [];
      view = RaceViewController(
        trackId: 'trk-andino',
        colors: const [Color(0xFFD7263D), Color(0xFF00A19A)],
        playerIndex: 1,
      )..connect((js) async => sent.add(js));
    });

    test('al cargar la página le pide la pista y los colores', () {
      view.onMessage('{"type":"loaded"}');
      expect(sent.single, startsWith('F1.init('));
      final config = jsonDecode(
        sent.single.substring(8, sent.single.length - 1),
      );
      expect(config, {
        'track': 'trk-andino',
        'cars': [
          {'color': '#d7263d'},
          {'color': '#00a19a'},
        ],
        'player': 1,
        'hz': RaceViewController.framesPerSecond,
      });
    });

    test('no manda poses hasta que la pista está cargada', () async {
      view.frame(_snapshot());
      expect(sent, isEmpty);
      view.onMessage('{"type":"ready"}');
      await view.ready;
      view.frame(_snapshot());
      expect(sent.single, 'F1.frame([1.23,-5.00,0.500,-0.100,42.3,3.0,3])');
    });

    test('dice si el coche va por pasto o grava para apoyarlo más bajo', () {
      view.onMessage('{"type":"ready"}');
      view.frame(_snapshot(surface: Surface.grass));
      view.frame(_snapshot(surface: Surface.gravel));
      view.frame(_snapshot(surface: Surface.kerb));
      expect(sent.map((js) => js.split(',').last), ['7])', '11])', '3])']);
    });

    test('choques y cámara', () {
      view.onMessage('{"type":"ready"}');
      view.crash(
        const CrashEvent(x: 10, y: 20.5, impulse: 12345.6, carIds: ['a']),
      );
      view.camera(RaceCamera.cockpit);
      expect(sent, ['F1.crash(10.00,20.50,12346)', "F1.camera('cockpit')"]);
    });

    test('un error al cargar la pista llega a quien espera', () {
      view.onMessage('{"type":"error","message":"sin WebGL"}');
      expect(view.ready, throwsA(isA<StateError>()));
      view.onMessage('no es json');
    });
  });
}
