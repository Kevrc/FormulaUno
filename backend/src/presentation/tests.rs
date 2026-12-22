//! Pruebas del contrato HTTP (códigos de estado y forma del JSON) con el repositorio en
//! memoria: comprueban la traducción de la capa, no las reglas, que ya prueba `business`.

use std::sync::Arc;

use axum::Router;
use axum::body::Body;
use axum::http::{Request, StatusCode};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use tower::ServiceExt;
use uuid::Uuid;

use super::router;
use crate::business::memory::MemoryRepository;
use crate::business::service::RaceService;

fn app() -> Router {
    let repo = MemoryRepository::new(&["drv-01", "drv-02"], &["trk-costa"]);
    router(Arc::new(RaceService::new(repo)))
}

async fn call(app: &Router, method: &str, uri: &str, body: Option<Value>) -> (StatusCode, Value) {
    let request = Request::builder()
        .method(method)
        .uri(uri)
        .header("content-type", "application/json")
        .body(body.map_or_else(Body::empty, |json| Body::from(json.to_string())))
        .expect("petición válida");
    let response = app.clone().oneshot(request).await.expect("respuesta");
    let status = response.status();
    let bytes = response
        .into_body()
        .collect()
        .await
        .expect("cuerpo")
        .to_bytes();
    (
        status,
        serde_json::from_slice(&bytes).unwrap_or(Value::Null),
    )
}

fn lap(id: Uuid, driver: &str, lap_ms: i64) -> Value {
    json!({ "id": id, "driver_id": driver, "track_id": "trk-costa", "lap_ms": lap_ms,
            "recorded_at": "2026-01-01T12:00:00Z" })
}

#[tokio::test]
async fn post_laps_responde_201_200_409_y_422() {
    let app = app();
    let id = Uuid::new_v4();

    let (created, body) = call(&app, "POST", "/laps", Some(lap(id, "drv-01", 70_000))).await;
    let (repeated, _) = call(&app, "POST", "/laps", Some(lap(id, "drv-01", 70_000))).await;
    let (conflict, conflict_body) =
        call(&app, "POST", "/laps", Some(lap(id, "drv-01", 71_000))).await;
    let (invalid, invalid_body) = call(
        &app,
        "POST",
        "/laps",
        Some(lap(Uuid::new_v4(), "drv-01", 40_000)),
    )
    .await;

    assert_eq!(
        (created, repeated, conflict, invalid),
        (
            StatusCode::CREATED,
            StatusCode::OK,
            StatusCode::CONFLICT,
            StatusCode::UNPROCESSABLE_ENTITY
        )
    );
    assert!(body["received_at"].is_string());
    assert_eq!(conflict_body["error"]["code"], "id_conflict");
    assert_eq!(invalid_body["error"]["code"], "lap_too_fast");
    assert!(invalid_body["error"]["message"].is_string());
}

#[tokio::test]
async fn sync_batch_devuelve_un_resultado_por_vuelta() {
    let app = app();
    let (ok, dup, bad) = (Uuid::new_v4(), Uuid::new_v4(), Uuid::new_v4());
    call(&app, "POST", "/laps", Some(lap(dup, "drv-02", 72_000))).await;
    let batch = json!({ "laps": [lap(ok, "drv-01", 70_000), lap(dup, "drv-02", 72_000), lap(bad, "drv-01", 39_000)] });

    let (status, body) = call(&app, "POST", "/sync/batch", Some(batch)).await;

    assert_eq!(status, StatusCode::OK);
    assert_eq!(
        body,
        json!({ "results": [
        { "id": ok, "status": "accepted" },
        { "id": dup, "status": "duplicate" },
        { "id": bad, "status": "rejected", "reason": "lap_too_fast" },
    ] })
    );
}

#[tokio::test]
async fn lote_vacio_es_422_con_formato_de_error() {
    let (status, body) = call(&app(), "POST", "/sync/batch", Some(json!({ "laps": [] }))).await;

    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["error"]["code"], "batch_empty");
}

#[tokio::test]
async fn leaderboard_devuelve_tabla_server_time_y_luego_changed_false() {
    let app = app();
    call(
        &app,
        "POST",
        "/laps",
        Some(lap(Uuid::new_v4(), "drv-01", 70_000)),
    )
    .await;

    let (status, first) = call(&app, "GET", "/leaderboard?track_id=trk-costa", None).await;
    let next = format!(
        "/leaderboard?track_id=trk-costa&updated_after={}",
        "2099-01-01T00:00:00Z"
    );
    let (_, second) = call(&app, "GET", &next, None).await;

    assert_eq!(status, StatusCode::OK);
    assert_eq!(first["changed"], true);
    assert_eq!(
        first["entries"],
        json!([{ "position": 1, "driver_id": "drv-01", "best_lap_ms": 70000, "points": 25 }])
    );
    assert!(first["server_time"].is_string());
    assert_eq!(
        (second["changed"].clone(), second["entries"].clone()),
        (json!(false), json!([]))
    );
}

#[tokio::test]
async fn errores_de_formato_y_rutas_usan_el_mismo_json_de_error() {
    let app = app();

    let (missing_track, a) = call(&app, "GET", "/leaderboard", None).await;
    let (bad_json, b) = call(&app, "POST", "/laps", Some(json!({ "id": "no-es-uuid" }))).await;
    let (unknown, c) = call(&app, "GET", "/no-existe", None).await;

    assert_eq!(missing_track, StatusCode::BAD_REQUEST);
    assert_eq!(bad_json, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(unknown, StatusCode::NOT_FOUND);
    for body in [a, b, c] {
        assert!(
            body["error"]["code"].is_string() && body["error"]["message"].is_string(),
            "{body}"
        );
    }
}
