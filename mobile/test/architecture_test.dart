import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Las capas de la app (README, "Arquitectura de la solución"): cada carpeta de
/// `lib/` solo importa lo que su capa tiene permitido. Igual que la prueba del
/// backend que impide que `business/` conozca axum o sqlx.
void main() {
  /// Cada `import` de los archivos de una capa, como "archivo → import".
  List<String> importsOf(String layer) => [
    for (final file in Directory('lib/$layer').listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart'))
        for (final m in RegExp(
          r"^import '([^']+)'",
          multiLine: true,
        ).allMatches(file.readAsStringSync()))
          '${file.path} → ${m[1]}',
  ];

  // shortcut: compara imports package:; un import relativo ('../ui/…') se
  // colaría. La app no usa ninguno; si aparecen, activar always_use_package_imports.
  List<String> violations(String layer, List<String> forbidden) => [
    for (final line in importsOf(layer))
      if (forbidden.any((f) => line.split(' → ').last.startsWith(f))) line,
  ];

  test('domain es Dart puro: solo dart: y el propio domain', () {
    final imports = importsOf('domain');
    expect(imports, isNotEmpty);
    expect(
      imports.where((line) {
        final target = line.split(' → ').last;
        // dart:ui es el motor de Flutter: tampoco vale en domain
        return target == 'dart:ui' ||
            !target.startsWith('dart:') &&
                !target.startsWith('package:formula_uno/domain/');
      }),
      isEmpty,
    );
  });

  test('data solo conoce domain', () {
    expect(
      violations('data', [
        'package:formula_uno/logic/',
        'package:formula_uno/ui/',
      ]),
      isEmpty,
    );
  });

  test('logic no conoce la interfaz', () {
    expect(
      violations('logic', [
        'package:formula_uno/ui/',
        'package:flutter/material.dart',
        'package:flutter/widgets.dart',
      ]),
      isEmpty,
    );
  });

  test('ui no hace SQL ni HTTP: eso pasa por logic', () {
    expect(
      violations('ui', [
        'package:formula_uno/data/lap_store.dart',
        'package:formula_uno/data/local_database.dart',
        'package:formula_uno/data/race_api.dart',
        'package:sqflite',
        'package:http',
      ]),
      isEmpty,
    );
  });
}
