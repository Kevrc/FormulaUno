# Fórmula Uno · 3 capas + móvil offline-first

Campeonato ficticio de 12 pilotos en 3 circuitos. Las vueltas se ganan corriendo.

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/menu.jpg" width="180" alt="Menú: circuito, récord, garaje 3D y botón Correr carrera"><br><sub>Menú</sub></td>
    <td align="center"><img src="docs/screenshots/garaje.jpg" width="180" alt="Garaje 3D: el monoplaza naranja de Ámbar Motorsport en la plataforma"><br><sub>Garaje 3D</sub></td>
    <td align="center">
      <img src="docs/screenshots/carrera.jpg" width="400" alt="Carrera: salida con 12 coches, HUD, minimapa y mandos táctiles"><br><sub>Carrera contra 11 rivales</sub><br><br>
      <img src="docs/screenshots/resultados.jpg" width="400" alt="Resultados: tu fila resaltada y 3 vueltas válidas guardadas en el teléfono"><br><sub>Resultados</sub>
    </td>
  </tr>
</table>

- **App móvil (Flutter):** un juego de carreras en 3D. Corres contra 11 rivales con IA, con física, choques y daño. Cada vuelta válida tuya se guarda al instante en SQLite, aunque no haya conexión, y se sube cuando pulsas **Sincronizar**.
- **Backend (Rust):** valida las vueltas, evita duplicados y calcula la clasificación con puntos de F1.

## Estructura

```
FormulaUno/
├── Cargo.toml                  workspace de cargo (miembro: backend)
├── docker-compose.yml          API + PostgreSQL
├── docs/screenshots/          capturas del README, tomadas en el simulador de iOS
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
    ├── assets/images/          car.png (si el 3D no carga) y las portadas hero_<circuito>.jpg
    ├── assets/game/            el juego en 3D: index.html + render.js + engine_sound.js (la carrera),
    │                           garage.html + garage.js (el garaje del menú), car.js (el coche, para los dos),
    │                           three.js r188 (vendor/), car_game.glb y tracks/<id>.glb + <id>.json (de Blender)
    ├── blender/                script que genera los GLB, el JSON de cada circuito, las portadas y el vídeo
    ├── lib/
    │   ├── main.dart           raíz de composición
    │   ├── domain/             Dart puro: tipos, catálogo, mezcla de clasificación,
    │   │                       circuito, reglas de vuelta, posiciones y daño
    │   ├── data/               LapStore (SQLite), RaceApi (HTTP), lector de circuitos
    │   │                       y GameAssetServer (sirve assets/game al WebView en 127.0.0.1)
    │   ├── logic/              SyncService, RaceController, simulación forge2d, IA y RaceSession
    │   └── ui/                 menú, pantalla de carrera (HUD, mandos, semáforo), vista 3D y tema
    └── test/                   capas, sync con HTTP simulado, dominio, simulación, pantallas y garaje 3D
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
| Teléfono físico | `flutter run --release --dart-define=API_URL=http://NOMBRE-DE-TU-MAC.local:8080` | El nombre sale de `scutil --get LocalHostName`. A diferencia de la IP, no cambia si el Mac cambia de red. El teléfono debe estar en la misma Wi-Fi y el firewall debe dejar pasar el puerto; iOS pide permiso de red local la primera vez. Si la red no resuelve nombres `.local`, usa la IP (`ipconfig getifaddr en0`). En iPhone hace falta `--release`: un build de depuración no abre sin Xcode conectado |

Si levantaste la API con `API_PORT=8088`, cambia también el puerto en `API_URL`.

Pruebas y análisis:

```bash
flutter analyze
```

```bash
flutter test
```

**HTTP sin cifrar, solo en desarrollo**

- **Android:** `android/app/src/debug/res/xml/network_security_config.xml` permite HTTP solo en los builds de depuración. El de `src/main`, que usa el build release, solo deja `localhost` y `127.0.0.1`, donde `GameAssetServer` sirve el juego al WebView.
- **iOS:** `NSAllowsLocalNetworking` permite HTTP solo hacia la red local (`localhost`, IPs, `.local`), nunca hacia dominios públicos. A diferencia de Android, esta excepción también queda en el build release: el juego la necesita para `127.0.0.1`. Un API de producción debería ir por HTTPS.

**Cómo se juega**

1. En el menú elige piloto y circuito, y pulsa **CORRER CARRERA**. La carrera se juega en horizontal y el menú en vertical.
2. Sales P10 de 12. Cuando se apagan las 5 luces del semáforo empiezan 3 vueltas.
3. Mandos: **◀ ▶** con el pulgar izquierdo, **ACELERAR** y **FRENAR** con el derecho. El botón de cámara cambia entre persecución y cockpit.
4. Física:
   - El agarre sube con la velocidad.
   - Si te pasas, derrapas o haces un trompo.
   - El pasto patina y la grava frena.
5. Choques contra muros y rivales:
   - Rebotas y el teléfono vibra.
   - Un golpe fuerte rompe el alerón (menos agarre) o el motor (menos velocidad punta). Con el motor destrozado abandonas.
6. Una vuelta es **válida** si pasas los 12 puntos de control en orden sin salirte de la pista. Cada vuelta válida se guarda **en ese momento** en el teléfono como `pendiente`, así que no se pierde aunque abandones o se cierre la app.
7. De vuelta en el menú, pulsa **Sincronizar** cuando haya red. La clasificación muestra las vueltas pendientes marcadas como `provisional`, junto con el número de pendientes y la fecha del último sync.

**Sonido.** El motor se sintetiza con WebAudio dentro del WebView, sin archivos de audio. Es un ciclo de explosiones de un V6 que se reproduce más rápido o más lento según las rpm de 8 marchas simuladas. Al soltar el gas petardea, y los choques cercanos suenan. El WebView se crea sin exigir un toque para reproducir audio, porque los toques van a los mandos de Flutter que hay encima.

**Piloto automático, solo para pruebas y demos.** Con `--dart-define=AUTOPILOT=true` la IA conduce tu coche. Así se grabó el vídeo y se probó la carrera en el simulador sin dedos. En un build *release* no existe (`!kReleaseMode`).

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

Generar los assets del juego (`mobile/assets/game/`: coche, circuitos en GLB y el JSON con trazado, muros, puntos de control, perfil de velocidad y parrilla):

```bash
cd mobile/blender && blender -b --factory-startup --python build_scene.py -- --game
```

Generar las portadas del menú (`mobile/assets/images/hero_<circuito>.jpg`, la parrilla de 12 coches al atardecer con EEVEE):

```bash
cd mobile/blender && blender -b --factory-startup --python build_scene.py -- --keyart
```

Opcional: vídeo de una vuelta y escena editable, en `mobile/blender/previews/`, que no se versiona:

```bash
cd mobile/blender && blender -b --factory-startup --python build_scene.py -- --video --only andino
```

Los GLB usan materiales PBR planos, sin Draco ni texturas KTX2. Así three.js no tiene que bajar decodificadores de internet, y el juego funciona en modo avión.

## Arquitectura de la solución

### Vista general

Son dos programas y un generador de assets. El teléfono funciona sin red, y el servidor es la fuente de verdad del campeonato.

```
TELÉFONO · Flutter, funciona sin red                        SERVIDOR · docker compose

ui ─▶ logic ─▶ data ─┬─ LapStore ──────▶ SQLite
                     │
                     └─ RaceApi ─── HTTP + JSON ───▶ API Rust (axum) ──▶ PostgreSQL
                                    /sync/batch      tres capas          sin puerto público
                                    /leaderboard
WebView (three.js) ◀── GameAssetServer (127.0.0.1) ◀── assets/game ◀── Blender (build_scene.py)
                                                       GLB + JSON      se corre antes de compilar
```

- La API tiene cuatro rutas. La app usa `POST /sync/batch` y `GET /leaderboard`. `POST /laps` registra una sola vuelta (con curl u otro cliente), y `GET /health` dice si la API está viva.
- Blender no corre en el teléfono: genera los GLB y el JSON de cada circuito una vez, y la app los lleva empaquetados en `assets/game`.

### Separación por capas

Los dos programas siguen la misma regla: **las dependencias apuntan hacia las reglas**. `business` en el backend y `domain` en la app no conocen a nadie, y las capas de fuera dependen de ellas. Lo que guarda datos o sale del teléfono (SQLite, HTTP, PostgreSQL) se crea solo en la raíz de composición (`main.rs` en el backend, `main.dart` en la app) y se pasa por constructor.

```mermaid
flowchart TB
  subgraph APP["App móvil · Flutter · funciona sin red · se conecta en main.dart"]
    UI["Interfaz · ui/<br/>pantallas, HUD, garaje, vista 3D"]
    LOGIC["Lógica · logic/<br/>RaceController · SyncService<br/>simulación forge2d · IA"]
    DATA["Datos · data/<br/>LapStore · RaceApi"]
    DOMAIN["Dominio · domain/ · Dart puro<br/>tipos · catálogo · reglas de vuelta · daño<br/>mezcla de clasificación"]
    SQLITE[("SQLite<br/>vueltas pending / synced")]
    UI --> LOGIC --> DATA
    UI -. "solo archivos de la app" .-> DATA
    UI & LOGIC & DATA --> DOMAIN
    DATA --> SQLITE
  end

  subgraph API["Backend · Rust · docker compose · se conecta en main.rs"]
    PRES["Presentación · presentation/<br/>axum · JSON · errores → HTTP"]
    PERS["Persistencia · persistence/<br/>PgRaceRepository · sqlx"]
    BUS["Negocio · business/<br/>RaceService · reglas · clasificación y puntos<br/>trait RaceRepository"]
    PG[("PostgreSQL<br/>drivers · tracks · laps")]
    PRES --> BUS
    PERS -- "implementa el trait" --> BUS
    PERS --> PG
  end

  DOMAIN ~~~ PRES
  DATA == "HTTP + JSON<br/>POST /sync/batch · GET /leaderboard" ==> PRES
```

Cada flecha se lee "depende de". Las reglas quedan abajo en los dos lados (`domain` y `business`), y ninguna flecha sale de ellas. En el backend, `persistence` apunta hacia `business` porque implementa su trait: es la inversión de dependencias. La flecha punteada es la única excepción de la app: la interfaz lee archivos de la propia app, pero nunca SQLite ni HTTP.

#### Backend (Rust)

| Capa | Carpeta | Qué hace | Puede usar | No puede usar | Cómo se prueba |
|---|---|---|---|---|---|
| **Presentación** | `presentation/` | Rutas axum. Convierte JSON en modelo y errores del negocio en códigos HTTP | `business` | `sqlx`, `persistence` | Contrato HTTP (`presentation/tests.rs`), con el repositorio en memoria |
| **Negocio** | `business/` | Reglas del campeonato, idempotencia, clasificación y puntos. Define el trait `RaceRepository` con lo que necesita guardar y leer | solo `std`, `chrono` y `uuid` (y `tokio` en sus pruebas) | `axum`, `sqlx` y las otras capas | Reglas (`business/tests.rs`) con `memory.rs`, un `RaceRepository` en memoria que solo existe en pruebas (`#[cfg(test)]`) |
| **Persistencia** | `persistence/` | `PgRaceRepository`: implementa el trait con sqlx, aplica las migraciones e inserta con `ON CONFLICT (id) DO NOTHING` | `business` (el trait y el modelo) | `axum`, `presentation` | Con curl contra PostgreSQL real (ver Criterios de aceptación) |
| Raíz de composición | `main.rs` | Lee `DATABASE_URL`, crea `PgRaceRepository`, lo pasa a `RaceService` y el servicio al router | las tres | — | — |

- `RaceService<R: RaceRepository>` recibe el repositorio por genérico. Con PostgreSQL en producción y `memory.rs` en pruebas, el negocio no cambia ni una línea.
- La frontera más importante la vigila una prueba: `negocio_no_depende_del_framework_web_ni_del_driver_de_base_de_datos` (`business/tests.rs`) falla si algún archivo de `business/` menciona `axum` o `sqlx`. Que `presentation` no use `sqlx` y `persistence` no use `axum` se cuida en revisión.

#### App móvil (Flutter)

| Capa | Carpeta | Qué hace | Puede usar | No puede usar | Cómo se prueba |
|---|---|---|---|---|---|
| **Dominio** | `domain/` | Tipos, catálogo de pilotos y circuitos, reglas de vuelta, posiciones, daño y mezcla de clasificación | solo `dart:` | Flutter, paquetes externos y las otras capas | `domain_test.dart`, `game_domain_test.dart` |
| **Datos** | `data/` | `LapStore` (el único que escribe SQL), `openLocalDatabase` (crea el esquema), `RaceApi` (el único que hace HTTP), y `loadTrackAsset` y `GameAssetServer` (archivos empaquetados en la app) | `domain`, sqflite, http, `flutter/services` | `logic`, `ui` | `sync_service_test.dart`: HTTP simulado y SQLite real (ffi) |
| **Lógica** | `logic/` | `RaceController` (el estado de la pantalla, un `ChangeNotifier`), `SyncService`, `RaceSimulation` (forge2d), `AiDriver` y `RaceSession` | `domain`, `data`, `flutter/foundation` | widgets y `ui` | `race_controller_test.dart`, `race_simulation_test.dart` |
| **Interfaz** | `ui/` | Menú, garaje, pantalla de carrera, HUD, mandos y vista 3D. Lee el estado de `RaceController` y llama a sus métodos | `logic` y `domain`; de `data`, solo los lectores de archivos de la app | `LapStore`, `local_database.dart`, `RaceApi`, sqflite, http | `home_screen_test.dart`, `race_screen_test.dart`, `garage_view_test.dart`, `race_view_test.dart` |
| Raíz de composición | `main.dart` | Abre SQLite y crea `LapStore`, `RaceApi`, `SyncService` y `RaceController`, que pasa a `HomeScreen` | todas | — | — |

- Las piezas se pasan por constructor. `HomeScreen` recibe el `RaceController` y la función `garage`, que construye el garaje 3D. `RaceScreen` recibe `onLap`, que guarda la vuelta, y `viewBuilder`, que construye la vista 3D. Las pruebas los cambian por versiones falsas, sin WebView.
- Las cuatro fronteras las vigila `test/architecture_test.dart`, que falla si una capa importa algo prohibido.
- Dos matices, para que la tabla diga la verdad:
  - `logic` no es Dart puro: `RaceController` usa `ChangeNotifier` de `flutter/foundation`, que no dibuja nada. Lo prohibido son los widgets.
  - `ui` sí importa `data`, pero solo para leer archivos de la propia app (el JSON del circuito y el servidor local del 3D). SQLite y HTTP quedan fuera de su alcance.
  - La carrera y el garaje crean sus propias piezas de juego mientras dura su pantalla: `RaceScreen` arma su `RaceSession`, y la vista 3D y el garaje usan el servidor local compartido (`GameAssetServer.shared()`). Nada de eso guarda datos ni sale del teléfono.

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
ui (HomeScreen, RaceScreen, GarageView) ─▶ logic (RaceController, SyncService) ─▶ data (LapStore → SQLite, RaceApi → HTTP)
 └─ solo archivos de la app ─▶ data (loadTrackAsset, GameAssetServer)
                               todas las capas ─▶ domain (tipos, catálogo, reglas, mezcla de clasificación)
```

- **Los widgets nunca ejecutan SQL ni HTTP.** Leen el estado de `RaceController` y llaman a sus métodos.
- `LapStore` es el único que escribe SQL, y `RaceApi` el único que hace HTTP.
- **Registrar una vuelta.** El juego llama a `RaceController.recordLap(ms)` al cerrar cada vuelta válida. Se guarda al instante en SQLite con un UUID v4 y `sync_status='pending'`. No toca la red.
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

### Móvil: el juego

```
RaceScreen (HUD, mandos, semáforo) ──toques──▶ RaceSession ──▶ RaceSimulation (forge2d, paso fijo 1/60 s)
     │                                            │            AiDriver × 11
     │                                            │            domain: lap_rules, race_standings, damage
     │                                            └─ vuelta válida ─▶ RaceScreen.onLap = RaceController.recordLap ─▶ SQLite (pending)
     └─ poses a 30 Hz ─────────▶ RaceView3D (WebView) ─▶ render.js ──┐
                                                                     ├─▶ car.js + three.js ◀── GameAssetServer (127.0.0.1)
HomeScreen ──escudería elegida──▶ GarageView (WebView) ─▶ garage.js ─┘
```

- **La física y las reglas van en Dart; el WebView solo dibuja.** Recibe la posición, el giro y la velocidad de los 12 coches 30 veces por segundo e interpola entre una y otra. Si mañana three.js se cambiara por otro motor de dibujo, la simulación no se enteraría.
- Por eso la carrera se prueba entera con `flutter test`, sin pantalla y con semilla fija: una carrera solo de IA en cada circuito, choques contra muros y entre coches, y la vuelta del jugador que llega a SQLite.
- **La vuelta del juego entra por el mismo camino que cualquier otra.** `recordLap` → SQLite `pending` → **Sincronizar** → `/sync/batch`. El backend, las reglas, la sincronización y la clasificación no cambiaron.
- `GameAssetServer` sirve `assets/game` solo en `127.0.0.1` y solo para GET de archivos de la app. Así la carrera y el garaje del menú cargan los GLB sin red.

### Recorrido de una vuelta, de punta a punta

1. **Carrera (ui → logic → domain).** `RaceScreen` pasa los toques a `RaceSession`, que avanza `RaceSimulation` en pasos de 1/60 s y juzga cada vuelta con `lap_rules`.
2. **Vuelta válida → SQLite (logic → data).** `RaceScreen` llama a `onLap`, que es `RaceController.recordLap`. Este crea un UUID v4 y `recorded_at`, y `LapStore.insertLap` guarda la fila como `pending`. No toca la red.
3. **Sincronizar (logic → data → HTTP).** `RaceController.sync` llama a `SyncService.sync`. Este lee `LapStore.pendingLaps`, y `RaceApi.syncBatch` las manda a `POST /sync/batch` en lotes de 500 como máximo.
4. **Servidor (presentation → business → persistence).**
   - `presentation` valida el JSON y lo convierte en `NewLap`.
   - `RaceService.sync_batch` aplica las reglas y la idempotencia.
   - `PgRaceRepository` inserta con `ON CONFLICT (id) DO NOTHING`.
   - Cada vuelta vuelve como `accepted`, `duplicate` o `rejected`.
5. **Marcar (data).** `LapStore.applyResults` deja las aceptadas y las duplicadas como `synced`, y las rechazadas como `rejected` con su motivo.
6. **Bajar la clasificación (data).** `RaceApi.leaderboard` pide `GET /leaderboard` de cada circuito con `updated_after`. `LapStore.saveLeaderboard` guarda la tabla y el nuevo cursor en una transacción.
7. **Pantalla (domain → ui).** `RaceController.refresh` mezcla la tabla guardada con las vueltas locales (`mergeLeaderboard`), y `HomeScreen` se vuelve a dibujar.

Si algo falla a mitad de camino:
- **Falla la subida (pasos 3 y 4):** ese lote sigue `pending` y se reintenta en el siguiente **Sincronizar**. Los lotes que el servidor ya confirmó quedan `synced`.
- **Falla solo la descarga (paso 6):** las vueltas ya están `synced` y se siguen viendo, porque la mezcla también incluye las sincronizadas.

### Datos: una base en cada lado

| | SQLite, en el teléfono | PostgreSQL, en el servidor |
|---|---|---|
| Tablas | `laps` (con `sync_status`: `pending`, `synced` o `rejected`, y `reject_reason`), `leaderboard_entries` (la última tabla descargada de cada circuito) y `track_sync` (el cursor `server_time` de cada circuito) | `drivers` y `tracks` (catálogo fijo, cargado por la migración) y `laps` (con `received_at` y un índice por circuito y fecha de llegada) |
| Para qué | Es lo que muestra la app: la pantalla nunca espera a la red | Es la verdad del campeonato: de aquí sale la clasificación oficial |
| Quién escribe | Solo `LapStore` | Solo `PgRaceRepository` |
| Esquema | `openLocalDatabase`, al abrir la base | `backend/migrations/0001_catalogo_y_vueltas.sql`, al arrancar la API |

- El `id` de cada vuelta lo genera el teléfono y es el mismo en las dos bases: es la clave de idempotencia.
- La regla de los 40 s no se repite como `CHECK` en PostgreSQL. Es una regla del negocio y vive en un solo sitio, `business/service.rs`.

### Despliegue

```
docker compose up --build
  db    postgres:17-alpine · volumen db-data · sin "ports": solo la API la ve
  api   backend/Dockerfile · DATABASE_URL · puerto ${API_PORT:-8080} → 8080
        espera al healthcheck de db y aplica las migraciones al arrancar

teléfono   flutter run --release --dart-define=API_URL=http://NOMBRE-DE-TU-MAC.local:8080
```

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

**Decisiones del juego**

- **Desviación pedida del enunciado.** El enunciado dejaba fuera los controles de conducción y pedía solo simular una vuelta. Por pedido expreso, la vuelta simulada se reemplazó por un juego de carreras. Lo que el enunciado evalúa (3 capas, offline-first, sync idempotente) sigue intacto.
- **Física 2D con forge2d (Box2D en Dart).** Los circuitos son planos, así que basta física en el plano de la pista. Un motor 3D completo solo añadiría vuelcos que nadie pidió y sería más difícil de ajustar. Además, al ser Dart puro, corre dentro de `flutter test`.
- **three.js en un WebView, dentro de la app.** Dibuja tal cual los GLB que salen de Blender. three.js va copiado en `assets/game/vendor` (versión fija, licencia MIT), sin CDN, para que el juego funcione en modo avión.
- **Circuitos a escala real (3,5–3,9 km).** Los primeros circuitos medían ~1,1 km y una vuelta perfecta duraba ~21 s. El backend rechaza toda vuelta de 40 s o menos, así que ninguna vuelta honesta se habría guardado. Se agrandaron los circuitos y no la regla. El exportador de Blender se niega a generar un circuito cuya vuelta perfecta dure menos de 50 s, y una prueba de Dart comprueba que los tres JSON de la app pasan de 45 s.
- **Las vueltas de la IA no se guardan.** Solo se guardan las del jugador. Si no, la clasificación se llenaría de tiempos que nadie corrió.
- **Una vuelta inválida no se guarda.** Es inválida si se salta un punto de control o se sale de la pista. Es como en la F1, y evita ganar tiempo con atajos.
- **El garaje usa el mismo motor 3D que la carrera.** Al elegir otra escudería (con ◀ ▶, deslizando o tocando un piloto), su coche entra rodando, frena con el morro hundido y queda balanceándose en la plataforma; el anterior acelera y se va. Los dos pilotos de un equipo comparten coche, así que cambiar entre ellos no repite la animación. El garaje y la carrera pintan el mismo `car_game.glb` con el color del equipo (`car.js`), así que el coche que eliges es el que corre. Mientras la carrera tapa el menú, el garaje deja de dibujar.
- **Menú en vertical, carrera en horizontal.** El menú se lee mejor de pie, y la carrera necesita ancho para los dos pulgares.
- **Identidad propia** (`ui/game_theme.dart`): asfalto oscuro, rojo de carreras, títulos en cursiva gruesa y los colores de cronometraje de la F1 (morado = mejor vuelta, verde = válida, amarillo = pendiente). Sustituye al tema generado por Material.

## Criterios de aceptación: qué se comprobó

Backend y sync comprobados el 21/12/2026; el juego, el 22/12/2026. En macOS con Docker, Rust 1.100 y Flutter 3.44, en el simulador iOS (iPhone 17).

| Criterio | Resultado | Cómo se comprobó |
|---|---|---|
| `cargo test` pasa sin PostgreSQL | ✅ | 19 pruebas: 14 de negocio y 5 del contrato HTTP, todas con el repositorio en memoria |
| `cargo clippy --all-targets -- -D warnings` sin avisos | ✅ | Ejecutado; sin avisos |
| `business/` no referencia `axum` ni `sqlx` | ✅ | `grep -rniE "axum\|sqlx" backend/src/business` no encuentra nada, y además lo vigila una prueba |
| `docker compose up --build` deja la API en el puerto 8080 | ✅ con matiz | Arrancó y respondió en `API_PORT=8088`, porque en la máquina de prueba el 8080 lo usaba otro programa. El contenedor escucha en 8080 y Compose publica `${API_PORT:-8080}` |
| Enviar dos veces el mismo lote no duplica | ✅ | Con curl contra PostgreSQL real, el segundo envío responde todo `duplicate` y `count(*) = count(distinct id)` |
| `flutter analyze` y `flutter test` pasan | ✅ | `flutter analyze` sin problemas; 61 pruebas pasan: las fronteras entre capas, sincronización con HTTP simulado, reglas de vuelta, daño, posiciones, una carrera solo de IA por circuito (los 12 terminan, nadie atraviesa un muro), menú y garaje, pantalla de carrera y resultados |
| Sin conexión: registrar 3 vueltas, cerrar, reabrir y verlas en la clasificación | ✅ con matiz | Con la versión anterior (vuelta simulada). Simulador iOS con la API apagada (`docker compose stop api`), porque el simulador no tiene modo avión. Detalle abajo |
| Al reconectar y pulsar Sincronizar, las 3 pasan a `synced` y aparecen en `GET /leaderboard` | ✅ | Tras `docker compose start api` y **Sincronizar**: 3 `sincronizada`, 0 pendientes, y `GET /leaderboard?track_id=trk-andino` las devuelve con 25/18/15 puntos |
| Garaje 3D sin red | ✅ | El garaje no usa el API: sus archivos salen de la app por `127.0.0.1`, como los de la carrera. En el simulador, cambiar de escudería hace entrar el coche nuevo. `garage_view_test.dart` comprueba qué se le pide a la página: el lado por el que entra, que un compañero de equipo no repita la animación y la pausa con el menú tapado. Si la página falla se ve `car.png` |
| Vueltas del juego sin conexión y luego sincronizadas | ✅ | Con la API apagada se corrió una carrera en el Volcán con el piloto automático: terminó P8 con 3 vueltas válidas guardadas como pendientes. **Sincronizar** avisó "Sin conexión con el servidor" y no perdió nada. Tras `docker compose start api` y **Sincronizar**: 0 pendientes, y `GET /leaderboard?track_id=trk-volcan` da P1 `drv-01` con 57 833 ms y 25 puntos. En PostgreSQL, `count(*) = count(distinct id)` y ninguna vuelta baja de 40 s |
| La carrera corre fluida | ✅ con matiz | 58–60 FPS con 12 coches en el simulador del Mac. No representa a un teléfono barato |

**Detalle del criterio sin conexión**

1. Se registraron 3 vueltas con la API apagada; quedaron como pendientes y en la clasificación como `provisional`.
2. Al pulsar **Sincronizar** apareció el aviso de que no hay conexión, y las vueltas siguieron pendientes.
3. La app se cerró del todo (`simctl terminate`) y se volvió a abrir: las 3 vueltas seguían ahí.

El vídeo `demo/formula_uno_demo.mp4` (3 min, no se versiona) muestra ese recorrido. Se grabó con `xcrun simctl io booted recordVideo` y se montó con ffmpeg: la parte central de la carrera va acelerada ×4.

**Qué no se pudo comprobar**

- El modo avión real de un teléfono. Para la app equivale a una conexión que falla, que es justo lo que se probó.
- La app en Android, porque no había emulador disponible. Está configurada (`10.0.2.2`, `network_security_config` de debug y de release), pero no se ejecutó. Tampoco el juego.
- Cerrar y reabrir la app con vueltas del juego pendientes. Se comprobó con la versión anterior, y la vuelta del juego se guarda por el mismo `LapStore`.
- Cómo se siente manejar con los dedos en un teléfono real: en el simulador las carreras se corrieron con el piloto automático.
- Un build *release* en un teléfono físico.
- El sonido con el interruptor de silencio de un iPhone real (iOS puede silenciar WebAudio) y en Android, donde está puesto `setMediaPlaybackRequiresUserGesture(false)` pero no se ejecutó. En el simulador iOS el audio arranca solo (`audio running`).
