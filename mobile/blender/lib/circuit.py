"""Circuito con ambiente de Fórmula 1, generado a partir de unos pocos puntos de control.

Lo que hace que "parezca F1": pianos rojo/blanco en las curvas, escapatorias de grava,
barreras TecPro con valla de seguridad, recta de meta con parrilla y semáforo de salida,
pit lane con garajes y torre de control, tribunas con público, carteles, puestos de
comisarios, árboles y montañas al fondo. Las piezas repetidas (público, árboles, barreras)
van en pocas mallas con color por vértice: un draw call por familia, no miles.
"""

import math
import random
from dataclasses import dataclass

from mathutils import Vector

from . import geo

SCALE = 5.5  # puntos de control pequeños -> circuito de 3,5-3,9 km, como uno real: así una vuelta
# perfecta del juego pasa de 50 s y nunca choca con la regla de 40 s del backend
ROAD_WIDTH = 14.0
STEP = 2.0  # metros entre muestras de la línea central
HALF = ROAD_WIDTH / 2
Z_ROAD, Z_PAINT, Z_GRAVEL = 0.12, 0.15, 0.05  # capas separadas: sin parpadeo de profundidad de lejos
PIT_AHEAD = 30  # muestras (60 m) desde la meta hasta el centro de boxes y tribuna principal
PIT_HALF = 52  # muestras a cada lado del centro de boxes donde el muro de boxes sustituye a la barrera
RUNOFF = 4.0  # escapatoria mínima entre el borde de pista y la barrera
GRID_SLOTS = 12  # un hueco por piloto del catálogo
GRID_GAP = 4  # muestras (8 m) entre coches de la parrilla, escalonados a izquierda y derecha
GRID_LATERAL = 3.5
KERB_WIDTH = 1.5
PIT_WALL = HALF + 6.5  # el muro de boxes (ver _pit_complex) sustituye a la barrera

LAYOUTS = {
    "andino": [(-110, -45), (-20, -50), (60, -50), (115, -35), (125, 10), (95, 45),
               (40, 42), (10, 18), (-30, 25), (-80, 50), (-120, 32), (-132, -12)],
    "volcan": [(-120, -50), (-20, -55), (80, -55), (128, -35), (110, -5), (55, 30), (15, 62),
               (-12, 72), (-30, 58), (-35, 30), (-60, 5), (-105, -15), (-132, -38)],
    "costa": [(-140, -40), (-40, -45), (60, -45), (125, -30), (135, 5), (110, 30), (70, 25),
              (40, 0), (10, -5), (-20, 15), (-40, 40), (-80, 50), (-125, 35), (-148, 0)],
}

TECPRO = [(0.45, 0.03, 0.03), (0.75, 0.75, 0.75), (0.03, 0.08, 0.35)]
# público realista: sobre todo tonos apagados, con manchas de color de las aficiones
SHIRTS = [(0.02, 0.02, 0.025)] * 3 + [(0.6, 0.6, 0.6)] * 2 + [
    (0.05, 0.07, 0.15), (0.25, 0.22, 0.18), (0.45, 0.03, 0.03), (0.45, 0.03, 0.03),
    (0.03, 0.08, 0.25), (0.6, 0.35, 0.05), (0.12, 0.14, 0.12)]
SKIN = [(0.55, 0.38, 0.27), (0.35, 0.22, 0.15), (0.7, 0.52, 0.4), (0.2, 0.12, 0.08)]
HAIR = [(0.03, 0.02, 0.015)] * 3 + [(0.25, 0.17, 0.08), (0.45, 0.03, 0.03), (0.6, 0.6, 0.6)]
TEAMS = [(0.5, 0.02, 0.02), (0.02, 0.05, 0.3), (0.85, 0.35, 0.02), (0.02, 0.3, 0.25),
         (0.03, 0.03, 0.03), (0.7, 0.7, 0.72), (0.02, 0.15, 0.55), (0.45, 0.45, 0.02),
         (0.3, 0.02, 0.25), (0.02, 0.45, 0.6)]


@dataclass(frozen=True)
class Track:
    pts: list
    tangents: list
    lefts: list
    kappa: list  # curvatura con signo (1/m): positiva = gira a la izquierda
    corner: list  # 0..1, cuánto de "curva" hay en cada muestra
    corner_side: list  # lado (+1 izq, -1 der) que queda por fuera de la curva: ahí va la grava
    outside: int  # lado (+1/-1) que da al exterior del trazado: tribunas, carteles
    length: float
    walls: dict  # {+1: [...], -1: [...]} distancia del centro a la barrera de cada lado


class Batch:
    """Acumula cajas, conos y quads con color por cara y los vuelca en una sola malla."""

    def __init__(self):
        self.verts, self.faces, self.colors = [], [], []

    def tri(self, a, b, c, color):
        base = len(self.verts)
        self.verts += [a, b, c]
        self.faces.append((base, base + 1, base + 2))
        self.colors.append(color)

    def quad(self, a, b, c, d, color):
        base = len(self.verts)
        self.verts += [a, b, c, d]
        self.faces.append((base, base + 1, base + 2, base + 3))
        self.colors.append(color)

    FACES = {"top": (4, 5, 7, 6), "y-": (0, 1, 5, 4), "y+": (2, 6, 7, 3), "x-": (0, 4, 6, 2),
             "x+": (1, 3, 7, 5), "bottom": (0, 2, 3, 1)}
    SIDES = ("top", "y-", "y+", "x-", "x+")  # sin cara inferior: apoya en el suelo y nadie la ve

    def box(self, center, size, yaw, color, faces=SIDES):
        sx, sy, sz = (s / 2 for s in size)
        rot = geo.rotation_z(yaw)
        corners = [Vector(center) + rot @ Vector((x * sx, y * sy, z * sz))
                   for z in (-1, 1) for y in (-1, 1) for x in (-1, 1)]
        for name in faces:
            self.quad(*(corners[i] for i in self.FACES[name]), color)

    def cone(self, base_center, radius, height, color, segments=7):
        base = len(self.verts)
        c = Vector(base_center)
        self.verts += [c + Vector((math.cos(a) * radius, math.sin(a) * radius, 0))
                       for a in (2 * math.pi * k / segments for k in range(segments))]
        self.verts.append(c + Vector((0, 0, height)))
        for k in range(segments):
            self.faces.append((base + k, base + (k + 1) % segments, base + segments))
            self.colors.append(color)

    def blob(self, center, radius, color, squash=0.8):
        """Copa de árbol: icosaedro achatado (20 caras)."""
        t = (1 + 5 ** 0.5) / 2
        unit = [(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t),
                (0, -1, -t), (0, 1, -t), (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)]
        tris = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4),
                (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8),
                (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
        base = len(self.verts)
        norm = math.sqrt(1 + t * t)
        self.verts += [Vector(center) + Vector((x, y, z * squash)) * (radius / norm) for x, y, z in unit]
        for a, b, c in tris:
            self.faces.append((base + a, base + b, base + c))
            self.colors.append(color)

    def flush(self, name, mat, smooth=False):
        if self.faces:
            geo.mesh_object(name, self.verts, self.faces, mat, smooth=smooth, colors=self.colors)


# ---------------------------------------------------------------- línea central

def _centerline(points, per_segment=40):
    """Catmull-Rom cerrado, remuestreado cada STEP metros y empezando a mitad de la recta 1."""
    n = len(points)
    dense = []
    for i in range(n):
        p0, p1, p2, p3 = (Vector(points[(i + k) % n]).to_3d() * SCALE for k in (-1, 0, 1, 2))
        for j in range(per_segment):
            t = j / per_segment
            dense.append(0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t
                                + (3 * p1 - p0 - 3 * p2 + p3) * t ** 3))
    dense = dense[per_segment // 2:] + dense[:per_segment // 2]
    lengths = [(dense[(i + 1) % len(dense)] - dense[i]).length for i in range(len(dense))]
    total = sum(lengths)
    count = int(total // STEP)
    out, seg, acc = [], 0, 0.0
    for k in range(count):
        target = k * total / count
        while acc + lengths[seg] < target:
            acc += lengths[seg]
            seg += 1
        out.append(dense[seg].lerp(dense[(seg + 1) % len(dense)], (target - acc) / lengths[seg]))
    return out, total


def _analyse(layout):
    pts, length = _centerline(layout)
    n = len(pts)
    tangents = [(pts[(i + 1) % n] - pts[i - 1]).normalized() for i in range(n)]
    lefts = [Vector((-t.y, t.x, 0)) for t in tangents]
    kappa = []
    for i in range(n):
        a, b = tangents[i - 1], tangents[(i + 1) % n]
        kappa.append(math.copysign(a.angle(b), a.cross(b).z) / (2 * STEP))
    raw = [min(1.0, max(0.0, (abs(k) - 1 / 150) / (1 / 45 - 1 / 150))) for k in kappa]
    peak = [max(raw[(i + d) % n] for d in range(-6, 7)) for i in range(n)]
    corner = [sum(peak[(i + d) % n] for d in range(-6, 7)) / 13 for i in range(n)]
    bend = [sum(kappa[(i + d) % n] for d in range(-8, 9)) for i in range(n)]
    corner_side = [-1 if b > 0 else 1 for b in bend]  # curva a la izquierda: su exterior es la derecha
    area = sum(p.x * q.y - q.x * p.y for p, q in zip(pts, pts[1:] + pts[:1]))
    outside = -1 if area > 0 else 1  # antihorario: la izquierda apunta al interior
    free = _free_space(pts, lefts)
    walls = {}
    for s in (1, -1):
        want = [RUNOFF + (18 if corner_side[i] == s else 2) * corner[i] for i in range(n)]
        room = [min(w, max(2.5, free[s][i] / 2 - 1)) for i, w in enumerate(want)]
        walls[s] = [HALF + sum(room[(i + d) % n] for d in range(-4, 5)) / 9 for i in range(n)]
    return Track(pts, tangents, lefts, kappa, corner, corner_side, outside, length, walls)


def _free_space(pts, lefts):
    """Distancia libre a cada lado hasta otro tramo de pista: la grava y los muros no lo invaden."""
    n = len(pts)
    free = {1: [], -1: []}
    for i, (p, left) in enumerate(zip(pts, lefts)):
        best = {1: 1e9, -1: 1e9}
        for j in range(0, n, 2):
            if min(abs(i - j), n - abs(i - j)) < 25:  # los 50 m vecinos son el mismo tramo
                continue
            d = pts[j] - p
            side = 1 if d.dot(left) > 0 else -1
            best[side] = min(best[side], d.length)
        for side in (1, -1):
            free[side].append(best[side] - ROAD_WIDTH)
    return free


def _in_pits(i, n):
    return min(abs(i - PIT_AHEAD), n - abs(i - PIT_AHEAD)) <= PIT_HALF


# ---------------------------------------------------------------- superficie de pista

def _ribbon(name, track, off_a, off_b, z, mat, mask=None, colors=None):
    """Franja cerrada entre dos desplazamientos laterales (fijos o por muestra)."""
    n = len(track.pts)
    oa = off_a if isinstance(off_a, list) else [off_a] * n
    ob = off_b if isinstance(off_b, list) else [off_b] * n
    verts = []
    for p, l, a, b in zip(track.pts, track.lefts, oa, ob):
        verts += [p + l * a + Vector((0, 0, z)), p + l * b + Vector((0, 0, z))]
    faces, face_colors = [], []
    for i in range(n):
        if mask is not None and not mask[i]:
            continue
        j = (i + 1) % n
        face = (2 * i, 2 * j, 2 * j + 1, 2 * i + 1)
        faces.append(face if ob[i] > oa[i] else tuple(reversed(face)))  # normal siempre hacia arriba
        if colors is not None:
            face_colors.append(colors[i])
    return geo.mesh_object(name, verts, faces, mat, colors=face_colors if colors else None)


def kerb_mask(track):
    """Muestras con piano a ambos lados. El juego lee esto mismo del JSON: una sola regla."""
    return [c > 0.25 for c in track.corner]


def gravel_sides(track):
    """Lado (+1 izq, -1 der, 0 ninguno) con escapatoria de grava en cada muestra: el exterior de la curva."""
    return [cs if c > 0.05 else 0 for c, cs in zip(track.corner, track.corner_side)]


def pit_wall_sides(track):
    """Lado del muro de boxes en cada muestra (0 si no hay): ahí la barrera queda más lejos."""
    n = len(track.pts)
    return [-track.outside if _in_pits(i, n) else 0 for i in range(n)]


def _surface(track, vcol):
    _ribbon("Asfalto", track, -HALF, HALF, Z_ROAD, geo.material("Asfalto", (0.04, 0.04, 0.045), roughness=0.85))
    white = geo.material("Pintura_blanca", (0.80, 0.80, 0.80), roughness=0.5)
    _ribbon("Linea_izq", track, HALF - 0.45, HALF - 0.25, Z_PAINT, white)
    _ribbon("Linea_der", track, -HALF + 0.25, -HALF + 0.45, Z_PAINT, white)
    kerbs = kerb_mask(track)
    stripes = [TECPRO[0] if i % 2 else TECPRO[1] for i in range(len(track.pts))]
    gravel = geo.material("Grava", (0.26, 0.22, 0.16), roughness=1.0)
    sides = gravel_sides(track)
    for side, tag in ((1, "izq"), (-1, "der")):
        _ribbon(f"Pianos_{tag}", track, side * HALF, side * (HALF + KERB_WIDTH), Z_PAINT + 0.02, vcol,
                mask=kerbs, colors=stripes)
        _ribbon(f"Grava_{tag}", track, side * (HALF + KERB_WIDTH), [side * (w - 1.0) for w in track.walls[side]],
                Z_GRAVEL, gravel, mask=[g == side for g in sides])


def _barriers(track, vcol):
    """Barreras a ambos lados: TecPro de colores en curvas, hormigón en rectas, valla encima."""
    wall, posts = Batch(), Batch()
    n = len(track.pts)
    fence_verts, fence_faces = [], []
    up, top = Vector((0, 0, 1.0)), Vector((0, 0, 5.0))
    for side in (1, -1):
        start = len(wall.faces)
        for i in range(n):
            if side == -track.outside and _in_pits(i, n):
                continue  # ahí está el muro de boxes
            j = (i + 1) % n
            a0 = track.pts[i] + track.lefts[i] * side * track.walls[side][i]
            a1 = track.pts[j] + track.lefts[j] * side * track.walls[side][j]
            b0, b1 = a0 + track.lefts[i] * side * 0.8, a1 + track.lefts[j] * side * 0.8
            color = TECPRO[i % 3] if track.corner[i] > 0.2 else (0.5, 0.5, 0.5)
            wall.quad(a0, a1, a1 + up, a0 + up, color)  # cara hacia la pista
            wall.quad(a0 + up, a1 + up, b1 + up, b0 + up, color)
            wall.quad(b1, b0, b0 + up, b1 + up, color)
            if i % 4 == 0:
                posts.box(b0 + Vector((0, 0, 3.0)), (0.12, 0.12, 4.0), 0, (0.25, 0.25, 0.27))
            k = len(fence_verts)
            fence_verts += [b0 + up, b1 + up, b1 + top, b0 + top]
            fence_faces.append((k, k + 1, k + 2, k + 3) if side > 0 else (k + 3, k + 2, k + 1, k))
        if side < 0:  # mismo orden de vértices al otro lado: se invierte para que mire a la pista
            wall.faces[start:] = [tuple(reversed(f)) for f in wall.faces[start:]]
    wall.flush("Barreras", vcol)
    posts.flush("Postes_valla", vcol)
    geo.mesh_object("Valla", fence_verts, fence_faces,
                    geo.material("Malla_valla", (0.12, 0.12, 0.13), roughness=0.6, alpha=0.22))


def _person(batch, base, yaw, shirt):
    """Figura de 1,75 m: referencia de escala humana (piernas, torso, cabeza)."""
    batch.box(base + Vector((0, 0, 0.43)), (0.28, 0.36, 0.86), yaw, (0.05, 0.05, 0.07))
    batch.box(base + Vector((0, 0, 1.18)), (0.26, 0.46, 0.64), yaw, shirt)
    batch.box(base + Vector((0, 0, 1.62)), (0.2, 0.18, 0.24), yaw, (0.55, 0.38, 0.27))


# ---------------------------------------------------------------- recta de meta y boxes

def frame_at(track, i):
    i %= len(track.pts)
    t = track.tangents[i]
    return track.pts[i], t, track.lefts[i], math.atan2(t.y, t.x)


def grid_marks(track):
    """Línea de cada hueco de parrilla (el morro del coche se apoya en ella): pos, tangente, izq, yaw."""
    marks = []
    for k in range(1, GRID_SLOTS + 1):
        p, t, l, yaw = frame_at(track, -GRID_GAP * k)
        marks.append((p + l * (GRID_LATERAL if k % 2 else -GRID_LATERAL), t, l, yaw))
    return marks


def _start_line(track, vcol, batch):
    half = HALF
    p, t, l, yaw = frame_at(track, 0)
    cells = 14
    for row in range(2):
        for col in range(cells):
            c = p + t * (row - 0.5) * 1.0 + l * (col - (cells - 1) / 2) * (ROAD_WIDTH / cells)
            batch.box(c + Vector((0, 0, Z_PAINT)), (1.0, ROAD_WIDTH / cells, 0.02), yaw,
                      (0.8, 0.8, 0.8) if (row + col) % 2 else (0.02, 0.02, 0.02))
    for gp, gt, gl, gyaw in grid_marks(track):  # parrilla escalonada, 8 m entre coches
        batch.box(gp + Vector((0, 0, Z_PAINT)), (0.25, 4.5, 0.02), gyaw, (0.8, 0.8, 0.8))
    # pórtico con el semáforo de salida (cinco luces rojas encendidas)
    for side in (1, -1):
        batch.box(p + l * side * (half + 2) + Vector((0, 0, 4.5)), (0.6, 0.6, 9), yaw, (0.12, 0.12, 0.13))
    batch.box(p + Vector((0, 0, 8.6)), (1.0, ROAD_WIDTH + 5, 1.2), yaw, (0.05, 0.05, 0.06))
    lamp = geo.material("Semaforo", (1.0, 0.02, 0.01), emission=12.0)
    for k in range(5):
        pod = p + l * (k - 2) * 1.6 + Vector((0, 0, 7.2))
        batch.box(pod, (0.5, 0.9, 1.6), yaw, (0.02, 0.02, 0.02))
        for dz in (0.35, -0.15):
            geo.sphere(f"Luz_salida_{k}_{dz}", pod - t * 0.27 + Vector((0, 0, dz)), 0.16, lamp, segments=12)


def _pit_complex(track, vcol, batch):
    """Pit lane, muro de boxes, garajes con colores de equipo y torre de control (lado interior)."""
    half = HALF
    p, t, l, yaw = frame_at(track, PIT_AHEAD)
    inner = l * -track.outside
    concrete, glass = (0.62, 0.62, 0.6), (0.06, 0.09, 0.12)
    batch.box(p + inner * PIT_WALL + Vector((0, 0, 0.6)), (200, 0.6, 1.2), yaw, concrete)
    geo.box("Valla_boxes", p + inner * PIT_WALL + Vector((0, 0, 2.7)), (200, 0.02, 3.0),
            geo.material("Malla_valla", (0.12, 0.12, 0.13), roughness=0.6, alpha=0.22), rot=(0, 0, yaw))
    geo.box("Pit_lane", p + inner * (half + 14) + Vector((0, 0, Z_ROAD - 0.05)), (210, 13, 0.1),
            geo.material("Asfalto", (0.04, 0.04, 0.045), roughness=0.85), rot=(0, 0, yaw))
    batch.box(p + inner * (half + 9) + Vector((0, 0, Z_PAINT)), (210, 0.2, 0.02), yaw, (0.8, 0.8, 0.8))
    for k in range(12):  # mecánicos con los colores de cada equipo frente a su garaje
        _person(batch, p + t * (k - 5.5) * 16 + inner * (half + 19.5) + Vector((0, 0, Z_ROAD)), yaw,
                TEAMS[k % len(TEAMS)])
    front = half + 21
    batch.box(p + inner * (front + 9) + Vector((0, 0, 3.75)), (200, 18, 7.5), yaw, concrete)
    for g in range(12):
        c = p + t * (g - 5.5) * 16 + inner * (front - 0.1)
        batch.box(c + Vector((0, 0, 2.4)), (12, 0.4, 4.8), yaw, (0.015, 0.015, 0.015))
        batch.box(c + Vector((0, 0, 5.6)), (12, 0.4, 0.9), yaw, TEAMS[g % len(TEAMS)])
    batch.box(p + inner * (front + 9) + Vector((0, 0, 9.5)), (200, 12, 4), yaw, glass)
    batch.box(p + inner * (front + 9) + Vector((0, 0, 11.7)), (204, 14, 0.4), yaw, (0.85, 0.85, 0.85))
    tower = p + t * 112 + inner * (front + 9)
    batch.box(tower + Vector((0, 0, 13)), (10, 10, 26), yaw, concrete)
    batch.box(tower + Vector((0, 0, 28)), (13, 13, 5), yaw, glass)
    face = -inner
    geo.text_mesh("Rotulo_boxes", "FORMULA UNO", 3.2, geo.material("Rotulo", (0.85, 0.85, 0.85), emission=0.5),
                  p + inner * (front + 2.9) + Vector((0, 0, 9.5)),
                  (math.pi / 2, 0, math.atan2(face.x, -face.y)), extrude=0.05)


# ---------------------------------------------------------------- público y alrededores

def _grandstand(batch, origin, t, outward, length, rows, rng):
    """Tribuna escalonada con público y techo sobre columnas.

    Cada espectador son dos caras (frente y arriba): de lado lo tapan sus vecinos, y así el público
    entero pesa un tercio que con cajas completas.
    """
    yaw = math.atan2(t.y, t.x)
    seats = int(length / 0.62)
    front = ("top", "y-" if outward.dot(Vector((-t.y, t.x, 0))) > 0 else "y+")
    for r in range(rows):
        row_center = origin + outward * (r * 0.85 + 0.42)
        height = (r + 1) * 0.5
        batch.box(row_center + Vector((0, 0, height / 2)), (length, 0.85, height), yaw, (0.5, 0.5, 0.5))
        for s in range(seats):
            spot = row_center + t * (s - seats / 2) * 0.62 + Vector((0, 0, height + 0.3))
            if rng.random() < 0.12:  # asiento vacío
                batch.box(spot - Vector((0, 0, 0.15)), (0.45, 0.4, 0.3), yaw, (0.03, 0.1, 0.4), front)
                continue
            batch.box(spot, (0.42, 0.36, 0.6), yaw, rng.choice(SHIRTS), front[1:])
            head = spot + Vector((0, 0, 0.41))
            batch.box(head, (0.2, 0.2, 0.22), yaw, rng.choice(SKIN), front[1:])
            batch.box(head, (0.2, 0.2, 0.22), yaw, rng.choice(HAIR), ("top",))
    roof_h = rows * 0.5 + 4.5
    depth = rows * 0.85 + 2
    batch.box(origin + outward * depth / 2 + Vector((0, 0, roof_h)), (length + 2, depth, 0.35), yaw,
              (0.8, 0.8, 0.82))
    for c in range(int(length // 15) + 1):
        base = origin + t * (c * 15 - length / 2) + outward * (depth - 0.3)
        batch.box(base + Vector((0, 0, roof_h / 2)), (0.4, 0.4, roof_h), yaw, (0.3, 0.3, 0.32))


def stand_corner(track):
    """Curva más cerrada cuyo exterior da al exterior del trazado: ahí cabe la segunda tribuna."""
    candidates = [i for i, cs in enumerate(track.corner_side) if cs == track.outside and track.corner[i] > 0.5]
    return max(candidates, key=lambda i: abs(track.kappa[i])) if candidates else None


def _stands(track, batch, rng):
    o = track.outside
    p, t, l, _ = frame_at(track, PIT_AHEAD)
    _grandstand(batch, p + l * o * (track.walls[o][PIT_AHEAD] + 4), t, l * o, 160, 12, rng)
    i = stand_corner(track)
    if i is not None:
        hp, ht, hl, _ = frame_at(track, i)
        _grandstand(batch, hp + hl * o * (track.walls[o][i] + 6), ht, hl * o, 70, 8, rng)


def _billboards_and_marshals(track, batch, rng):
    n, o = len(track.pts), track.outside
    for i in range(0, n, 20):
        near_stand = min(abs(i - PIT_AHEAD), n - abs(i - PIT_AHEAD)) < 50
        if track.corner[i] > 0.08 or near_stand:
            continue
        p, t, l, yaw = frame_at(track, i)
        c = p + l * o * (track.walls[o][i] + 2.5)
        batch.box(c + Vector((0, 0, 2.6)), (10, 0.25, 2.6), yaw, rng.choice(TEAMS))
        batch.box(c - l * o * 0.13 + Vector((0, 0, 2.6)), (9.6, 0.02, 0.35), yaw, (0.85, 0.85, 0.85))
        for d in (-4, 4):
            batch.box(c + t * d + Vector((0, 0, 0.7)), (0.2, 0.2, 1.4), yaw, (0.3, 0.3, 0.3))
    for i in range(n):  # puesto de comisarios en cada vértice de curva
        c = track.corner
        if c[i] > 0.5 and c[i] >= c[i - 1] and c[i] > c[(i + 1) % n]:
            p, t, l, yaw = frame_at(track, i)
            side = track.corner_side[i]
            hut = p + l * side * (track.walls[side][i] + 3)
            batch.box(hut + Vector((0, 0, 1.2)), (2.4, 2.4, 2.4), yaw, (0.9, 0.35, 0.02))
            batch.box(hut + Vector((0, 0, 2.55)), (3.0, 3.0, 0.3), yaw, (0.8, 0.8, 0.8))
            for d in (-2.2, 2.2):  # comisarios con mono naranja junto al puesto
                _person(batch, hut + t * d, yaw, (0.9, 0.35, 0.02))


def _nature(track, center, radius, vcol, rng):
    """Césped con franjas de corte, bosquecillos fuera de la pista y montañas en el horizonte."""
    ground = Batch()
    cell = 20.0
    cells = int(2 * radius / cell)
    for gx in range(cells):
        for gy in range(cells):
            x0, y0 = center.x - radius + gx * cell, center.y - radius + gy * cell
            shade = (0.035, 0.10, 0.02) if gx % 2 else (0.045, 0.125, 0.025)
            jitter = rng.uniform(0.9, 1.08)
            ground.quad(Vector((x0, y0, 0)), Vector((x0 + cell, y0, 0)), Vector((x0 + cell, y0 + cell, 0)),
                        Vector((x0, y0 + cell, 0)), tuple(v * jitter for v in shade))
    ground.flush("Cesped", geo.vertex_color_material("Cesped_vc", roughness=0.9))
    _trees(track, center, radius, vcol, rng)
    _mountains(center, radius, vcol, rng)


def _tree(batch, p, rng):
    h = rng.uniform(8, 16)
    green = (rng.uniform(0.02, 0.05), rng.uniform(0.06, 0.12), rng.uniform(0.015, 0.03))
    batch.box(p + Vector((0, 0, h * 0.25)), (0.45, 0.45, h * 0.5), rng.uniform(0, 3), (0.09, 0.06, 0.04))
    if rng.random() < 0.4:  # conífera: dos conos apilados
        for r, z0, height in ((0.30, 0.2, 0.55), (0.22, 0.45, 0.55)):
            batch.cone(p + Vector((0, 0, h * z0)), h * r, h * height, green, segments=9)
        return
    for _ in range(3):  # frondoso: copa de tres masas que se solapan, no una bola perfecta
        off = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.3, 0.4))) * h * 0.18
        batch.blob(p + Vector((0, 0, h * 0.65)) + off, h * rng.uniform(0.24, 0.32), green)


def _trees(track, center, radius, vcol, rng):
    """Árboles agrupados en bosquecillos, como crecen de verdad, lejos de pista y edificios."""
    trees, probe = Batch(), track.pts[::4]
    clear = HALF + 48
    far_enough = lambda p: min((p - q).length for q in probe) > clear
    clusters = []
    while len(clusters) < 28:
        c = center + Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0)) * radius * 0.9
        if far_enough(c):
            clusters.append(c)
    for c in clusters:
        for _ in range(rng.randint(8, 18)):
            p = c + Vector((rng.gauss(0, 14), rng.gauss(0, 14), 0))
            if far_enough(p):
                _tree(trees, p, rng)
    trees.flush("Arboles", vcol, smooth=True)


def _mountains(center, radius, vcol, rng, segments=160, rows=6):
    """Lomas verdes cercanas y una cordillera lejana azulada, nevada por encima de cierta altura.

    Malla continua (vértices compartidos) con sombreado suave: con caras sueltas cada triángulo
    se ve como una franja. Altura angular ~5-10°, como unas montañas reales a 1-2 km.
    """
    rings = ((1.02, 1.4, 6, 45, (0.03, 0.07, 0.025), None),
             (2.3, 3.6, 110, 280, (0.07, 0.085, 0.11), 200.0))
    for ring, (f0, f1, hmin, hmax, tint, snow_line) in enumerate(rings):
        phase = rng.uniform(0, 6)
        verts, faces, colors = [], [], []
        for k in range(segments):
            a = 2 * math.pi * k / segments
            ridge = hmin + (hmax - hmin) * (0.5 + 0.35 * math.sin(3 * a + phase) * math.cos(7 * a + ring)
                                            + 0.15 * math.sin(17 * a + 2 * phase))
            for r in range(rows):
                t = r / (rows - 1)
                radial = radius * (f0 + (f1 - f0) * t)
                bump = rng.uniform(-0.04, 0.04) * ridge if 0 < r < rows - 1 else 0.0
                verts.append(center + Vector((math.cos(a) * radial, math.sin(a) * radial, ridge * t ** 1.4 + bump)))
        for k in range(segments):
            k2 = (k + 1) % segments
            for r in range(rows - 1):
                a, b = k * rows + r, k2 * rows + r
                faces.append((a, a + 1, b + 1, b))
                # color por esquina: la nieve se funde con la roca en vez de cortar en escalones
                colors.append([(0.75, 0.77, 0.80) if snow_line and verts[i].z > snow_line else tint
                               for i in faces[-1]])
        geo.mesh_object(f"Montanas_{ring}", verts, faces, vcol, smooth=True, colors=colors)


# ---------------------------------------------------------------- entrada

def build(track_id, seed):
    track = _analyse(LAYOUTS[track_id])
    rng = random.Random(seed)
    vcol = geo.vertex_color_material("Color_vertice")
    xs, ys = [p.x for p in track.pts], [p.y for p in track.pts]
    center = Vector(((max(xs) + min(xs)) / 2, (max(ys) + min(ys)) / 2, 0))
    radius = max((p - center).length for p in track.pts) + 160
    _surface(track, vcol)
    _barriers(track, vcol)
    props = Batch()
    _start_line(track, vcol, props)
    _pit_complex(track, vcol, props)
    _stands(track, props, rng)
    _billboards_and_marshals(track, props, rng)
    props.flush("Instalaciones", vcol)
    _nature(track, center, radius, vcol, rng)
    return track
