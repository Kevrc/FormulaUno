//! Errores del dominio. El negocio no conoce códigos HTTP: dice QUÉ regla falló y la capa de
//! presentación decide cómo contarlo (422, 409...). La persistencia, a su vez, traduce los
//! fallos de su driver a `RepoError`, así el negocio no depende de ninguna base de datos.

use std::fmt;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RuleViolation {
    /// `lap_ms` no supera `MIN_LAP_MS`.
    LapTooFast,
    UnknownDriver,
    UnknownTrack,
    /// Mismo `id` que una vuelta guardada, pero con otros datos.
    IdConflict,
    BatchEmpty,
    BatchTooLarge,
}

impl RuleViolation {
    /// Código estable que viaja al cliente (en errores y en `reason` del lote).
    pub fn code(self) -> &'static str {
        match self {
            Self::LapTooFast => "lap_too_fast",
            Self::UnknownDriver => "unknown_driver",
            Self::UnknownTrack => "unknown_track",
            Self::IdConflict => "id_conflict",
            Self::BatchEmpty => "batch_empty",
            Self::BatchTooLarge => "batch_too_large",
        }
    }
}

impl fmt::Display for RuleViolation {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        use super::service::{MAX_BATCH, MIN_LAP_MS};
        match self {
            Self::LapTooFast => write!(f, "lap_ms debe ser mayor que {MIN_LAP_MS}"),
            Self::UnknownDriver => write!(f, "el piloto no existe en el catálogo"),
            Self::UnknownTrack => write!(f, "el circuito no existe en el catálogo"),
            Self::IdConflict => write!(f, "ya existe una vuelta con ese id y otros datos"),
            Self::BatchEmpty => write!(f, "el lote no trae vueltas"),
            Self::BatchTooLarge => write!(f, "el lote supera las {MAX_BATCH} vueltas"),
        }
    }
}

/// Fallo del almacenamiento. El detalle se registra en el servidor; el cliente solo sabe
/// que no se pudo completar y que puede reintentar.
#[derive(Debug, Clone, PartialEq)]
pub struct RepoError(pub String);

impl fmt::Display for RepoError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "error de almacenamiento: {}", self.0)
    }
}

#[derive(Debug, Clone, PartialEq)]
pub enum RaceError {
    Rule(RuleViolation),
    Storage(RepoError),
}

impl From<RuleViolation> for RaceError {
    fn from(violation: RuleViolation) -> Self {
        Self::Rule(violation)
    }
}

impl From<RepoError> for RaceError {
    fn from(err: RepoError) -> Self {
        Self::Storage(err)
    }
}

impl fmt::Display for RaceError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Rule(violation) => violation.fmt(f),
            Self::Storage(err) => err.fmt(f),
        }
    }
}

impl std::error::Error for RaceError {}
