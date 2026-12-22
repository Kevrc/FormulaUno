# Fórmula Uno · 3 capas + móvil offline-first

Registro de vueltas de un campeonato ficticio (12 pilotos, 3 circuitos).

- **App móvil (Flutter):** funciona sin conexión. Guarda cada vuelta al instante en SQLite y la sube cuando el usuario pulsa **Sincronizar**.
- **Backend (Rust):** valida las vueltas, evita duplicados y calcula la clasificación con puntos de F1.

## Estructura

```
FormulaUno/
├── Cargo.toml                  workspace de cargo (miembro: backend)
├── docker-compose.yml          API + PostgreSQL
├── backend/
│   ├── Dockerfile
│   ├── migrations/
│   │   └── 0001_catalogo_y_vueltas.sql   esquema + catálogo fijo (pilotos y circuitos)
│   └── src/
│       ├── main.rs             raíz de composición: conecta las 3 capas
│       ├── lib.rs
│       ├── business/           reglas del campeonato (no conoce HTTP ni la BD)
│       │   ├── service.rs      RaceService: casos de uso y reglas
│       │   ├── repository.rs   trait RaceRepository (lo que el negocio necesita guardar/leer)
│       │   ├── model.rs        tipos del dominio
│       │   ├── error.rs        errores propios del dominio
│       │   ├── points.rs       puntos por posición
│       │   ├── memory.rs       repositorio en memoria (solo pruebas)
│       │   └── tests.rs
│       ├── persistence/        PgRaceRepository (sqlx + PostgreSQL)
│       └── presentation/       axum: rutas, DTO JSON, errores → HTTP, pruebas del contrato
└── mobile/
    ├── pubspec.yaml
    ├── assets/models/car.glb   monoplaza 3D hecho en Blender (va dentro de la app)
    ├── assets/images/car.png   imagen fija si el 3D falta o no carga
    ├── blender/                script que genera car.glb (y, aparte, renders y vídeo)
    ├── lib/
    │   ├── main.dart           raíz de composición
    │   ├── domain/             tipos, catálogo, mezcla de clasificación, simulación (Dart puro)
    │   ├── data/               LapStore (SQLite) y RaceApi (HTTP): único sitio con SQL o HTTP
    │   ├── logic/              SyncService y RaceController (estado de la pantalla)
    │   └── ui/                 widgets: HomeScreen y CarViewer
    └── test/                   sync con HTTP simulado, dominio y visor 3D
```

## Arrancar el backend

```bash
docker compose up --build
```

La API queda en `http://localhost:8080` y aplica las migraciones al arrancar.

Si el puerto 8080 ya está ocupado, elige otro:

```bash
API_PORT=8088 docker compose up --build
```

Sin Docker hace falta un PostgreSQL propio:

```bash
DATABASE_URL=postgres://usuario:clave@localhost/formula_uno cargo run -p formula-uno-backend
```

## Pruebas del backend (no necesitan PostgreSQL)

```bash
cargo test
```

```bash
cargo clippy --all-targets -- -D warnings
```

## App móvil

```bash
cd mobile && flutter pub get
```

Elige la línea según dónde corra la app:

| Dónde corre | Comando | Por qué esa URL |
|---|---|---|
| Emulador Android | `flutter run` | `10.0.2.2` es el PC visto desde el emulador (es el valor por defecto) |
| Simulador iOS | `flutter run --dart-define=API_URL=http://localhost:8080` | El simulador comparte la red del Mac |
| Teléfono físico | `flutter run --dart-define=API_URL=http://192.168.1.50:8080` | Usa la IP de tu PC en la Wi-Fi (`ipconfig getifaddr en0` en macOS). El teléfono debe estar en la misma red y el firewall debe dejar pasar el puerto 8080 |

Si levantaste la API con `API_PORT=8088`, cambia también el puerto en `API_URL`.

Pruebas y análisis:

```bash
flutter analyze
```

```bash
flutter test
```

**HTTP sin cifrar, solo en desarrollo**

- **Android:** `android/app/src/debug/res/xml/network_security_config.xml` permite HTTP solo en los builds de depuración. El de `src/main`, que usa el build release, solo deja `localhost`, que necesita el visor 3D para servir el GLB.
- **iOS:** `NSAllowsLocalNetworking` permite HTTP solo hacia la red local (`localhost`, IPs, `.local`), nunca hacia dominios públicos. A diferencia de Android, esta excepción también queda en el build release: el visor 3D la necesita para `localhost`. Un API de producción debería ir por HTTPS.

**Uso**

1. Elige piloto y circuito.
2. Pulsa **Iniciar / Registrar vuelta**. La vuelta simulada dura 8 s, con el cronómetro acelerado.
3. La vuelta queda guardada en el teléfono como `pendiente`.
4. Pulsa **Sincronizar** cuando haya red. La clasificación muestra las vueltas pendientes marcadas como `provisional`, junto con el número de pendientes y la fecha del último sync.

## Ejemplos con curl

Las peticiones con cuerpo necesitan un `id` UUID v4. En el móvil lo genera la app.

```bash
ID=$(uuidgen | tr A-Z a-z)
```

**`POST /laps`**

```bash
curl -i -X POST http://localhost:8080/laps -H 'content-type: application/json' \
  -d "{\"id\":\"$ID\",\"driver_id\":\"drv-01\",\"track_id\":\"trk-costa\",\"lap_ms\":71234,\"recorded_at\":\"2026-12-21T10:00:00Z\"}"
```

| Respuesta | Cuándo |
|---|---|
| `201` | Vuelta nueva |
| `200` | Mismo `id` y mismos datos: no se duplica |
| `409` (`id_conflict`) | Mismo `id` con otros datos |
| `422` (`lap_too_fast`) | `lap_ms` de 40000 o menos |

**`POST /sync/batch`** (de 1 a 500 vueltas)

```bash
curl -X POST http://localhost:8080/sync/batch -H 'content-type: application/json' -d "{\"laps\":[
  {\"id\":\"$(uuidgen | tr A-Z a-z)\",\"driver_id\":\"drv-02\",\"track_id\":\"trk-costa\",\"lap_ms\":72000,\"recorded_at\":\"2026-12-21T10:01:00Z\"},
  {\"id\":\"$ID\",\"driver_id\":\"drv-01\",\"track_id\":\"trk-costa\",\"lap_ms\":71234,\"recorded_at\":\"2026-12-21T10:00:00Z\"},
  {\"id\":\"$(uuidgen | tr A-Z a-z)\",\"driver_id\":\"drv-03\",\"track_id\":\"trk-costa\",\"lap_ms\":39000,\"recorded_at\":\"2026-12-21T10:02:00Z\"}]}"
```

Responde `200` con un resultado por vuelta:

```json
{"results":[{"id":"…","status":"accepted"},{"id":"…","status":"duplicate"},{"id":"…","status":"rejected","reason":"lap_too_fast"}]}
```

**`GET /leaderboard`**

Clasificación completa:

```bash
curl "http://localhost:8080/leaderboard?track_id=trk-costa"
```

```json
{"track_id":"trk-costa","changed":true,"server_time":"…Z","entries":[{"position":1,"driver_id":"drv-01","best_lap_ms":71234,"points":25}, …]}
```

Si no llegó nada después de `updated_after`, responde `changed: false` con `entries` vacío:

```bash
curl "http://localhost:8080/leaderboard?track_id=trk-costa&updated_after=2026-12-21T10:05:00Z"
```

**Errores**

Todos los errores tienen la misma forma:

```bash
curl "http://localhost:8080/leaderboard?track_id=trk-luna"
```

```json
{"error":{"code":"unknown_track","message":"el circuito no existe en el catálogo"}}
```

## Modelo 3D (Blender)

Blender solo genera el archivo. La app no depende de Blender para funcionar.

Generar el monoplaza que usa la app (`mobile/assets/models/car.glb`):

```bash
cd mobile/blender && blender -b --factory-startup --python build_scene.py
```

Opcional: vídeo de una vuelta y escena editable, en `mobile/blender/previews/`, que no se versiona:

```bash
cd mobile/blender && blender -b --factory-startup --python build_scene.py -- --video --only andino
```

El GLB usa materiales PBR planos, sin Draco ni texturas KTX2. Así `model-viewer` no tiene que bajar decodificadores de internet y el visor funciona en modo avión.

## Arquitectura de la solución

### Backend: tres capas

```
            ┌──────────────── main.rs (solo conecta) ────────────────┐
            ▼                        ▼                               ▼
HTTP ─▶ presentation ─────────▶ business ◀──────────────── persistence ─▶ PostgreSQL
        (axum, JSON)        (RaceService +               (PgRaceRepository,
                             trait RaceRepository)        sqlx)
```

- **Las flechas apuntan hacia el negocio.** `business` define el trait `RaceRepository` con lo que necesita, y `persistence` lo implementa: es inversión de dependencias.
- El negocio no importa `axum` ni `sqlx`. Una prueba (`business/tests.rs`) recorre la carpeta y falla si aparecen.
- Por eso las reglas se prueban con `cargo test` usando un repositorio en memoria, sin levantar ninguna base de datos.

| Regla | Dónde vive | Por qué ahí |
|---|---|---|
| `lap_ms > 40000` (`MIN_LAP_MS`), piloto y circuito del catálogo | `business/service.rs` | Son reglas del campeonato. Valen igual si la vuelta llega por `/laps` o por `/sync/batch`, y se prueban sin BD |
| Idempotencia: mismo `id` y mismos datos es `duplicate`; mismo `id` con otros datos es conflicto | `business/service.rs` | Qué cuenta como "lo mismo" es una decisión del dominio |
| Inserción atómica (`ON CONFLICT (id) DO NOTHING`) | `persistence/` | Es una garantía de almacenamiento: con dos envíos simultáneos del mismo `id`, solo uno inserta |
| Mejor vuelta por piloto, desempates (`recorded_at` y luego `id`) y puntos 25‑18‑15‑12‑10‑8‑6‑4‑2‑1 | `business/service.rs` y `points.rs` | Es la clasificación del campeonato, no una consulta SQL |
| `received_at` y `server_time` (hora del servidor menos 5 s) | `business/`, con reloj inyectable | Un solo reloj de referencia, que se puede fijar en las pruebas |
| 201/200/409/422/503 y `{ "error": { "code", "message" } }` | `presentation/error.rs` | Son parte del protocolo HTTP. El negocio solo dice qué regla falló |

**Cursor `server_time`.** El servidor toma su hora *antes* de consultar y le resta 5 s.

- Una vuelta que llega mientras se arma la respuesta queda después del cursor, así que entra en la siguiente descarga.
- Repetir una vuelta en la tabla es inofensivo, porque se manda la tabla completa. Perderla no lo sería.
- Se manda la tabla completa, y no solo las filas cambiadas, porque una vuelta nueva puede mover posiciones y puntos de todos.

### Móvil: offline-first

```
ui (HomeScreen, CarViewer) ─▶ logic (RaceController, SyncService) ─▶ data (LapStore → SQLite, RaceApi → HTTP)
                                         └──────────────▶ domain (tipos, catálogo, mezcla, simulación)
```

- **Los widgets nunca ejecutan SQL ni HTTP.** Leen el estado de `RaceController` y llaman a sus métodos.
- `LapStore` es el único que escribe SQL, y `RaceApi` el único que hace HTTP.
- **Registrar una vuelta.** Se guarda al instante en SQLite con un UUID v4 y `sync_status='pending'`. No toca la red.
- **La clasificación siempre se lee de SQLite.** Se mezcla la última tabla descargada con las vueltas locales no rechazadas, tomando la mejor por piloto. Si la mejor sale de una vuelta pendiente, la fila se marca `provisional`. También se incluyen las ya sincronizadas: así no desaparecen si la subida salió bien pero la descarga falló.
- **Sincronizar** sigue estos pasos:
  1. Sube las pendientes a `/sync/batch` en lotes de 500 como máximo.
  2. Marca las `accepted` y `duplicate` como `synced`, y las `rejected` como `rejected` con su motivo.
  3. Pide `/leaderboard` de cada circuito, mandando el último `server_time` como `updated_after`.
  4. Guarda la tabla y el nuevo `server_time` en **una** transacción.
- **Si falla la red** (sin conexión, servidor apagado, o 10 s sin respuesta), las vueltas siguen pendientes y se muestra un aviso claro.
- **Reintentar no crea duplicados**, por dos razones:
  - el `id` es la clave de idempotencia;
  - `recorded_at` se guarda como el texto exacto que se envió, así que el reenvío es idéntico y el servidor responde `duplicate`.
- El botón **Sincronizar** se desactiva mientras sincroniza.

## Decisiones tomadas (la opción más simple donde el enunciado no decía nada)

- El cuerpo de `/sync/batch` es `{"laps": [ … ]}`.
- Un lote vacío o de más de 500 vueltas se rechaza entero con `422` (`batch_empty`, `batch_too_large`).
- Dentro de un lote, un `id` repetido con otros datos sale `rejected` con `reason: "id_conflict"`. En `/laps` es `409`.
- **Errores de formato:**
  - JSON mal formado o con tipos incorrectos: el código que da axum (`400` o `422`) con `code: "invalid_request"`;
  - falta `track_id` en `/leaderboard`: `400 invalid_request`;
  - circuito desconocido en `/leaderboard`: `422 unknown_track`;
  - ruta inexistente: `404 not_found`.
- Si la base de datos falla, la respuesta es `503 storage_unavailable` con un mensaje genérico. El detalle solo va al log del servidor.
- `recorded_at` y `received_at` se truncan a microsegundos, que es la precisión de PostgreSQL. Así un reenvío con nanosegundos sigue contando como idéntico.
- La mejor vuelta por piloto se elige en el negocio a partir de todas las vueltas del circuito. Es suficiente para un proyecto didáctico. Con decenas de miles de vueltas convendría `DISTINCT ON` en SQL; está anotado en el código.
- `/health` es una ruta extra para comprobar que el contenedor responde.
- El "seed" de la app es una lista constante en `lib/domain/catalog.dart`. Una prueba compara sus ids con los de la migración del backend.
- La app repite la tabla de puntos solo para la clasificación provisional sin conexión. Al sincronizar manda la del servidor.
- Cada sync descarga la clasificación de los 3 circuitos.
- La contraseña de PostgreSQL en `docker-compose.yml` es un valor por defecto solo para desarrollo. Se cambia con `POSTGRES_PASSWORD`, y la base de datos no se publica fuera de la red de Compose.

## Criterios de aceptación: qué se comprobó

Comprobado el 21/12/2026 en macOS con Docker, Rust 1.100 y Flutter 3.44, en el simulador iOS (iPhone 17).

| Criterio | Resultado | Cómo se comprobó |
|---|---|---|
| `cargo test` pasa sin PostgreSQL | ✅ | 19 pruebas: 14 de negocio y 5 del contrato HTTP, todas con el repositorio en memoria |
| `cargo clippy --all-targets -- -D warnings` sin avisos | ✅ | Ejecutado; sin avisos |
| `business/` no referencia `axum` ni `sqlx` | ✅ | `grep -rniE "axum\|sqlx" backend/src/business` no encuentra nada, y además lo vigila una prueba |
| `docker compose up --build` deja la API en el puerto 8080 | ✅ con matiz | Arrancó y respondió en `API_PORT=8088`, porque en la máquina de prueba el 8080 lo usaba otro programa. El contenedor escucha en 8080 y Compose publica `${API_PORT:-8080}` |
| Enviar dos veces el mismo lote no duplica | ✅ | Con curl contra PostgreSQL real, el segundo envío responde todo `duplicate` y `count(*) = count(distinct id)` |
| `flutter analyze` y `flutter test` pasan | ✅ | `flutter analyze` sin problemas; 16 pruebas pasan, 7 de ellas de sincronización con HTTP simulado |
| Sin conexión: registrar 3 vueltas, cerrar, reabrir y verlas en la clasificación | ✅ con matiz | Simulador iOS con la API apagada (`docker compose stop api`), porque el simulador no tiene modo avión. Detalle abajo |
| Al reconectar y pulsar Sincronizar, las 3 pasan a `synced` y aparecen en `GET /leaderboard` | ✅ | Tras `docker compose start api` y **Sincronizar**: 3 `sincronizada`, 0 pendientes, y `GET /leaderboard?track_id=trk-andino` las devuelve con 25/18/15 puntos |
| Visor 3D sin red | ✅ | El monoplaza se ve con la API apagada. Que falte el GLB está cubierto por una prueba (`car_viewer_test.dart`) |

**Detalle del criterio sin conexión**

1. Se registraron 3 vueltas con la API apagada; quedaron como pendientes y en la clasificación como `provisional`.
2. Al pulsar **Sincronizar** apareció el aviso de que no hay conexión, y las vueltas siguieron pendientes.
3. La app se cerró del todo (`simctl terminate`) y se volvió a abrir: las 3 vueltas seguían ahí.

**Qué no se pudo comprobar**

- El modo avión real de un teléfono. Para la app equivale a una conexión que falla, que es justo lo que se probó.
- La app en Android, porque no había emulador disponible. Está configurada (`10.0.2.2`, `network_security_config` de debug y de release), pero no se ejecutó.
- Un build *release* en un teléfono físico.
