//! Entidades del dominio: tipos de Rust puros, sin rastro de HTTP ni de SQL.

use std::collections::HashSet;

use chrono::{DateTime, Utc};
use uuid::Uuid;

/// Vuelta tal como la envía el móvil. El `id` lo genera el móvil al guardarla en SQLite,
/// así un reenvío (reintento, vuelta al modo online) se reconoce como la misma vuelta.
#[derive(Debug, Clone, PartialEq)]
pub struct NewLap {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
}

/// Vuelta aceptada. `received_at` lo pone el servidor y nunca el móvil: el reloj del teléfono
/// puede estar mal, y esta fecha decide qué cambió desde la última sincronización.
#[derive(Debug, Clone, PartialEq)]
pub struct Lap {
    pub id: Uuid,
    pub driver_id: String,
    pub track_id: String,
    pub lap_ms: i64,
    pub recorded_at: DateTime<Utc>,
    pub received_at: DateTime<Utc>,
}

impl Lap {
    /// Mismo contenido enviado por el móvil (no compara `received_at`, que es del servidor).
    pub fn same_data(&self, other: &Lap) -> bool {
        self.driver_id == other.driver_id
            && self.track_id == other.track_id
            && self.lap_ms == other.lap_ms
            && self.recorded_at == other.recorded_at
    }
}

/// Identificadores válidos de pilotos y circuitos (el catálogo vive en la base de datos).
#[derive(Debug, Clone, Default, PartialEq)]
pub struct Catalog {
    pub drivers: HashSet<String>,
    pub tracks: HashSet<String>,
}

/// Respuesta del repositorio al guardar.
#[derive(Debug, Clone, PartialEq)]
pub enum InsertOutcome {
    Inserted,
    /// Ya existía una vuelta con ese `id`; se devuelve la guardada para compararla.
    AlreadyExists(Lap),
}

#[derive(Debug, Clone, PartialEq)]
pub enum Registered {
    Created(Lap),
    /// Reenvío idéntico: no se guarda otra vez.
    Duplicate(Lap),
}

/// Una fila de la clasificación: la mejor vuelta de un piloto en un circuito.
#[derive(Debug, Clone, PartialEq)]
pub struct Standing {
    pub position: u32,
    pub driver_id: String,
    pub best_lap_ms: i64,
    pub points: u32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Leaderboard {
    pub track_id: String,
    /// `false` si no llegó ninguna vuelta después de `updated_after` (y `entries` va vacío).
    pub changed: bool,
    /// Lo que el móvil debe mandar como siguiente `updated_after`.
    pub server_time: DateTime<Utc>,
    pub entries: Vec<Standing>,
}

#[derive(Debug, Clone, PartialEq)]
pub enum SyncOutcome {
    Accepted,
    Duplicate,
    Rejected(super::error::RuleViolation),
}

#[derive(Debug, Clone, PartialEq)]
pub struct SyncResult {
    pub id: Uuid,
    pub outcome: SyncOutcome,
}
