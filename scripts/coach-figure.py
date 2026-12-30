#!/usr/bin/env python3
"""Rendert Jess, den Coach, als bewegte 3D-Figur für `CoachFigure`.

Aufruf: pip install bpy numpy pillow pillow-heif scikit-image && scripts/coach-figure.py
Rund 15 Minuten auf vier Kernen. Mit `--preview bild.png` entstehen nur die Mienen und das Blinzeln nebeneinander, zum Ansehen,
mit `--film concerned` nur dieser eine Film.

Jede Miene ist eine Haltung (`Pose`) desselben Modells. Alle Filme beginnen beim selben Bild mit geschlossenen Augen: So führt der
Weg von jeder Miene in jede andere über ein Blinzeln, und ein Film je Miene genügt. `glance` lässt beim Überlegen den Blick wandern.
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
FRAMES = {"calm": 14, "thinking": 14, "pleased": 14, "concerned": 14, "surprised": 14, "glance": 9}  # 30 Bilder je Sekunde
STEP = 0.012  # Feinheit des Netzes, der Kopf ist rund eine Einheit groß


@dataclass(frozen=True)
class Pose:
    """Haltung und Miene. Winkel in Grad, Längen in Einheiten des Modells."""
    pitch: float = 0  # Kopf heben
    roll: float = 0  # Kopf neigen
    yaw: float = 0  # Kopf drehen
    ear: float = 0  # Ohren anlegen
    lid: float = 0.098  # Höhe des Oberlids über der Mitte des Auges
    lid_tilt: float = 0
    shut: float = 0  # 0 Auge offen, 1 nur noch ein Bogen
    arc: float = -0.04  # Wölbung dieses Bogens, nach oben lacht er
    eye: float = 0.09
    gaze_x: float = 0
    gaze_y: float = 0
    brow: float = 0.03
    brow_tilt: float = 0.08  # Außen tiefer. Fallen die Brauen innen ab, wirkt Jess böse.
    mouth: float = 0  # Höhe des Mundwinkels vorn
    smile: float = 0.041  # Um so viel steigt der Mund nach hinten an
    open: float = 0  # 1 ist ein rundes O

    def toward(self, other, amount):
        return Pose(*(a + (b - a) * amount for a, b in ((getattr(self, f.name), getattr(other, f.name)) for f in fields(self))))


MOODS = {
    "calm": Pose(),
    "thinking": Pose(pitch=5, roll=-6, ear=4, lid=0.126, gaze_x=0.02, gaze_y=0.03, brow=0.045, brow_tilt=0.176, mouth=0.035, smile=-0.1),
    "pleased": Pose(pitch=6, ear=-6, shut=1, arc=0.076, brow=0.045, brow_tilt=0.064, smile=0.082),
    "concerned": Pose(pitch=-6, ear=-24, lid=0.081, lid_tilt=0.4, brow=0.045, brow_tilt=0.416, mouth=0.055, smile=-0.2),
    "surprised": Pose(pitch=5, ear=8, lid=0.148, eye=0.097, gaze_y=0.012, brow=0.085, brow_tilt=0.096, smile=0, open=1),
}
CLOSED = Pose(pitch=-2, shut=1, brow=0, brow_tilt=0.064, smile=0.027)
GLANCE = replace(MOODS["thinking"], yaw=9, roll=-3, pitch=3, gaze_x=-0.025, gaze_y=0.02)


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
    return replace(result, **{name: getattr(CLOSED.toward(mood, lids), name) for name in ("lid", "lid_tilt", "shut", "arc", "eye")},
                   open=max(result.open, 0))


# Form: Abstandsfelder, mit gefasten Kanten verschnitten. Quer x, nach vorn y, nach oben z. Die Umrisse sind Punkte (y, z) in der
# Seitenansicht: ein Springer aus einem Block, mit wenigen geraden Schnitten.

NECK = np.array([0, -0.12, -0.45], np.float32)
BACK = [(-0.58, -1.5), (-0.58, -0.5), (-0.5, -0.05), (-0.34, 0.32), (-0.12, 0.6), (0.16, 0.6)]
MUZZLE = [(0.7, 0.005), (0.575, -0.42), (0.45, -0.485), (0.1, -0.29)]
MUZZLE_OPEN = [(0.7, 0.015), (0.555, -0.485), (0.43, -0.555), (0.1, -0.3)]
CHEST = [(0, -0.44), (0.38, -0.98), (0.38, -1.5)]
MANE = [(-0.1, 0.745), (-0.2, 0.725), (-0.45, 0.385), (-0.625, -0.02), (-0.71, -0.49), (-0.71, -1.5),
        (-0.35, -1.5), (-0.35, -0.5), (-0.275, -0.07), (-0.15, 0.24), (-0.1, 0.36)]
FRINGE = [(-0.12, 0.555), (-0.12, 0.745), (0.17, 0.745), (0.475, 0.41), (0.395, 0.335), (0.3, 0.425), (0.14, 0.565)]
BROW = [(-0.115, -0.045), (-0.1, 0), (-0.03, 0.03), (0.05, 0.03), (0.11, -0.005), (0.1, -0.035), (0.03, -0.005), (-0.03, -0.008)]
# Breite, Tiefe von und bis, Höhe: Das Ohr läuft zu und ist oben gerade abgeschnitten.
EAR = [(0.07, -0.1, 0.1, -0.1, -0.1), (0.065, -0.095, 0.085, 0.12, 0.12), (0.05, -0.08, 0.01, 0.42, 0.385)]
EAR_PLACE = np.array([0.245, -0.01, 0.62], np.float32)  # Näher beieinander sähe Jess klein aus wie ein Einhorn.
EYE_PLACE, BROW_PLACE = (0.095, 0.125), (0.1, 0.33)
MOUTH, MOUTH_ANGLE = (0.635, -0.265), math.radians(35)


def vec(*values):
    return np.array(values, np.float32)


def merge(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k / 4


def cut(a, b, k):
    return -merge(-a, -b, k)


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def turn(pitch, side, yaw):
    from mathutils import Euler
    return np.array(Euler((math.radians(pitch), math.radians(side), math.radians(yaw)), "XYZ").to_matrix(), np.float32)


def unbent(p, pose):
    """Dreht die Punkte in die gerade Haltung zurück. Der Fuß steht fest, dazwischen gibt der Hals nach."""
    share = smooth(p[..., 2], -1.0, -0.35)[..., None]
    return p * (1 - share) + ((p - NECK) @ turn(pose.pitch, pose.roll, pose.yaw) + NECK) * share


def outline(u, v, points):
    """Abstand zu einem Vieleck, innen negativ."""
    nearest, sign = np.full(u.shape, 1e9, np.float32), np.ones(u.shape, np.float32)
    for (au, av), (bu, bv) in zip(points, points[-1:] + points[:-1]):
        eu, ev, wu, wv = bu - au, bv - av, u - au, v - av
        t = np.clip((wu * eu + wv * ev) / (eu * eu + ev * ev), 0, 1)
        nearest = np.minimum(nearest, (wu - eu * t) ** 2 + (wv - ev * t) ** 2)
        above, below, left = v >= av, v < bv, eu * wv > ev * wu
        sign = np.where((above & below & left) | ~(above | below | left), -sign, sign)
    return sign * np.sqrt(nearest)


def slab(side, x, half, bevel, k=0.018):
    """Platte aus einem Umriss, mit gefaster Kante."""
    edge = np.abs(x) - half
    return cut(cut(side, edge, k), (side + edge + bevel) * 0.7071, k)


def head(p, open=0):
    x, y, z = p[..., 0], p[..., 1], p[..., 2]
    muzzle = [(a + (c - a) * open, b + (d - b) * open) for (a, b), (c, d) in zip(MUZZLE, MUZZLE_OPEN)]
    nostril = np.hypot(np.hypot(y - 0.56, z - 0.005), (np.abs(x) - 0.3) * 0.8) - 0.034
    return cut(slab(outline(y, z, BACK + muzzle + CHEST), x, 0.3, 0.075), -nostril, 0.01)


def mouth(p, pose):
    """Schnitt ins Holz, der sich mit der Miene hebt oder senkt. Offen wächst darin ein Kreis, den das Maul vorn anschneidet.

    Liefert den Schnitt und das dunkle Holz dahinter."""
    y, z = p[..., 1] - MOUTH[0], p[..., 2] - MOUTH[1]
    c, s = math.cos(MOUTH_ANGLE), math.sin(MOUTH_ANGLE)
    y, z = y * c - z * s, y * s + z * c
    back = np.clip(-y / 0.3, 0, 1.2)
    slit = np.abs(z - pose.mouth - pose.smile * back * back) - max(0.24 * pose.open * (1 - pose.open), 0)
    corner = -0.25 + 0.18 * min(pose.open / 0.4, 1) - y  # Der Mundwinkel rückt nach vorn, bis der Kreis ihn verdeckt.
    gap, behind = np.maximum(slit - 0.017, corner), np.maximum(slit - 0.05, corner + 0.02)
    if pose.open > 0.05:
        circle = np.hypot(y + 0.068, z + 0.014) - 0.103 * pose.open
        gap, behind = np.minimum(gap, circle), np.minimum(behind, circle - 0.03)
    return gap, behind


def mane(p):
    """Ein Block, dessen Kanten dem Körper folgen. Der Pony greift über die Stirn, zwei Kerben auf jeder Seite teilen ihn."""
    x, y, z = np.abs(p[..., 0]), p[..., 1], p[..., 2]
    fringe = slab(outline(y, z, FRINGE), x, 0.345, 0.05, 0.015)
    depth = 0.7 * (y - 0.17) + 0.72 * (z - 0.745)  # Unter der Oberseite der Schräge
    notch = np.maximum(np.abs(x - 0.115) - 0.022 + np.maximum(-depth, 0) * 0.25, np.maximum(-0.045 - depth, 0.16 - y))
    return np.minimum(cut(fringe, -notch, 0.008), slab(outline(y, z, MANE), x, 0.37, 0.075))


def ear(q):
    """Zwei gestapelte Stümpfe, als Schnitt ihrer Ebenen."""
    from scipy.spatial import ConvexHull
    corners = np.array([(x, y, z) for half, near, far, low, high in EAR for x in (-half, half) for y, z in ((near, low), (far, high))])
    planes = []
    for plane in ConvexHull(corners).equations:
        if not any(np.allclose(plane, known, atol=1e-3) for known in planes):
            planes.append(plane)
    result = None
    for plane in planes:
        d = q @ plane[:3].astype(np.float32) + np.float32(plane[3])
        result = d if result is None else cut(result, d, 0.016)
    return result


def lids(u, pose):
    """Kante des Oberlids und des Unterlids. Schließt sich das Auge, treffen sie sich als Bogen."""
    line = pose.arc * (1 - (u / 0.115) ** 2) - 0.02
    lid, below = pose.lid + pose.lid_tilt * u, -0.2
    # Erst fällt das Oberlid, das Unterlid kommt ihm ganz zuletzt entgegen.
    return lid + (line + 0.024 - lid) * pose.shut, below + (line - 0.024 - below) * pose.shut ** 3


def eye(u, v, pose):
    """Fläche zwischen den Lidern."""
    upper, lower = lids(u, pose)
    steep = np.sqrt(1 + (pose.lid_tilt * (1 - pose.shut) - 2 * pose.arc * u / 0.115 ** 2 * pose.shut) ** 2)
    width, ends = pose.eye + 0.02 * pose.shut, pose.shut ** 6
    side = (np.hypot(u, v / 1.3) - width) * (1 - ends) + (np.abs(u) - 0.112) * ends
    return cut(cut(side, (v - upper) / steep, 0.012), (lower - v) / steep, 0.012)


def eyebrow(u, v, pose):
    v = v - pose.brow + 0.03
    c, s = math.cos(pose.brow_tilt), math.sin(pose.brow_tilt)
    return outline(u * c + v * s, v * c - u * s, BROW)


# Aufbau in Blender

class Studio:
    # Kamera fast von der Seite, wie man einen Springer erkennt: Jess blickt nach rechts, zur Sprechblase.
    TURN, TILT, CENTER, FRAME, DISTANCE = 60, 5, (0, -0.04, -0.03), 1.96, 7

    def __init__(self):
        import bpy
        from mathutils import Matrix, Vector
        self.bpy, self.Matrix, self.Vector = bpy, Matrix, Vector
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.scene, self.things = bpy.context.scene, []
        self.cream, self.green = self.material("F0E2C4", 0.42, 0.25, soft=0.05), self.material("8DB878", 0.45, 0.25)
        self.brown = self.material("3E2718", 0.45, 0.3)
        self.black, self.white = self.material("16110F", 0.08, 0.8), self.material("FFFFFF", 0.2)
        self.eyes, self.brows = self.seat(*EYE_PLACE), self.seat(*BROW_PLACE)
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
        for turn, tilt, size, power in ((-38, 48, 2.2, 126), (60, 15, 3, 25), (150, 45, 2, 101), (-150, 40, 2, 50)):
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
        thing = self.mesh((points + np.array(corner)).tolist(), faces[:, ::-1].tolist(), paint, matrix)
        # Wo eine ebene Fläche fast genau auf einer Lage des Gitters liegt, entstehen winzige Dreiecke, zu sehen als dunkle Linie.
        thing.modifiers.new("weld", "WELD").merge_threshold = step * 0.15
        return thing

    def ball(self, matrix, paint):
        self.bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=48, radius=1)
        thing = self.bpy.context.object
        thing.data.materials.append(paint)
        thing.data.polygons.foreach_set("use_smooth", [True] * len(thing.data.polygons))
        thing.matrix_world = matrix
        self.things.append(thing)

    def seat(self, y, z):
        """Platz auf der Seite des Kopfes: u nach vorn, v nach oben, n nach außen."""
        def distance(point):
            return float(head(point[None])[0])
        spot = vec(0.8, y, z)
        while (gap := distance(spot)) > 0.001:
            spot[0] -= gap * 0.6
        steps = np.eye(3, dtype=np.float32) * 0.03
        n = self.Vector([distance(spot + step) - distance(spot - step) for step in steps]).normalized()
        u = self.Vector((0, 1, 0))
        u = (u - n * n.dot(u)).normalized()
        v = n.cross(u)
        return self.Matrix([(u[i], v[i], n[i], spot[i]) for i in range(3)] + [(0, 0, 0, 1)])

    def plate(self, shape, size, thick, dome, rounding, paint, matrices):
        """Flache Einlage, die leicht aus dem Holz steht."""
        low = (-size, -size, -0.06)
        grid = lattice(low, (size, size, thick + 0.03), 0.006)
        u, v, n = grid[..., 0], grid[..., 1], grid[..., 2]
        d = cut(np.maximum(shape(u, v), -n - 0.05), n - thick + dome * (u * u + v * v), rounding)
        for matrix in matrices:
            self.surface(d, low, paint, matrix, 0.006)

    def build(self, pose):
        for thing in self.things:
            data = thing.data
            self.bpy.data.objects.remove(thing, do_unlink=True)
            self.bpy.data.meshes.remove(data)
        self.things = []

        low = (-0.62, -1.12, -1.45)
        p = unbent(lattice(low, (0.62, 1.0, 1.12), STEP), pose)
        solid = head(p, pose.open)
        gap, behind = mouth(p, pose)
        self.surface(cut(solid, -gap, 0.01), low, self.cream)
        self.surface(np.maximum(solid + 0.035 + 0.02 * pose.open, behind), low, self.brown)
        self.surface(mane(p), low, self.green)

        # Ohren, Augen und Brauen sind starr und folgen dem Kopf.
        Matrix, Vector = self.Matrix, self.Vector
        bent = Matrix(turn(pose.pitch, pose.roll, pose.yaw).tolist()).to_4x4()
        near = Matrix.Translation(Vector(NECK)) @ bent @ Matrix.Translation(-Vector(NECK))
        both = near, near @ Matrix.Diagonal((-1, 1, 1, 1))
        low = (0, EAR_PLACE[1] - 0.32, EAR_PLACE[2] - 0.16)
        ears = ear((lattice(low, (0.5, EAR_PLACE[1] + 0.32, 1.12), 0.006) - EAR_PLACE) @ turn(pose.ear, 15, 0))
        for side in both:
            self.surface(ears, low, self.cream, side, 0.006)

        shut = pose.shut
        self.plate(lambda u, v: eye(u, v, pose), 0.15, 0.03 - 0.008 * shut, 1.5 * (1 - shut), 0.02 - 0.008 * shut, self.black,
                   [side @ self.eyes for side in both])
        x, y = 0.022 + pose.gaze_x, 0.018 + pose.gaze_y
        # Unter dem Lid ist kein Lichtpunkt, auf dem Bogen des geschlossenen Auges auch nicht.
        size = min(lids(x, pose)[0] - y - 0.006, 0.06 * (1 - shut), 0.021)
        if size > 0.002:
            for side in both:
                self.ball(side @ self.eyes @ Matrix.Translation((x, y, 0.026)) @ Matrix.Diagonal((size, size, 0.008, 1)), self.white)
        # Nur die nahe Braue, die ferne stünde als Zacke über den Umriss.
        self.plate(lambda u, v: eyebrow(u, v, pose), 0.21, 0.05, 0, 0.015, self.brown, [near @ self.brows])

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
