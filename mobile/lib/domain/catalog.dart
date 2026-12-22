// Catálogo fijo de la app (su "seed"). Los ids son EXACTAMENTE los de
// backend/migrations/0001_catalogo_y_vueltas.sql: el servidor rechaza cualquier
// otro con unknown_driver / unknown_track. Una prueba compara ambos archivos.

class Driver {
  const Driver(this.id, this.name, this.team);

  final String id;
  final String name;
  final String team;
}

class Track {
  const Track(this.id, this.name);

  final String id;
  final String name;
}

const drivers = <Driver>[
  Driver('drv-01', 'Mateo Ríos', 'Escudería Cóndor'),
  Driver('drv-02', 'Lucía Andrade', 'Escudería Cóndor'),
  Driver('drv-03', 'Iker Salazar', 'Volta Racing'),
  Driver('drv-04', 'Sofía Paredes', 'Volta Racing'),
  Driver('drv-05', 'Diego Montalvo', 'Tormenta GP'),
  Driver('drv-06', 'Valentina Cruz', 'Tormenta GP'),
  Driver('drv-07', 'Tomás Herrera', 'Ámbar Motorsport'),
  Driver('drv-08', 'Camila Vega', 'Ámbar Motorsport'),
  Driver('drv-09', 'Andrés Molina', 'Pacífico Racing'),
  Driver('drv-10', 'Renata Ortiz', 'Pacífico Racing'),
  Driver('drv-11', 'Joaquín Navarro', 'Quasar F1 Team'),
  Driver('drv-12', 'Elena Castro', 'Quasar F1 Team'),
];

const tracks = <Track>[
  Track('trk-andino', 'Circuito Andino'),
  Track('trk-volcan', 'Autódromo del Volcán'),
  Track('trk-costa', 'Circuito de la Costa'),
];

Driver driverById(String id) =>
    drivers.firstWhere((d) => d.id == id, orElse: () => Driver(id, id, ''));

/// Las escuderías en el orden del catálogo: cada una tiene dos pilotos y un coche.
final teams = {for (final d in drivers) d.team}.toList(growable: false);
