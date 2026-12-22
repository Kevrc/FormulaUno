import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:formula_uno/data/lap_store.dart';
import 'package:formula_uno/data/local_database.dart';
import 'package:formula_uno/data/race_api.dart';
import 'package:formula_uno/logic/race_controller.dart';
import 'package:formula_uno/logic/sync_service.dart';
import 'package:formula_uno/ui/game_theme.dart';
import 'package:formula_uno/ui/garage_view.dart';
import 'package:formula_uno/ui/home_screen.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// URL del API. Por defecto, el anfitrión visto desde el emulador de Android.
/// Simulador iOS: `--dart-define=API_URL=http://localhost:8080`
/// Teléfono físico: `--dart-define=API_URL=http://NOMBRE-DE-TU-MAC.local:8080` (misma Wi-Fi;
/// el nombre sale de `scutil --get LocalHostName` y, a diferencia de la IP, no cambia)
const apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.0.2.2:8080',
);

/// Raíz de composición: el único sitio que conoce todas las piezas y las conecta.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // los menús van en vertical; solo la carrera gira a horizontal
  await SystemChrome.setPreferredOrientations(menuOrientations);
  final db = await openLocalDatabase(
    databaseFactory,
    p.join(await getDatabasesPath(), 'formula_uno.db'),
  );
  final store = LapStore(db);
  final api = RaceApi(http.Client(), Uri.parse(apiUrl));
  final controller = RaceController(
    store: store,
    syncService: SyncService(store, api),
  );
  await controller.refresh();
  runApp(FormulaUnoApp(controller: controller));
}

class FormulaUnoApp extends StatelessWidget {
  const FormulaUnoApp({super.key, required this.controller});

  final RaceController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fórmula Uno',
      debugShowCheckedModeBanner: false,
      theme: gameTheme(),
      home: HomeScreen(
        controller: controller,
        garage: (driver) => GarageView(driver: driver),
      ),
    );
  }
}
