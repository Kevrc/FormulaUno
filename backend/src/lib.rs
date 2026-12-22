//! API de Fórmula Uno en tres capas: `presentation -> business <- persistence`.
//! `main.rs` es el único sitio que conoce las tres y las conecta.

pub mod business;
pub mod persistence;
pub mod presentation;
