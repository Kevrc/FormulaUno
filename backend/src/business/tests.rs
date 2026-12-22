//! Pruebas de las reglas con el repositorio en memoria: `cargo test` no necesita PostgreSQL.

use std::cell::Cell;
use std::fs;
use std::path::Path;

use chrono::{DateTime, TimeDelta, Utc};
use uuid::Uuid;

use super::error::{RaceError, RuleViolation};
use super::memory::MemoryRepository;
use super::model::{NewLap, Registered, SyncOutcome};
use super::service::{MAX_BATCH, MIN_LAP_MS, RaceService, SERVER_TIME_MARGIN_SECS};

const DRIVERS: [&str; 12] = [
    "drv-01", "drv-02", "drv-03", "drv-04", "drv-05", "drv-06", "drv-07", "drv-08", "drv-09",
    "drv-10", "drv-11", "drv-12",
];
const TRACKS: [&str; 3] = ["trk-andino", "trk-volcan", "trk-costa"];
const TRACK: &str = "trk-costa";
const START: i64 = 1_767_225_600; // 2026-01-01T00:00:00Z

thread_local! {
    // Cada prueba corre en su propio hilo: su reloj no interfiere con las demás.
    static NOW: Cell<i64> = const { Cell::new(START) };
}

/// Reloj de prueba: avanza 1 s en cada lectura, así cada `received_at` es distinto.
fn tick() -> DateTime<Utc> {
    NOW.with(|now| {
        let secs = now.get();
        now.set(secs + 1);
        at(secs)
    })
}

fn at(secs: i64) -> DateTime<Utc> {
    DateTime::from_timestamp(secs, 0).expect("fecha válida")
}

fn service() -> RaceService<MemoryRepository> {
    RaceService::with_clock(MemoryRepository::new(&DRIVERS, &TRACKS), tick)
}

fn lap(driver: &str, lap_ms: i64) -> NewLap {
    NewLap {
        id: Uuid::new_v4(),
        driver_id: driver.to_owned(),
        track_id: TRACK.to_owned(),
        lap_ms,
        recorded_at: at(1_000),
    }
}

#[tokio::test]
async fn rechaza_40000_ms_y_acepta_40001() {
    let svc = service();

    let at_limit = svc.register_lap(lap("drv-01", MIN_LAP_MS)).await;
    let above = svc.register_lap(lap("drv-01", MIN_LAP_MS + 1)).await;

    assert_eq!(at_limit, Err(RaceError::Rule(RuleViolation::LapTooFast)));
    assert!(matches!(above, Ok(Registered::Created(_))));
    assert_eq!(svc.repository().stored().len(), 1);
}

#[tokio::test]
async fn rechaza_piloto_o_circuito_fuera_del_catalogo() {
    let svc = service();
    let unknown_track = NewLap {
        track_id: "trk-luna".to_owned(),
        ..lap("drv-01", 70_000)
    };

    let driver = svc.register_lap(lap("drv-99", 70_000)).await;
    let track = svc.register_lap(unknown_track).await;

    assert_eq!(driver, Err(RaceError::Rule(RuleViolation::UnknownDriver)));
    assert_eq!(track, Err(RaceError::Rule(RuleViolation::UnknownTrack)));
    assert!(svc.repository().stored().is_empty());
}

#[tokio::test]
async fn reenvio_identico_es_duplicado_y_no_se_guarda_dos_veces() {
    let svc = service();
    let original = lap("drv-01", 70_000);
    // Mismo instante con nanosegundos: tras truncar a microsegundos es el mismo dato.
    let resend = NewLap {
        recorded_at: original.recorded_at + TimeDelta::nanoseconds(300),
        ..original.clone()
    };

    let first = svc.register_lap(original).await;
    let second = svc.register_lap(resend).await;

    let Ok(Registered::Created(created)) = first else {
        panic!("la primera debía crearse")
    };
    assert_eq!(second, Ok(Registered::Duplicate(created)));
    assert_eq!(svc.repository().stored().len(), 1);
}

#[tokio::test]
async fn reenvio_con_otros_datos_es_conflicto_y_conserva_el_original() {
    let svc = service();
    let original = lap("drv-01", 70_000);
    let altered = NewLap {
        lap_ms: 65_000,
        ..original.clone()
    };

    svc.register_lap(original).await.expect("primera vuelta");
    let second = svc.register_lap(altered).await;

    assert_eq!(second, Err(RaceError::Rule(RuleViolation::IdConflict)));
    assert_eq!(svc.repository().stored()[0].lap_ms, 70_000);
}

#[tokio::test]
async fn lote_con_validas_duplicadas_e_invalidas_da_un_resultado_por_vuelta() {
    let svc = service();
    let already = lap("drv-02", 72_000);
    svc.register_lap(already.clone())
        .await
        .expect("vuelta previa");
    let valid = lap("drv-01", 70_000);
    let too_fast = lap("drv-03", 39_000);
    let conflict = NewLap {
        lap_ms: 99_000,
        ..already.clone()
    };
    let batch = vec![
        valid.clone(),
        already.clone(),
        too_fast.clone(),
        conflict,
        valid.clone(),
    ];

    let results = svc.sync_batch(batch).await.expect("el lote se procesa");

    let outcomes: Vec<_> = results.iter().map(|r| (r.id, r.outcome.clone())).collect();
    assert_eq!(
        outcomes,
        vec![
            (valid.id, SyncOutcome::Accepted),
            (already.id, SyncOutcome::Duplicate),
            (
                too_fast.id,
                SyncOutcome::Rejected(RuleViolation::LapTooFast)
            ),
            (already.id, SyncOutcome::Rejected(RuleViolation::IdConflict)),
            (valid.id, SyncOutcome::Duplicate),
        ]
    );
    assert_eq!(svc.repository().stored().len(), 2);
}

#[tokio::test]
async fn reenviar_el_mismo_lote_no_crea_duplicados() {
    let svc = service();
    let batch = vec![lap("drv-01", 70_000), lap("drv-02", 71_000)];

    svc.sync_batch(batch.clone()).await.expect("primer envío");
    let again = svc.sync_batch(batch).await.expect("segundo envío");

    assert!(again.iter().all(|r| r.outcome == SyncOutcome::Duplicate));
    assert_eq!(svc.repository().stored().len(), 2);
}

#[tokio::test]
async fn lote_vacio_o_de_mas_de_500_se_rechaza_entero() {
    let svc = service();
    let oversized = (0..=MAX_BATCH).map(|_| lap("drv-01", 70_000)).collect();

    let empty = svc.sync_batch(Vec::new()).await;
    let too_large = svc.sync_batch(oversized).await;

    assert_eq!(empty, Err(RaceError::Rule(RuleViolation::BatchEmpty)));
    assert_eq!(
        too_large,
        Err(RaceError::Rule(RuleViolation::BatchTooLarge))
    );
    assert!(svc.repository().stored().is_empty());
}

#[tokio::test]
async fn clasificacion_cuenta_solo_la_mejor_vuelta_de_cada_piloto() {
    let svc = service();
    for (driver, ms) in [
        ("drv-01", 75_000),
        ("drv-01", 68_000),
        ("drv-02", 70_000),
        ("drv-01", 90_000),
    ] {
        svc.register_lap(lap(driver, ms))
            .await
            .expect("vuelta válida");
    }
    let elsewhere = NewLap {
        track_id: "trk-andino".to_owned(),
        ..lap("drv-03", 50_000)
    };
    svc.register_lap(elsewhere).await.expect("otro circuito");

    let board = svc.leaderboard(TRACK, None).await.expect("clasificación");

    let rows: Vec<_> = board
        .entries
        .iter()
        .map(|e| (e.position, e.driver_id.as_str(), e.best_lap_ms))
        .collect();
    assert_eq!(rows, vec![(1, "drv-01", 68_000), (2, "drv-02", 70_000)]);
}

#[tokio::test]
async fn empate_gana_el_recorded_at_mas_antiguo_y_despues_el_id() {
    let svc = service();
    let later = NewLap {
        recorded_at: at(2_000),
        ..lap("drv-01", 70_000)
    };
    let earlier = NewLap {
        recorded_at: at(1_000),
        ..lap("drv-02", 70_000)
    };
    let same_time_low_id = NewLap {
        id: Uuid::from_u128(1),
        recorded_at: at(3_000),
        ..lap("drv-03", 71_000)
    };
    let same_time_high_id = NewLap {
        id: Uuid::from_u128(2),
        recorded_at: at(3_000),
        ..lap("drv-04", 71_000)
    };
    for new in [later, same_time_high_id, earlier, same_time_low_id] {
        svc.register_lap(new).await.expect("vuelta válida");
    }

    let board = svc.leaderboard(TRACK, None).await.expect("clasificación");

    let order: Vec<_> = board.entries.iter().map(|e| e.driver_id.as_str()).collect();
    assert_eq!(order, vec!["drv-02", "drv-01", "drv-03", "drv-04"]);
}

#[tokio::test]
async fn puntos_f1_por_posicion_y_el_undecimo_recibe_cero() {
    let svc = service();
    for (i, driver) in DRIVERS.iter().enumerate() {
        svc.register_lap(lap(driver, 60_000 + i as i64 * 100))
            .await
            .expect("vuelta válida");
    }

    let board = svc.leaderboard(TRACK, None).await.expect("clasificación");

    let points: Vec<u32> = board.entries.iter().map(|e| e.points).collect();
    assert_eq!(points, vec![25, 18, 15, 12, 10, 8, 6, 4, 2, 1, 0, 0]);
    assert_eq!(board.entries[10].driver_id, "drv-11");
}

#[tokio::test]
async fn sin_vueltas_nuevas_responde_changed_false_y_server_time_con_margen() {
    let svc = service();
    svc.register_lap(lap("drv-01", 70_000))
        .await
        .expect("vuelta válida");
    let first = svc
        .leaderboard(TRACK, None)
        .await
        .expect("primera descarga");
    let query_time = NOW.with(Cell::get);

    let second = svc
        .leaderboard(TRACK, Some(first.server_time + TimeDelta::seconds(10)))
        .await;

    let second = second.expect("segunda descarga");
    assert!(first.changed && !second.changed);
    assert!(second.entries.is_empty());
    assert_eq!(
        second.server_time,
        at(query_time) - TimeDelta::seconds(SERVER_TIME_MARGIN_SECS)
    );
}

#[tokio::test]
async fn una_vuelta_nueva_tras_el_cursor_devuelve_la_tabla_completa() {
    let svc = service();
    svc.register_lap(lap("drv-01", 70_000))
        .await
        .expect("vuelta válida");
    let cursor = NOW.with(Cell::get) - 1; // received_at de la primera vuelta
    svc.register_lap(lap("drv-02", 69_000))
        .await
        .expect("vuelta nueva");

    let board = svc
        .leaderboard(TRACK, Some(at(cursor)))
        .await
        .expect("clasificación");

    assert!(board.changed);
    assert_eq!(
        board.entries.len(),
        2,
        "manda toda la tabla, no solo la fila nueva"
    );
    assert_eq!(board.entries[0].driver_id, "drv-02");
}

#[tokio::test]
async fn clasificacion_de_un_circuito_desconocido_es_un_error() {
    let result = service().leaderboard("trk-luna", None).await;

    assert_eq!(
        result.map(|b| b.changed),
        Err(RaceError::Rule(RuleViolation::UnknownTrack))
    );
}

#[test]
fn negocio_no_depende_del_framework_web_ni_del_driver_de_base_de_datos() {
    // Los nombres se arman por partes para que este archivo tampoco los contenga.
    let forbidden = [concat!("ax", "um"), concat!("sq", "lx")];
    let dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("src/business");
    let mut checked = 0;
    for entry in fs::read_dir(&dir).expect("carpeta business") {
        let path = entry.expect("entrada").path();
        let source = fs::read_to_string(&path).expect("archivo legible");
        for name in forbidden {
            assert!(!source.contains(name), "{} menciona {name}", path.display());
        }
        checked += 1;
    }
    assert!(checked >= 5, "solo se revisaron {checked} archivos");
}
