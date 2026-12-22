import 'package:flutter_test/flutter_test.dart';
import 'package:formula_uno/domain/catalog.dart';
import 'package:formula_uno/ui/garage_view.dart';

void main() {
  late List<String> sent;
  late int errors;
  late int readies;
  late GarageController garage;

  setUp(() {
    sent = [];
    errors = 0;
    readies = 0;
    garage = GarageController(
      'Volta Racing',
      onReady: () => readies++,
      onError: () => errors++,
    )..connect((js) async => sent.add(js));
  });

  test('al cargar la página pide el coche de la escudería elegida', () {
    garage.onMessage('{"type":"loaded"}');

    expect(sent, ['Garage.init({"color":"#1b4dd8"})']);
  });

  test('otra escudería entra por el lado según su orden; un compañero de '
      'equipo no repite la animación', () {
    garage
      ..select(driverById('drv-04')) // compañero en Volta
      ..select(driverById('drv-05')) // Tormenta, la siguiente
      ..select(driverById('drv-01')); // Cóndor, antes

    expect(sent, ["Garage.show('#f4b400', 1)", "Garage.show('#d7263d', -1)"]);
  });

  test('un cambio antes de cargar se aplica al cargar', () {
    garage
      ..select(driverById('drv-12'))
      ..onMessage('{"type":"loaded"}');

    expect(sent.last, 'Garage.init({"color":"#7b2ff7"})');
  });

  test('avisa cuando el coche cargó o falló, e ignora lo que no es JSON', () {
    garage
      ..onMessage('hola')
      ..onMessage('{"type":"ready"}')
      ..onMessage('{"type":"error","message":"sin GLB"}');

    expect(readies, 1);
    expect(errors, 1);
  });

  test('se pausa con el menú tapado', () {
    garage.pause(true);

    expect(sent, ['Garage.pause(true)']);
  });
}
