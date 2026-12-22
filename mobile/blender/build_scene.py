"""Genera el monoplaza para la app y, a petición, los circuitos con sus renders y el vídeo.

Uso (Blender 5.x, sin interfaz):
    blender -b --factory-startup --python build_scene.py -- [--game] [--preview] [--video] [--only andino]

Sin opciones   exporta mobile/assets/models/car.glb (el modelo que muestra la app).
--game         assets del juego en mobile/assets/game/: car_game.glb y tracks/<id>.glb + <id>.json
--preview      renders fijos en previews/ (vista general de cada circuito y planos del principal)
--keyart       portadas del menú en mobile/assets/images/hero_<id>.jpg (parrilla con los 12 coches)
--video        vídeo de una vuelta en previews/vuelta_andino.mp4 y la escena en previews/andino.blend

El GLB lleva solo valores PBR planos, sin Draco ni texturas KTX2: model-viewer los cargaría
desde un CDN y la app tiene que funcionar en modo avión.
"""

import sys
from pathlib import Path

import bpy

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from lib import car, circuit, game_export, geo, motion, render  # noqa: E402

FPS = 24
HERO_TRACK = "andino"
OUT_DIR = HERE.parent / "assets" / "models"
GAME_DIR = HERE.parent / "assets" / "game"
PREVIEW_DIR = HERE / "previews"


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    geo.reset()


def export_car():
    """Solo el monoplaza, parado y centrado: es lo que enseña el visor 3D de la app."""
    reset_scene()
    car.build()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    path = OUT_DIR / "car.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(path), export_format="GLB", export_apply=True, export_animations=False,
        export_draco_mesh_compression_enable=False, export_yup=True,
        export_cameras=False, export_lights=False,
    )
    print(f"GLB monoplaza: {path} ({path.stat().st_size // 1024} KB)")


def export_game(only=None):
    """Monoplaza ligero y, por circuito, el escenario (GLB) y sus datos para la simulación (JSON)."""
    reset_scene()
    game_export.build_car()
    print(f"car_game.glb: {game_export.export_glb(GAME_DIR / 'car_game.glb')} KB")
    for seed, track_id in enumerate(circuit.LAYOUTS):
        if only and track_id != only:
            continue
        reset_scene()
        track = circuit.build(track_id, seed)
        data = game_export.track_data(track_id, track)
        name = data["id"]
        glb = game_export.export_glb(GAME_DIR / "tracks" / f"{name}.glb")
        js = game_export.write_json(GAME_DIR / "tracks" / f"{name}.json", data)
        print(f"{name}: {data['length']:.0f} m, vuelta perfecta {data['ideal_lap_s']} s, GLB {glb} KB, JSON {js} KB")


def build_track(track_id, seed):
    reset_scene()
    bpy.context.scene.name = "Vuelta"
    track = circuit.build(track_id, seed)
    root, steer, spin = car.build()
    lap, _, positions = motion.animate(root, steer, spin, track, FPS)
    print(f"Circuito {track_id}: {track.length:.0f} m, vuelta {lap:.2f} s")
    return track, root, lap, positions


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    only = args[args.index("--only") + 1] if "--only" in args else None
    if "--game" in args:
        export_game(only)
        return
    if "--keyart" in args:
        for seed, track_id in enumerate(circuit.LAYOUTS):
            if only and track_id != only:
                continue
            reset_scene()
            track = circuit.build(track_id, seed)
            cars = render.grid_cars(track, game_export.CAR_NOSE)
            render.lookdev()
            render.keyart(bpy.context.scene, track, cars, OUT_DIR.parent / "images" / f"hero_{track_id}.jpg",
                          samples=int(args[args.index("--samples") + 1]) if "--samples" in args else 48)
        return
    if not ("--preview" in args or "--video" in args):
        export_car()
        return
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    for seed, track_id in enumerate(circuit.LAYOUTS):
        if only and track_id != only:
            continue
        track, root, lap, positions = build_track(track_id, seed)
        scene = bpy.context.scene
        render.lookdev()  # nodos procedurales: solo para render, nunca viajan al GLB
        if "--preview" in args:
            render.stills(scene, root, track, PREVIEW_DIR, track_id, hero=track_id == HERO_TRACK)
        if "--video" in args and track_id == HERO_TRACK:
            times, _, _ = motion.lap_times(track)
            shots = render.video(scene, root, track, positions, times, lap,
                                 PREVIEW_DIR / f"vuelta_{track_id}.mp4")
            print("Planos:", shots)
            bpy.ops.wm.save_as_mainfile(filepath=str(PREVIEW_DIR / f"{track_id}.blend"))
            if "--no-render" not in args:
                bpy.ops.render.render(animation=True)

main()
