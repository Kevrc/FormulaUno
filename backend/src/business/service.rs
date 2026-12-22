//! `RaceService`: los casos de uso del campeonato y TODAS sus reglas (tiempo mínimo,
//! catálogo, idempotencia, mejor vuelta, desempates y puntos). La capa HTTP solo traduce
//! peticiones a estas llamadas y la base de datos solo guarda y lee: se puede cambiar el
//! framework web o el motor de base de datos sin tocar una sola regla.

use std::cmp::Ordering;
use std::collections::HashMap;

use chrono::{DateTime, SubsecRound, TimeDelta, Utc};

use super::error::{RaceError, RuleViolation};
use super::model::{
    Catalog, InsertOutcome, Lap, Leaderboard, NewLap, Registered, Standing, SyncOutcome, SyncResult,
};
use super::points::points_for;
use super::repository::RaceRepository;

/// Una vuelta tiene que durar MÁS de 40 s: 40 000 ms exactos se rechazan.
pub const MIN_LAP_MS: i64 = 40_000;
/// Máximo de vueltas por petición de sincronización; el móvil parte sus pendientes en lotes.
pub const MAX_BATCH: usize = 500;
/// `server_time` se devuelve con este margen hacia atrás: una vuelta cuyo `received_at` se
/// asignó justo antes de consultar, pero que aún no estaba confirmada, entra en la próxima.
pub const SERVER_TIME_MARGIN_SECS: i64 = 5;

pub struct RaceService<R: RaceRepository> {
    repo: R,
    clock: fn() -> DateTime<Utc>,
}

impl<R: RaceRepository> RaceService<R> {
    pub fn new(repo: R) -> Self {
        Self::with_clock(repo, Utc::now)
    }

    /// Reloj inyectable: las pruebas fijan la hora en vez de depender del reloj real.
    pub fn with_clock(repo: R, clock: fn() -> DateTime<Utc>) -> Self {
        Self { repo, clock }
    }

    #[cfg(test)]
    pub(crate) fn repository(&self) -> &R {
        &self.repo
    }

    /// Registra una vuelta. Un reenvío idéntico devuelve `Duplicate` sin guardar otra vez,
    /// así el móvil puede reintentar sin miedo; con el mismo `id` y otros datos es un conflicto.
    pub async fn register_lap(&self, lap: NewLap) -> Result<Registered, RaceError> {
        let catalog = self.repo.catalog().await?;
        self.register_with(&catalog, lap).await
    }

    /// Sube de 1 a `MAX_BATCH` vueltas y devuelve un resultado por cada una. Una vuelta que
    /// incumple una regla se marca `Rejected` y el resto sigue. Si falla el almacenamiento se
    /// corta el lote; el móvil lo reintenta entero y las que ya entraron vuelven como `Duplicate`.
    pub async fn sync_batch(&self, laps: Vec<NewLap>) -> Result<Vec<SyncResult>, RaceError> {
        if laps.is_empty() {
            return Err(RuleViolation::BatchEmpty.into());
        }
        if laps.len() > MAX_BATCH {
            return Err(RuleViolation::BatchTooLarge.into());
        }
        let catalog = self.repo.catalog().await?;
        let mut results = Vec::with_capacity(laps.len());
        for lap in laps {
            let id = lap.id;
            let outcome = match self.register_with(&catalog, lap).await {
                Ok(Registered::Created(_)) => SyncOutcome::Accepted,
                Ok(Registered::Duplicate(_)) => SyncOutcome::Duplicate,
                Err(RaceError::Rule(violation)) => SyncOutcome::Rejected(violation),
                Err(storage @ RaceError::Storage(_)) => return Err(storage),
            };
            results.push(SyncResult { id, outcome });
        }
        Ok(results)
    }

    /// Clasificación completa de un circuito, o `changed: false` si no llegó nada nuevo
    /// después de `updated_after`. Se manda la tabla entera y no solo lo que cambió porque una
    /// sola vuelta nueva puede mover la posición y los puntos de todos.
    pub async fn leaderboard(
        &self,
        track_id: &str,
        updated_after: Option<DateTime<Utc>>,
    ) -> Result<Leaderboard, RaceError> {
        // Se toma ANTES de consultar: lo que llegue durante la consulta queda después del cursor.
        let server_time = (self.clock)() - TimeDelta::seconds(SERVER_TIME_MARGIN_SECS);
        let catalog = self.repo.catalog().await?;
        if !catalog.tracks.contains(track_id) {
            return Err(RuleViolation::UnknownTrack.into());
        }
        let changed = match updated_after {
            Some(after) => self.repo.has_laps_after(track_id, after).await?,
            None => true,
        };
        let entries = if changed {
            standings(self.repo.laps_for_track(track_id).await?)
        } else {
            Vec::new()
        };
        Ok(Leaderboard {
            track_id: track_id.to_owned(),
            changed,
            server_time,
            entries,
        })
    }

    async fn register_with(&self, catalog: &Catalog, new: NewLap) -> Result<Registered, RaceError> {
        validate(catalog, &new)?;
        let lap = Lap {
            id: new.id,
            driver_id: new.driver_id,
            track_id: new.track_id,
            lap_ms: new.lap_ms,
            // PostgreSQL guarda microsegundos: truncar aquí hace que un reenvío con más decimales
            // se reconozca como el mismo dato y no como un conflicto.
            recorded_at: new.recorded_at.trunc_subsecs(6),
            received_at: (self.clock)().trunc_subsecs(6),
        };
        match self.repo.insert_lap(&lap).await? {
            InsertOutcome::Inserted => Ok(Registered::Created(lap)),
            InsertOutcome::AlreadyExists(saved) if saved.same_data(&lap) => {
                Ok(Registered::Duplicate(saved))
            }
            InsertOutcome::AlreadyExists(_) => Err(RuleViolation::IdConflict.into()),
        }
    }
}

fn validate(catalog: &Catalog, lap: &NewLap) -> Result<(), RuleViolation> {
    if lap.lap_ms <= MIN_LAP_MS {
        return Err(RuleViolation::LapTooFast);
    }
    if !catalog.drivers.contains(&lap.driver_id) {
        return Err(RuleViolation::UnknownDriver);
    }
    if !catalog.tracks.contains(&lap.track_id) {
        return Err(RuleViolation::UnknownTrack);
    }
    Ok(())
}

/// Orden de carrera: menor tiempo; a igual tiempo, quien lo marcó antes (`recorded_at`);
/// y si aún empatan, el `id` de la vuelta, para que el orden sea siempre el mismo.
fn race_order(a: &Lap, b: &Lap) -> Ordering {
    a.lap_ms
        .cmp(&b.lap_ms)
        .then(a.recorded_at.cmp(&b.recorded_at))
        .then(a.id.cmp(&b.id))
}

/// Mejor vuelta de cada piloto, ordenadas, con su posición y sus puntos.
fn standings(laps: Vec<Lap>) -> Vec<Standing> {
    let mut best: HashMap<String, Lap> = HashMap::new();
    for lap in laps {
        let improves = best
            .get(&lap.driver_id)
            .is_none_or(|current| race_order(&lap, current) == Ordering::Less);
        if improves {
            best.insert(lap.driver_id.clone(), lap);
        }
    }
    let mut ordered: Vec<Lap> = best.into_values().collect();
    ordered.sort_by(race_order);
    ordered
        .into_iter()
        .zip(1u32..)
        .map(|(lap, position)| Standing {
            position,
            driver_id: lap.driver_id,
            best_lap_ms: lap.lap_ms,
            points: points_for(position),
        })
        .collect()
}
