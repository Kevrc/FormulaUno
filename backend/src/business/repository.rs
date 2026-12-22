//! Puerto de salida del negocio: qué necesita guardar y leer, sin decir cómo.
//!
//! El trait vive en `business` y no en `persistence` porque el contrato lo define quien lo
//! usa. PostgreSQL lo implementa desde fuera y las pruebas lo implementan en memoria, así la
//! dependencia apunta hacia dentro: persistence -> business, nunca al revés.

use std::future::Future;

use chrono::{DateTime, Utc};

use super::error::RepoError;
use super::model::{Catalog, InsertOutcome, Lap};

pub trait RaceRepository: Send + Sync {
    fn catalog(&self) -> impl Future<Output = Result<Catalog, RepoError>> + Send;

    /// Guarda la vuelta si su `id` no existe; si existe, devuelve la guardada.
    /// Debe ser atómico: dos envíos simultáneos del mismo `id` no pueden duplicarla.
    fn insert_lap(
        &self,
        lap: &Lap,
    ) -> impl Future<Output = Result<InsertOutcome, RepoError>> + Send;

    /// ¿Llegó alguna vuelta a este circuito con `received_at` posterior a `after`?
    fn has_laps_after(
        &self,
        track_id: &str,
        after: DateTime<Utc>,
    ) -> impl Future<Output = Result<bool, RepoError>> + Send;

    /// Todas las vueltas del circuito. Quedarse con la mejor de cada piloto es regla de negocio
    /// y se hace en `RaceService`, no aquí.
    fn laps_for_track(
        &self,
        track_id: &str,
    ) -> impl Future<Output = Result<Vec<Lap>, RepoError>> + Send;
}
