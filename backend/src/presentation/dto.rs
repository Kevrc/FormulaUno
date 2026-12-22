//! Formas JSON de la API. Están separadas del modelo de dominio para que cambiar el contrato
//! HTTP (nombres de campo, formato) no obligue a tocar las reglas, y al revés.

use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::business::model::{Lap, Leaderboard, NewLap, Standing, SyncOutcome, SyncResult};

#[derive(Debug, Clone, Deserialize)]
pub struct LapIn {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
}

impl From<LapIn> for NewLap {
    fn from(dto: LapIn) -> Self {
        Self {
            id: dto.id,
            driver_id: dto.driver_id,
            track_id: dto.track_id,
            lap_ms: dto.lap_ms,
            recorded_at: dto.recorded_at,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct LapOut {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
    pub received_at: DateTime<Utc>,
}

impl From<Lap> for LapOut {
    fn from(lap: Lap) -> Self {
        Self {
            id: lap.id,
            driver_id: lap.driver_id,
            track_id: lap.track_id,
            lap_ms: lap.lap_ms,
            recorded_at: lap.recorded_at,
            received_at: lap.received_at,
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct BatchIn {
    pub laps: Vec<LapIn>,
}

#[derive(Debug, Serialize)]
pub struct BatchOut {
    pub results: Vec<ResultOut>,
}

#[derive(Debug, Serialize)]
pub struct ResultOut {
    pub id: Uuid,
    pub status: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reason: Option<&'static str>,
}

impl From<SyncResult> for ResultOut {
    fn from(result: SyncResult) -> Self {
        let (status, reason) = match result.outcome {
            SyncOutcome::Accepted => ("accepted", None),
            SyncOutcome::Duplicate => ("duplicate", None),
            SyncOutcome::Rejected(violation) => ("rejected", Some(violation.code())),
        };
        Self {
            id: result.id,
            status,
            reason,
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct LeaderboardQuery {
    pub track_id: String,
    pub updated_after: Option<DateTime<Utc>>,
}

#[derive(Debug, Serialize)]
pub struct LeaderboardOut {
    pub track_id: String,
    pub changed: bool,
    pub server_time: DateTime<Utc>,
    pub entries: Vec<EntryOut>,
}

#[derive(Debug, Serialize)]
pub struct EntryOut {
    pub position: u32,
    pub driver_id: String,
    pub best_lap_ms: i64,
    pub points: u32,
}

impl From<Standing> for EntryOut {
    fn from(row: Standing) -> Self {
        Self {
            position: row.position,
            driver_id: row.driver_id,
            best_lap_ms: row.best_lap_ms,
            points: row.points,
        }
    }
}

impl From<Leaderboard> for LeaderboardOut {
    fn from(board: Leaderboard) -> Self {
        Self {
            track_id: board.track_id,
            changed: board.changed,
            server_time: board.server_time,
            entries: board.entries.into_iter().map(EntryOut::from).collect(),
        }
    }
}
