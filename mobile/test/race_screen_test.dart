import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/race_session.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:formula_uno/ui/race_screen.dart';
import 'package:formula_uno/ui/race_hud.dart';
import 'package:formula_uno/ui/race_view_3d.dart';

/// Vista 3D falsa: la "página" carga al instante y se anotan las llamadas.
class _FakeView extends StatefulWidget {
  const _FakeView(this.controller, this.calls);

  final RaceViewController controller;
  final List<String> calls;

  @override
  State<_FakeView> createState() => _FakeViewState();
}

class _FakeViewState extends State<_FakeView> {
  @override
  void initState() {
    super.initState();
    widget.controller
      ..connect((js) async => widget.calls.add(js))
      ..onMessage('{"type":"loaded"}')
      ..onMessage('{"type":"ready"}');
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

Future<TrackData> _track(String id) async => TrackData.fromJson(
  jsonDecode(File('assets/game/tracks/$id.json').readAsStringSync())
      as Map<String, dynamic>,
);

void main() {
  testWidgets(
    'semáforo y HUD; cada vuelta válida se entrega al momento para guardarla',
    (tester) async {
      await tester.runAsync(() => physicsReady);
      final calls = <String>[];
      final saved = <int>[];
      await tester.binding.setSurfaceSize(const Size(844, 390));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: RaceScreen(
            driver: drivers[4],
            track: tracks.first,
            autopilot: true,
            seed: 1,
            loadTrack: _track,
            viewBuilder: (c) => _FakeView(c, calls),
            onLap: (ms) async => saved.add(ms),
          ),
        ),
      );
      // physicsReady se completó fuera del reloj falso: su aviso llega por el bucle real
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(calls.first, startsWith('F1.init('));
      expect(find.text('P10/12', findRichText: true), findsOneWidget);
      expect(find.text('VUELTA 1/3'), findsOneWidget);
      expect(find.text('ACELERAR'), findsOneWidget);
      expect(find.byType(StartLights), findsOneWidget);

      // semáforo + primera vuelta, en saltos de 8 pasos de simulación
      for (var i = 0; i < 700 && saved.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 134));
      }

      expect(saved, hasLength(1));
      expect(saved.single, greaterThan(40000));
      expect(find.text('VUELTA 2/3'), findsOneWidget);
      expect(find.textContaining('Vuelta 1: '), findsOneWidget);
      expect(find.byType(StartLights), findsNothing);
      expect(calls.where((c) => c.startsWith('F1.frame(')), isNotEmpty);
    },
  );

  testWidgets('resultados: tu fila resaltada y la vuelta rápida en morado', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    CarResult car(String id, int? best, {bool retired = false}) => CarResult(
      id: id,
      lapsCompleted: retired ? 1 : 3,
      progress: 0,
      bestLapMs: best,
      finished: !retired,
      retired: retired,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: gameTheme(),
        home: Scaffold(
          body: RaceResults(
            results: [
              car('drv-03', 57350),
              car('drv-01', 55850),
              car('drv-07', null, retired: true),
            ],
            playerId: 'drv-01',
            savedLaps: 2,
            onExit: () {},
          ),
        ),
      ),
    );

    expect(find.text('Terminaste P2'), findsOneWidget);
    final best = tester.widget<Text>(find.text('0:55.850'));
    expect(best.style?.color, timingPurple);
    expect(
      tester.widget<Text>(find.text('0:57.350')).style?.color,
      isNot(timingPurple),
    );
    expect(find.text('Abandono'), findsOneWidget);
    final mine = tester.widget<TimingRow>(
      find.ancestor(
        of: find.text('Mateo Ríos'),
        matching: find.byType(TimingRow),
      ),
    );
    expect(mine.highlight, isTrue);
  });

  testWidgets('resultados: si terminas atrás, tu fila se ve sin desplazarte', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(844, 390));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: gameTheme(),
        home: Scaffold(
          body: RaceResults(
            results: [
              for (final d in drivers)
                CarResult(
                  id: d.id,
                  lapsCompleted: 3,
                  progress: 0,
                  bestLapMs: 57000,
                  finished: true,
                  retired: false,
                ),
            ],
            playerId: drivers.last.id,
            savedLaps: 3,
            onExit: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Terminaste P12'), findsOneWidget);
    expect(find.text(drivers.last.name).hitTestable(), findsOneWidget);
  });
}
