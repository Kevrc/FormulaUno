import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/race_session.dart';
import 'package:formula_uno/logic/race_simulation.dart';
import 'package:formula_uno/ui/game_web_view.dart';
import 'package:webview_flutter/webview_flutter.dart';

enum RaceCamera { chase, cockpit }

/// Lo que la pantalla de carrera le pide al render 3D, traducido a llamadas a
/// `window.F1` de render.js. La vista real es un WebView; en pruebas basta con
/// [connect] a un [JsRunner] falso y pasar a [onMessage] lo que diría la página.
class RaceViewController {
  RaceViewController({
    required this.trackId,
    required this.colors,
    required this.playerIndex,
  });

  static const framesPerSecond = 30;

  final String trackId;
  final List<Color> colors;
  final int playerIndex;
  final _ready = Completer<void>();
  JsRunner? _run;

  /// Último FPS que midió la página (solo informativo, para depurar).
  int? fps;

  Future<void> get ready => _ready.future;
  bool get isReady => _ready.isCompleted;

  void connect(JsRunner run) => _run = run;

  /// No se pudo abrir la vista (por ejemplo, el servidor local no arrancó).
  void fail(Object error) {
    if (!isReady) _ready.completeError(error);
  }

  void _init() {
    final config = {
      'track': trackId,
      'cars': [
        for (final c in colors) {'color': cssHex(c)},
      ],
      'player': playerIndex,
      'hz': framesPerSecond,
    };
    _send('F1.init(${jsonEncode(config)})');
  }

  /// Mensajes de la página: `loaded` (render.js listo para recibir la pista),
  /// `ready` (pista y coches cargados), `error` y `fps`.
  void onMessage(String raw) {
    final Map<String, dynamic> message;
    try {
      message = jsonDecode(raw) as Map<String, dynamic>;
    } on FormatException {
      return; // la página solo manda JSON; otra cosa no es nuestra
    }
    switch (message['type']) {
      case 'loaded':
        _init();
      case 'ready' when !isReady:
        _ready.complete();
      case 'error':
        fail(StateError('${message['message']}'));
      case 'fps':
        fps = message['fps'] as int?;
    }
  }

  void frame(RaceSnapshot snapshot) {
    if (!isReady) return;
    final values = [
      for (final c in snapshot.cars) ...[
        c.x.toStringAsFixed(2),
        c.y.toStringAsFixed(2),
        c.yaw.toStringAsFixed(3),
        c.steer.toStringAsFixed(3),
        c.speed.toStringAsFixed(1),
        c.slip.toStringAsFixed(1),
        (c.visible ? 1 : 0) | (c.wingBroken ? 2 : 0) | _groundFlag(c.surface),
      ],
    ];
    _send('F1.frame([${values.join(',')}])');
  }

  void crash(CrashEvent e) {
    if (!isReady) return;
    _send(
      'F1.crash(${e.x.toStringAsFixed(2)},${e.y.toStringAsFixed(2)},'
      '${e.impulse.round()})',
    );
  }

  void camera(RaceCamera mode) {
    if (isReady) _send("F1.camera('${mode.name}')");
  }

  // shortcut: un error de JavaScript en una pose se ignora; la siguiente la corrige.
  void _send(String js) => _run?.call(js).ignore();

  /// render.js: 4 = pasto, 8 = grava (más bajos que el asfalto y los pianos).
  static int _groundFlag(Surface s) => switch (s) {
    Surface.grass => 4,
    Surface.gravel => 8,
    Surface.asphalt || Surface.kerb => 0,
  };
}

/// El WebView que dibuja la carrera con three.js. No simula nada: recibe poses.
class RaceView3D extends StatefulWidget {
  const RaceView3D({super.key, required this.controller});

  final RaceViewController controller;

  @override
  State<RaceView3D> createState() => _RaceView3DState();
}

class _RaceView3DState extends State<RaceView3D> {
  WebViewController? _web;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final (WebViewController, Uri) opened;
    try {
      opened = await openGamePage(
        path: '/index.html',
        query: kDebugMode ? {'debug': '1'} : null,
        channel: 'F1Bridge',
        onMessage: widget.controller.onMessage,
      );
    } on SocketException catch (e) {
      widget.controller.fail(e);
      return;
    }
    final (web, page) = opened;
    if (!mounted) return;
    widget.controller.connect(web.runJavaScript);
    setState(() => _web = web);
    await web.loadRequest(page);
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    if (web == null) return const ColoredBox(color: Color(0xFF0B0D12));
    return WebViewWidget(controller: web);
  }
}
