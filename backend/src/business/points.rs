//! Puntuación de la Fórmula 1. Es una regla del campeonato, no de cómo se muestra ni de cómo
//! se guarda: por eso vive en negocio y no en la consulta SQL ni en el JSON.

pub const F1_POINTS: [u32; 10] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1];

/// Puntos de una posición (la primera es 1). Del 11.º en adelante, cero.
pub fn points_for(position: u32) -> u32 {
    position
        .checked_sub(1)
        .and_then(|index| F1_POINTS.get(index as usize))
        .copied()
        .unwrap_or(0)
}
