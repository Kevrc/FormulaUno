"""Primitivas de malla y materiales PBR compartidas por el monoplaza y el circuito.

Todo en metros (1 unidad de Blender = 1 m): el realismo empieza por la escala.
"""

import math

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

_materials: dict = {}


def reset() -> None:
    _materials.clear()


def forget(name) -> None:
    """La próxima material(name) crea uno nuevo (p. ej. otra pintura para otro coche)."""
    _materials.pop(name, None)


def material(name, color, metallic=0.0, roughness=0.5, coat=0.0, emission=0.0, alpha=1.0):
    """Principled BSDF con valores plausibles: es lo que el exportador glTF traduce a PBR."""
    if name in _materials:
        return _materials[name]
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, alpha)
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Coat Weight"].default_value = coat
    if emission:
        bsdf.inputs["Emission Color"].default_value = (*color, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission
    if alpha < 1.0:  # vallas: glTF lo exporta como alphaMode BLEND
        bsdf.inputs["Alpha"].default_value = alpha
        if hasattr(mat, "surface_render_method"):
            mat.surface_render_method = "BLENDED"
    _materials[name] = mat
    return mat


def vertex_color_material(name, roughness=0.8):
    """Un solo material para miles de piezas de color distinto (público, árboles, césped):
    el color va en el atributo de vértice, que glTF exporta como COLOR_0. Un draw call, no mil."""
    if name in _materials:
        return _materials[name]
    mat = material(name, (1, 1, 1), roughness=roughness)
    nodes = mat.node_tree.nodes
    attr = nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Col"
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    mat.node_tree.links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def link(obj, parent=None):
    obj.parent = parent
    bpy.context.scene.collection.objects.link(obj)
    return obj


def mesh_object(name, verts, faces, mat, parent=None, smooth=False, colors=None):
    """colors: por cara, un color RGB o una lista con un color por esquina (atributo "Col")."""
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([tuple(v) for v in verts], [], faces)
    if colors is not None:  # antes de validate(): si quita caras, recorta los colores a la vez
        attr = mesh.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
        flat = []
        for face, color in zip(faces, colors):
            corners = color if isinstance(color, list) else [color] * len(face)
            for corner in corners:
                flat.extend((*corner, 1.0))
        attr.data.foreach_set("color", flat)
    mesh.validate()
    if smooth:
        mesh.shade_smooth()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    return link(obj, parent)


def from_bmesh(name, bm, mat, parent=None, smooth=False):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    if smooth:
        mesh.shade_smooth()
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    return link(obj, parent)


def empty(name, location=(0, 0, 0), parent=None):
    obj = bpy.data.objects.new(name, None)
    obj.location = location
    return link(obj, parent)


def _place(bm, center, rot):
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Euler(rot).to_matrix())
    bmesh.ops.translate(bm, vec=center, verts=bm.verts)


def box(name, center, size, mat, parent=None, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=size, verts=bm.verts)
    _place(bm, center, rot)
    return from_bmesh(name, bm, mat, parent)


def cylinder(name, center, radius, depth, mat, parent=None, axis="Z", segments=32, rot=None):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segments, radius1=radius, radius2=radius,
                          depth=depth)
    axis_rot = {"Z": (0, 0, 0), "Y": (math.pi / 2, 0, 0), "X": (0, math.pi / 2, 0)}[axis]
    _place(bm, center, rot or axis_rot)
    return from_bmesh(name, bm, mat, parent, smooth=True)


def rod(name, p1, p2, radius, mat, parent=None, caps=True, segments=8):
    """Barra entre dos puntos (suspensión, postes, soportes)."""
    p1, p2 = Vector(p1), Vector(p2)
    direction = p2 - p1
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=caps, segments=segments, radius1=radius, radius2=radius,
                          depth=direction.length)
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0),
                     matrix=direction.to_track_quat("Z", "Y").to_matrix())
    bmesh.ops.translate(bm, vec=(p1 + p2) / 2, verts=bm.verts)
    return from_bmesh(name, bm, mat, parent, smooth=True)


def tube(name, points, radius, mat, parent=None, ring=10):
    """Tubo continuo a lo largo de una polilínea (halo, raíles): sin juntas visibles."""
    pts = [Vector(p) for p in points]
    verts, faces = [], []
    for i, p in enumerate(pts):
        tangent = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        side = tangent.cross(Vector((0, 0, 1)))
        if side.length < 1e-4:
            side = tangent.cross(Vector((0, 1, 0)))
        side.normalize()
        up = side.cross(tangent)
        for k in range(ring):
            a = 2 * math.pi * k / ring
            verts.append(p + (side * math.cos(a) + up * math.sin(a)) * radius)
    for i in range(len(pts) - 1):
        for k in range(ring):
            a, b = i * ring + k, i * ring + (k + 1) % ring
            faces.append((a, b, b + ring, a + ring))
    return mesh_object(name, verts, faces, mat, parent, smooth=True)


def lathe(name, profile, mat, parent=None, segments=40, center=(0, 0, 0)):
    """Revoluciona un perfil (radio, y) alrededor del eje Y: neumáticos con flanco redondeado."""
    verts, faces = [], []
    n = len(profile)
    for s in range(segments):
        a = 2 * math.pi * s / segments
        for r, y in profile:
            verts.append(Vector((r * math.cos(a), y, r * math.sin(a))) + Vector(center))
    for s in range(segments):
        for k in range(n - 1):
            a, b = s * n + k, ((s + 1) % segments) * n + k
            faces.append((a, a + 1, b + 1, b))
    return mesh_object(name, verts, faces, mat, parent, smooth=True)


def sphere(name, center, radius, mat, parent=None, scale=(1, 1, 1), segments=24):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segments, v_segments=segments // 2, radius=radius)
    bmesh.ops.scale(bm, vec=scale, verts=bm.verts)
    bmesh.ops.translate(bm, vec=center, verts=bm.verts)
    return from_bmesh(name, bm, mat, parent, smooth=True)


def loft(name, sections, mat, parent=None, ring=16, power=0.55):
    """Carrocería por secciones (x, semiancho_arriba, semiancho_abajo, z_abajo, z_arriba).

    Semiancho distinto arriba y abajo da la forma de un F1 moderno: costados que se estrechan
    hacia el suelo (undercut de los pontones) o techo más estrecho que la base.
    """
    verts, faces = [], []
    for x, w_top, w_bot, z_bot, z_top in sections:
        zc, h = (z_top + z_bot) / 2, (z_top - z_bot) / 2
        for k in range(ring):
            a = 2 * math.pi * k / ring + math.pi / ring
            c, s = math.cos(a), math.sin(a)
            w = w_bot + (w_top - w_bot) * (s + 1) / 2
            verts.append((x, w * math.copysign(abs(c) ** power, c),
                          zc + h * math.copysign(abs(s) ** power, s)))
    for i in range(len(sections) - 1):
        for k in range(ring):
            a, b = i * ring + k, i * ring + (k + 1) % ring
            faces.append((a, b, b + ring, a + ring))
    faces.append(tuple(reversed(range(ring))))
    last = (len(sections) - 1) * ring
    faces.append(tuple(range(last, last + ring)))
    return mesh_object(name, verts, faces, mat, parent, smooth=True)


def text_mesh(name, body, size, mat, location, rotation, parent=None, extrude=0.004):
    """Texto convertido a malla (el exportador glTF no exporta curvas de texto)."""
    curve = bpy.data.curves.new(f"{name}_curva", "FONT")
    curve.body = body
    curve.size = size
    curve.extrude = extrude
    curve.align_x = "CENTER"
    curve.align_y = "CENTER"
    tmp = bpy.data.objects.new(f"{name}_tmp", curve)
    bpy.context.scene.collection.objects.link(tmp)
    depsgraph = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(tmp.evaluated_get(depsgraph))
    bpy.data.objects.remove(tmp)
    obj = bpy.data.objects.new(name, mesh)
    obj.data.materials.append(mat)
    obj.location = location
    obj.rotation_euler = rotation
    return link(obj, parent)


def rotation_z(angle):
    return Matrix.Rotation(angle, 3, "Z")
