import 'package:flutter/material.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/leaderboard_merge.dart';
import 'package:formula_uno/domain/models.dart';
import 'package:formula_uno/logic/race_controller.dart';
import 'package:formula_uno/ui/race_screen.dart';

/// Pantalla única. Solo pinta el estado de `RaceController` y le pasa los toques.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.controller,
    required this.carViewer,
  });

  final RaceController controller;
  final Widget carViewer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fórmula Uno')),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SizedBox(height: 220, child: carViewer),
            const SizedBox(height: 16),
            _Selectors(controller: controller),
            const SizedBox(height: 16),
            _RaceCard(controller: controller),
            const SizedBox(height: 12),
            _SyncCard(controller: controller),
            const SizedBox(height: 16),
            Text(
              'Clasificación · ${controller.track.name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            _Leaderboard(rows: controller.board),
            const SizedBox(height: 16),
            Text(
              'Mis vueltas en este circuito',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            _MyLaps(laps: controller.laps),
          ],
        ),
      ),
    );
  }
}

class _Selectors extends StatelessWidget {
  const _Selectors({required this.controller});

  final RaceController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        DropdownMenu<Driver>(
          label: const Text('Piloto'),
          expandedInsets: EdgeInsets.zero,
          initialSelection: controller.driver,
          onSelected: (d) => d == null ? null : controller.selectDriver(d),
          dropdownMenuEntries: [
            for (final d in drivers)
              DropdownMenuEntry(value: d, label: '${d.name} · ${d.team}'),
          ],
        ),
        const SizedBox(height: 12),
        DropdownMenu<Track>(
          label: const Text('Circuito'),
          expandedInsets: EdgeInsets.zero,
          initialSelection: controller.track,
          onSelected: (t) => t == null ? null : controller.selectTrack(t),
          dropdownMenuEntries: [
            for (final t in tracks) DropdownMenuEntry(value: t, label: t.name),
          ],
        ),
      ],
    );
  }
}

/// Abre la carrera con el piloto y el circuito elegidos. Cada vuelta válida
/// vuelve aquí y se guarda en SQLite como `pending`.
class _RaceCard extends StatelessWidget {
  const _RaceCard({required this.controller});

  final RaceController controller;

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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              'Carrera a 3 vueltas contra 11 rivales. Sales P10.',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            const Text(
              'Cada vuelta válida se guarda al instante en el teléfono.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _race(context),
              icon: const Icon(Icons.sports_score),
              label: const Text('Correr carrera'),
            ),
          ],
        ),
      ),
    );
  }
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
                FilledButton.tonalIcon(
                  onPressed: controller.syncing ? null : controller.sync,
                  icon: controller.syncing
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync),
                  label: const Text('Sincronizar'),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Pendientes: ${controller.pendingCount}'),
                      Text(
                        'Último sync: ${last == null ? 'nunca' : _formatDate(last)}',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (controller.message != null) ...[
              const SizedBox(height: 8),
              Text(controller.message!),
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
        child: Text('Aún no hay vueltas en este circuito.'),
      );
    }
    return Column(
      children: [
        for (final row in rows)
          ListTile(
            dense: true,
            leading: CircleAvatar(child: Text('${row.position}')),
            title: Text(driverById(row.driverId).name),
            subtitle: Text(driverById(row.driverId).team),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${formatLapMs(row.bestLapMs)} · ${row.points} pts'),
                if (row.provisional)
                  Text(
                    'provisional',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.tertiary,
                    ),
                  ),
              ],
            ),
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
    if (laps.isEmpty) return const Text('Todavía no registraste vueltas aquí.');
    return Column(
      children: [
        for (final lap in laps)
          ListTile(
            dense: true,
            title: Text(
              '${formatLapMs(lap.lapMs)} · ${driverById(lap.driverId).name}',
            ),
            trailing: Text(switch (lap.status) {
              SyncStatus.pending => 'pendiente',
              SyncStatus.synced => 'sincronizada',
              SyncStatus.rejected =>
                'rechazada: ${lap.rejectReason ?? 'sin motivo'}',
            }),
          ),
      ],
    );
  }
}
