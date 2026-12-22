# Imagen de la API. Se construye desde la raíz del repositorio (contexto ".") porque el
# Cargo.lock es del workspace: así la imagen usa exactamente las mismas versiones que local.

FROM rust:1-slim-bookworm AS build
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY backend backend
RUN cargo build --release --locked -p formula-uno-backend

FROM debian:bookworm-slim
COPY --from=build /app/target/release/formula-uno-backend /usr/local/bin/formula-uno-api
# Sin privilegios: la API no necesita ser root dentro del contenedor.
USER 65534
ENV BIND_ADDR=0.0.0.0:8080
EXPOSE 8080
CMD ["formula-uno-api"]
