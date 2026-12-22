import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:formula_uno/data/track_asset_loader.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/lap_rules.dart';
import 'package:formula_uno/domain/leaderboard_merge.dart' show formatLapMs;
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/race_session.dart';
import 'package:formula_uno/logic/race_simulation.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:formula_uno/ui/race_hud.dart';
import 'package:formula_uno/ui/race_view_3d.dart';

/// Solo para pruebas y demos (`--dart-define=AUTOPILOT=true`): la IA lleva tu
/// coche. En release es siempre `false`.
const autopilotEnabled = !kReleaseMode && bool.fromEnvironment('AUTOPILOT');

typedef RaceViewBuilder = Widget Function(RaceViewController controller);

const _maxCatchUpSteps =
    8; // si el teléfono se atrasa, la carrera va más lenta en vez de saltar
const _steerRate = 5.0; // cuánto tarda el volante en ir a tope: 1/5 s
const _hapticGap = Duration(milliseconds: 300);
const _toastTime = Duration(seconds: 3);

/// La carrera: 3D de fondo, HUD y mandos encima. Cada vuelta válida del jugador
/// se entrega a [onLap] en el momento (la app la guarda en SQLite como pending).
class RaceScreen extends StatefulWidget {
  const RaceScreen({
    super.key,
    required this.driver,
    required this.track,
    required this.onLap,
    this.viewBuilder = _realView,
    this.loadTrack = loadTrackAsset,
    this.autopilot = autopilotEnabled,
    this.seed,
  });

  final Driver driver;
  final Track track;
  final Future<void> Function(int lapMs) onLap;
  final RaceViewBuilder viewBuilder;
  final Future<TrackData> Function(String trackId) loadTrack;
  final bool autopilot;
  final int? seed;

  static Widget _realView(RaceViewController c) => RaceView3D(controller: c);

  @override
  State<RaceScreen> createState() => _RaceScreenState();
}

class _RaceScreenState extends State<RaceScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker = createTicker(_onTick);
  final _snapshot = ValueNotifier<RaceSnapshot?>(null);
  RaceSession? _session;
  RaceViewController? _view;
  TrackData? _track;
  String? _error;
  String? _toast;
  Timer? _toastTimer;
  bool _running = false;
  bool _paused = false;
  int _saved = 0;
  RaceCamera _camera = RaceCamera.chase;
  Duration _lastTick = Duration.zero;
  double _pendingTime = 0;
  int _stepsSinceFrame = 0;
  DateTime _lastHaptic = DateTime(2000);
  double _steer = 0;
  bool _left = false;
  bool _right = false;
  bool _throttle = false;
  bool _brake = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]),
    );
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final track = await widget.loadTrack(widget.track.id);
      await physicsReady;
      if (!mounted) return;
      final session = RaceSession(
        track: track,
        playerId: widget.driver.id,
        seed: widget.seed ?? DateTime.now().millisecondsSinceEpoch,
        autopilot: widget.autopilot,
      );
      final view = RaceViewController(
        trackId: widget.track.id,
        colors: [
          for (final id in session.gridOrder)
            teamColors[driverById(id).team] ?? Colors.grey,
        ],
        playerIndex: session.gridOrder.indexOf(widget.driver.id),
      );
      setState(() {
        _session = session;
        _view = view;
        _track = track;
      });
      _snapshot.value = session.snapshot();
      await view.ready;
      view.frame(session.snapshot());
      if (!mounted) return;
      setState(() => _running = true);
      unawaited(_ticker.start());
    } on Exception catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _onTick(Duration elapsed) {
    final session = _session;
    final view = _view;
    final dt =
        (elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond;
    _lastTick = elapsed;
    if (session == null || view == null || _paused) return;
    _pendingTime += dt;
    var steps = 0;
    while (_pendingTime >= simDt && steps < _maxCatchUpSteps) {
      _pendingTime -= simDt;
      steps++;
      _step(session, view);
    }
    if (steps == _maxCatchUpSteps) _pendingTime = 0;
    final snapshot = session.snapshot();
    _snapshot.value = snapshot;
    _stepsSinceFrame += steps;
    if (_stepsSinceFrame >=
        simStepsPerSecond ~/ RaceViewController.framesPerSecond) {
      view.frame(snapshot);
      _stepsSinceFrame = 0;
    }
    if (session.phase == RacePhase.finished) {
      view.frame(snapshot);
      _ticker.stop();
      setState(() {});
    }
  }

  void _step(RaceSession session, RaceViewController view) {
    final target = (_left ? 1.0 : 0.0) - (_right ? 1.0 : 0.0);
    _steer += (target - _steer).clamp(-_steerRate * simDt, _steerRate * simDt);
    final result = session.tick(
      CarControls(
        steer: _steer,
        throttle: _throttle ? 1 : 0,
        brake: _brake ? 1 : 0,
      ),
    );
    for (final crash in result.crashes) {
      view.crash(crash);
      if (crash.carIds.contains(widget.driver.id)) _buzz(crash.impulse);
    }
    for (final lap in result.playerLaps) {
      if (lap.valid) {
        unawaited(_save(lap));
      } else {
        _showToast(
          'Vuelta ${lap.lapNumber} invalidada: te saliste de los límites de pista',
        );
      }
    }
  }

  Future<void> _save(LapCompleted lap) async {
    try {
      await widget.onLap(lap.lapMs);
      _saved++;
      _showToast(
        'Vuelta ${lap.lapNumber}: ${formatLapMs(lap.lapMs)} · guardada',
      );
    } on Exception catch (e) {
      _showToast('No se pudo guardar la vuelta: $e');
    }
  }

  void _buzz(double impulse) {
    final now = DateTime.now();
    if (now.difference(_lastHaptic) < _hapticGap) return;
    _lastHaptic = now;
    unawaited(
      impulse > 15000
          ? HapticFeedback.heavyImpact()
          : HapticFeedback.mediumImpact(),
    );
  }

  void _showToast(String text) {
    if (!mounted) return;
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(_toastTime, () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _toggleCamera() {
    setState(
      () => _camera = _camera == RaceCamera.chase
          ? RaceCamera.cockpit
          : RaceCamera.chase,
    );
    _view?.camera(_camera);
  }

  void _setPaused(bool paused) => setState(() => _paused = paused);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final finished = _session?.phase == RacePhase.finished;
    if (state != AppLifecycleState.resumed && _running && !finished) {
      _setPaused(true);
    }
  }

  /// Teclado del ordenador (simulador o escritorio): flechas y C.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    final down = event is KeyDownEvent;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _left = down;
      case LogicalKeyboardKey.arrowRight:
        _right = down;
      case LogicalKeyboardKey.arrowUp:
        _throttle = down;
      case LogicalKeyboardKey.arrowDown:
        _brake = down;
      case LogicalKeyboardKey.keyC when down:
        _toggleCamera();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _toastTimer?.cancel();
    _session?.dispose();
    _snapshot.dispose();
    unawaited(SystemChrome.setPreferredOrientations(menuOrientations));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final session = _session;
    final track = _track;
    final finished = session?.phase == RacePhase.finished;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (view != null) widget.viewBuilder(view),
            if (_error != null)
              _Message(
                text: 'No se pudo abrir la carrera:\n$_error',
                onExit: _exit,
              )
            else if (!_running)
              const _Message(text: 'Preparando el circuito…', loading: true),
            if (session != null && track != null && _running)
              SafeArea(
                child: ValueListenableBuilder(
                  valueListenable: _snapshot,
                  builder: (context, snapshot, _) => snapshot == null
                      ? const SizedBox.shrink()
                      : Stack(
                          children: [
                            RaceHud(
                              snapshot: snapshot,
                              track: track,
                              laps: session.laps,
                              playerId: widget.driver.id,
                            ),
                            if (snapshot.phase == RacePhase.lights)
                              Align(
                                alignment: const Alignment(0, -0.35),
                                child: StartLights(lit: snapshot.lightsOn),
                              ),
                            if (snapshot.player.retired)
                              const Align(
                                child: _Banner('ABANDONO: motor destruido'),
                              ),
                          ],
                        ),
                ),
              ),
            if (_running && !finished) SafeArea(child: _controls()),
            if (_toast != null)
              Align(
                alignment: const Alignment(0, 0.15),
                child: _Banner(_toast!),
              ),
            if (_paused)
              _PauseMenu(onResume: () => _setPaused(false), onExit: _exit),
            if (finished && session != null)
              RaceResults(
                results: session.results(),
                playerId: widget.driver.id,
                savedLaps: _saved,
                onExit: _exit,
              ),
          ],
        ),
      ),
    );
  }

  Widget _controls() => Padding(
    padding: const EdgeInsets.all(12),
    child: Stack(
      children: [
        Positioned(
          left: 0,
          top: 92,
          child: Row(
            children: [
              IconButton.filledTonal(
                onPressed: () => _setPaused(true),
                icon: const Icon(Icons.pause),
                tooltip: 'Pausa',
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: _toggleCamera,
                icon: const Icon(Icons.videocam),
                tooltip: 'Cambiar cámara',
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.bottomLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HoldButton(
                label: 'Izquierda',
                icon: Icons.chevron_left,
                onChanged: (v) => _left = v,
              ),
              const SizedBox(width: 14),
              HoldButton(
                label: 'Derecha',
                icon: Icons.chevron_right,
                onChanged: (v) => _right = v,
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.bottomRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              HoldButton(
                label: 'FRENAR',
                color: Colors.redAccent,
                size: const Size(84, 70),
                onChanged: (v) => _brake = v,
              ),
              const SizedBox(width: 14),
              HoldButton(
                label: 'ACELERAR',
                color: Colors.greenAccent,
                size: const Size(96, 110),
                onChanged: (v) => _throttle = v,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  void _exit() => Navigator.of(context).maybePop();
}

class _Banner extends StatelessWidget {
  const _Banner(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.black87,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.loading = false, this.onExit});

  final String text;
  final bool loading;
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF0B0D12),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading) const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          if (onExit != null) ...[
            const SizedBox(height: 16),
            FilledButton(onPressed: onExit, child: const Text('Volver')),
          ],
        ],
      ),
    ),
  );
}

class _PauseMenu extends StatelessWidget {
  const _PauseMenu({required this.onResume, required this.onExit});

  final VoidCallback onResume;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black54,
    child: Center(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Pausa', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text('Las vueltas válidas que ya diste están guardadas.'),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onResume,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Continuar'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: onExit,
                child: const Text('Abandonar carrera'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
