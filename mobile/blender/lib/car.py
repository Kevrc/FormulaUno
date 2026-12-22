"""Monoplaza estilo F1 (reglamento 2022+) a escala real, mirando a +X con el suelo en z=0.

Medidas de referencia: largo ~5,6 m, ancho 2,0 m, alto 0,95 m, batalla 3,6 m,
neumático de 18" (diámetro 0,72 m), ancho de neumático 305 mm delante y 405 mm detrás.
Las ruedas van en objetos aparte (dirección y giro), como pide un vehículo animado.
"""

import math

from . import geo

WHEELBASE = 3.6
FRONT_AXLE, REAR_AXLE = WHEELBASE / 2, -WHEELBASE / 2
TIRE_RADIUS = 0.36
RIM_RADIUS = 0.228
COVER_SYMMETRY = 4  # el dibujo del tapacubos se repite cada 90°: el giro en bucle no "salta"


def palette():
    return {
        "paint": geo.material("Pintura", (0.50, 0.02, 0.02), roughness=0.22, coat=1.0),
        "white": geo.material("Blanco_livery", (0.80, 0.80, 0.80), roughness=0.25, coat=1.0),
        "carbon": geo.material("Carbono", (0.02, 0.02, 0.022), roughness=0.35, coat=0.5),
        "matte": geo.material("Negro_mate", (0.012, 0.012, 0.012), roughness=0.6),
        "rubber": geo.material("Goma", (0.025, 0.025, 0.025), roughness=0.85),
        "band": geo.material("Banda_compuesto", (0.85, 0.62, 0.02), roughness=0.5),
        "metal": geo.material("Metal_oscuro", (0.35, 0.35, 0.36), metallic=1.0, roughness=0.3),
        "helmet": geo.material("Casco", (0.85, 0.60, 0.02), roughness=0.2, coat=1.0),
        "visor": geo.material("Visera", (0.01, 0.01, 0.012), metallic=0.6, roughness=0.05),
        "rain": geo.material("Luz_lluvia", (1.0, 0.02, 0.01), emission=8.0),
    }


def build():
    """Devuelve (raíz, ruedas_delanteras_con_dirección, todas_las_ruedas_que_giran)."""
    m = palette()
    root = geo.empty("Monoplaza")
    _body(root, m)
    _cockpit(root, m)
    _aero(root, m)
    steer, spin = [], []
    for axle_x, width, y, axle in ((FRONT_AXLE, 0.305, 0.845, "Del"), (REAR_AXLE, 0.405, 0.795, "Tras")):
        for side, tag in ((1, "I"), (-1, "D")):
            pivot = geo.empty(f"Direccion_{axle}_{tag}", (axle_x, side * y, TIRE_RADIUS), root)
            hub = geo.empty(f"Rueda_{axle}_{tag}", (0, 0, 0), pivot)
            _wheel(hub, width, side, m)
            geo.box(f"Toma_freno_{axle}_{tag}", (0, -side * (width / 2 + 0.07), 0),
                    (0.26, 0.10, 0.26), m["carbon"], pivot)
            _suspension(root, axle_x, y, width, side, f"{axle}_{tag}", m["carbon"])
            spin.append(hub)
            if axle == "Del":
                steer.append(pivot)
    return root, steer, spin


def _body(root, m):
    geo.loft("Monocasco", [
        (2.88, 0.02, 0.02, 0.17, 0.21), (2.70, 0.08, 0.09, 0.14, 0.27),
        (2.35, 0.12, 0.13, 0.15, 0.34), (1.90, 0.15, 0.17, 0.17, 0.44),
        (1.40, 0.20, 0.24, 0.18, 0.56), (0.90, 0.24, 0.30, 0.18, 0.64),
        (0.40, 0.26, 0.34, 0.16, 0.68), (0.00, 0.24, 0.34, 0.16, 0.72),
        (-0.25, 0.12, 0.30, 0.16, 0.98), (-0.60, 0.10, 0.28, 0.16, 0.92),
        (-1.10, 0.09, 0.24, 0.16, 0.76), (-1.60, 0.08, 0.20, 0.16, 0.58),
        (-2.00, 0.07, 0.14, 0.18, 0.44), (-2.30, 0.05, 0.09, 0.20, 0.36),
    ], m["paint"], root)
    # pontones con "undercut": más estrechos abajo que arriba, como los F1 de efecto suelo
    geo.loft("Pontones", [
        (0.95, 0.42, 0.30, 0.20, 0.58), (0.75, 0.70, 0.40, 0.14, 0.62),
        (0.30, 0.76, 0.42, 0.12, 0.62), (-0.30, 0.70, 0.38, 0.12, 0.56),
        (-0.90, 0.52, 0.30, 0.12, 0.46), (-1.50, 0.30, 0.22, 0.12, 0.36),
        (-1.95, 0.16, 0.14, 0.14, 0.30),
    ], m["paint"], root)
    geo.loft("Punta_blanca", [
        (2.90, 0.005, 0.005, 0.185, 0.195), (2.88, 0.02, 0.02, 0.17, 0.21),
        (2.62, 0.093, 0.103, 0.138, 0.290),
    ], m["white"], root)
    for side, tag in ((1, "I"), (-1, "D")):
        geo.box(f"Entrada_ponton_{tag}", (0.80, side * 0.55, 0.42), (0.05, 0.26, 0.28), m["matte"], root)
    _floor(root, m)
    geo.box("Aleta_motor", (-1.1, 0, 0.80), (1.1, 0.012, 0.14), m["paint"], root, rot=(0, math.radians(-19), 0))
    geo.sphere("Toma_aire", (-0.13, 0, 0.88), 0.09, m["matte"], root, scale=(0.25, 0.9, 1.2))
    geo.box("T_cam", (-0.30, 0, 1.00), (0.12, 0.06, 0.05), m["helmet"], root)
    geo.text_mesh("Numero", "27", 0.16, m["white"], (2.10, 0, 0.402), (math.radians(12.5), 0, math.pi / 2), root)


def _floor(root, m):
    # se estrecha antes de las ruedas traseras (borde interior del neumático en y=0,59)
    outline = [(1.35, 0.55), (0.90, 0.90), (-1.30, 0.90), (-1.42, 0.55), (-2.05, 0.52),
               (-2.05, -0.52), (-1.42, -0.55), (-1.30, -0.90), (0.90, -0.90), (1.35, -0.55)]
    verts = [(x, y, 0.045) for x, y in outline] + [(x, y, 0.065) for x, y in outline]
    n = len(outline)
    faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
    faces += [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    geo.mesh_object("Fondo_plano", verts, faces, m["matte"], root)
    for side, tag in ((1, "I"), (-1, "D")):
        geo.box(f"Borde_fondo_{tag}", (-0.2, side * 0.9, 0.09), (2.2, 0.02, 0.06), m["carbon"], root)
    geo.box("Difusor", (-2.15, 0, 0.18), (0.5, 1.0, 0.02), m["carbon"], root, rot=(0, math.radians(18), 0))
    for y in (-0.4, -0.15, 0.15, 0.4):
        geo.box(f"Aleta_difusor_{y:+.2f}", (-2.15, y, 0.16), (0.5, 0.01, 0.16), m["carbon"], root,
                rot=(0, math.radians(18), 0))


def _cockpit(root, m):
    geo.sphere("Habitaculo", (0.42, 0, 0.675), 0.40, m["matte"], root, scale=(1.0, 0.62, 0.06))
    geo.sphere("Casco", (0.12, 0, 0.76), 0.13, m["helmet"], root, scale=(1.15, 1, 1))
    geo.sphere("Visera", (0.21, 0, 0.775), 0.10, m["visor"], root, scale=(0.6, 1.05, 0.32))
    for side, tag in ((1, "I"), (-1, "D")):
        geo.box(f"Reposacabezas_{tag}", (0.08, side * 0.17, 0.72), (0.3, 0.08, 0.1), m["carbon"], root)
        geo.rod(f"Espejo_brazo_{tag}", (0.86, side * 0.30, 0.62), (0.80, side * 0.52, 0.70), 0.012,
                m["carbon"], root)
        geo.box(f"Espejo_{tag}", (0.80, side * 0.56, 0.71), (0.06, 0.15, 0.07), m["paint"], root)
    # halo: tubo continuo desde los anclajes traseros, rodeando la cabeza, hasta el pilar central
    arc = []
    for k in range(-14, 15):
        phi = math.radians(140 * k / 14)
        arc.append((0.32 + 0.30 * math.cos(phi), 0.26 * math.sin(phi), 0.86 + 0.03 * math.cos(phi)))
    geo.tube("Halo", [(-0.02, -0.24, 0.70)] + arc + [(-0.02, 0.24, 0.70)], 0.024, m["carbon"], root)
    geo.tube("Halo_pilar", [(0.62, 0, 0.89), (0.71, 0, 0.78), (0.80, 0, 0.66)], 0.03, m["carbon"], root)


def _aero(root, m):
    wing_rot = lambda deg: (0, math.radians(deg), 0)  # ángulo positivo: borde de salida hacia arriba
    geo.box("Aleron_del_principal", (2.98, 0, 0.075), (0.32, 1.96, 0.022), m["carbon"], root, rot=wing_rot(2))
    geo.box("Aleron_del_2", (2.80, 0, 0.12), (0.22, 1.90, 0.018), m["paint"], root, rot=wing_rot(12))
    geo.box("Aleron_del_3", (2.66, 0, 0.18), (0.16, 1.80, 0.015), m["carbon"], root, rot=wing_rot(22))
    for side, tag in ((1, "I"), (-1, "D")):
        geo.box(f"Deriva_del_{tag}", (2.80, side * 0.99, 0.15), (0.62, 0.018, 0.24), m["carbon"], root)
        geo.rod(f"Pilar_morro_{tag}", (2.62, side * 0.07, 0.17), (2.80, side * 0.18, 0.09), 0.012,
                m["carbon"], root)
        geo.box(f"Deriva_tras_{tag}", (-2.55, side * 0.51, 0.72), (0.66, 0.018, 0.62), m["white"], root)
        geo.rod(f"Cuello_cisne_{tag}", (-2.20, side * 0.05, 0.40), (-2.42, side * 0.06, 0.95), 0.015,
                m["carbon"], root)
    geo.box("Aleron_tras_principal", (-2.48, 0, 0.80), (0.34, 1.0, 0.03), m["carbon"], root, rot=wing_rot(6))
    geo.box("Aleron_tras_DRS", (-2.66, 0, 0.93), (0.24, 1.0, 0.022), m["paint"], root, rot=wing_rot(30))
    geo.box("Ala_viga", (-2.32, 0, 0.44), (0.22, 0.80, 0.02), m["carbon"], root, rot=wing_rot(12))
    geo.cylinder("Escape", (-2.33, 0, 0.52), 0.05, 0.14, m["metal"], root, axis="X")
    geo.box("Luz_lluvia", (-2.42, 0, 0.36), (0.04, 0.10, 0.06), m["rain"], root)


def _wheel(hub, width, side, m):
    half = width / 2
    profile = [(0.235, -half + 0.012), (0.29, -half), (0.335, -half + 0.012), (0.355, -half + 0.04),
               (0.36, -half + 0.08), (0.36, half - 0.08), (0.355, half - 0.04), (0.335, half - 0.012),
               (0.29, half), (0.235, half - 0.012)]
    geo.lathe(f"{hub.name}_neumatico", profile, m["rubber"], hub)
    geo.cylinder(f"{hub.name}_llanta", (0, 0, 0), RIM_RADIUS, width - 0.03, m["metal"], hub, axis="Y")
    for s in (1, -1):
        y = s * (half + 0.0015)
        ring = [(0.305, y), (0.285, y)] if s > 0 else [(0.285, y), (0.305, y)]
        geo.lathe(f"{hub.name}_banda_{s:+d}", ring, m["band"], hub)
    cover_y = side * (half - 0.012)
    geo.cylinder(f"{hub.name}_tapacubos", (0, cover_y, 0), RIM_RADIUS - 0.004, 0.01, m["carbon"], hub, axis="Y")
    for k in range(COVER_SYMMETRY // 2):  # dos barras en cruz: el giro se lee desde lejos
        geo.box(f"{hub.name}_dibujo_{k}", (0, cover_y + side * 0.006, 0), (0.30, 0.004, 0.018),
                m["paint"], hub, rot=(0, math.pi / 2 * k, 0))


def _suspension(root, axle_x, y, width, side, tag, mat):
    upright_y = side * (y - width / 2 - 0.06)
    for z_chassis, z_upright in ((0.50, 0.48), (0.24, 0.22)):  # trapecio superior e inferior
        for dx in (-0.25, 0.25):
            geo.rod(f"Trapecio_{tag}_{z_chassis}_{dx:+}", (axle_x + dx, side * 0.20, z_chassis),
                    (axle_x, upright_y, z_upright), 0.014, mat, root)
    geo.rod(f"Bieleta_{tag}", (axle_x, upright_y, 0.24), (axle_x - 0.2 * math.copysign(1, axle_x),
            side * 0.18, 0.52), 0.012, mat, root)
