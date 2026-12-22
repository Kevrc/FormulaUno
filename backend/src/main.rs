//! Raíz de composición: el único sitio que conoce las tres capas. Crea el repositorio de
//! PostgreSQL, se lo inyecta al servicio de negocio y monta las rutas HTTP encima.

use std::error::Error;
use std::sync::Arc;

use formula_uno_backend::business::service::RaceService;
use formula_uno_backend::persistence::PgRaceRepository;
use formula_uno_backend::presentation;

const DEFAULT_BIND_ADDR: &str = "0.0.0.0:8080";

#[tokio::main]
async fn main() -> Result<(), Box<dyn Error>> {
    tracing_subscriber::fmt::init();
    let database_url = std::env::var("DATABASE_URL").map_err(
        |_| "falta la variable de entorno DATABASE_URL (p. ej. postgres://usuario:clave@host/db)",
    )?;
    let bind_addr = std::env::var("BIND_ADDR").unwrap_or_else(|_| DEFAULT_BIND_ADDR.to_owned());

    let repository = PgRaceRepository::connect(&database_url).await?;
    let app = presentation::router(Arc::new(RaceService::new(repository)));

    let listener = tokio::net::TcpListener::bind(&bind_addr).await?;
    tracing::info!("API de Fórmula Uno escuchando en {bind_addr}");
    axum::serve(listener, app)
        .with_graceful_shutdown(shutdown_signal())
        .await?;
    Ok(())
}

/// Ctrl+C en local o SIGTERM de `docker compose stop`: termina las peticiones en curso y sale.
async fn shutdown_signal() {
    let ctrl_c = async {
        if let Err(err) = tokio::signal::ctrl_c().await {
            tracing::error!(error = %err, "no se pudo escuchar Ctrl+C");
            std::future::pending::<()>().await;
        }
    };
    #[cfg(unix)]
    let terminate = async {
        match tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()) {
            Ok(mut signal) => {
                signal.recv().await;
            }
            Err(err) => {
                tracing::error!(error = %err, "no se pudo escuchar SIGTERM");
                std::future::pending::<()>().await;
            }
        }
    };
    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();
    tokio::select! {
        () = ctrl_c => {},
        () = terminate => {},
    }
}
