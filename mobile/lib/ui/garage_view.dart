import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:formula_uno/ui/game_web_view.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Lo que el menú le pide al garaje 3D, traducido a `window.Garage` de
/// garage.js. Como el de la carrera: en pruebas basta un [JsRunner] falso.
class GarageController {
  GarageController(this._team, {required this.onReady, required this.onError});

  /// El coche ya está cargado y entrando.
  final VoidCallback onReady;

  /// La página no pudo cargar el coche.
  final VoidCallback onError;
  String _team;
  JsRunner? _run;

  void connect(JsRunner run) => _run = run;

  /// Mensajes de la página: `loaded` (lista para cargar el coche), `ready` y `error`.
  void onMessage(String raw) {
    final Object? message;
    try {
      message = jsonDecode(raw);
    } on FormatException {
      return; // la página solo manda JSON; otra cosa no es nuestra
    }
    if (message is! Map) return;
    switch (message['type']) {
      case 'loaded':
        _send('Garage.init(${jsonEncode({'color': _color(_team)})})');
      case 'ready':
        onReady();
      case 'error':
        onError();
    }
  }

  /// El coche de otra escudería entra rodando: por la derecha si va después
  /// en el catálogo. Entre compañeros de equipo el coche es el mismo y no se mueve.
  void select(Driver driver) {
    final from = teams.indexOf(_team);
    final to = teams.indexOf(driver.team);
    if (to == from) return;
    _team = driver.team;
    _send("Garage.show('${_color(_team)}', ${(to - from).sign})");
  }

  /// Con el menú tapado por la carrera no se dibuja.
  void pause(bool paused) => _send('Garage.pause($paused)');

  static String _color(String team) => cssHex(teamColors[team] ?? Colors.grey);

  // shortcut: un error de JavaScript se ignora; el siguiente cambio lo corrige.
  void _send(String js) => _run?.call(js).ignore();
}

/// El garaje del menú: el monoplaza de la escudería de [driver] en 3D, con el
/// mismo motor y el mismo modelo que la carrera.
class GarageView extends StatefulWidget {
  const GarageView({super.key, required this.driver});

  final Driver driver;

  @override
  State<GarageView> createState() => _GarageViewState();
}

class _GarageViewState extends State<GarageView> {
  late final _garage = GarageController(
    widget.driver.team,
    onReady: () => _setState(() => _ready = true),
    onError: _fail,
  );
  WebViewController? _web;
  bool _ready = false;
  bool _failed = false;
  bool? _visible;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final (WebViewController, Uri) opened;
    try {
      opened = await openGamePage(
        path: '/garage.html',
        channel: 'GarageBridge',
        onMessage: _garage.onMessage,
      );
    } on SocketException {
      _fail();
      return;
    }
    final (web, page) = opened;
    if (!mounted) return;
    _garage.connect(web.runJavaScript);
    setState(() => _web = web);
    await web.loadRequest(page);
  }

  void _fail() => _setState(() => _failed = true);

  void _setState(VoidCallback change) {
    if (mounted) setState(change);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // TickerMode se apaga cuando otra pantalla (la carrera) tapa el menú
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _visible) return;
    _visible = visible;
    _garage.pause(!visible);
  }

  @override
  void didUpdateWidget(GarageView old) {
    super.didUpdateWidget(old);
    _garage.select(widget.driver);
  }

  @override
  Widget build(BuildContext context) {
    final web = _web;
    if (_failed) {
      return Image.asset(
        'assets/images/car.png',
        fit: BoxFit.contain,
        excludeFromSemantics: true,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        // solo se mira: deslizar y tocar son del menú
        if (web != null) IgnorePointer(child: WebViewWidget(controller: web)),
        // la primera vez WebKit tarda en arrancar: que no parezca un hueco
        if (!_ready)
          const ColoredBox(
            color: asphalt,
            child: Center(child: CircularProgressIndicator(color: racingRed)),
          ),
      ],
    );
  }
}
