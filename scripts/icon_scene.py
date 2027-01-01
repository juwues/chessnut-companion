"""Die Szene des App-Icons für `app-icon.py`: zwei Springer auf einem Brett, das selbst das Icon ist. Braucht `bpy`.

Material, Licht und Drehbank kommen aus `table-board.py`, damit Icon und App zusammenpassen. Der Springer ist ein eigener:
kantiger geschnitzt als der auf dem Brett, denn große Flächen und stumpfe Ohren erkennt man auch in 29 Punkt.
Maße in Hundertsteln des 1024er-Bildes: Das Icon ist 10,24 breit, sein Mittelpunkt ist der Nullpunkt.
"""
import math
import pathlib
from dataclasses import dataclass, field

import bpy
import numpy as np
from mathutils import Matrix
from scipy.ndimage import gaussian_filter
from shapely.geometry import Polygon, box
from skimage.measure import marching_cubes

HERE = pathlib.Path(__file__).resolve().parent
table = {"__file__": str(HERE / "table-board.py"), "__name__": "table"}
exec(compile((HERE / "table-board.py").read_text().split("\nif MODELS:")[0], "table-board.py", "exec"), table)
table["TURN"] = 0  # Das Brett liegt hier gerade zur Kamera.
shape_tools, scene, direction, aim, color = (table[name] for name in ("knight_shape", "scene", "direction", "aim", "color"))

WIDTH = 10.24

# --- Gestaltung: hier ändern ------------------------------------------------------------------------------------------

PALETTES = {
    "hell": dict(ivory="FBF4E4", green="1F5A41", fields=(("2F7353", "28654A"), ("F5ECD8", "EBDFC6")), wood=("482A18", "8F5F3B"), sky=0.52, sun=2.0),
    "dark": dict(ivory="FBF4E4", green="1A4A37", fields=(("1F5A43", "184B37"), ("EADFC7", "DACCAF")), wood=("2A190F", "60402A"), sky=0.4, sun=2.2),
}


@dataclass(frozen=True)
class Design:
    """Für eine Variante nur nennen, was anders ist."""
    tilt: float = 27  # Blick auf das Brett in Grad, 90 wäre genau von oben
    squares: int = 6  # mit 4 stünden die Ohren genau auf einer Feldlinie
    edge: float = 0.78  # sichtbare Höhe des Bretts unten
    margins: tuple = (0.62, 0.62, 0.64)  # Rahmen seitlich, oben, unten
    corner: float = 1.5
    size: float = 5.35  # Breite eines Felds, zu dem die Figur passen würde
    apart: float = 2.08  # Abstand der Figuren von der Mitte
    foot: float = -2.6
    turns: tuple = (-8, 189)
    palettes: dict = field(default_factory=dict)  # etwa {"hell": {"green": "…"}}


# --- Springer ---------------------------------------------------------------------------------------------------------

# Umriss von der Seite als (x, Höhe), ein Feld ist eine Einheit breit, das Maul zeigt nach +x. Der Nacken ist rund, der Rest hat Ecken.
NECK = [(-.215, .2), (-.25, .36), (-.262, .52), (-.252, .68), (-.215, .83), (-.155, .955), (-.105, 1.02)]
HEAD = [(-.108, 1.15), (-.045, 1.178), (.03, 1.05),  # Ohr
        (.095, 1), (.3, .765), (.34, .675), (.336, .598), (.3, .553), (.225, .55),  # Stirn, Nasenrücken, Maul
        (.185, .6), (.115, .572), (.045, .592),  # Ganasche, Kehle
        (.062, .515), (.125, .42), (.2, .31), (.214, .2)]  # Brust
JAW = [(-.03, 1.2), (.2, 1.1), (.5, .7), (.4, .5), (.2, .5), (.115, .56), (.04, .585), (-.05, .66), (-.085, .78), (-.075, .95)]


def through(points, steps=10):
    """Kurve durch alle Punkte (Catmull-Rom)."""
    p = np.array(points)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    return [0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t**2 + (3 * b - a - 3 * c + d) * t**3)
            for a, b, c, d in zip(p, p[1:], p[2:], p[3:]) for t in np.arange(steps) / steps] + [p[-2]]


def knight(step=0.005):
    """Punkte und Flächen, `step` ist die Feinheit."""
    rise, join, carve, to_path = (getattr(shape_tools, name) for name in ("rise", "join", "carve", "to_path"))

    def ring(polygon):
        return np.array(polygon.exterior.coords)[:-1]

    def deep(values):
        return values[:, :, None]

    def line(*points):
        return deep(to_path(np.array(points), flat_x, flat_z)[0])

    def plane(x, z, angle, value, slope):
        return value + slope * ((flat_x - x) * math.cos(math.radians(angle)) + (flat_z - z) * math.sin(math.radians(angle)))

    x, z, y = np.arange(-0.3613, 0.44, step), np.arange(0.1617, 1.24, step), np.arange(0, 0.27, step)
    flat_x, flat_z = np.meshgrid(x, z, indexing="ij")
    outline = Polygon(through(NECK) + HEAD).buffer(-0.016).buffer(0.032, quad_segs=8).buffer(-0.016, quad_segs=8)
    edge = shape_tools.to_outline(ring(outline), flat_x, flat_z)
    # Halbe Dicke aus ebenen Flächen, wie mit dem Messer geschnitten. Der Kopf steht als Block vor dem Hals.
    neck = np.minimum(np.minimum(0.205, plane(0, 0.25, 90, 0.205, -0.135)), plane(0, 0.62, 90, 0.142, -0.13))
    head = np.minimum(np.minimum(plane(0.03, 0.78, -52, 0.15, -0.06), plane(0.15, 0.77, -50, 0.138, -0.27)), plane(0.02, 0.93, 45, 0.14, -0.36))
    in_head = 1 - rise(shape_tools.to_outline(ring(Polygon(JAW).buffer(-0.03).buffer(0.03)), flat_x, flat_z), -0.014, 0.02)
    thickness = neck * (1 - in_head) + np.maximum(head, 0.058) * in_head
    thickness = np.where(flat_z > 1.03, np.minimum(thickness, 0.1), thickness)
    # Mähne: ein abgesetztes Band am Nacken mit wenigen breiten Kerben.
    to_neck, along = to_path(np.array(through(NECK)), flat_x, flat_z)
    mane = (1 - rise(to_neck, 0.098, 0.11)) * rise(flat_z, 0.235, 0.25) * (1 - rise(flat_z, 1, 1.02))
    notch = np.clip(1 - np.abs(((along + to_neck) / 0.118 + 0.1) % 1 - 0.5) / 0.12, 0, 1)
    thickness = thickness + mane * (0.017 - 0.027 * notch)

    X, Z, Y = deep(flat_x), deep(flat_z), y[None, None, :]
    across, side = deep(edge + mane * notch * 0.006), deep(thickness)
    bevel = deep(np.where(flat_z > 1.04, 0.02, np.where(in_head > 0.5, 0.036, 0.05)))
    shape = np.maximum(np.maximum(across, Y - side), (across + Y - side) / math.sqrt(2) + bevel * 0.72)
    shape = join(shape, np.maximum(np.hypot(X, Y) - 0.232, Z - 0.235), 0.03)
    shape = carve(shape, np.maximum(Y - 0.016 - 0.3 * np.clip(Z - 1.045, 0, 1), 1.045 - Z), 0.008)  # Spalt zwischen den Ohren
    shape = carve(shape, np.maximum(line((.046, .868), (.096, .848)) - 0.015, side - 0.02 - Y), 0.007)  # Auge
    eye = np.sqrt(((X - 0.072) / 0.027) ** 2 + ((Z - 0.858) / 0.0125) ** 2 + ((Y - side + 0.017) / 0.0155) ** 2) - 1
    shape = join(shape, eye * 0.014, 0.003)
    shape = carve(shape, np.maximum(line((.292, .675), (.31, .652)) - 0.0125, side - 0.03 - Y), 0.008)  # Nüster
    shape = carve(shape, np.maximum(line((.225, .59), (.37, .618)) - 0.0075, side - 0.03 - Y), 0.006)  # Maul
    shape = np.maximum(shape, 0.2 - Z)
    # Beide Seiten sind gleich. Der Weichzeichner bricht die Kanten, ohne die Flächen zu verlieren.
    whole = gaussian_filter(np.concatenate([shape[:, :, :0:-1], shape], 2), 0.0048 / step)
    points, faces, _, _ = marching_cubes(whole, 0, spacing=(step,) * 3)
    points += (x[0], z[0], -y[-1])
    return points[:, (0, 2, 1)].tolist(), faces[:, ::-1].tolist()


# --- Material ---------------------------------------------------------------------------------------------------------

def ceramic(hex, roughness, coat, **more):
    result = table["material"](hex, roughness, coat)
    inputs = result.node_tree.nodes["Principled BSDF"].inputs
    for name, value in ({"Coat Roughness": 0.16} | more).items():
        inputs[name].default_value = value
    return result


def field_paint(hex):
    """Matter als die Figuren, sonst legt sich der Himmel grau darüber."""
    return ceramic(hex, 0.55, 0.08, **{"Specular IOR Level": 0.3})


def wood(dark, light):
    """Ein Rahmen aus einem Stück: Die Maserung läuft ringsum mit, ohne Fugen."""
    result = ceramic("000000", 0.4, 0.12, **{"Coat Roughness": 0.25, "Specular IOR Level": 0.35})
    nodes, links = result.node_tree.nodes, result.node_tree.links

    def calculate(operation, a, b=0.0):
        node = nodes.new("ShaderNodeMath")
        node.operation = operation
        for slot, value in zip(node.inputs, (a, b)):
            if isinstance(value, (int, float)):
                slot.default_value = value
            else:
                links.new(value, slot)
        return node.outputs[0]

    def noise(length, width, detail):
        """`length` und `width`: wie dicht sie längs und quer zum Rahmen wechselt."""
        place, grain = nodes.new("ShaderNodeCombineXYZ"), nodes.new("ShaderNodeTexNoise")
        across = calculate("MULTIPLY", calculate("ADD", ring, calculate("MULTIPLY", z, -0.8)), width)
        for slot, value in zip(place.inputs, (calculate("MULTIPLY", calculate("DIVIDE", x, ring), length), calculate("MULTIPLY", calculate("DIVIDE", y, ring), length), across)):
            links.new(value, slot)
        grain.inputs["Scale"].default_value, grain.inputs["Detail"].default_value = 1, detail
        links.new(place.outputs[0], grain.inputs["Vector"])
        return grain.outputs["Fac"]

    place, split = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeSeparateXYZ")
    links.new(place.outputs["Object"], split.inputs[0])
    x, y, z = split.outputs
    ring = calculate("POWER", calculate("ADD", *(calculate("POWER", calculate("ABSOLUTE", v), 5) for v in (x, y))), 0.2)
    grain = calculate("ADD", calculate("MULTIPLY", noise(1.3, 8, 4), 0.58), calculate("MULTIPLY", noise(9, 60, 4), 0.42))
    ramp = nodes.new("ShaderNodeValToRGB")
    for stop, position, hex in zip(ramp.color_ramp.elements, (0.33, 0.67), (dark, light)):
        stop.position, stop.color = position, color(hex)
    links.new(grain, ramp.inputs[0])
    links.new(ramp.outputs[0], nodes["Principled BSDF"].inputs["Base Color"])
    return result


# --- Szene ------------------------------------------------------------------------------------------------------------

def squircle(width, height, steps=400):
    def bend(value):
        return math.copysign(abs(value) ** 0.4, value)
    angles = [2 * math.pi * k / steps for k in range(steps)]
    return Polygon([(width / 2 * bend(math.cos(a)), height / 2 * bend(math.sin(a))) for a in angles])


def slab(shape, top, depth, bevel, paint, stretch, scale=1.0, middle=0.0):
    """Platte mit gerundeter Oberkante. `stretch` gleicht die Verkürzung durch den schrägen Blick aus."""
    data = bpy.data.curves.new("slab", "CURVE")
    data.dimensions, data.fill_mode = "2D", "BOTH"
    # Viele Punkte je Kante: Sonst zieht die Fase die Ecken ein, und gerade Feldlinien wirken gebogen.
    ring = list(shape.segmentize(0.06).exterior.coords)[:-1]
    line = data.splines.new("POLY")
    line.points.add(len(ring) - 1)
    for point, (x, y) in zip(line.points, ring):
        point.co = (x * scale, y * scale, 0, 1)
    line.use_cyclic_u = True
    data.extrude, data.bevel_depth, data.bevel_resolution, data.offset = depth / 2 - bevel, bevel, 6, -bevel
    data.materials.append(paint)
    result = bpy.data.objects.new("slab", data)
    scene.collection.objects.link(result)
    result.scale, result.location = (1 / scale, stretch / scale, 1), (0, middle * stretch, top - depth / 2)


def board(design, colors):
    """Das Brett füllt das Icon: oben, links und rechts bis zum Rand, unten bleibt seine Kante zu sehen."""
    tilt = math.radians(design.tilt)
    stretch, bleed, n = 1 / math.sin(tilt), 0.06, design.squares
    bottom, top = -WIDTH / 2 + design.edge, WIDTH / 2 + bleed
    slab(squircle(WIDTH + 2 * bleed, top - bottom), 0, max(4, (design.edge + 0.6) / math.cos(tilt)), 0.2, wood(*colors["wood"]),
         stretch, 0.89, (bottom + top) / 2)
    side, above, below = design.margins
    left, low, high = -WIDTH / 2 + side, bottom + below, WIDTH / 2 - above
    dx, dy = (WIDTH - 2 * side) / n, (high - low) / n
    inside = box(left + design.corner, low + design.corner, -left - design.corner, high - design.corner).buffer(design.corner, quad_segs=40)
    paints = {hex: field_paint(hex) for half in colors["fields"] for hex in half}
    for column in range(n):
        for row in range(n):
            tile = box(left + column * dx, low + row * dy, left + (column + 1) * dx, low + (row + 1) * dy).intersection(inside)
            slab(tile, 0.03, 0.5, 0.03, paints[colors["fields"][column >= n / 2][(column + row) % 2]], stretch)
    return stretch


def place_knight(form, paint, x, y, size, turn):
    known = set(scene.collection.objects)
    table["lathe"](table["foot"](0.34) + [(0.26, 0.2), (0.24, 0.235), (0, 0.24)], paint, steps=220)
    table["mesh"](*form, paint)
    holder = bpy.data.objects.new("knight", None)
    for part in set(scene.collection.objects) - known:
        part.parent = holder
    scene.collection.objects.link(holder)
    holder.matrix_world = Matrix.Translation((x, y, 0.034)) @ Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Scale(size, 4)


def light_up(colors):
    table["light_up"]()
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = colors["sky"]
    sun = next(thing for thing in scene.collection.objects if thing.type == "LIGHT")
    sun.data.energy, sun.data.angle, sun.data.color = colors["sun"], math.radians(10), (1, 0.955, 0.875)
    aim(sun, direction(math.radians(-50), math.radians(47)))
    # Ein schwacher warmer Schein von vorn, sonst wird Elfenbein im Schatten grau.
    data = bpy.data.lights.new("front", "SUN")
    data.energy, data.angle, data.color = 0.35, math.radians(40), (1, 0.93, 0.82)
    front = bpy.data.objects.new("front", data)
    scene.collection.objects.link(front)
    aim(front, direction(math.radians(-18), math.radians(12)))


def render(design, appearance, target, pixels, samples):
    for thing in list(scene.collection.objects):
        bpy.data.objects.remove(thing, do_unlink=True)
    colors = PALETTES[appearance] | design.palettes.get(appearance, {})
    light_up(colors)
    stretch, form = board(design, colors), knight()
    for side, paint, turn in ((-1, ceramic(colors["ivory"], 0.32, 0.5, **{"Subsurface Weight": 0.25, "Subsurface Radius": (0.5, 0.32, 0.2), "Subsurface Scale": 0.35}), design.turns[0]),
                              (1, ceramic(colors["green"], 0.28, 0.5), design.turns[1])):
        place_knight(form, paint, side * design.apart, design.foot * stretch, design.size, turn)
    data = bpy.data.cameras.new("camera")
    data.type, data.ortho_scale = "ORTHO", WIDTH
    camera = scene.camera = bpy.data.objects.new("camera", data)
    scene.collection.objects.link(camera)
    toward = direction(0, math.radians(design.tilt))
    camera.location = toward * 60
    aim(camera, toward)
    output = scene.render
    output.engine, output.film_transparent, output.filepath = "CYCLES", True, str(target)
    output.resolution_x = output.resolution_y = pixels
    output.image_settings.color_mode = "RGBA"
    scene.cycles.samples, scene.cycles.use_denoising = samples, True
    scene.view_settings.view_transform = "Standard"
    bpy.ops.render.render(write_still=True)
