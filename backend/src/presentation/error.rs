//! Traducción de errores a HTTP. El negocio dice QUÉ regla falló; decidir que un conflicto es
//! un 409 y una regla incumplida un 422 es asunto del protocolo, por eso vive aquí.
//! Todos los errores salen con la misma forma: `{ "error": { "code": "...", "message": "..." } }`.

use axum::Json;
use axum::extract::rejection::{JsonRejection, QueryRejection};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use serde_json::json;

use crate::business::error::{RaceError, RuleViolation};

#[derive(Debug)]
pub struct ApiError {
    status: StatusCode,
    code: &'static str,
    message: String,
}

impl ApiError {
    pub fn new(status: StatusCode, code: &'static str, message: impl Into<String>) -> Self {
        Self {
            status,
            code,
            message: message.into(),
        }
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let body = json!({ "error": { "code": self.code, "message": self.message } });
        (self.status, Json(body)).into_response()
    }
}

impl From<RaceError> for ApiError {
    fn from(err: RaceError) -> Self {
        match err {
            RaceError::Rule(violation) => Self::new(
                status_for(violation),
                violation.code(),
                violation.to_string(),
            ),
            RaceError::Storage(cause) => {
                // El detalle (puede incluir SQL o la cadena de conexión) se queda en el registro.
                tracing::error!(error = %cause, "fallo de almacenamiento");
                Self::new(
                    StatusCode::SERVICE_UNAVAILABLE,
                    "storage_unavailable",
                    "no se pudo acceder a los datos; reintenta más tarde",
                )
            }
        }
    }
}

fn status_for(violation: RuleViolation) -> StatusCode {
    match violation {
        RuleViolation::IdConflict => StatusCode::CONFLICT,
        RuleViolation::LapTooFast
        | RuleViolation::UnknownDriver
        | RuleViolation::UnknownTrack
        | RuleViolation::BatchEmpty
        | RuleViolation::BatchTooLarge => StatusCode::UNPROCESSABLE_ENTITY,
    }
}

/// JSON mal formado o con campos de otro tipo: lo rechaza axum antes de llegar al negocio.
impl From<JsonRejection> for ApiError {
    fn from(rejection: JsonRejection) -> Self {
        Self::new(rejection.status(), "invalid_request", rejection.body_text())
    }
}

impl From<QueryRejection> for ApiError {
    fn from(rejection: QueryRejection) -> Self {
        Self::new(rejection.status(), "invalid_request", rejection.body_text())
    }
}
