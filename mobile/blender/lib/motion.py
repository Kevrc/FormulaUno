"""Vuelta con física simplificada: el coche frena antes de las curvas y acelera al salir.

A velocidad constante un coche "flota": el peso se lee cuando la velocidad cambia. El perfil
de velocidad sale de tres límites reales de un F1: aceleración lateral, frenada y tracción.
"""

import math

import bpy

from . import car, circuit

G = 9.81
V_MAX = 88.0  # m/s (~317 km/h) al final de la recta
A_LATERAL = 4.0 * G  # paso por curva
A_BRAKE = 4.5 * G  # frenada
A_TRACTION = 10.0  # aceleración media saliendo de curva


def speed_profile(track, v_max=V_MAX, a_lat=A_LATERAL, a_brake=A_BRAKE, a_traction=A_TRACTION):
    """Velocidad por muestra: límite de curva, luego pasadas de aceleración y de frenada (bucle).

    Los límites por defecto son los de un F1 real (vídeo); el juego pasa los de su coche.
    """
    n = len(track.pts)
    v = [min(v_max, math.sqrt(a_lat / max(abs(k), 1e-6))) for k in track.kappa]
    for _ in range(2):  # dos vueltas para que el bucle cerrado converja
        for i in range(n):
            v[i] = min(v[i], math.sqrt(v[i - 1] ** 2 + 2 * a_traction * circuit.STEP))
        for i in reversed(range(n)):
            v[i] = min(v[i], math.sqrt(v[(i + 1) % n] ** 2 + 2 * a_brake * circuit.STEP))
    return v


def lap_times(track, **limits):
    """Instante (s) en que el coche pasa por cada muestra, y el tiempo total de vuelta."""
    v = speed_profile(track, **limits)
    n = len(v)
    times, t = [], 0.0
    for i in range(n):
        times.append(t)
        t += circuit.STEP / ((v[i] + v[(i + 1) % n]) / 2)
    return times, t, v


def _sample(track, times, lap, t):
    """Posición fraccional (índice de muestra) en el instante t."""
    t %= lap
    lo, hi = 0, len(times) - 1
    while lo < hi:  # búsqueda binaria del último instante <= t
        mid = (lo + hi + 1) // 2
        if times[mid] <= t:
            lo = mid
        else:
            hi = mid - 1
    nxt = times[lo + 1] if lo + 1 < len(times) else lap
    return lo + (t - times[lo]) / (nxt - times[lo])


def animate(root, steer, spin, track, fps):
    """Claves por fotograma: posición/rumbo del coche, dirección delantera y giro de ruedas."""
    times, lap, _ = lap_times(track)
    frames = round(lap * fps)
    scene = bpy.context.scene
    scene.render.fps = fps
    scene.frame_start, scene.frame_end = 0, frames
    bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"
    n = len(track.pts)
    spin_total = track.length / car.TIRE_RADIUS
    step_angle = 2 * math.pi / car.COVER_SYMMETRY
    spin_scale = round(spin_total / step_angle) * step_angle / spin_total  # bucle sin saltos
    yaw_prev, positions = None, []
    for frame in range(frames + 1):
        f = _sample(track, times, lap, frame / frames * lap) if frame < frames else float(n)
        i, frac = int(f) % n, f - int(f)
        j = (i + 1) % n
        pos = track.pts[i].lerp(track.pts[j], frac)
        tan = track.tangents[i].lerp(track.tangents[j], frac)
        yaw = math.atan2(tan.y, tan.x)
        if yaw_prev is not None:
            yaw += round((yaw_prev - yaw) / (2 * math.pi)) * 2 * math.pi
        yaw_prev = yaw
        kappa = track.kappa[i] * (1 - frac) + track.kappa[j] * frac
        root.location = (pos.x, pos.y, circuit.Z_ROAD)
        root.rotation_euler = (0, 0, yaw)
        root.keyframe_insert("location", frame=frame)
        root.keyframe_insert("rotation_euler", frame=frame)
        for pivot in steer:  # Ackermann simplificado: ángulo = atan(batalla × curvatura)
            pivot.rotation_euler = (0, 0, max(-0.35, min(0.35, math.atan(car.WHEELBASE * kappa))))
            pivot.keyframe_insert("rotation_euler", frame=frame)
        for hub in spin:
            hub.rotation_euler = (0, f * circuit.STEP / car.TIRE_RADIUS * spin_scale, 0)
            hub.keyframe_insert("rotation_euler", frame=frame)
        positions.append(pos.copy())
    return lap, frames, positions
