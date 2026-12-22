//! Capa de presentación: traduce entre HTTP/JSON y el dominio. No contiene reglas.

mod dto;
mod error;
mod routes;

pub use routes::router;

#[cfg(test)]
mod tests;
