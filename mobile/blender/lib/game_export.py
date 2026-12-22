"""Assets del juego: monoplaza ligero, circuitos en GLB y datos de pista en JSON.

La simulación (Dart) y el render (three.js) usan la MISMA geometría que dibuja Blender: la línea
central, los muros, pianos, grava y el perfil de velocidad salen de aquí. Si se recalcularan en
otro lenguaje, la pared física acabaría a un metro de la barrera que se ve.
"""

import json

import bpy

from . import car, circuit, motion

G = 9.81
# Límites del coche del juego. La simulación los lee del JSON en vez de repetirlos en Dart.
CAR_LIMITS = {"v_max": 80.0, "a_lat": 3.0 * G, "a_brake": 4.0 * G, "a_traction": 10.0}
MIN_IDEAL_LAP_S = 50.0  # margen sobre la regla de 40 s del backend: la línea de carrera ahorra algo
CHECKPOINTS = 12
CAR_NOSE = 2.85  # del centro del coche al morro: el morro se apoya en la línea del hueco
TRACK_IDS = {"andino": "trk-andino", "volcan": "trk-volcan", "costa": "trk-costa"}

FRONT_WING = ("Aleron_del", "Deriva_del", "Pilar_morro")
WHEELS = {"Del_I": "FL", "Del_D": "FR", "Tras_I": "RL", "Tras_D": "RR"}


def export_glb(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", export_apply=True, export_animations=False,
        export_draco_mesh_compression_enable=False, export_yup=True,
        export_cameras=False, export_lights=False,
    )
    return path.stat().st_size // 1024


def build_car():
    """Monoplaza con pocas mallas: Body, FrontWing (se esconde al romperse) y 4 ruedas.

    12 coches con ~100 piezas cada uno serían ~1200 draw calls: un móvil no llega a 30 fps.
    Nodos: Steer_XX (gira con la dirección) > Wheel_XX (rueda) > malla.
    """
    root, _, _ = car.build()
    meshes = lambda: [o for o in bpy.data.objects if o.type == "MESH"]  # por nombre: la caché de hijos
    for ob in [o for o in meshes() if o.name.startswith("Toma_freno")]:  # se queda vieja al borrar
        bpy.data.objects.remove(ob)  # no se ven desde la cámara del juego
    for tag, code in WHEELS.items():
        _join([o for o in meshes() if o.name.startswith(f"Rueda_{tag}_")], f"Wheel_{code}_mesh")
        bpy.data.objects[f"Rueda_{tag}"].name = f"Wheel_{code}"
        bpy.data.objects[f"Direccion_{tag}"].name = f"Steer_{code}"
    _join([o for o in meshes() if o.name.startswith(FRONT_WING)], "FrontWing")
    _join([o for o in meshes() if not o.name.startswith(("Wheel_", "FrontWing"))], "Body")
    return root


def track_data(name, track):
    """Contrato tracks/<id>.json que leen la simulación y el render."""
    _, ideal, speed = motion.lap_times(track, **CAR_LIMITS)
    assert ideal >= MIN_IDEAL_LAP_S, f"{name}: vuelta perfecta de {ideal:.1f} s, menos de {MIN_IDEAL_LAP_S} s"
    n = len(track.pts)
    pits = circuit.pit_wall_sides(track)
    walls = {s: [circuit.PIT_WALL if pits[i] == s else w for i, w in enumerate(track.walls[s])] for s in (1, -1)}
    grid = [(p - t * CAR_NOSE, yaw) for p, t, _, yaw in circuit.grid_marks(track)]
    return {
        "id": TRACK_IDS[name], "step": circuit.STEP, "length": round(track.length, 1),
        "road_half": circuit.HALF, "kerb_width": circuit.KERB_WIDTH, "ideal_lap_s": round(ideal, 2),
        "car": {k: round(v, 3) for k, v in CAR_LIMITS.items()},
        "pts": [[round(p.x, 2), round(p.y, 2)] for p in track.pts],
        "kappa": [round(k, 5) for k in track.kappa],
        "speed": [round(v, 2) for v in speed],
        "wall_left": [round(w, 2) for w in walls[1]],
        "wall_right": [round(w, 2) for w in walls[-1]],
        "kerb": [int(k) for k in circuit.kerb_mask(track)],
        "gravel": circuit.gravel_sides(track),
        "checkpoints": [round(i * n / CHECKPOINTS) for i in range(CHECKPOINTS)],
        "grid": [[round(c.x, 2), round(c.y, 2), round(yaw, 4)] for c, yaw in grid],
    }


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, separators=(",", ":")))
    return path.stat().st_size // 1024


def _join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    objs[0].name = objs[0].data.name = name
    return objs[0]
