import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:formula_uno/data/track_asset_loader.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/leaderboard_merge.dart';
import 'package:formula_uno/domain/models.dart';
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/race_controller.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:formula_uno/ui/race_screen.dart';
import 'package:formula_uno/ui/track_outline.dart';

/// Menú del juego: portada del circuito, piloto, circuito y el botón de salida
/// siempre a mano. Solo pinta el estado de `RaceController` y le pasa los toques.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller, required this.garage});

  final RaceController controller;

  /// El coche del piloto elegido (en la app, `GarageView`; en pruebas, uno falso).
  final Widget Function(Driver driver) garage;

  /// Cada vuelta válida de la carrera vuelve aquí y se guarda en SQLite como `pending`.
  void _race(BuildContext context) {
    final driver = controller.driver;
    final track = controller.track;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RaceScreen(
          driver: driver,
          track: track,
          onLap: (lapMs) =>
              controller.recordLap(driver: driver, track: track, lapMs: lapMs),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Stack(
            children: [
              ListView(
                padding: EdgeInsets.zero,
                children: [
                  _Hero(
                    track: controller.track,
                    record: controller.board.firstOrNull,
                  ),
                  const KerbStripe(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 130),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _SectionTitle(
                          'Tu monoplaza',
                          'desliza para cambiar de escudería',
                        ),
                        _Garage(
                          selected: controller.driver,
                          onSelect: controller.selectDriver,
                          viewer: garage,
                        ),
                        const _SectionTitle('Piloto', 'elige con quién corres'),
                        _DriverPicker(
                          selected: controller.driver,
                          onSelect: controller.selectDriver,
                        ),
                        const _SectionTitle(
                          'Circuito',
                          '3 vueltas · 12 coches',
                        ),
                        _TrackPicker(
                          selected: controller.track,
                          onSelect: controller.selectTrack,
                        ),
                        const _SectionTitle(
                          'Sincronización',
                          'tus vueltas al servidor',
                        ),
                        _SyncCard(controller: controller),
                        _SectionTitle('Clasificación', controller.track.name),
                        _Leaderboard(rows: controller.board),
                        const _SectionTitle('Mis vueltas', 'en este circuito'),
                        _MyLaps(laps: controller.laps),
                      ],
                    ),
                  ),
                ],
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _StartBar(onStart: () => _race(context)),
              ),
              // que el menú no se lea por detrás de la hora y la batería
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: MediaQuery.paddingOf(context).top + 8,
                child: const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xF00B0D12), Color(0x000B0D12)],
                        stops: [0.7, 1],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Portada del circuito elegido (render de Blender) con el logo y el récord.
class _Hero extends StatelessWidget {
  const _Hero({required this.track, required this.record});

  final Track track;
  final BoardRow? record;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final record = this.record;
    const shadow = [Shadow(color: Colors.black87, blurRadius: 12)];
    return SizedBox(
      height: 290 + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 400),
            child: Image.asset(
              'assets/images/hero_${track.id.replaceFirst('trk-', '')}.jpg',
              key: ValueKey(track.id),
              fit: BoxFit.cover,
              // el monoplaza de la pole está a la derecha del render
              alignment: const Alignment(0.75, 0),
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const ColoredBox(color: panel),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xB0000000),
                  Color(0x00000000),
                  Color(0x000B0D12),
                  asphalt,
                ],
                stops: [0, 0.32, 0.55, 1],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            top: top + 10,
            child: Text.rich(
              const TextSpan(
                children: [
                  TextSpan(text: 'FÓRMULA '),
                  TextSpan(
                    text: 'UNO',
                    style: TextStyle(color: racingRed),
                  ),
                ],
              ),
              semanticsLabel: 'Fórmula Uno',
              style: raceTitle.copyWith(
                fontSize: 34,
                letterSpacing: -0.5,
                shadows: shadow,
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  color: racingRed,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text(
                    'GRAN PREMIO',
                    style: raceTitle.copyWith(fontSize: 11, letterSpacing: 1.5),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  track.name.toUpperCase(),
                  style: raceTitle.copyWith(fontSize: 30, shadows: shadow),
                ),
                Row(
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      size: 16,
                      color: record == null ? Colors.white70 : timingPurple,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        record == null
                            ? 'Sin récord todavía: pon tú el primero'
                            : 'RÉCORD ${formatLapMs(record.bestLapMs)} · '
                                  '${driverById(record.driverId).name}',
                        overflow: TextOverflow.ellipsis,
                        style: timing.copyWith(
                          color: record == null ? Colors.white70 : timingPurple,
                          shadows: shadow,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Botón de salida fijo abajo, con un brillo que late para invitar a correr.
class _StartBar extends StatefulWidget {
  const _StartBar({required this.onStart});

  final VoidCallback onStart;

  @override
  State<_StartBar> createState() => _StartBarState();
}

class _StartBarState extends State<_StartBar>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // sin animaciones si el sistema pide reducir el movimiento
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 0.5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x000B0D12), asphalt],
        stops: [0, 0.35],
      ),
    ),
    child: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 28, 16, 12),
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) => DecoratedBox(
          decoration: ShapeDecoration(
            shape: const BeveledRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(10)),
            ),
            shadows: [
              BoxShadow(
                color: racingRed.withValues(alpha: 0.3 + 0.4 * _pulse.value),
                blurRadius: 8 + 20 * _pulse.value,
              ),
            ],
          ),
          child: child,
        ),
        child: SizedBox(
          height: 66,
          width: double.infinity,
          child: FilledButton(
            onPressed: widget.onStart,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.flag, size: 28),
                const SizedBox(width: 12),
                // con letra grande se encoge en vez de salirse del botón
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CORRER CARRERA',
                          style: raceTitle.copyWith(fontSize: 22),
                        ),
                        const Text(
                          'SALES P10 · 11 RIVALES · 3 VUELTAS',
                          style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1.2,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// El monoplaza de la escudería elegida. ◀ ▶ o deslizar cambian de escudería
/// y eligen a su primer piloto; tocar un piloto de otro equipo también lo cambia.
class _Garage extends StatelessWidget {
  const _Garage({
    required this.selected,
    required this.onSelect,
    required this.viewer,
  });

  final Driver selected;
  final ValueChanged<Driver> onSelect;
  final Widget Function(Driver driver) viewer;

  /// px/s: más lento es arrastrar sin querer cambiar
  static const _swipeSpeed = 250.0;

  @override
  Widget build(BuildContext context) {
    final team = teams.indexOf(selected.team);
    final color = teamColors[selected.team] ?? Colors.grey;
    void go(int step) =>
        onSelect(drivers.firstWhere((d) => d.team == teams[team + step]));
    final previous = team > 0 ? () => go(-1) : null;
    final next = team < teams.length - 1 ? () => go(1) : null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (d) {
        final speed = d.primaryVelocity ?? 0;
        if (speed.abs() < _swipeSpeed) return;
        // hacia la izquierda: el coche siguiente entra por la derecha
        (speed < 0 ? next : previous)?.call();
      },
      child: SizedBox(
        height: 220,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Semantics(
              container: true,
              image: true,
              label: 'Monoplaza de ${selected.team}',
              child: viewer(selected),
            ),
            Positioned(
              left: 12,
              top: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 32,
                    height: 4,
                    color: color,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    selected.team.toUpperCase(),
                    style: raceTitle.copyWith(fontSize: 16),
                  ),
                  Text(
                    '${team + 1} / ${teams.length}',
                    style: timing.copyWith(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: _GarageArrow(
                icon: Icons.chevron_left,
                label: 'Escudería anterior',
                onPressed: previous,
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: _GarageArrow(
                icon: Icons.chevron_right,
                label: 'Escudería siguiente',
                onPressed: next,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GarageArrow extends StatelessWidget {
  const _GarageArrow({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: label,
    iconSize: 32,
    icon: Icon(icon),
    style: IconButton.styleFrom(
      backgroundColor: const Color(0x99000000),
      foregroundColor: kerbWhite,
      disabledBackgroundColor: Colors.transparent,
      disabledForegroundColor: Colors.white24,
    ),
  );
}

/// Tarjetas de piloto con el color de su equipo; la elegida, resaltada.
class _DriverPicker extends StatefulWidget {
  const _DriverPicker({required this.selected, required this.onSelect});

  final Driver selected;
  final ValueChanged<Driver> onSelect;

  @override
  State<_DriverPicker> createState() => _DriverPickerState();
}

const _driverCardWidth = 132.0;
const _driverCardGap = 8.0;

class _DriverPickerState extends State<_DriverPicker> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // que el piloto guardado se vea sin buscarlo (solo esta fila, no la página)
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(jump: true));
  }

  @override
  void didUpdateWidget(_DriverPicker old) {
    super.didUpdateWidget(old);
    // elegido desde el garaje: su tarjeta puede estar fuera de la vista
    if (old.selected.id != widget.selected.id) _reveal(jump: false);
  }

  void _reveal({required bool jump}) {
    if (!_scroll.hasClients) return;
    final i = drivers.indexWhere((d) => d.id == widget.selected.id);
    final x = ((i - 0.5) * (_driverCardWidth + _driverCardGap)).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (jump) return _scroll.jumpTo(x);
    unawaited(
      _scroll.animateTo(
        x,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 92,
    child: ListView.separated(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      itemCount: drivers.length,
      separatorBuilder: (_, _) => const SizedBox(width: _driverCardGap),
      itemBuilder: (context, i) {
        final d = drivers[i];
        final selected = d.id == widget.selected.id;
        final color = teamColors[d.team] ?? Colors.grey;
        final space = d.name.indexOf(' ');
        return Semantics(
          button: true,
          selected: selected,
          label: '${d.name}, ${d.team}',
          excludeSemantics: true,
          child: InkWell(
            onTap: () => widget.onSelect(d),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: _driverCardWidth,
              decoration: BoxDecoration(
                color: selected ? color.withValues(alpha: 0.28) : panel,
                border: Border.all(
                  color: selected ? color : Colors.white12,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(height: 5, color: color),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.name.substring(0, space),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          d.name.substring(space + 1).toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: raceTitle.copyWith(fontSize: 17),
                        ),
                        Text(
                          d.team,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: color, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Los tres circuitos con su trazado real (del mismo JSON que usa la carrera).
class _TrackPicker extends StatefulWidget {
  const _TrackPicker({required this.selected, required this.onSelect});

  final Track selected;
  final ValueChanged<Track> onSelect;

  @override
  State<_TrackPicker> createState() => _TrackPickerState();
}

class _TrackPickerState extends State<_TrackPicker> {
  // sin el JSON la tarjeta sale sin dibujo: elegir circuito no depende de él
  late final Future<List<TrackData?>> _data = Future.wait([
    for (final t in tracks)
      loadTrackAsset(t.id)
          .then<TrackData?>((d) => d)
          .catchError((Object _) => null, test: (e) => e is FormatException),
  ]);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _data,
    builder: (context, snapshot) => Row(
      children: [
        for (final (i, t) in tracks.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _TrackCard(
              track: t,
              data: snapshot.data?[i],
              selected: t.id == widget.selected.id,
              onTap: () => widget.onSelect(t),
            ),
          ),
        ],
      ],
    ),
  );
}

class _TrackCard extends StatelessWidget {
  const _TrackCard({
    required this.track,
    required this.data,
    required this.selected,
    required this.onTap,
  });

  final Track track;
  final TrackData? data;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final data = this.data;
    return Semantics(
      button: true,
      selected: selected,
      label: track.name,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: selected ? const Color(0x33E10600) : panel,
            border: Border.all(
              color: selected ? racingRed : Colors.white12,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 64,
                width: double.infinity,
                child: data == null
                    ? null
                    : CustomPaint(painter: _OutlinePainter(data, selected)),
              ),
              const SizedBox(height: 6),
              Text(
                track.name
                    .split(' ')
                    .last
                    .toUpperCase(), // ANDINO, VOLCÁN, COSTA
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: raceTitle.copyWith(fontSize: 15),
              ),
              Text(
                data == null
                    ? ' '
                    : '${(data.length / 1000).toStringAsFixed(1).replaceAll('.', ',')} km',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OutlinePainter extends CustomPainter {
  _OutlinePainter(this.track, this.selected);

  final TrackData track;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final map = TrackProjection(track, size);
    final path = map.outline();
    if (selected) {
      canvas.drawPath(
        path,
        Paint()
          ..color = racingRed.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = selected ? kerbWhite : Colors.white38
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    // salida
    final start = map.at(track.pts.first.x, track.pts.first.y);
    canvas.drawCircle(start, 4, Paint()..color = racingRed);
  }

  @override
  bool shouldRepaint(_OutlinePainter old) =>
      old.track != track || old.selected != selected;
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, this.detail);

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(width: 4, height: 20, color: racingRed),
        const SizedBox(width: 8),
        Text(title.toUpperCase(), style: raceTitle.copyWith(fontSize: 18)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            detail,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54),
          ),
        ),
      ],
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.value, this.label, {this.color = kerbWhite});

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(value, style: raceTitle.copyWith(fontSize: 26, color: color)),
      Text(
        label.toUpperCase(),
        style: const TextStyle(
          color: Colors.white54,
          fontSize: 11,
          letterSpacing: 1.2,
        ),
      ),
    ],
  );
}

class _SyncCard extends StatelessWidget {
  const _SyncCard({required this.controller});

  final RaceController controller;

  @override
  Widget build(BuildContext context) {
    final last = controller.lastSync;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Fact(
                  '${controller.pendingCount}',
                  'pendientes',
                  color: controller.pendingCount > 0
                      ? timingYellow
                      : timingGreen,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    'Último sync\n${last == null ? 'nunca' : _formatDate(last)}',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: controller.syncing ? null : controller.sync,
                icon: controller.syncing
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),
                label: const Text('SINCRONIZAR'),
              ),
            ),
            if (controller.message != null) ...[
              const SizedBox(height: 10),
              Text(
                controller.message!,
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatDate(DateTime utc) {
    final d = utc.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }
}

class _Leaderboard extends StatelessWidget {
  const _Leaderboard({required this.rows});

  final List<BoardRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Aún no hay vueltas en este circuito.',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }
    return Column(
      children: [
        for (final row in rows)
          TimingRow(
            lead: 'P${row.position}',
            title: driverById(row.driverId).name,
            subtitle: driverById(row.driverId).team,
            stripe: teamColors[driverById(row.driverId).team] ?? Colors.grey,
            time: formatLapMs(row.bestLapMs),
            // morado = el más rápido, como en el cronometraje de la F1
            timeColor: row.position == 1 ? timingPurple : Colors.white,
            note: row.provisional
                ? '${row.points} pts · provisional'
                : '${row.points} pts',
            noteColor: row.provisional ? timingYellow : Colors.white54,
          ),
      ],
    );
  }
}

class _MyLaps extends StatelessWidget {
  const _MyLaps({required this.laps});

  final List<LocalLap> laps;

  @override
  Widget build(BuildContext context) {
    if (laps.isEmpty) {
      return const Text(
        'Todavía no registraste vueltas aquí.',
        style: TextStyle(color: Colors.white54),
      );
    }
    return Column(
      children: [
        for (final lap in laps)
          TimingRow(
            lead: '',
            title: driverById(lap.driverId).name,
            subtitle: driverById(lap.driverId).team,
            stripe: switch (lap.status) {
              SyncStatus.pending => timingYellow,
              SyncStatus.synced => timingGreen,
              SyncStatus.rejected => racingRed,
            },
            time: formatLapMs(lap.lapMs),
            note: switch (lap.status) {
              SyncStatus.pending => 'pendiente',
              SyncStatus.synced => 'sincronizada',
              SyncStatus.rejected =>
                'rechazada: ${lap.rejectReason ?? 'sin motivo'}',
            },
            noteColor: switch (lap.status) {
              SyncStatus.pending => timingYellow,
              SyncStatus.synced => timingGreen,
              SyncStatus.rejected => racingRed,
            },
          ),
      ],
    );
  }
}
