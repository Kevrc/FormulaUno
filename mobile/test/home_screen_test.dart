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
          garage: (_) => const SizedBox.expand(),
        ),
      ),
    );
    // los trazados de los circuitos se leen de los assets fuera del reloj falso
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();

    expect(find.text('CORRER CARRERA'), findsOneWidget);
    expect(find.text('CIRCUITO ANDINO'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Lucía Andrade, Escudería Cóndor'));
    // el garaje empuja los circuitos hacia abajo, detrás del botón de salida
    await tester.ensureVisible(find.bySemanticsLabel('Autódromo del Volcán'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Autódromo del Volcán'));
    // selectTrack relee SQLite fuera del reloj falso
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(controller.driver.id, 'drv-02');
    expect(controller.track.id, 'trk-volcan');
    // la portada quedó arriba, fuera de la vista
    await tester.fling(find.byType(ListView).first, const Offset(0, 800), 3000);
    await tester.pump(
      const Duration(seconds: 1),
    ); // el botón de salida late sin parar
    expect(find.text('AUTÓDROMO DEL VOLCÁN'), findsOneWidget);
    await tester.runAsync(db.close);
  });

  testWidgets('el garaje cambia de escudería con las flechas y deslizando, y '
      'elige a su primer piloto', (tester) async {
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
    final shown = <String>[];
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: gameTheme(),
        home: HomeScreen(
          controller: controller,
          garage: (driver) {
            shown.add(driver.team);
            return const SizedBox.expand();
          },
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    IconButton arrow(String label) => tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip(label),
        matching: find.byType(IconButton),
      ),
    );

    expect(shown.last, 'Escudería Cóndor');
    expect(arrow('Escudería anterior').onPressed, isNull);

    await tester.tap(find.byTooltip('Escudería siguiente'));
    await tester.pump();
    expect(controller.driver.id, 'drv-03');
    expect(shown.last, 'Volta Racing');

    await tester.fling(
      find.text('VOLTA RACING'), // dentro del garaje
      const Offset(-200, 0),
      1000,
    );
    await tester.pump(
      const Duration(seconds: 1),
    ); // el botón de salida late sin parar
    expect(controller.driver.id, 'drv-05');

    await tester.fling(
      find.text('TORMENTA GP'), // dentro del garaje
      const Offset(200, 0),
      1000,
    );
    await tester.pump(
      const Duration(seconds: 1),
    ); // el botón de salida late sin parar
    expect(controller.driver.id, 'drv-03');
    await tester.runAsync(db.close);
  });
}
