//! `PgRaceRepository`: el adaptador de PostgreSQL. Usa `sqlx::query` con parámetros (no las
//! macros `query!`), así el proyecto compila sin una base de datos encendida.

use chrono::{DateTime, Utc};
use sqlx::postgres::PgPoolOptions;
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

use crate::business::error::RepoError;
use crate::business::model::{Catalog, InsertOutcome, Lap};
use crate::business::repository::RaceRepository;

const MAX_CONNECTIONS: u32 = 10;
const SELECT_BY_ID: &str =
    "SELECT id, driver_id, track_id, lap_ms, recorded_at, received_at FROM laps WHERE id = $1";
const SELECT_BY_TRACK: &str = "SELECT id, driver_id, track_id, lap_ms, recorded_at, received_at FROM laps WHERE track_id = $1";

pub struct PgRaceRepository {
    pool: PgPool,
}

impl PgRaceRepository {
    /// Conecta y aplica las migraciones pendientes: el esquema y el catálogo quedan listos al arrancar.
    pub async fn connect(database_url: &str) -> Result<Self, sqlx::Error> {
        let pool = PgPoolOptions::new()
            .max_connections(MAX_CONNECTIONS)
            .connect(database_url)
            .await?;
        sqlx::migrate!("./migrations").run(&pool).await?;
        Ok(Self { pool })
    }
}

/// Fila tal como sale de la tabla `laps`.
#[derive(FromRow)]
struct LapRow {
    id: Uuid,
    driver_id: String,
    track_id: String,
    lap_ms: i64,
    recorded_at: DateTime<Utc>,
    received_at: DateTime<Utc>,
}

impl From<LapRow> for Lap {
    fn from(row: LapRow) -> Self {
        Self {
            id: row.id,
            driver_id: row.driver_id,
            track_id: row.track_id,
            lap_ms: row.lap_ms,
            recorded_at: row.recorded_at,
            received_at: row.received_at,
        }
    }
}

/// El negocio no conoce `sqlx::Error`: recibe un `RepoError` con el detalle para el registro.
fn storage(err: sqlx::Error) -> RepoError {
    RepoError(err.to_string())
}

impl RaceRepository for PgRaceRepository {
    async fn catalog(&self) -> Result<Catalog, RepoError> {
        let drivers: Vec<String> = sqlx::query_scalar("SELECT id FROM drivers")
            .fetch_all(&self.pool)
            .await
            .map_err(storage)?;
        let tracks: Vec<String> = sqlx::query_scalar("SELECT id FROM tracks")
            .fetch_all(&self.pool)
            .await
            .map_err(storage)?;
        Ok(Catalog {
            drivers: drivers.into_iter().collect(),
            tracks: tracks.into_iter().collect(),
        })
    }

    async fn insert_lap(&self, lap: &Lap) -> Result<InsertOutcome, RepoError> {
        // ON CONFLICT DO NOTHING es atómico: si dos peticiones traen el mismo id a la vez,
        // solo una inserta y la otra ve `rows_affected = 0`.
        let inserted = sqlx::query(
            "INSERT INTO laps (id, driver_id, track_id, lap_ms, recorded_at, received_at) \
             VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (id) DO NOTHING",
        )
        .bind(lap.id)
        .bind(&lap.driver_id)
        .bind(&lap.track_id)
        .bind(lap.lap_ms)
        .bind(lap.recorded_at)
        .bind(lap.received_at)
        .execute(&self.pool)
        .await
        .map_err(storage)?
        .rows_affected();
        if inserted == 1 {
            return Ok(InsertOutcome::Inserted);
        }
        let saved: LapRow = sqlx::query_as(SELECT_BY_ID)
            .bind(lap.id)
            .fetch_one(&self.pool)
            .await
            .map_err(storage)?;
        Ok(InsertOutcome::AlreadyExists(saved.into()))
    }

    async fn has_laps_after(
        &self,
        track_id: &str,
        after: DateTime<Utc>,
    ) -> Result<bool, RepoError> {
        sqlx::query_scalar(
            "SELECT EXISTS (SELECT 1 FROM laps WHERE track_id = $1 AND received_at > $2)",
        )
        .bind(track_id)
        .bind(after)
        .fetch_one(&self.pool)
        .await
        .map_err(storage)
    }

    async fn laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, RepoError> {
        // shortcut: trae todas las vueltas del circuito y el negocio elige la mejor por piloto;
        // con decenas de miles de vueltas convendría un DISTINCT ON en SQL (sin mover el orden ni los puntos).
        let rows: Vec<LapRow> = sqlx::query_as(SELECT_BY_TRACK)
            .bind(track_id)
            .fetch_all(&self.pool)
            .await
            .map_err(storage)?;
        Ok(rows.into_iter().map(Lap::from).collect())
    }
}
