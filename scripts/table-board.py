#!/usr/bin/env python3
"""Rendert das Bluetooth-Schachbrett und seine Figuren für `TableBoard`.

Aufruf: pip install bpy numpy pillow scikit-image && scripts/table-board.py [--styles | --falls | --models]
Die Kamera hat keine Perspektive. Dadurch sieht eine Figur auf jedem Feld gleich aus, und zwölf Bilder genügen für jede Stellung.
Winkel und Maßstab stehen auch in `TableBoard`. Aus denselben Aufnahmen sind die Figuren der Kacheln (`PieceTile`) geschnitten.

Mit `--styles` entstehen nur die Bretter des Zusatzpakets, aus den Texturen von `scripts/board-styles.py`.
Mit `--falls` entsteht nur der König, der beim Matt umkippt, in Bildern von `FALL_STEP` zu `FALL_STEP` Grad.
Mit `--models` entstehen stattdessen dieselben Formen als 3D-Modelle für RealityKit (`TableScene`), mit gröberen Rundungen.
"""
import json
import math
import pathlib
import sys

import bpy
import numpy as np
from mathutils import Vector
from PIL import Image

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import knight_shape  # noqa: E402

TURN, TILT = math.radians(32), math.radians(38)
MODELS, STYLES, FALLS = "--models" in sys.argv, "--styles" in sys.argv, "--falls" in sys.argv
PIXELS = 130  # je Feld, reicht bei dreifacher Auflösung für Felder bis 43 pt, also auch auf dem größten iPhone
PHOTO_PIXELS = 170  # für die Figuren, denn auf den Kacheln sind sie größer
BOARD, PIECE = (13, 8.6), 3.6  # Bildgrößen in Feldern
FALL, FALL_STEP, FALL_END = 4.6, 10, 94  # Bildgröße in Feldern, Grad von Bild zu Bild und bis er auf Fuß und Kragen liegt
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
    """Vier Leisten, auf Gehrung gesägt: Die Maserung läuft in jeder der Länge nach."""
    result = material("5C402B", 0.42, 0.3)
    nodes, links = result.node_tree.nodes, result.node_tree.links

    def calculate(operation, a, b=0.0, c=0.0):
        node = nodes.new("ShaderNodeMath")
        node.operation = operation
        for slot, value in zip(node.inputs, (a, b, c)):
            if isinstance(value, (int, float)):
                slot.default_value = value
            else:
                links.new(value, slot)
        return node.outputs[0]

    def noise(length, width, detail):
        """`length` und `width`: wie dicht sie längs und quer zur Leiste wechselt."""
        place, grain = nodes.new("ShaderNodeCombineXYZ"), nodes.new("ShaderNodeTexNoise")
        for slot, value in zip(place.inputs, (calculate("MULTIPLY", lengthwise, length), calculate("MULTIPLY", crosswise, width), calculate("MULTIPLY", split.outputs["Z"], width))):
            links.new(value, slot)
        grain.inputs["Scale"].default_value, grain.inputs["Detail"].default_value = 1, detail
        links.new(place.outputs[0], grain.inputs["Vector"])
        return grain.outputs["Fac"]

    place, split = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeSeparateXYZ")
    links.new(place.outputs["Object"], split.inputs[0])
    x, y = split.outputs["X"], split.outputs["Y"]
    from_side = calculate("SUBTRACT", calculate("ABSOLUTE", x), calculate("ABSOLUTE", y))
    is_side = calculate("GREATER_THAN", from_side, 0)
    lengthwise = calculate("ADD", calculate("MULTIPLY", y, is_side), calculate("MULTIPLY", x, calculate("SUBTRACT", 1, is_side)))
    crosswise = calculate("ADD", calculate("MULTIPLY", x, is_side), calculate("MULTIPLY", y, calculate("SUBTRACT", 1, is_side)))
    # Breite Jahresringe, darin feine Fasern.
    grain = calculate("ADD", calculate("MULTIPLY", noise(0.55, 9, 4), 0.72), calculate("MULTIPLY", noise(2.2, 55, 3), 0.28))
    ramp = nodes.new("ShaderNodeValToRGB")
    for stop, position, hex in zip(ramp.color_ramp.elements, (0.34, 0.66), ("422B1C", "79563B")):
        stop.position, stop.color = position, color(hex)
    links.new(grain, ramp.inputs[0])
    # Dunkle Fugen: an der Gehrung und rings um die Felder.
    edge = calculate("MAXIMUM", calculate("ABSOLUTE", x), calculate("ABSOLUTE", y))
    seam = calculate("MAXIMUM", calculate("MULTIPLY", calculate("LESS_THAN", calculate("ABSOLUTE", from_side), 0.014), 0.45), calculate("MULTIPLY", calculate("LESS_THAN", edge, 4.03), 0.75))
    darken = nodes.new("ShaderNodeMix")
    darken.data_type, darken.blend_type = "RGBA", "MIX"
    links.new(seam, darken.inputs["Factor"])
    links.new(ramp.outputs[0], darken.inputs[6])
    darken.inputs[7].default_value = color("1C120B")
    links.new(darken.outputs[2], nodes["Principled BSDF"].inputs["Base Color"])
    return result


WHITE, BLACK = material("F1EADA", 0.4, 0.3), material("2B2A2B", 0.36, 0.4)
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


def lathe(profile, paint, steps=36 if MODELS else 144):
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
    mesh(*knight_shape.knight(0.016 if MODELS else 0.005), paint)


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
    # Kreuz mit Armen, die nach außen breiter werden.
    outline = [(-.045, 1.57), (.045, 1.57), (.026, 1.7), (.1, 1.678), (.1, 1.782), (.026, 1.758), (.052, 1.845), (-.052, 1.845), (-.026, 1.758), (-.1, 1.782), (-.1, 1.678), (-.026, 1.7)]
    count, half = len(outline), 0.035
    faces = [tuple(range(count)), tuple(range(2 * count - 1, count - 1, -1))] + [((i + 1) % count, i, count + i, count + (i + 1) % count) for i in range(count)]
    cross = mesh([(x, y, z) for y in (-half, half) for x, z in outline], faces, paint)
    edges = cross.modifiers.new("bevel", "BEVEL")
    edges.width, edges.segments = 0.012, 3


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

SKY = (0.2, 0.42, 1.55)  # Helligkeit gegenüber dem Fenster, dazwischen und darin

def direction(turn, tilt):
    return Vector((math.sin(turn) * math.cos(tilt), -math.cos(turn) * math.cos(tilt), math.sin(tilt)))


def aim(thing, toward):
    thing.rotation_euler = (-toward).to_track_quat("-Z", "Y").to_euler()


def light_up():
    scene.world = bpy.data.worlds.new("w")
    scene.world.use_nodes = True
    nodes, links = scene.world.node_tree.nodes, scene.world.node_tree.links
    sky = nodes["Background"].inputs
    # Zusammen so hell, dass die Felder die Farben aus `Theme` behalten.
    sky[1].default_value = 0.5
    # Ein weiches Fenster links oben, gegenüber dunkler: Das gibt den Figuren Rundung und einen ruhigen Schimmer statt Glanz.
    place, toward, ramp = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeVectorMath"), nodes.new("ShaderNodeValToRGB")
    toward.operation, toward.inputs[1].default_value = "DOT_PRODUCT", direction(TURN + math.radians(-95), math.radians(48))
    ramp.color_ramp.elements.new(0.5)
    for stop, position, light in zip(ramp.color_ramp.elements, (0, 0.55, 0.93), SKY):
        stop.position, stop.color = position, (light, light, light, 1)
    spread = nodes.new("ShaderNodeMapRange")
    spread.inputs["From Min"].default_value = -1
    links.new(place.outputs["Generated"], toward.inputs[0])
    links.new(toward.outputs["Value"], spread.inputs["Value"])
    links.new(spread.outputs["Result"], ramp.inputs[0])
    links.new(ramp.outputs[0], sky[0])
    for turn, tilt, energy, softness in ((-125, 50, 1.9, 22), (60, 35, 0.3, 60)):
        data = bpy.data.lights.new("s", "SUN")
        data.energy, data.angle = energy, math.radians(softness)
        sun = bpy.data.objects.new("s", data)
        scene.collection.objects.link(sun)
        aim(sun, direction(TURN + math.radians(turn), math.radians(tilt)))


def shoot(name, width, height, lift=0.0, pixels=PIXELS):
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
    render.resolution_x, render.resolution_y = round(width * pixels), round(height * pixels)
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


def cut_tile(photo, name, kind):
    """Der Schatten darf über den Rand laufen, dort schneidet ihn die Kachel ab."""
    share, middle = TILE_CROPS[kind]
    side = photo.width * share
    left, top = (photo.width - side) / 2, photo.height * middle - side / 2
    folder = TILE_TARGET / f"{name}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    photo.resize((TILE_PIXELS, TILE_PIXELS), Image.LANCZOS, (left, top, left + side, top + side)).save(folder / f"{name}.png", optimize=True)
    write(folder, {"images": [{"filename": f"{name}.png", "idiom": "universal", "scale": "3x"}]})


def take_photos():
    light_up()
    TARGET.mkdir(exist_ok=True)
    write(TARGET, {})
    TILE_TARGET.mkdir(exist_ok=True)
    write(TILE_TARGET, {})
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
            path = shoot(f"table-{side}{kind}", PIECE, PIECE, lift=0.5, pixels=PHOTO_PIXELS)
            trim_shadow(path)
            photo = Image.open(path)
            photo.load()
            cut_tile(photo, f"tile-{side}{kind}", kind)
            photo.resize((round(PIECE * PIXELS),) * 2, Image.LANCZOS).save(path, optimize=True)


def shoot_falls():
    """Er kippt quer zum Blick über den Rand seines Fußes. Nach rechts und nach links, denn gespiegelt läge der Schatten falsch."""
    light_up()
    across = Vector((math.cos(TURN), math.sin(TURN), 0))
    for side, paint in (("w", WHITE), ("b", BLACK)):
        for way, away in (("right", across), ("left", -across)):
            for step, angle in enumerate((*range(FALL_STEP, 90, FALL_STEP), FALL_END), 1):
                king(paint)
                pivot = bpy.data.objects.new("pivot", None)
                scene.collection.objects.link(pivot)
                edge = away * 0.37
                for thing in scene.collection.objects:
                    if thing.type == "MESH":
                        thing.parent = pivot
                        thing.location -= edge
                pivot.rotation_mode = "AXIS_ANGLE"
                axis = Vector((0, 0, 1)).cross(away)
                pivot.rotation_axis_angle = (math.radians(angle), *axis)
                # Der Fuß rutscht dabei zurück, so bleibt er näher an seinem Feld.
                pivot.location = edge - away * 0.55 * (angle / FALL_END)
                bpy.ops.mesh.primitive_circle_add(radius=3, vertices=64, fill_type="NGON")
                bpy.context.object.is_shadow_catcher = True
                name = f"table-{side}K-{way}-{step}"
                path = shoot(name, FALL, FALL)
                trim_shadow(path)
                write(path.parent, {"images": [{"filename": f"{name}.png", "idiom": "universal", "scale": "3x"}], "properties": {"compression-type": "lossy"}})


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
elif FALLS:
    shoot_falls()
else:
    take_photos()
