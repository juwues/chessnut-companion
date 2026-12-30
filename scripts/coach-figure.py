#!/usr/bin/env python3
"""Rendert Jess, den Coach, als bewegte 3D-Figur für `CoachFigure`.

Aufruf: pip install bpy numpy pillow pillow-heif scikit-image && scripts/coach-figure.py
Rund 10 Minuten auf vier Kernen. Mit `--preview bild.png` entstehen nur die vier Mienen und das Blinzeln nebeneinander, zum Ansehen,
mit `--film concerned` nur dieser eine Film.

Jede Miene ist eine Haltung (`Pose`) desselben Modells. Alle Filme beginnen beim selben Bild mit geschlossenen Augen: So führt der
Weg von jeder Miene in jede andere über ein Blinzeln, und vier Filme genügen für zwölf Übergänge. Ein fünfter lässt den Blick wandern.
"""
import math
import multiprocessing
import pathlib
import sys
import tempfile
from dataclasses import dataclass, fields, replace

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

TARGET = pathlib.Path(__file__).parent.parent / "App/Jess"
WIDTH, HEIGHT = 288, 346  # Der Kreis ist so breit wie das Bild, darüber ist Platz für die Ohren. Steht auch in `CoachFilm`.
FRAMES = {"calm": 14, "thinking": 14, "pleased": 14, "concerned": 14, "glance": 9}  # 30 Bilder je Sekunde
STEP = 0.012  # Feinheit des Netzes, der Kopf ist rund eine Einheit groß


@dataclass(frozen=True)
class Pose:
    """Haltung und Miene. Winkel in Grad, Längen in Einheiten des Modells."""
    pitch: float = 0  # Kopf heben
    roll: float = 0  # Kopf neigen
    ear: float = 0  # Ohren anlegen
    ear_out: float = 0
    ear_far: float = 0  # Um so viel steht das hintere Ohr weiter ab als das vordere
    upper: float = 0.42  # Lider, 0 offen, 1 bis zur Mitte
    lower: float = 0
    cheek: float = 0  # Unterlid wölbt sich nach oben, wie beim Lachen
    lid_roll: float = 0  # Lider fallen nach außen ab
    gaze_x: float = -12  # Mit -12 sieht Jess fast aus dem Bild heraus
    gaze_y: float = 2
    brow: float = 0
    brow_tilt: float = 0
    smile: float = 0.55
    open: float = 0
    mouth_width: float = 0.27
    mouth_x: float = 0

    def toward(self, other, amount):
        return Pose(*(a + (b - a) * amount for a, b in ((getattr(self, f.name), getattr(other, f.name)) for f in fields(self))))


MOODS = {
    "calm": Pose(),
    "thinking": Pose(gaze_x=10, gaze_y=24, roll=-6, pitch=4, brow=0.05, brow_tilt=-0.5, smile=0.1, mouth_width=0.13, mouth_x=0.07,
                     ear=4, upper=0.30),
    "pleased": Pose(cheek=1, lower=0.80, upper=0.25, open=0.085, smile=0.8, mouth_width=0.29, pitch=6, ear=-6, brow=0.07),
    "concerned": Pose(brow_tilt=1.0, brow=0.03, smile=-0.8, mouth_width=0.19, pitch=-5, ear=-10, ear_out=44, ear_far=-20, gaze_x=-13, gaze_y=7,
                      upper=0.34, lower=0.1, lid_roll=17),
}
CLOSED = Pose(upper=1.13, lower=0.87, gaze_x=-8, gaze_y=0, smile=0.4, mouth_width=0.23, brow=-0.03, pitch=-2)
GLANCE = replace(MOODS["thinking"], gaze_x=-24, gaze_y=20, roll=-3)


def spring(t):
    """Feder mit leichtem Überschwingen, t von 0 bis 1."""
    return 1 - math.exp(-6.2 * t) * (math.cos(7.2 * t) + 6.2 / 7.2 * math.sin(7.2 * t)) if t < 1 else 1


def pose(film, frame):
    t = frame / (FRAMES[film] - 1)
    if film == "glance":
        return MOODS["thinking"].toward(GLANCE, t * t * (3 - 2 * t))
    mood = MOODS[film]
    result = CLOSED.toward(mood, spring(t))
    # Die Augen gehen schneller auf, als der Kopf in seine Haltung findet, und schwingen nicht über.
    lids = 1 - (1 - min(t / 0.42, 1)) ** 2
    return replace(result, **{name: getattr(CLOSED.toward(mood, lids), name) for name in ("upper", "lower", "cheek", "lid_roll")},
                   open=max(result.open, 0))


# Form: Abstandsfelder, weich miteinander verschmolzen. Quer x, nach vorn y, nach oben z.

EYE, EYE_RADIUS = np.array([0.215, 0.33, 0.17], np.float32), 0.205
NECK = np.array([0, -0.12, -0.45], np.float32)


def vec(*values):
    return np.array(values, np.float32)


def merge(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k / 4


def cut(a, b, k):
    return -merge(-a, -b, k)


def ellipsoid(p, center, radii):
    q, r = p - vec(*center), vec(*radii)
    outer = np.linalg.norm(q / r, axis=-1)
    return outer * (outer - 1) / np.maximum(np.linalg.norm(q / (r * r), axis=-1), 1e-6)


def cone(p, a, b, start, end):
    a, b = vec(*a), vec(*b)
    t = np.clip(((p - a) @ (b - a)) / ((b - a) @ (b - a)), 0, 1)
    return np.linalg.norm(p - a - t[..., None] * (b - a), axis=-1) - (start + (end - start) * t)


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mirrored(p):
    return np.concatenate([np.abs(p[..., :1]), p[..., 1:]], -1)


def turn(pitch, side, yaw):
    from mathutils import Euler
    return np.array(Euler((math.radians(pitch), math.radians(side), math.radians(yaw)), "XYZ").to_matrix(), np.float32)


def unbent(p, pose):
    """Dreht die Punkte in die gerade Haltung zurück. Der Fuß steht fest, dazwischen gibt der Hals nach."""
    share = smooth(p[..., 2], -1.0, -0.35)[..., None]
    return p * (1 - share) + ((p - NECK) @ turn(pose.pitch, pose.roll, 0) + NECK) * share


def skull(p):
    s = mirrored(p)
    d = ellipsoid(p, (0, 0, 0.08), (0.47, 0.48, 0.46))
    d = merge(d, cone(p, (0, 0.2, -0.09), (0, 0.56, -0.25), 0.37, 0.31), 0.22)  # Maul
    d = merge(d, ellipsoid(s, (0.13, 0.63, -0.24), (0.215, 0.2, 0.22)), 0.16)  # Nase
    d = merge(d, ellipsoid(s, (0.25, 0.1, -0.18), (0.28, 0.32, 0.33)), 0.2)  # Wangen
    return merge(d, cone(p, (0, -0.14, -0.1), (0, -0.22, -0.8), 0.38, 0.375), 0.22)  # Hals


def foot(p):
    """Gedrechselter Ring und Fuß wie bei einer Schachfigur."""
    radius = np.hypot(p[..., 0], p[..., 1] + 0.24)
    ring = np.hypot(np.maximum(radius - 0.41, 0), p[..., 2] + 0.8) - 0.07
    return merge(ring, np.maximum(radius - 0.4 - 0.45 * smooth(-p[..., 2], 0.88, 1.45), p[..., 2] + 0.84), 0.03)


def mouth(p, pose):
    """Schlitz entlang einer Linie um das Maul, offen wird daraus ein Lachen."""
    x, z, width = p[..., 0] - pose.mouth_x, p[..., 2], pose.mouth_width
    share = np.clip(np.abs(x) / width, 0, 1)
    line, slit = -0.4 + 1.9 * pose.smile * x * x, 0.017 * np.sqrt(np.maximum(1 - share ** 4, 0))
    slope = np.sqrt(1 + (3.8 * pose.smile * x) ** 2)
    d = cut((z - line - slit) / slope, (line - slit - pose.open * (1 - share ** 2) - z) / slope, 0.01)
    return np.maximum(cut(d, np.abs(x) - width, 0.01), 0.35 - p[..., 1])


def ears(p, pose):
    """Tütenform: außen spitz zulaufend, nach vorn ausgehöhlt."""
    near = (mirrored(p) - vec(0.2, -0.06, 0.4)) @ turn(pose.ear, 12 + pose.ear_out, -18)
    far = (mirrored(p) - vec(0.2, -0.06, 0.4)) @ turn(pose.ear, 12 + pose.ear_out + pose.ear_far, -18)
    q = np.where(p[..., :1] > 0, near, far)
    x, y, z = q[..., 0], q[..., 1], q[..., 2]
    t = np.clip((z + 0.05) / 0.56, 0, 1)
    radius = 0.175 * np.sqrt(np.maximum(1 - t ** 2.2, 0)) * (0.78 + 1.2 * t * (1 - t))
    outer = np.maximum((np.hypot(x, y / 0.72) - radius) * 0.75, -0.12 - z)
    hollow = np.maximum((np.hypot(x, y - 0.1) - np.maximum(radius - 0.05, 0) * 0.95) * 0.75, np.maximum(z - 0.44, 0.03 - z))
    return outer, hollow


def mane(p):
    """Kamm aus Wülsten wie in Holz geschnitzt, davor drei Strähnen in der Stirn."""
    d = np.full(p.shape[:-1], 9, np.float32)
    for i in range(9):
        t = i / 8
        angle, below = math.radians(78 + t * 88), (t - 0.62) / 0.38
        center = (0, -0.52 - 0.16 * below, 0.33 - 0.98 * below) if below > 0 else (0, 0.02 + 0.561 * math.cos(angle), 0.6 * math.sin(angle) - 0.02)
        radius = 0.2 + 0.06 * math.sin(math.pi * min(t * 1.1, 1))
        d = merge(d, ellipsoid(p, center, (0.18, radius, radius)), 0.03)
    for start, end, length, width in ((0, 0.08, 0.24, 0.105), (-0.06, -0.12, 0.18, 0.09), (0.07, 0.2, 0.15, 0.085)):
        points = []
        for u in (k / 6 for k in range(7)):
            reach = length / 0.3
            points.append(((start + (end - start) * u, 0.12 + 0.36 * math.sin(u * 1.5) * reach ** 0.5, 0.6 - 0.24 * u * u * reach),
                           width * (1 - 0.85 * u ** 2.2)))
        for (a, start_width), (b, end_width) in zip(points, points[1:]):
            d = merge(d, cone(p, a, b, start_width, end_width), 0.03)
    return d


# Aufbau in Blender

class Studio:
    # Kamera schräg von vorn: Jess blickt nach rechts, zur Sprechblase.
    TURN, TILT, CENTER, FRAME, DISTANCE = 36, 5, (0, 0.09, -0.02), 1.84, 7

    def __init__(self):
        import bpy
        from mathutils import Matrix, Vector
        self.bpy, self.Matrix, self.Vector = bpy, Matrix, Vector
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.scene, self.things = bpy.context.scene, []
        self.cream = self.material("F3E8D0", 0.42, 0.3, soft=0.12)
        self.green, self.brow = self.material("5F8556", 0.45, 0.25), self.material("3F6239", 0.5, 0.2)
        self.inner_ear, self.throat, self.tongue = self.material("D2A884", 0.6), self.material("4A2520", 0.6), self.material("C9685A", 0.45, 0.3)
        self.eye = self.eye_material()
        self.set_up()

    @staticmethod
    def color(hex):
        parts = [int(hex[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        return tuple(p / 12.92 if p <= 0.04045 else ((p + 0.055) / 1.055) ** 2.4 for p in parts) + (1,)

    def material(self, hex, roughness, coat=0.0, soft=0.0):
        result = self.bpy.data.materials.new("m")
        result.use_nodes = True
        inputs = result.node_tree.nodes["Principled BSDF"].inputs
        for name, value in {"Base Color": self.color(hex), "Roughness": roughness, "Coat Weight": coat, "Coat Roughness": 0.2,
                            "Subsurface Weight": soft, "Subsurface Radius": (0.12, 0.07, 0.04), "Subsurface Scale": 1}.items():
            inputs[name].default_value = value
        return result

    def eye_material(self):
        """Ringe um die Blickrichtung: Weiß, Iris, Pupille."""
        result = self.material("FFFFFF", 0.12, 0.6)
        nodes, links = result.node_tree.nodes, result.node_tree.links
        place, split, ramp = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeSeparateXYZ"), nodes.new("ShaderNodeValToRGB")
        links.new(place.outputs["Object"], split.inputs[0])
        links.new(split.outputs["Y"], ramp.inputs[0])
        links.new(ramp.outputs[0], nodes["Principled BSDF"].inputs["Base Color"])
        stops = ramp.color_ramp.elements
        stops[0].color, stops[1].color = self.color("FFFCF4"), self.color("17120F")
        for position, hex in ((0.775, "FFFCF4"), (0.79, "3B2415"), (0.85, "7A4B26"), (0.895, "6A3F20"), (0.905, "17120F")):
            stops.new(position).color = self.color(hex)
        return result

    def direction(self, turn, tilt):
        a, b = math.radians(turn), math.radians(tilt)
        return self.Vector((math.sin(a) * math.cos(b), math.cos(a) * math.cos(b), math.sin(b)))

    def place(self, data, toward, distance, center=(0, 0, 0)):
        thing = self.bpy.data.objects.new("o", data)
        self.scene.collection.objects.link(thing)
        thing.location = self.Vector(center) + toward * distance
        thing.rotation_euler = (-toward).to_track_quat("-Z", "Y").to_euler()
        return thing

    def set_up(self):
        camera = self.bpy.data.cameras.new("c")
        camera.sensor_fit, camera.angle = "HORIZONTAL", 2 * math.atan(self.FRAME / 2 / self.DISTANCE)
        self.scene.camera = self.place(camera, self.direction(self.TURN, self.TILT), self.DISTANCE, self.CENTER)
        world = self.scene.world = self.bpy.data.worlds.new("w")
        world.use_nodes = True
        sky = world.node_tree.nodes["Background"].inputs
        sky[0].default_value, sky[1].default_value = (1, 0.97, 0.92, 1), 0.45
        # Hauptlicht von rechts oben, Aufhellung von links, zwei Lichter von hinten für die Kanten.
        for turn, tilt, size, power in ((-38, 48, 2.2, 150), (60, 15, 3, 30), (150, 45, 2, 120), (-150, 40, 2, 60)):
            light = self.bpy.data.lights.new("l", "AREA")
            light.energy, light.size, light.color = power, size, (1, 0.95, 0.89)
            self.place(light, self.direction(self.TURN + turn, tilt), 4)
        render = self.scene.render
        render.engine, render.film_transparent, render.filter_size = "CYCLES", True, 1.2
        render.resolution_x, render.resolution_y = WIDTH, HEIGHT
        render.image_settings.color_mode = "RGBA"
        self.scene.view_settings.view_transform = "Standard"
        # Festes Rauschen, sonst flimmert der Film.
        self.scene.cycles.samples, self.scene.cycles.use_denoising, self.scene.cycles.seed = 96, True, 1

    def mesh(self, points, faces, paint, matrix=None):
        data = self.bpy.data.meshes.new("d")
        data.from_pydata(points, [], faces)
        data.polygons.foreach_set("use_smooth", [True] * len(data.polygons))
        data.materials.append(paint)
        thing = self.bpy.data.objects.new("o", data)
        self.scene.collection.objects.link(thing)
        if matrix is not None:
            thing.matrix_world = matrix
        self.things.append(thing)
        return thing

    def surface(self, field, corner, paint, matrix=None, step=STEP):
        from skimage import measure
        points, faces, _, _ = measure.marching_cubes(field, 0, spacing=(step,) * 3)
        return self.mesh((points + np.array(corner)).tolist(), faces[:, ::-1].tolist(), paint, matrix)

    def ball(self, matrix, paint):
        self.bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=48, radius=1)
        thing = self.bpy.context.object
        thing.data.materials.append(paint)
        thing.data.polygons.foreach_set("use_smooth", [True] * len(thing.data.polygons))
        thing.matrix_world = matrix
        self.things.append(thing)

    def lid(self, radius, start, end, bulge, matrix, across=48, along=24):
        """Kugelschale um die Querachse des Auges, 0 Grad ist vorn, 90 oben."""
        points = []
        for i in range(across + 1):
            angle = math.pi * i / across
            edge = end + bulge * (1 - math.sin(angle) ** 1.5)
            for j in range(along + 1):
                a = math.radians(start + (edge - start) * j / along)
                points.append((math.cos(angle) * radius, math.sin(angle) * math.cos(a) * radius, math.sin(angle) * math.sin(a) * radius))
        row = along + 1
        faces = [(i * row + j, i * row + j + 1, (i + 1) * row + j + 1, (i + 1) * row + j) for i in range(across) for j in range(along)]
        thing = self.mesh(points, faces, self.cream, matrix)
        shell = thing.modifiers.new("shell", "SOLIDIFY")
        shell.thickness, shell.offset = 0.03, 1
        rim = thing.modifiers.new("rim", "BEVEL")
        rim.width, rim.segments, rim.angle_limit = 0.012, 4, math.radians(50)

    def lash_line(self, angle, matrix):
        """Dunkle Linie, wo sich die Lider treffen. Ohne sie wirkt das geschlossene Auge wie eine glatte Kugel."""
        a, radius = math.radians(angle), EYE_RADIUS * 1.015 + 0.026
        points = [(math.cos(t) * radius, math.sin(t) * math.cos(a) * radius, math.sin(t) * math.sin(a) * radius)
                  for t in np.linspace(0.12, 0.88, 17) * math.pi]
        low, high = np.min(points, 0) - 0.04, np.max(points, 0) + 0.04
        grid = lattice(low, high, 0.006)
        d = np.min([cone(grid, a, b, 0.013, 0.013) for a, b in zip(points, points[1:])], 0)
        self.surface(d, low, self.throat, matrix, 0.006)

    def eyebrow(self, side, pose, matrix):
        points = []
        for t in np.linspace(-1, 1, 9):
            x, z = 0.2 + 0.125 * t, 0.43 + pose.brow + 0.035 * (1 - t * t) - 0.095 * pose.brow_tilt * t
            # Von außen zur Kopfmitte, bis die Braue aufliegt.
            middle = vec(x * 0.6, -0.05, 0.08)
            inward = middle - vec(x, 0.34, z)
            inward /= np.linalg.norm(inward)
            spot = middle - inward
            for _ in range(60):
                gap = min(float(skull(spot[None])[0]), float(np.linalg.norm(spot - EYE)) - EYE_RADIUS * 1.14)
                if gap < 0.004:
                    break
                spot = spot + inward * gap * 0.8
            spot = spot - inward * 0.012
            points.append(((side * spot[0], spot[1], spot[2]), 0.04 * (1 - 0.45 * t * t)))
        places = np.array([p for p, _ in points])
        low = places.min(0) - 0.08
        grid = lattice(low, places.max(0) + 0.08, 0.008)
        d = np.full(grid.shape[:-1], 9, np.float32)
        for (a, start), (b, end) in zip(points, points[1:]):
            d = merge(d, cone(grid, a, b, start, end), 0.02)
        self.surface(d, low, self.brow, matrix, 0.008)

    def build(self, pose):
        for thing in self.things:
            data = thing.data
            self.bpy.data.objects.remove(thing, do_unlink=True)
            self.bpy.data.meshes.remove(data)
        self.things = []

        low = (-0.95, -1.2, -1.45)
        grid = lattice(low, (0.95, 1.05, 1.12), STEP)
        p = unbent(grid, pose)
        s = mirrored(p)
        plain = skull(p)
        solid = merge(plain, foot(grid), 0.02)
        solid = cut(solid, EYE_RADIUS * 0.98 - np.linalg.norm(s - EYE, axis=-1), 0.05)
        inside = solid + 0.075
        outer, hollow = ears(p, pose)
        solid = cut(merge(solid, outer, 0.09), -hollow, 0.03)
        solid = cut(solid, -ellipsoid(s, (0.135, 0.825, -0.165), (0.04, 0.07, 0.052)), 0.03)
        solid = cut(solid, -np.maximum(mouth(p, pose), -(plain + 0.09)), 0.022)
        self.surface(solid, low, self.cream)
        self.surface(np.maximum(np.maximum(inside, 0.3 - p[..., 1]), p[..., 2] + 0.27), low, self.throat)
        self.surface(mane(p), low, self.green)
        self.surface(np.maximum(outer + 0.012, hollow - 0.006), low, self.inner_ear)

        # Augen, Lider, Brauen und Zunge sind starr und folgen dem Kopf.
        Matrix, Vector = self.Matrix, self.Vector
        head = Matrix.Translation(Vector(NECK)) @ Matrix(turn(pose.pitch, pose.roll, 0).tolist()).to_4x4() @ Matrix.Translation(-Vector(NECK))
        if pose.open > 0.02:
            self.ball(head @ Matrix.Translation((pose.mouth_x, 0.6, -0.44 - pose.open * 0.75)) @ Matrix.Diagonal((0.13, 0.15, 0.05, 1)), self.tongue)
        for side in (1, -1):
            splay = math.radians(-13 * side)
            socket = head @ Matrix.Translation(Vector((side * EYE[0], EYE[1], EYE[2]))) @ Matrix.Rotation(splay, 4, "Z")
            gaze = Matrix.Rotation(math.radians(pose.gaze_x) - 0.75 * splay, 4, "Z") @ Matrix.Rotation(math.radians(pose.gaze_y), 4, "X")
            self.ball(socket @ gaze @ Matrix.Diagonal((EYE_RADIUS, EYE_RADIUS, EYE_RADIUS, 1)), self.eye)
            lids = socket @ Matrix.Rotation(math.radians(side * pose.lid_roll), 4, "Y")
            self.lid(EYE_RADIUS * 1.015, 150, 95 - 95 * pose.upper, 0, lids)
            self.lid(EYE_RADIUS * 1.01, -150, -95 + 95 * pose.lower, -30 * pose.cheek, lids)
            if pose.upper + pose.lower >= 2:
                self.lash_line(95 - 95 * pose.upper, lids)
            self.eyebrow(side, pose, head)

    def photograph(self, pose, path):
        self.build(pose)
        self.scene.render.filepath = str(path)
        self.bpy.ops.render.render(write_still=True)


def lattice(low, high, step):
    axes = [np.arange(a, b + step, step, np.float32) for a, b in zip(low, high)]
    return np.stack(np.meshgrid(*axes, indexing="ij"), -1)


# Bilder

def disc(scale=4):
    result = Image.new("L", (WIDTH * scale, HEIGHT * scale), 0)
    ImageDraw.Draw(result).ellipse((0, (HEIGHT - WIDTH) * scale, WIDTH * scale - 1, HEIGHT * scale - 1), fill=255)
    return result.resize((WIDTH, HEIGHT), Image.LANCZOS)


def shaded(figure):
    """Legt den weichen Schatten der Figur auf den Kreis. Den Kreis selbst zeichnet die App, damit sein Rand in jeder Größe scharf ist."""
    alpha = figure.getchannel("A")
    shadow = Image.new("L", figure.size, 0)
    shadow.paste(alpha, (-round(WIDTH * 0.03), round(WIDTH * 0.035)))
    shadow = np.asarray(shadow.filter(ImageFilter.GaussianBlur(WIDTH * 0.035)), float) * np.asarray(disc(), float) / 255 * 0.34
    under = Image.new("RGBA", figure.size, (0x5A, 0x38, 0x18, 0))
    under.putalpha(Image.fromarray(shadow.round().astype(np.uint8)))
    return Image.alpha_composite(under, figure)


def work(job):
    global studio
    if "studio" not in globals():
        studio = Studio()
    target, path = job
    studio.photograph(target, path)


def render(poses):
    with tempfile.TemporaryDirectory() as folder, multiprocessing.get_context("spawn").Pool(4) as pool:
        paths = [pathlib.Path(folder) / f"{i}.png" for i in range(len(poses))]
        for done, _ in enumerate(pool.imap_unordered(work, zip(poses, paths)), 1):
            print(f"Bild {done} von {len(poses)}", file=sys.stderr, flush=True)
        return [shaded(Image.open(path)) for path in paths]


def side_by_side(pictures):
    result = Image.new("RGBA", (WIDTH * len(pictures), HEIGHT))
    for i, picture in enumerate(pictures):
        result.paste(picture, (i * WIDTH, 0))
    return result


def main():
    if "--preview" in sys.argv:
        side_by_side(render([*MOODS.values(), CLOSED])).save(sys.argv[sys.argv.index("--preview") + 1])
        return
    from pillow_heif import register_heif_opener
    register_heif_opener()
    films = [sys.argv[sys.argv.index("--film") + 1]] if "--film" in sys.argv else list(FRAMES)
    names = [(film, frame) for film in films for frame in range(FRAMES[film])]
    pictures = dict(zip(names, render([pose(*name) for name in names])))
    TARGET.mkdir(exist_ok=True)
    for film in films:
        side_by_side([pictures[film, frame] for frame in range(FRAMES[film])]).save(TARGET / f"jess-{film}.heic", quality=82)


if __name__ == "__main__":
    main()
