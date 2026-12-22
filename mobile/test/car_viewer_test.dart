import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/ui/car_viewer.dart';

void main() {
  testWidgets('si el modelo 3D no está en la app, muestra la imagen fija', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CarViewer(modelAsset: 'assets/models/no_existe.glb'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Imagen del monoplaza'), findsOneWidget);
  });
}
