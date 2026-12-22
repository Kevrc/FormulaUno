import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/domain/track_data.dart';
import 'package:formula_uno/logic/race_session.dart';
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
}
