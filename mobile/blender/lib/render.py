"""Look de render (no viaja en el GLB) y realización del vídeo con varios planos de TV.

Reglas de dirección aplicadas: sensor de 36 mm explícito antes de hablar de focales;
posición, apunte y foco de cada cámara son objetos separados; obturador de 180°;
los planos se cortan con marcadores de la línea de tiempo.
"""

import math
from pathlib import Path

import bpy
from mathutils import Vector

from . import circuit, geo

SENSOR_MM = 36.0
SUN_ELEVATION, SUN_AZIMUTH = math.radians(34), math.radians(215)


# ---------------------------------------------------------------- lookdev

def _noise(nodes, scale, detail=6.0):
    coords = nodes.new("ShaderNodeTexCoord")
    tex = nodes.new("ShaderNodeTexNoise")
    tex.inputs["Scale"].default_value = scale
    tex.inputs["Detail"].default_value = detail
    tex.id_data.links.new(coords.outputs["Object"], tex.inputs["Vector"])
    return tex


def _map(nodes, links, socket, lo, hi):
    node = nodes.new("ShaderNodeMapRange")
    node.inputs["To Min"].default_value = lo
    node.inputs["To Max"].default_value = hi
    links.new(socket, node.inputs["Value"])
    return node.outputs["Result"]


def _bump(nodes, links, bsdf, scale, strength):
    bump = nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = strength
    bump.inputs["Distance"].default_value = 0.02
    links.new(_noise(nodes, scale, 10).outputs["Fac"], bump.inputs["Height"])
    links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])


def lookdev():
    """Asfalto con grano y variación, grava rugosa y suciedad suave en todo lo de color por vértice.

    Va DESPUÉS de exportar el GLB: el exportador glTF no entiende nodos procedurales.
    """
    for mat in bpy.data.materials:
        nodes, links = mat.node_tree.nodes, mat.node_tree.links
        bsdf = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf is None:
            continue
        if mat.name.startswith("Asfalto"):
            links.new(_map(nodes, links, _noise(nodes, 0.08).outputs["Fac"], 0.025, 0.065), bsdf.inputs["Base Color"])
            links.new(_map(nodes, links, _noise(nodes, 0.5).outputs["Fac"], 0.62, 0.92), bsdf.inputs["Roughness"])
            _bump(nodes, links, bsdf, 60.0, 0.25)
        elif mat.name.startswith("Grava"):
            _bump(nodes, links, bsdf, 40.0, 0.8)
        elif mat.name.startswith("Cesped"):
            _tint(nodes, links, bsdf, 0.02, 0.65, 1.25)
            _bump(nodes, links, bsdf, 30.0, 0.35)
        elif mat.name.startswith("Color_vertice"):
            _tint(nodes, links, bsdf, 0.04, 0.8, 1.12)


def _tint(nodes, links, bsdf, scale, lo, hi):
    """Multiplica el color por vértice por un ruido amplio: rompe la uniformidad de plástico."""
    vcol = next(n for n in nodes if n.type == "VERTEX_COLOR")
    mult = nodes.new("ShaderNodeVectorMath")
    mult.operation = "SCALE"
    links.new(vcol.outputs["Color"], mult.inputs[0])
    links.new(_map(nodes, links, _noise(nodes, scale).outputs["Fac"], lo, hi), mult.inputs["Scale"])
    links.new(mult.outputs["Vector"], bsdf.inputs["Base Color"])


def _sky(scene):
    world = bpy.data.worlds.new("Cielo")
    if hasattr(world, "use_nodes"):
        world.use_nodes = True
    nodes, links = world.node_tree.nodes, world.node_tree.links
    background = next(n for n in nodes if n.type == "BACKGROUND")
    sky = nodes.new("ShaderNodeTexSky")
    types = [i.identifier for i in sky.bl_rna.properties["sky_type"].enum_items]
    preferred = [t for key in ("MULTIPLE", "NISHITA", "SINGLE") for t in types if key in t]
    sky.sky_type = preferred[0] if preferred else types[0]
    for attr, value in (("sun_disc", False), ("sun_elevation", SUN_ELEVATION),
                        ("sun_rotation", SUN_AZIMUTH - math.pi / 2)):
        if hasattr(sky, attr):
            setattr(sky, attr, value)
    links.new(sky.outputs["Color"], background.inputs["Color"])
    background.inputs["Strength"].default_value = 0.22
    scene.world = world
    print(f"Cielo: {sky.sky_type}")


def setup(scene, samples):
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    eevee = scene.eevee
    for attr, value in (("taa_render_samples", samples), ("use_raytracing", True), ("use_shadows", True),
                        ("shadow_ray_count", 2), ("use_gtao", True)):
        if hasattr(eevee, attr):
            setattr(eevee, attr, value)
    try:
        scene.view_settings.view_transform = "AgX"
        scene.view_settings.look = "AgX - Medium High Contrast"
    except TypeError as err:  # otra configuración de OCIO: se queda con la transformación por defecto
        print(f"Gestión de color por defecto: {err}")
    _sky(scene)
    sun = bpy.data.objects.new("Sol", bpy.data.lights.new("Sol", "SUN"))
    sun.data.energy = 5.0
    sun.data.angle = math.radians(0.6)
    sun.rotation_euler = (math.pi / 2 - SUN_ELEVATION, 0, SUN_AZIMUTH + math.pi / 2)
    scene.collection.objects.link(sun)


# ---------------------------------------------------------------- cámaras

def camera(name, lens, focus=None, fstop=5.6, clip_start=0.5):
    data = bpy.data.cameras.new(name)
    data.sensor_fit = "HORIZONTAL"
    data.sensor_width = SENSOR_MM
    data.lens = lens
    data.clip_start, data.clip_end = clip_start, 5000
    if focus is not None:
        data.dof.use_dof = True
        data.dof.focus_object = focus
        data.dof.aperture_fstop = fstop
    return geo.link(bpy.data.objects.new(name, data))


def aim(cam, target):
    constraint = cam.constraints.new("TRACK_TO")
    constraint.target = target
    constraint.track_axis = "TRACK_NEGATIVE_Z"
    constraint.up_axis = "UP_Y"


def _heading(positions, f):
    n = len(positions) - 1
    d = positions[(f + 6) % n] - positions[(f - 6) % n]
    return math.atan2(d.y, d.x)


def _smooth(positions, f, window=24):
    n = len(positions) - 1
    return sum((positions[(f + d) % n] for d in range(-window, window + 1)), Vector()) / (2 * window + 1)


# ---------------------------------------------------------------- planos

def _shot_front_tracking(root):
    """Coche de cámara por delante y a un lado, mirando hacia atrás al alerón delantero (50 mm)."""
    focus = geo.empty("Foco_frontal", (2.8, 0, 0.3), root)
    cam = camera("Cam_frontal", 50, focus, 4.0)
    cam.parent = root
    cam.location = (10.5, -4.2, 1.1)
    aim(cam, geo.empty("Apunte_frontal", (0.6, 0, 0.45), root))
    return cam


def _shot_chase(root):
    """Persecución clásica de videojuego/TV: detrás y por encima, mirando por delante del coche."""
    focus = geo.empty("Foco_persecucion", (-2.4, 0, 0.8), root)
    cam = camera("Cam_persecucion", 35, focus, 8.0)
    cam.parent = root
    cam.location = (-9.0, 0.0, 2.4)
    aim(cam, geo.empty("Apunte_persecucion", (6.0, 0, 0.6), root))  # aire en la dirección de marcha
    return cam


def _shot_onboard(root):
    """Cámara T sobre la toma de aire: el halo y la pista delante (24 mm)."""
    cam = camera("Cam_onboard", 24, clip_start=0.05)
    cam.parent = root
    cam.location = (-0.30, 0.0, 1.10)
    aim(cam, geo.empty("Apunte_onboard", (12.0, 0, 0.55), root))
    return cam


def _shot_trackside(root, track, sample):
    """Teleobjetivo en una plataforma de TV a 4 m en el interior de la curva, con la tribuna detrás.

    A la altura de los ojos la barrera interior tapa el coche (mide 1 m y el coche 0,95 m).
    """
    p, _, left, _ = circuit.frame_at(track, sample)
    side = -track.corner_side[sample]  # interior de la curva
    cam = camera("Cam_curva", 85, root, 4.0)
    cam.location = p + left * side * (circuit.HALF + 14) + Vector((0, 0, 4.0))
    aim(cam, geo.empty("Apunte_curva", (2.0, 0, 0.5), root))
    return cam


def _shot_finish(root, track):
    """Plano de TV clásico: teleobjetivo de 300 mm al final de la recta, el coche cruza el pórtico."""
    p, _, left, _ = circuit.frame_at(track, 100)
    o = track.outside
    cam = camera("Cam_meta", 300, root, 5.6, clip_start=2.0)
    cam.location = p + left * o * (circuit.HALF + 2.5) + Vector((0, 0, 2.2))
    aim(cam, geo.empty("Apunte_meta", (3.0, 0, 0.5), root))
    return cam


def _shot_helicopter(positions, start, end):
    """Helicóptero: sigue una trayectoria suavizada (sin sacudidas ni sobreoscilación de cámara)."""
    prefs = bpy.context.preferences.edit
    prefs.keyframe_new_interpolation_type = "BEZIER"
    prefs.keyframe_new_handle_type = "AUTO_CLAMPED"
    target = geo.empty("Apunte_helicoptero")
    cam = camera("Cam_helicoptero", 50, target, 8.0, clip_start=1.0)
    aim(cam, target)
    for f in range(start - 12, end + 13, 6):
        center = _smooth(positions, f, 12)
        target.location = center + Vector((0, 0, 0.5))
        target.keyframe_insert("location", frame=f)
        if (f - start) % 12 == 0:
            yaw = _heading(positions, f)
            back = Vector((-math.cos(yaw), -math.sin(yaw), 0))
            side = Vector((-back.y, back.x, 0))
            cam.location = _smooth(positions, f, 36) + back * 28 + side * 22 + Vector((0, 0, 32))
            cam.keyframe_insert("location", frame=f)
    return cam


def _cycle(obj):
    """Repite la animación del coche más allá de la vuelta (el vídeo continúa unos segundos)."""
    action = obj.animation_data.action
    curves = getattr(action, "fcurves", None)
    if curves is None:  # Blender 5: acciones con ranuras
        from bpy_extras import anim_utils
        bag = anim_utils.action_get_channelbag_for_slot(action, obj.animation_data.action_slot)
        curves = bag.fcurves if bag else []
    for fc in curves:
        fc.modifiers.new("CYCLES")


def video(scene, root, track, positions, times, lap, out_path: Path, samples=16):
    """Corta seis planos con marcadores; el final se alarga 1,6 s para ver al coche cruzar la meta."""
    fps = scene.render.fps
    frames = len(positions) - 1
    tail = round(1.6 * fps)
    for obj in [root] + [o for o in root.children_recursive if o.animation_data]:
        _cycle(obj)
    setup(scene, samples)
    scene.render.use_motion_blur = True
    scene.render.motion_blur_shutter = 0.5  # 180°
    corner = circuit.stand_corner(track)
    t_corner = times[corner] if corner is not None else lap * 0.45
    plan = [(0.0, _shot_front_tracking(root)), (3.5, _shot_chase(root)),
            (t_corner - 2.4, _shot_trackside(root, track, corner if corner is not None else 0)),
            (t_corner + 2.6, None), (lap - 5.8, _shot_onboard(root)), (lap - 1.9, _shot_finish(root, track))]
    plan.sort(key=lambda s: s[0])
    kept = []
    for start, cam in plan:  # planos de menos de 2 s se descartan: no da tiempo a leerlos
        if kept and start - kept[-1][0] < 2.0:
            continue
        kept.append((start, cam))
    cuts = []
    for k, (start, cam) in enumerate(kept):
        f0 = round(start * fps)
        f1 = round(kept[k + 1][0] * fps) if k + 1 < len(kept) else frames + tail
        if cam is None:
            cam = _shot_helicopter(positions, f0, f1)
        scene.timeline_markers.new(cam.name, frame=f0).camera = cam
        cuts.append((cam.name, round(start, 2)))
        if k == 0:
            scene.camera = cam
    scene.frame_start, scene.frame_end = 0, frames + tail
    settings = scene.render.image_settings
    if hasattr(settings, "media_type"):  # Blender 5 separa imagen y vídeo
        settings.media_type = "VIDEO"
    settings.file_format = "FFMPEG"
    scene.render.ffmpeg.format = "MPEG4"
    scene.render.ffmpeg.codec = "H264"
    scene.render.ffmpeg.constant_rate_factor = "HIGH"
    scene.render.filepath = str(out_path)
    return cuts


def stills(scene, root, track, out_dir: Path, track_id, hero: bool):
    """Vista general de cada circuito; para el principal también el coche y la curva con tribuna."""
    setup(scene, 48)
    xs, ys = [p.x for p in track.pts], [p.y for p in track.pts]
    center = Vector(((max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2, 0))
    extent = max(max(xs) - min(xs), max(ys) - min(ys))
    target = geo.empty("Apunte_foto")
    cam = camera("Cam_foto", 35, clip_start=1.0)
    aim(cam, target)
    scene.camera = cam
    shots = [("circuito", center, center + Vector((-0.15, -0.85, 0.62)) * extent, 35, None)]
    if hero:
        scene.frame_set(0)
        car = root.matrix_world.translation.copy()
        yaw = root.matrix_world.to_euler().z
        fwd, left = Vector((math.cos(yaw), math.sin(yaw), 0)), Vector((-math.sin(yaw), math.cos(yaw), 0))
        shots.append(("monoplaza", car + Vector((0, 0, 0.5)), car + fwd * 6.5 - left * 4.5 + Vector((0, 0, 1.3)),
                      50, root))
        shots.append(("recta", car + fwd * 40, car - fwd * 25 + left * 3 + Vector((0, 0, 4)), 35, None))
        corner = circuit.stand_corner(track)
        if corner is not None:
            p, _, l, _ = circuit.frame_at(track, corner)
            side = -track.corner_side[corner]
            shots.append(("curva", p + Vector((0, 0, 3)), p + l * side * 45 + Vector((0, 0, 8)), 35, None))
    for name, look_at, eye, lens, focus in shots:
        target.location, cam.location, cam.data.lens = look_at, eye, lens
        cam.data.dof.use_dof = focus is not None
        cam.data.dof.focus_object = focus
        cam.data.dof.aperture_fstop = 5.6
        scene.render.filepath = str(out_dir / f"{track_id}_{name}.png")
        bpy.ops.render.render(write_still=True)


# ---------------------------------------------------------------- portada

# colores de equipo del catálogo de la app (lib/ui/game_theme.dart), dos coches por equipo
TEAM_HEX = ["D7263D", "1B4DD8", "F4B400", "FF7A00", "00A19A", "7B2FF7"]


def _linear(hex_rgb):
    def chan(c):
        c = int(c, 16) / 255
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(chan(hex_rgb[i:i + 2]) for i in (0, 2, 4))


def grid_cars(track, car_nose):
    """Los 12 coches en la parrilla, cada uno con la pintura de su equipo."""
    from . import car
    cars = []
    for k, (p, t, _, yaw) in enumerate(circuit.grid_marks(track)):
        geo.forget("Pintura")  # cada coche, su propia pintura
        root, _, _ = car.build()
        paint = geo.material("Pintura", (0.5, 0.02, 0.02))
        color = (*_linear(TEAM_HEX[(k * 5) % len(TEAM_HEX)]), 1.0)
        paint.diffuse_color = color
        bsdf = next(n for n in paint.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        bsdf.inputs["Base Color"].default_value = color
        root.location = p - t * car_nose
        root.rotation_euler.z = yaw
        cars.append(root)
    return cars


def _sunset_behind(scene, look_dir, elevation=math.radians(3), side=0.35):
    """Atardecer a contraluz: el sol bajo, delante de la cámara y algo a un lado."""
    azimuth = math.atan2(look_dir.y, look_dir.x) + side  # hacia dónde está el sol
    sky = next(n for n in scene.world.node_tree.nodes if n.type == "TEX_SKY")
    sky.sun_elevation, sky.sun_rotation = elevation, azimuth - math.pi / 2
    sky.sun_disc = True
    scene.world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.35
    sun = bpy.data.objects["Sol"]
    sun.rotation_euler = (math.pi / 2 - elevation, 0, azimuth + math.pi / 2)
    sun.data.color = (1.0, 0.62, 0.36)
    sun.data.energy = 3.5


def keyart(scene, track, cars, out_path: Path, samples=48, size=(1600, 960)):
    """Portada del menú: la parrilla vista desde el asfalto, justo antes de la salida."""
    setup(scene, samples)
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.image_settings.file_format = "JPEG"
    scene.render.image_settings.quality = 86
    pole = cars[0].location
    _, t, l, _ = circuit.frame_at(track, -circuit.GRID_GAP)
    _sunset_behind(scene, -t)
    # desde el asfalto, por delante y a un lado de la pole: su morro a tres cuartos
    # y el resto de la parrilla alejándose en diagonal
    target = geo.empty("Apunte_portada", pole - t * 4 - l * 2.0 + Vector((0, 0, 0.35)))
    cam = camera("Cam_portada", 35, focus=cars[0], fstop=2.8, clip_start=0.1)
    cam.location = pole + t * 6 - l * 1.2 + Vector((0, 0, 0.55))
    aim(cam, target)
    scene.camera = cam
    scene.render.filepath = str(out_path)
    bpy.ops.render.render(write_still=True)
