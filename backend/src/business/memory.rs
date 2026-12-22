//! Repositorio en memoria para las pruebas: cumple el mismo contrato que PostgreSQL, así
//! las reglas se prueban con `cargo test` sin levantar ninguna base de datos.

use std::sync::Mutex;

use chrono::{DateTime, Utc};

use super::error::RepoError;
use super::model::{Catalog, InsertOutcome, Lap};
use super::repository::RaceRepository;

pub struct MemoryRepository {
    catalog: Catalog,
    laps: Mutex<Vec<Lap>>,
}

impl MemoryRepository {
    pub fn new(drivers: &[&str], tracks: &[&str]) -> Self {
        let catalog = Catalog {
            drivers: drivers.iter().map(|d| (*d).to_owned()).collect(),
            tracks: tracks.iter().map(|t| (*t).to_owned()).collect(),
        };
        Self {
            catalog,
            laps: Mutex::new(Vec::new()),
        }
    }

    pub fn stored(&self) -> Vec<Lap> {
        self.laps.lock().expect("mutex envenenado").clone()
    }
}

impl RaceRepository for MemoryRepository {
    async fn catalog(&self) -> Result<Catalog, RepoError> {
        Ok(self.catalog.clone())
    }

    async fn insert_lap(&self, lap: &Lap) -> Result<InsertOutcome, RepoError> {
        // Comprobar y guardar con el candado tomado: atómico, como ON CONFLICT en PostgreSQL.
        let mut laps = self.laps.lock().expect("mutex envenenado");
        if let Some(saved) = laps.iter().find(|saved| saved.id == lap.id) {
            return Ok(InsertOutcome::AlreadyExists(saved.clone()));
        }
        laps.push(lap.clone());
        Ok(InsertOutcome::Inserted)
    }

    async fn has_laps_after(
        &self,
        track_id: &str,
        after: DateTime<Utc>,
    ) -> Result<bool, RepoError> {
        let laps = self.laps.lock().expect("mutex envenenado");
        Ok(laps
            .iter()
            .any(|lap| lap.track_id == track_id && lap.received_at > after))
    }

    async fn laps_for_track(&self, track_id: &str) -> Result<Vec<Lap>, RepoError> {
        let laps = self.laps.lock().expect("mutex envenenado");
        Ok(laps
            .iter()
            .filter(|lap| lap.track_id == track_id)
            .cloned()
            .collect())
    }
}
