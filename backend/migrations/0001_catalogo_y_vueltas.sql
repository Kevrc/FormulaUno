-- Catálogo fijo de pilotos y circuitos (ficticios). Los mismos ids están en la app:
-- mobile/lib/data/catalog.dart. Si se cambia uno, se cambia el otro.
CREATE TABLE drivers (
    id   TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    team TEXT NOT NULL
);

CREATE TABLE tracks (
    id   TEXT PRIMARY KEY,
    name TEXT NOT NULL
);

-- `id` lo genera el móvil: la clave primaria es la que hace atómica la idempotencia
-- (INSERT ... ON CONFLICT DO NOTHING). El mínimo de 40 000 ms NO se repite aquí como CHECK:
-- es regla de negocio y vive en un solo sitio (business/service.rs).
CREATE TABLE laps (
    id          UUID PRIMARY KEY,
    driver_id   TEXT NOT NULL REFERENCES drivers (id),
    track_id    TEXT NOT NULL REFERENCES tracks (id),
    lap_ms      BIGINT NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL
);

-- La clasificación y el cursor `updated_after` siempre filtran por circuito y fecha de llegada.
CREATE INDEX laps_track_received ON laps (track_id, received_at);

INSERT INTO tracks (id, name) VALUES
    ('trk-andino', 'Circuito Andino'),
    ('trk-volcan', 'Autódromo del Volcán'),
    ('trk-costa',  'Circuito de la Costa');

INSERT INTO drivers (id, name, team) VALUES
    ('drv-01', 'Mateo Ríos',       'Escudería Cóndor'),
    ('drv-02', 'Lucía Andrade',    'Escudería Cóndor'),
    ('drv-03', 'Iker Salazar',     'Volta Racing'),
    ('drv-04', 'Sofía Paredes',    'Volta Racing'),
    ('drv-05', 'Diego Montalvo',   'Tormenta GP'),
    ('drv-06', 'Valentina Cruz',   'Tormenta GP'),
    ('drv-07', 'Tomás Herrera',    'Ámbar Motorsport'),
    ('drv-08', 'Camila Vega',      'Ámbar Motorsport'),
    ('drv-09', 'Andrés Molina',    'Pacífico Racing'),
    ('drv-10', 'Renata Ortiz',     'Pacífico Racing'),
    ('drv-11', 'Joaquín Navarro',  'Quasar F1 Team'),
    ('drv-12', 'Elena Castro',     'Quasar F1 Team');
