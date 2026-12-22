import 'dart:async';

// Lo que se dibuja encima del 3D: HUD, semáforo, minimapa, botones táctiles y
// resultados. Todo son widgets Flutter: los toques van directo a la simulación
// en Dart, sin pasar por JavaScript.
import 'package:flutter/material.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/damage.dart';
import 'package:formula_uno/domain/leaderboard_merge.dart' show formatLapMs;
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/race_session.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:formula_uno/ui/track_outline.dart';

const _panelColor = Color(0xB3101218);
const _red = racingRed;
const _hud = TextStyle(
  color: Colors.white,
  fontWeight: FontWeight.w800,
  fontFeatures: [FontFeature.tabularFigures()],
);

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: _panelColor,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: child,
    ),
  );
}

/// Posición, vuelta, tiempos, velocidad, daño y minimapa.
class RaceHud extends StatelessWidget {
  const RaceHud({
    super.key,
    required this.snapshot,
    required this.track,
    required this.laps,
    required this.playerId,
  });

  final RaceSnapshot snapshot;
  final TrackData track;
  final int laps;
  final String playerId;

  @override
  Widget build(BuildContext context) {
    final p = snapshot.player;
    final best = p.bestLapMs;
    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 8,
          child: Center(
            child: _Panel(
              child: Column(
                children: [
                  Text(
                    formatLapMs(p.currentLapMs),
                    style: _hud.copyWith(fontSize: 26),
                  ),
                  if (!p.currentLapValid)
                    Text(
                      'VUELTA INVALIDADA',
                      style: _hud.copyWith(color: _red, fontSize: 12),
                    ),
                  Text(
                    'MEJOR ${best == null ? '--:--.---' : formatLapMs(best)}',
                    style: _hud.copyWith(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          top: 8,
          child: _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: 'P${p.position}',
                    style: _hud.copyWith(fontSize: 30),
                    children: [
                      TextSpan(
                        text: '/${snapshot.cars.length}',
                        style: _hud.copyWith(
                          fontSize: 14,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  'VUELTA ${p.lap}/$laps',
                  style: _hud.copyWith(fontSize: 13),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 12,
          top: 8,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${p.speedKmh}', style: _hud.copyWith(fontSize: 30)),
                    Text(
                      'km/h',
                      style: _hud.copyWith(fontSize: 11, color: Colors.white70),
                    ),
                    const SizedBox(height: 4),
                    _DamageBar(label: 'ALERÓN', value: p.damage.frontWing),
                    _DamageBar(label: 'MOTOR', value: p.damage.engine),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _Panel(
                child: SizedBox(
                  width: 130,
                  height: 90,
                  child: CustomPaint(
                    painter: _Minimap(track, snapshot, playerId),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DamageBar extends StatelessWidget {
  const _DamageBar({required this.label, required this.value});

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    final color = value < 0.3
        ? Colors.greenAccent
        : value < wingBreakLevel
        ? Colors.amber
        : _red;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: _hud.copyWith(fontSize: 10)),
        const SizedBox(width: 6),
        SizedBox(
          width: 60,
          height: 6,
          child: LinearProgressIndicator(
            value: value.clamp(0.0, 1.0),
            color: color,
            backgroundColor: Colors.white24,
            semanticsLabel: 'Daño $label',
          ),
        ),
      ],
    );
  }
}

/// La pista y un punto por coche; el jugador, más grande y con borde blanco.
class _Minimap extends CustomPainter {
  _Minimap(this.track, this.snapshot, this.playerId);

  final TrackData track;
  final RaceSnapshot snapshot;
  final String playerId;

  @override
  void paint(Canvas canvas, Size size) {
    final map = TrackProjection(track, size);
    final at = map.at;
    final path = map.outline();
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white54
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    for (final c in snapshot.cars.where((c) => c.visible)) {
      final me = c.id == playerId;
      final o = at(c.x, c.y);
      if (me) canvas.drawCircle(o, 5, Paint()..color = Colors.white);
      canvas.drawCircle(
        o,
        me ? 3.5 : 2.5,
        Paint()..color = me ? _red : Colors.amberAccent,
      );
    }
  }

  @override
  bool shouldRepaint(_Minimap old) => old.snapshot != snapshot;
}

/// Semáforo de salida: 5 luces rojas que se encienden y se apagan juntas.
class StartLights extends StatelessWidget {
  const StartLights({super.key, required this.lit});

  final int lit;

  @override
  Widget build(BuildContext context) => _Panel(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < lightCount; i++)
          Padding(
            padding: const EdgeInsets.all(5),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < lit ? _red : const Color(0xFF2A2A2A),
                boxShadow: i < lit
                    ? const [BoxShadow(color: _red, blurRadius: 14)]
                    : null,
              ),
            ),
          ),
      ],
    ),
  );
}

/// Botón que vale mientras se mantiene pulsado (varios a la vez, con varios dedos).
class HoldButton extends StatefulWidget {
  const HoldButton({
    super.key,
    required this.label,
    required this.onChanged,
    this.icon,
    this.color = Colors.white,
    this.size = const Size(84, 84),
  });

  final String label;
  final IconData? icon;
  final Color color;
  final Size size;
  final ValueChanged<bool> onChanged;

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> {
  int _pointers = 0;

  void _set(int delta) {
    final was = _pointers > 0;
    setState(() => _pointers = (_pointers + delta).clamp(0, 10));
    if (was != _pointers > 0) widget.onChanged(_pointers > 0);
  }

  @override
  Widget build(BuildContext context) {
    final down = _pointers > 0;
    return Semantics(
      button: true,
      label: widget.label,
      child: Listener(
        onPointerDown: (_) => _set(1),
        onPointerUp: (_) => _set(-1),
        onPointerCancel: (_) => _set(-1),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 60),
          width: widget.size.width,
          height: widget.size.height,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: down ? 0.55 : 0.22),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: widget.color.withValues(alpha: 0.7),
              width: 2,
            ),
          ),
          alignment: Alignment.center,
          child: widget.icon != null
              ? Icon(widget.icon, color: Colors.white, size: 40)
              : Text(widget.label, style: _hud.copyWith(fontSize: 13)),
        ),
      ),
    );
  }
}

/// Clasificación final, con el jugador resaltado.
class RaceResults extends StatelessWidget {
  const RaceResults({
    super.key,
    required this.results,
    required this.playerId,
    required this.savedLaps,
    required this.onExit,
  });

  final List<CarResult> results;
  final String playerId;
  final int savedLaps;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final me = results.indexWhere((r) => r.id == playerId);
    final retired = results[me].retired;
    final fastest = results
        .map((r) => r.bestLapMs)
        .whereType<int>()
        .fold<int?>(null, (a, b) => a == null || b < a ? b : a);
    return ColoredBox(
      color: Colors.black54,
      child: Center(
        child: Card(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 340),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    retired ? 'Abandono' : 'Terminaste P${me + 1}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(
                    '$savedLaps ${savedLaps == 1 ? 'vuelta válida guardada' : 'vueltas válidas guardadas'} '
                    'en el teléfono (pendientes de sincronizar)',
                  ),
                  const Divider(),
                  Expanded(
                    // 12 filas: se construyen todas para poder llevar la tuya a la vista
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final (i, r) in results.indexed)
                            _RevealIf(
                              r.id == playerId,
                              child: TimingRow(
                                lead: 'P${i + 1}',
                                title: driverById(r.id).name,
                                subtitle: driverById(r.id).team,
                                stripe:
                                    teamColors[driverById(r.id).team] ??
                                    Colors.grey,
                                highlight: r.id == playerId,
                                time: r.retired
                                    ? 'Abandono'
                                    : r.bestLapMs == null
                                    ? '--:--.---'
                                    : formatLapMs(r.bestLapMs!),
                                // morado = vuelta rápida de la carrera
                                timeColor:
                                    r.bestLapMs != null &&
                                        r.bestLapMs == fastest
                                    ? timingPurple
                                    : Colors.white,
                                note: r.bestLapMs == null && !r.retired
                                    ? '${r.lapsCompleted} v. · sin vuelta válida'
                                    : '${r.lapsCompleted} v.',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: onExit,
                    icon: const Icon(Icons.garage),
                    label: const Text('Volver al garaje'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Al aparecer, desplaza la lista hasta [child] si [reveal]: si terminas P7 o
/// más atrás, tu fila no queda escondida bajo las demás.
class _RevealIf extends StatefulWidget {
  const _RevealIf(this.reveal, {required this.child});

  final bool reveal;
  final Widget child;

  @override
  State<_RevealIf> createState() => _RevealIfState();
}

class _RevealIfState extends State<_RevealIf> {
  @override
  void initState() {
    super.initState();
    if (!widget.reveal) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(Scrollable.ensureVisible(context, alignment: 0.5));
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
