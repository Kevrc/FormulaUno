//! Capa de persistencia: implementa el puerto `RaceRepository` del negocio con PostgreSQL.
//! Aquí no hay reglas: solo SQL, el mapeo de filas y la traducción de errores del driver.

mod pg_repository;

pub use pg_repository::PgRaceRepository;
