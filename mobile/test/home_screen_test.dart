import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/data/lap_store.dart';
import 'package:formula_uno/data/local_database.dart';
import 'package:formula_uno/data/race_api.dart';
import 'package:formula_uno/logic/race_controller.dart';
import 'package:formula_uno/logic/sync_service.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:formula_uno/ui/home_screen.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets('el menú cabe en un iPhone y elegir piloto y circuito cambia la '
      'portada', (tester) async {
    final db = (await tester.runAsync(
      () => openLocalDatabase(databaseFactoryFfi, inMemoryDatabasePath),
    ))!;
    final store = LapStore(db);
    final controller = RaceController(
      store: store,
      syncService: SyncService(
        store,
        RaceApi(http.Client(), Uri.parse('http://127.0.0.1:9')),
      ),
    );
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: gameTheme(),
        home: HomeScreen(
          controller: controller,
          carViewer: const SizedBox.expand(),
        ),
      ),
    );
    // los trazados de los circuitos se leen de los assets fuera del reloj falso
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(find.text('CORRER CARRERA'), findsOneWidget);
    expect(find.text('CIRCUITO ANDINO'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Lucía Andrade, Escudería Cóndor'));
    await tester.tap(find.bySemanticsLabel('Autódromo del Volcán'));
    // selectTrack relee SQLite fuera del reloj falso
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(controller.driver.id, 'drv-02');
    expect(controller.track.id, 'trk-volcan');
    expect(find.text('AUTÓDROMO DEL VOLCÁN'), findsOneWidget);
    await tester.runAsync(db.close);
  });
}
