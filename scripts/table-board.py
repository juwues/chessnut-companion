#!/usr/bin/env python3
"""Rendert das Bluetooth-Schachbrett und seine Figuren für `TableBoard`.

Aufruf: pip install bpy numpy pillow && scripts/table-board.py [--styles | --tiles | --models]
Die Kamera hat keine Perspektive. Dadurch sieht eine Figur auf jedem Feld gleich aus, und zwölf Bilder genügen für jede Stellung.
Winkel und Maßstab stehen auch in `TableBoard`.

Mit `--styles` entstehen nur die Bretter des Zusatzpakets, aus den Texturen von `scripts/board-styles.py`.
Mit `--tiles` entstehen nur die Figuren der Kacheln (`PieceTile`): dieselben Aufnahmen, feiner gerendert und eng ausgeschnitten.
Mit `--models` entstehen stattdessen dieselben Formen als 3D-Modelle für RealityKit (`TableScene`), mit gröberen Rundungen.
"""
import json
import math
import pathlib
import shutil
import sys

import bpy
import numpy as np
from mathutils import Vector
from PIL import Image

TURN, TILT = math.radians(32), math.radians(38)
MODELS, STYLES, TILES = (f"--{name}" in sys.argv for name in ("models", "styles", "tiles"))
PIXELS = 280 if TILES else 100  # je Feld, 100 reichen bei dreifacher Auflösung für Felder bis 33 pt
BOARD, PIECE = (13, 8.6), 3.6  # Bildgrößen in Feldern
TARGET = pathlib.Path(__file__).parent.parent / "App/Assets.xcassets/Table"
TILE_TARGET = TARGET.parent / "Tiles"
# Ausschnitt je Figur: Anteil an der Breite der Aufnahme und Mitte von oben. Kleine Figuren kommen näher heran, König und Dame bleiben die größten.
TILE_CROPS = {"P": (1 / 2.5, 0.547), "N": (1 / 2.25, 0.524), "B": (1 / 2.25, 0.51), "R": (1 / 2.25, 0.53), "Q": (1 / 1.9, 0.478), "K": (1 / 1.78, 0.468)}
TILE_PIXELS = 240  # für die größte Kachel, 80 pt
STYLE_SOURCE = pathlib.Path(__file__).parent.parent / "App/Assets.xcassets/BoardStyles"
MODEL_TARGET = pathlib.Path(__file__).parent.parent / "App/Models"

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


# Material

def color(hex):
    parts = [int(hex[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(p / 12.92 if p <= 0.04045 else ((p + 0.055) / 1.055) ** 2.4 for p in parts) + (1,)


def material(hex, roughness, coat=0.0):
    result = bpy.data.materials.new("m")
    result.use_nodes = True
    shader = result.node_tree.nodes["Principled BSDF"]
    for name, value in {"Base Color": color(hex), "Roughness": roughness, "Coat Weight": coat, "Coat Roughness": 0.25}.items():
        shader.inputs[name].default_value = value
    return result


def wood():
    result = material("5C402B", 0.45, 0.3)
    nodes, links = result.node_tree.nodes, result.node_tree.links
    place, stretch = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeMapping")
    grain, ramp = nodes.new("ShaderNodeTexNoise"), nodes.new("ShaderNodeValToRGB")
    stretch.inputs["Scale"].default_value = (0.5, 7, 7)
    grain.inputs["Scale"].default_value, grain.inputs["Detail"].default_value = 1.4, 5
    for stop, position, hex in zip(ramp.color_ramp.elements, (0.3, 0.72), ("452E1E", "735138")):
        stop.position, stop.color = position, color(hex)
    links.new(place.outputs["Object"], stretch.inputs[0])
    links.new(stretch.outputs[0], grain.inputs["Vector"])
    links.new(grain.outputs["Fac"], ramp.inputs[0])
    links.new(ramp.outputs[0], nodes["Principled BSDF"].inputs["Base Color"])
    return result


WHITE, BLACK = material("F1EADA", 0.42, 0.25), material("2B2A2B", 0.38, 0.35)
LIGHT, DARK, WOOD = material("E9E4D4", 0.6), material("7A9270", 0.6), wood()


# Grundformen

def add(data, paint):
    result = bpy.data.objects.new("o", data)
    scene.collection.objects.link(result)
    data.materials.append(paint)
    return result


def mesh(points, faces, paint, smooth=True):
    data = bpy.data.meshes.new("d")
    data.from_pydata(points, [], faces)
    for face in data.polygons:
        face.use_smooth = smooth
    return add(data, paint)


def lathe(profile, paint, steps=36 if MODELS else 72):
    """Dreht ein Profil aus (Radius, Höhe) um die Achse, wie an der Drechselbank."""
    angles = [2 * math.pi * k / steps for k in range(steps)]
    points = [(max(r, 0) * math.cos(a), max(r, 0) * math.sin(a), z) for r, z in profile for a in angles]
    faces = [(i * steps + k, i * steps + (k + 1) % steps, (i + 1) * steps + (k + 1) % steps, (i + 1) * steps + k)
             for i in range(len(profile) - 1) for k in range(steps)]
    result = mesh(points, faces, paint)
    result.modifiers.new("edges", "EDGE_SPLIT").split_angle = math.radians(50)
    return result


def sphere(x, y, z, radius, paint):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16 if MODELS else 40, ring_count=10 if MODELS else 24, radius=radius, location=(x, y, z))
    result = bpy.context.object
    result.data.materials.append(paint)
    for face in result.data.polygons:
        face.use_smooth = True
    return result


def box(center, size, paint, bevel):
    bpy.ops.mesh.primitive_cube_add(size=1, location=center)
    result = bpy.context.object
    result.scale = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    result.data.materials.append(paint)
    edges = result.modifiers.new("bevel", "BEVEL")
    edges.width, edges.segments = bevel, 4
    return result


def arc(r, z, width, height, start, end, steps=8):
    angles = [math.radians(start + (end - start) * i / steps) for i in range(steps + 1)]
    return [(r + width * math.cos(a), z + height * math.sin(a)) for a in angles]


def curve(a, b, c, steps=12):
    return [tuple((1 - t) ** 2 * p + 2 * t * (1 - t) * q + t * t * r for p, q, r in zip(a, b, c)) for t in (i / steps for i in range(steps + 1))]


def foot(r):
    return [(0, 0), (r * 0.96, 0)] + arc(r * 0.93, 0.05, r * 0.07, 0.05, -90, 90, 6) + arc(r * 0.8, 0.145, r * 0.1, 0.055, -60, 90)


def collar(r, z, height):
    return arc(r - height * 0.8, z, height * 0.9, height, -90, 90)


# Figuren, ein Feld ist eine Einheit breit

def pawn(paint):
    lathe(foot(0.29) + curve((0.2, 0.2), (0.11, 0.3), (0.1, 0.52)) + collar(0.19, 0.56, 0.035) + [(0.09, 0.6)], paint)
    sphere(0, 0, 0.74, 0.165, paint)


def rook(paint):
    lathe(foot(0.33) + curve((0.25, 0.2), (0.18, 0.3), (0.175, 0.66)) + collar(0.25, 0.7, 0.035)
          + [(0.235, 0.74), (0.25, 0.96), (0.17, 0.96), (0.17, 0.86), (0, 0.86)], paint)
    steps = 8
    for k in range(6):
        angles = [math.pi * k / 3 - 0.34 + 0.68 * i / steps for i in range(steps + 1)]
        points = [(r * math.cos(a), r * math.sin(a), z) for z in (0.955, 1.07) for r in (0.17, 0.25) for a in angles]
        n = steps + 1
        faces = [(0, n, 3 * n, 2 * n), (steps, n + steps, 3 * n + steps, 2 * n + steps)]
        for i in range(steps):
            faces += [(2 * n + i, 2 * n + i + 1, 3 * n + i + 1, 3 * n + i), (n + i, n + i + 1, 3 * n + i + 1, 3 * n + i), (i, i + 1, 2 * n + i + 1, 2 * n + i)]
        mesh(points, faces, paint, smooth=False)


def knight(paint):
    lathe(foot(0.34) + [(0.26, 0.2), (0.24, 0.235), (0, 0.24)], paint)
    outline = [(-.2, .22), (-.235, .45), (-.215, .72), (-.14, .95), (-.03, 1.1), (0, 1.235), (.055, 1.13), (.11, 1.09), (.17, 1), (.255, .86),
               (.335, .745), (.325, .665), (.26, .625), (.205, .645), (.165, .7), (.075, .675), (.1, .56), (.175, .42), (.2, .22)]
    data = bpy.data.curves.new("head", "CURVE")
    data.dimensions, data.fill_mode = "2D", "BOTH"
    data.extrude, data.bevel_depth, data.bevel_resolution, data.offset = 0.055, 0.062, 3 if MODELS else 6, -0.05
    spline = data.splines.new("BEZIER")
    spline.bezier_points.add(len(outline) - 1)
    for point, (x, z) in zip(spline.bezier_points, outline):
        point.co = (x, z, 0)
        point.handle_left_type = point.handle_right_type = "AUTO"
    spline.use_cyclic_u, spline.resolution_u = True, 5 if MODELS else 10
    add(data, paint).rotation_euler = (math.pi / 2, 0, 0)
    for side in (1, -1):
        sphere(0.115, side * 0.118, 0.93, 0.028, paint)


def bishop(paint):
    head = lathe(foot(0.32) + curve((0.23, 0.2), (0.1, 0.34), (0.095, 0.76)) + collar(0.21, 0.8, 0.04) + collar(0.15, 0.86, 0.025) + [(0.1, 0.89)]
                 + curve((0.1, 0.89), (0.26, 1.02), (0.13, 1.24), 14) + curve((0.13, 1.24), (0.07, 1.32), (0.035, 1.33), 6), paint)
    notch = box((0.15, 0, 1.13), (0.3, 0.6, 0.04), paint, 0.001)
    notch.rotation_euler, notch.hide_render = (0, math.radians(-50), 0), True
    cut = head.modifiers.new("notch", "BOOLEAN")
    cut.operation, cut.object = "DIFFERENCE", notch
    head.modifiers.move(1, 0)
    sphere(0, 0, 1.36, 0.055, paint)


def queen(paint):
    lathe(foot(0.36) + curve((0.27, 0.2), (0.12, 0.42), (0.115, 1)) + collar(0.24, 1.04, 0.04) + collar(0.17, 1.11, 0.03)
          + curve((0.115, 1.14), (0.13, 1.3), (0.235, 1.45)) + curve((0.2, 1.45), (0.12, 1.47), (0, 1.52), 6), paint)
    for k in range(9):
        sphere(0.215 * math.cos(2 * math.pi * k / 9), 0.215 * math.sin(2 * math.pi * k / 9), 1.465, 0.042, paint)
    sphere(0, 0, 1.56, 0.062, paint)


def king(paint):
    lathe(foot(0.37) + curve((0.28, 0.2), (0.13, 0.42), (0.125, 1.08)) + collar(0.25, 1.12, 0.04) + collar(0.18, 1.19, 0.03)
          + curve((0.125, 1.22), (0.14, 1.34), (0.225, 1.5)) + curve((0.225, 1.5), (0.15, 1.58), (0.05, 1.59), 8) + [(0, 1.59)], paint)
    box((0, 0, 1.71), (0.065, 0.06, 0.27), paint, 0.015)
    box((0, 0, 1.73), (0.2, 0.075, 0.065), paint, 0.015)


def picture(name, size, roughness, coat, folds=False):
    """Eine Textur des flachen Bretts, von oben aufgelegt und `size` Felder breit. `folds`: An den Seiten knickt sie um, statt zu verlaufen."""
    result = material("FFFFFF", roughness, coat)
    nodes, links = result.node_tree.nodes, result.node_tree.links
    place, image, spot = nodes.new("ShaderNodeNewGeometry"), nodes.new("ShaderNodeTexImage"), nodes.new("ShaderNodeVectorMath")
    image.image = bpy.data.images.load(str(STYLE_SOURCE / f"{name}.imageset/{name}.jpg"))
    image.extension = "EXTEND"
    point = place.outputs["Position"]
    if folds:
        # Je tiefer der Punkt, desto weiter innen liegt seine Stelle im Bild.
        split, depth, fold = nodes.new("ShaderNodeSeparateXYZ"), nodes.new("ShaderNodeMath"), nodes.new("ShaderNodeVectorMath")
        depth.operation, depth.inputs[1].default_value, depth.inputs[2].default_value = "MULTIPLY_ADD", 2 / size, 1
        fold.operation = "SCALE"
        links.new(point, split.inputs[0])
        links.new(split.outputs["Z"], depth.inputs[0])
        links.new(point, fold.inputs[0])
        links.new(depth.outputs[0], fold.inputs["Scale"])
        point = fold.outputs[0]
    spot.operation = "MULTIPLY_ADD"
    spot.inputs[1].default_value, spot.inputs[2].default_value = (1 / size, 1 / size, 0), (0.5, 0.5, 0)
    links.new(point, spot.inputs[0])
    links.new(spot.outputs[0], image.inputs["Vector"])
    links.new(image.outputs["Color"], nodes["Principled BSDF"].inputs["Base Color"])
    return result


def board(style=None):
    frame = box((0, 0, -0.21), (9, 9, 0.44), picture(f"frame-{style}", 9, 0.5, 0.15, folds=True) if style else WOOD, 0.08)
    corners = frame.modifiers.new("corners", "BEVEL")
    corners.width, corners.segments, corners.limit_method = 0.5, 10, "WEIGHT"
    frame.modifiers.move(1, 0)
    weights = frame.data.attributes.new("bevel_weight_edge", "FLOAT", "EDGE")
    for index, edge in enumerate(frame.data.edges):
        a, b = (frame.data.vertices[v].co for v in edge.vertices)
        weights.data[index].value = 1 if abs(a.z - b.z) > 0.1 else 0
    if style:
        # Weiß sitzt vorn, im Bild also unten.
        mesh([(-4, -4, 0.012), (4, -4, 0.012), (4, 4, 0.012), (-4, 4, 0.012)], [(0, 1, 2, 3)], picture(f"board-{style}", 8, 0.6, 0), smooth=False)
        return
    for x in range(-4, 4):
        for y in range(-4, 4):
            mesh([(x, y, 0.012), (x + 1, y, 0.012), (x + 1, y + 1, 0.012), (x, y + 1, 0.012)], [(0, 1, 2, 3)], LIGHT if (x + y) % 2 else DARK, smooth=False)


# Aufnahme

def direction(turn, tilt):
    return Vector((math.sin(turn) * math.cos(tilt), -math.cos(turn) * math.cos(tilt), math.sin(tilt)))


def aim(thing, toward):
    thing.rotation_euler = (-toward).to_track_quat("-Z", "Y").to_euler()


def light_up():
    scene.world = bpy.data.worlds.new("w")
    scene.world.use_nodes = True
    sky = scene.world.node_tree.nodes["Background"].inputs
    # Zusammen so hell, dass die Felder die Farben aus `Theme` behalten.
    sky[0].default_value, sky[1].default_value = (1, 1, 1, 1), 0.5
    for turn, tilt, energy, softness in ((-125, 50, 1.9, 22), (60, 35, 0.3, 60)):
        data = bpy.data.lights.new("s", "SUN")
        data.energy, data.angle = energy, math.radians(softness)
        sun = bpy.data.objects.new("s", data)
        scene.collection.objects.link(sun)
        aim(sun, direction(TURN + math.radians(turn), math.radians(tilt)))


def shoot(name, width, height, lift=0.0):
    data = bpy.data.cameras.new("c")
    data.type, data.ortho_scale = "ORTHO", width
    camera = scene.camera = bpy.data.objects.new("c", data)
    scene.collection.objects.link(camera)
    up = Vector((-math.sin(TURN) * math.sin(TILT), math.cos(TURN) * math.sin(TILT), math.cos(TILT)))
    camera.location = up * lift + direction(TURN, TILT) * 40
    aim(camera, direction(TURN, TILT))
    folder = TARGET / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    render = scene.render
    render.engine, render.film_transparent = "CYCLES", True
    render.resolution_x, render.resolution_y = round(width * PIXELS), round(height * PIXELS)
    render.image_settings.color_mode = "RGBA"
    render.filepath = str(folder / f"{name}.png")
    scene.cycles.samples, scene.cycles.use_denoising = 96, True
    scene.view_settings.view_transform = "Standard"
    bpy.ops.render.render(write_still=True)
    write(folder, {"images": [{"filename": f"{name}.png", "idiom": "universal", "scale": "3x"}]})
    for thing in list(scene.collection.objects):
        if thing.type != "LIGHT":
            bpy.data.objects.remove(thing, do_unlink=True)
    return folder / f"{name}.png"


def shoot_styles():
    light_up()
    for style in ("walnut", "slate", "bog-oak"):
        board(style)
        folder = shoot(f"table-board-{style}", *BOARD).parent
        # Die Maserung lässt sich verlustfrei kaum verkleinern, in der App wären es sonst mehrere Megabyte.
        write(folder, {"images": [{"filename": f"table-board-{style}.png", "idiom": "universal", "scale": "3x"}], "properties": {"compression-type": "lossy"}})


def write(folder, content):
    (folder / "Contents.json").write_text(json.dumps(content | {"info": {"author": "xcode", "version": 1}}, indent=2) + "\n")


def trim_shadow(path):
    """Der Schattenfänger nimmt auch weit neben der Figur noch etwas Licht weg, das ergäbe einen sichtbaren Rand."""
    pixels = np.array(Image.open(path))
    alpha = pixels[..., 3].astype(float)
    is_shadow = pixels[..., :3].max(-1) < 6
    pixels[..., 3] = np.where(is_shadow, np.clip((alpha - 26) / (255 - 26) * 255, 0, 255), alpha).round()
    pixels[pixels[..., 3] == 0] = 0
    Image.fromarray(pixels).save(path, optimize=True)


PIECES = (("P", pawn), ("N", knight), ("B", bishop), ("R", rook), ("Q", queen), ("K", king))


def cut_tile(path, name, kind):
    """Der Schatten darf über den Rand laufen, dort schneidet ihn die Kachel ab."""
    picture = Image.open(path)
    share, middle = TILE_CROPS[kind]
    side = picture.width * share
    left, top = (picture.width - side) / 2, picture.height * middle - side / 2
    folder = TILE_TARGET / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    picture.resize((TILE_PIXELS, TILE_PIXELS), Image.LANCZOS, (left, top, left + side, top + side)).save(folder / f"{name}.png", optimize=True)
    write(folder, {"images": [{"filename": f"{name}.png", "idiom": "universal", "scale": "3x"}]})
    shutil.rmtree(path.parent)


def take_photos():
    light_up()
    TARGET.mkdir(exist_ok=True)
    write(TARGET, {})
    if TILES:
        TILE_TARGET.mkdir(exist_ok=True)
        write(TILE_TARGET, {})
    else:
        board()
        shoot("table-board", *BOARD)
    for side, paint in (("w", WHITE), ("b", BLACK)):
        for kind, make in PIECES:
            make(paint)
            if kind == "N":
                # Schräg zur Kamera, von vorn wäre er nur ein schmaler Strich.
                pivot = bpy.data.objects.new("pivot", None)
                scene.collection.objects.link(pivot)
                for thing in scene.collection.objects:
                    if thing.type in ("MESH", "CURVE"):
                        thing.parent = pivot
                pivot.rotation_euler = (0, 0, TURN + math.radians(-25))
            bpy.ops.mesh.primitive_circle_add(radius=2.5, vertices=64, fill_type="NGON")
            bpy.context.object.is_shadow_catcher = True
            photo = shoot(f"{'photo' if TILES else 'table'}-{side}{kind}", PIECE, PIECE, lift=0.5)
            trim_shadow(photo)
            if TILES:
                cut_tile(photo, f"tile-{side}{kind}", kind)


def join(name, things):
    """Fasst Teile zu einem Netz zusammen und rechnet Kerben und Rundungen fest ein."""
    bpy.ops.object.select_all(action="DESELECT")
    for thing in things:
        thing.select_set(True)
    bpy.context.view_layer.objects.active = things[0]
    bpy.ops.object.convert(target="MESH")
    if len(things) > 1:
        bpy.ops.object.join()
    result = bpy.context.object
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    result.name = result.data.name = name
    # Die Farben setzt die App, sonst läge jede Figur doppelt vor.
    result.data.materials.clear()
    return result


def bake_wood(frame):
    """Die Maserung entsteht in Blender aus Rauschen, RealityKit braucht sie als Bild."""
    frame.data.materials.append(WOOD)
    bpy.context.view_layer.objects.active = frame
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(island_margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")
    picture = bpy.data.images.new("wood", 1024, 1024)
    node = WOOD.node_tree.nodes.new("ShaderNodeTexImage")
    node.image, WOOD.node_tree.nodes.active = picture, node
    scene.render.engine, scene.cycles.samples = "CYCLES", 4
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, margin=8)
    picture.filepath_raw, picture.file_format = str(MODEL_TARGET / "wood.jpg"), "JPEG"
    picture.save()
    frame.data.materials.clear()


def export_models():
    MODEL_TARGET.mkdir(parents=True, exist_ok=True)
    board()
    things = [thing for thing in scene.collection.objects]
    frame = next(thing for thing in things if thing.data.materials[0] == WOOD)
    fields = {paint: [t for t in things if t.data.materials[0] == paint] for paint in (LIGHT, DARK)}
    join("light", fields[LIGHT])
    join("dark", fields[DARK])
    bake_wood(join("frame", [frame]))
    for name, make in PIECES:
        known = set(scene.collection.objects)
        make(WHITE)
        new = [thing for thing in scene.collection.objects if thing not in known and not thing.hide_render]
        join(name, new)
        for helper in [thing for thing in scene.collection.objects if thing.hide_render]:
            bpy.data.objects.remove(helper, do_unlink=True)
    for thing in scene.collection.objects:
        print(thing.name, len(thing.data.polygons), [round(v, 2) for v in thing.dimensions])
    bpy.ops.wm.usd_export(filepath=str(MODEL_TARGET / "board.usdc"), export_materials=False, export_animation=False, convert_orientation=True,
                          export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y", triangulate_meshes=True, root_prim_path="/board")


if MODELS:
    export_models()
elif STYLES:
    shoot_styles()
else:
    take_photos()
