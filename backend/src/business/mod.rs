//! Capa de negocio: reglas del campeonato. Solo depende de la biblioteca estándar, `chrono`
//! y `uuid`; nunca del framework web ni del driver de base de datos (lo comprueba una prueba).

pub mod error;
pub mod model;
pub mod points;
pub mod repository;
pub mod service;

#[cfg(test)]
pub mod memory;
#[cfg(test)]
mod tests;
