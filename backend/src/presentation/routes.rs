//! Rutas HTTP. Cada manejador hace tres cosas y ninguna regla: convierte el JSON en tipos del
//! dominio, llama a `RaceService` y convierte la respuesta (o el error) otra vez en HTTP.

use std::sync::Arc;

use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::extract::{Query, State};
use axum::http::StatusCode;
use axum::routing::{get, post};
use axum::{Json, Router};

use super::dto::{BatchIn, BatchOut, LapIn, LapOut, LeaderboardOut, LeaderboardQuery, ResultOut};
use super::error::ApiError;
use crate::business::model::{NewLap, Registered};
use crate::business::repository::RaceRepository;
use crate::business::service::RaceService;

type Shared<R> = State<Arc<RaceService<R>>>;

pub fn router<R: RaceRepository + 'static>(service: Arc<RaceService<R>>) -> Router {
    Router::new()
        .route("/laps", post(create_lap::<R>))
        .route("/sync/batch", post(sync_batch::<R>))
        .route("/leaderboard", get(leaderboard::<R>))
        .route("/health", get(|| async { "ok" }))
        .fallback(|| async {
            ApiError::new(StatusCode::NOT_FOUND, "not_found", "ruta inexistente")
        })
        .method_not_allowed_fallback(|| async {
            ApiError::new(
                StatusCode::METHOD_NOT_ALLOWED,
                "method_not_allowed",
                "método no permitido en esta ruta",
            )
        })
        .with_state(service)
}

/// 201 si la vuelta es nueva; 200 si es un reenvío idéntico (no se duplica).
async fn create_lap<R: RaceRepository>(
    State(service): Shared<R>,
    payload: Result<Json<LapIn>, JsonRejection>,
) -> Result<(StatusCode, Json<LapOut>), ApiError> {
    let Json(lap) = payload?;
    match service.register_lap(lap.into()).await? {
        Registered::Created(saved) => Ok((StatusCode::CREATED, Json(saved.into()))),
        Registered::Duplicate(saved) => Ok((StatusCode::OK, Json(saved.into()))),
    }
}

async fn sync_batch<R: RaceRepository>(
    State(service): Shared<R>,
    payload: Result<Json<BatchIn>, JsonRejection>,
) -> Result<Json<BatchOut>, ApiError> {
    let Json(batch) = payload?;
    let laps: Vec<NewLap> = batch.laps.into_iter().map(NewLap::from).collect();
    let results = service.sync_batch(laps).await?;
    Ok(Json(BatchOut {
        results: results.into_iter().map(ResultOut::from).collect(),
    }))
}

async fn leaderboard<R: RaceRepository>(
    State(service): Shared<R>,
    query: Result<Query<LeaderboardQuery>, QueryRejection>,
) -> Result<Json<LeaderboardOut>, ApiError> {
    let Query(query) = query?;
    let board = service
        .leaderboard(&query.track_id, query.updated_after)
        .await?;
    Ok(Json(board.into()))
}
