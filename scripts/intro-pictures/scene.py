#!/usr/bin/env python3
"""Rendert ein Bild der Einführung mit den echten Formen der App, durchsichtig bis auf Dinge und Schatten. Alle auf einmal: build.py.

Aufruf: scene.py <karte> <ziel.png> [--quick], je Bild ein bis zwei Minuten
Karten: titel, brett, brett-an, gegner, zuzweit, online. Was darauf steht, sagt karten.py.
Karten: titel, brett, brett-an, gegner, zuzweit, online
Eine Einheit ist ein Feld des Bretts. Die Bildschirme der Telefone sind echte Aufnahmen aus den UI-Tests, mit Uhrzeit und Statuszeile eines Fotos. Farben über „Standard“, damit Felder und Bildschirme ihre Farben aus der App behalten.
"""
import math, pathlib, sys
HERE = pathlib.Path(__file__).resolve().parent
card, target = sys.argv[1], pathlib.Path(sys.argv[2]).resolve()
QUICK = "--quick" in sys.argv
sys.argv = sys.argv[:1]
sys.path.insert(0, str(HERE))
import bpy
from mathutils import Matrix, Vector

# Formen und Farben des Bretts kommen aus scripts/table-board.py, damit überall dasselbe Brett zu sehen ist.
source = (HERE.parent / "table-board.py").read_text().split("# Aufnahme")[0]
B = {"__file__": str(HERE.parent / "table-board.py"), "__name__": "table"}
exec(compile(source, "table-board.py", "exec"), B)
scene = bpy.context.scene
color, material, box, WOOD, WHITE, BLACK = (B[n] for n in ("color", "material", "box", "WOOD", "WHITE", "BLACK"))
MAKE = {"P": B["pawn"], "N": B["knight"], "B": B["bishop"], "R": B["rook"], "Q": B["queen"], "K": B["king"]}
rad = math.radians


def group(make, *args):
    known = set(scene.collection.objects)
    make(*args)
    pivot = bpy.data.objects.new("pivot", None)
    scene.collection.objects.link(pivot)
    for thing in [t for t in scene.collection.objects if t not in known and t is not pivot]:
        if thing.parent is None:
            thing.parent = pivot
    return pivot


def copy(original):
    """Dieselben Netze noch einmal, ohne Speicher zu verdoppeln."""
    pivot = original.copy()
    scene.collection.objects.link(pivot)
    for child in original.children:
        twin = child.copy()
        scene.collection.objects.link(twin)
        twin.parent = pivot
        twin.matrix_parent_inverse = child.matrix_parent_inverse
        for m in twin.modifiers:
            if m.type == "BOOLEAN":
                helper = next(c for c in original.children if c == m.object)
                m.object = next(t for t in pivot.children if t.data == helper.data)
    return pivot


forms = {}


def piece(name, paint=None):
    """Der Läufer braucht für seine Kerbe eine Hilfsform, deshalb wird er jedes Mal neu gebaut."""
    side, kind = (WHITE if name.isupper() else BLACK), name.upper()
    if kind == "B" or name not in forms:
        forms[name] = group(MAKE[kind], paint or side)
        return forms[name]
    return copy(forms[name])


def led():
    """Leuchtendes Feld, innen heller, wie im Brett der App."""
    m = bpy.data.materials.new("led")
    m.use_nodes = True
    nodes, links = m.node_tree.nodes, m.node_tree.links
    shader = nodes["Principled BSDF"]
    at, ramp = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeValToRGB")
    far = nodes.new("ShaderNodeVectorMath"); far.operation = "LENGTH"
    links.new(at.outputs["Object"], far.inputs[0]); links.new(far.outputs["Value"], ramp.inputs[0])
    ramp.color_ramp.elements[0].position, ramp.color_ramp.elements[0].color = 0.05, color("FFDD94")
    ramp.color_ramp.elements[1].position, ramp.color_ramp.elements[1].color = 0.62, color("FFA62B")
    links.new(ramp.outputs[0], shader.inputs["Emission Color"])
    shader.inputs["Emission Strength"].default_value = 1.05
    shader.inputs["Base Color"].default_value = color("5A3A10")
    return m


def coordinates():
    """Vorn und rechts auf den Rahmen gedruckt, Lage und Größe wie `TableCoordinates`. Auf dem Bildschirm nehmen sie die Schrift von iOS, Inter kommt ihr hier am nächsten."""
    paint, rim = material("C9B692", 0.6), 4.23
    font = next((bpy.data.fonts.load(f) for f in ("/System/Library/Fonts/SFNS.ttf", "/usr/share/fonts/opentype/inter/Inter-SemiBold.otf") if pathlib.Path(f).exists()), None)
    marks = [(c, i - 3.5, -rim) for i, c in enumerate("abcdefgh")] + [(str(i + 1), rim, i - 3.5) for i in range(8)]
    for text, x, y in marks:
        data = bpy.data.curves.new("mark", "FONT")
        data.body, data.size, data.align_x = text, 0.34, "CENTER"
        if font: data.font = font
        data.materials.append(paint)
        o = bpy.data.objects.new("mark", data); scene.collection.objects.link(o)
        # Alle auf einer Grundlinie, sonst hüpften die Buchstaben.
        o.location = (x, y - 0.11, 0.013)


def board(fen, lit=(), at=(0, 0), turn=0):
    whole = group(lambda: (B["board"](), coordinates()))
    for y, row in enumerate(fen.split("/")):
        x = 0
        for c in row:
            if c.isdigit():
                x += int(c); continue
            p = piece(c)
            p.location = (x - 3.5, 3.5 - y, 0.012)
            # Springer schauen leicht zur Seite, sonst wären sie von vorn nur ein Strich.
            p.rotation_euler = (0, 0, rad(30 if c == "N" else 200 if c == "n" else 0))
            p.parent = whole
            x += 1
    if lit:
        paint = led()
        for x, y in lit:
            bpy.ops.mesh.primitive_plane_add(size=0.98, location=(x - 3.5, y - 3.5, 0.02))
            o = bpy.context.object; o.data.materials.append(paint); o.parent = whole
            data = bpy.data.lights.new("glow", "AREA"); data.size, data.energy, data.color = 0.9, 9, (1, 0.55, 0.12)
            g = bpy.data.objects.new("glow", data); scene.collection.objects.link(g)
            g.location, g.rotation_euler, g.parent = (x - 3.5, y - 3.5, 0.06), (math.pi, 0, 0), whole
    whole.location, whole.rotation_euler = (at[0], at[1], 0.43), (0, 0, rad(turn))
    return whole


# Telefon: 71 mal 148,6 Millimeter, Rahmen aus Titan, schwarzer Rand unter Glas
W, H, D, R = 71.0, 148.6, 8.2, 12.6


def rounded(w, h, r, steps=24):
    # Etwas weicher als ein Kreisbogen, wie die Ecken am echten Gerät.
    pts = []
    n = 2.35
    for cx, cy, a0 in ((w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90), (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)):
        for i in range(steps + 1):
            a = rad(a0 + 90 * i / steps); c, s = math.cos(a), math.sin(a)
            pts.append((cx + r * math.copysign(abs(c) ** (2 / n), c), cy + r * math.copysign(abs(s) ** (2 / n), s)))
    return pts


def sheet(points, z, paint, uv=None):
    data = bpy.data.meshes.new("s")
    data.from_pydata([(x, y, z) for x, y in points], [], [tuple(range(len(points)))])
    data.materials.append(paint)
    if uv:
        layer = data.uv_layers.new()
        for loop in data.loops:
            x, y = points[loop.vertex_index]
            layer.data[loop.index].uv = (x / uv[0] + 0.5, y / uv[1] + 0.5)
    o = bpy.data.objects.new("s", data); scene.collection.objects.link(o)
    return o


def shell(w, h, r, profile, paint):
    """Umlaufender Rahmen: je Punkt des Profils ein Ring (Einzug, Höhe)."""
    rings = [[(x * (w / 2 - i) / (w / 2), y * (h / 2 - i) / (h / 2), z) for x, y in rounded(w, h, r)] for i, z in profile]
    n = len(rings[0])
    points = [p for ring in rings for p in ring]
    faces = [(a * n + k, a * n + (k + 1) % n, (a + 1) * n + (k + 1) % n, (a + 1) * n + k) for a in range(len(rings) - 1) for k in range(n)]
    data = bpy.data.meshes.new("f"); data.from_pydata(points, [], faces)
    for f in data.polygons: f.use_smooth = True
    data.materials.append(paint)
    o = bpy.data.objects.new("f", data); scene.collection.objects.link(o)
    return o


def metal(hex, roughness):
    m = material(hex, roughness)
    m.node_tree.nodes["Principled BSDF"].inputs["Metallic"].default_value = 1
    return m


def phone(screen, scale, tone="8E8A84"):
    def make():
        frame, edge = metal(tone, 0.28), material("050506", 0.12, 0.6)
        e = 1.7
        side = [(e * (1 - math.sin(rad(a))), -D / 2 + e * (1 - math.cos(rad(a)))) for a in range(0, 91, 10)]
        shell(W, H, R, side + [(i, -z) for i, z in reversed(side)], frame)
        sheet([(x * (1 - 2 * e / W), y * (1 - 2 * e / H)) for x, y in rounded(W, H, R)][::-1], -D / 2, frame)
        glass = bpy.data.materials.new("screen"); glass.use_nodes = True
        nodes, links = glass.node_tree.nodes, glass.node_tree.links
        s = nodes["Principled BSDF"]
        t = nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(str(HERE / "screens" / f"{screen}.jpg")); t.interpolation = "Cubic"
        s.inputs["Base Color"].default_value = (0, 0, 0, 1); s.inputs["Roughness"].default_value = 0.09
        s.inputs["Specular IOR Level"].default_value = 0.3
        links.new(t.outputs[0], s.inputs["Emission Color"]); s.inputs["Emission Strength"].default_value = 1
        w, h = W - 2 * e, H - 2 * e
        sheet(rounded(w, h, R - e), D / 2 + 0.02, edge)
        sw, sh = 66.2, 66.2 * 2436 / 1124
        sheet(rounded(sw, sh, R - 2.4), D / 2 + 0.05, glass, (sw, sh))
        # Tasten
        for x, y, l in ((-1, 33, 6), (-1, 20, 10.5), (-1, 7, 10.5), (1, 17, 17)):
            box((x * (W / 2 + 0.05), y, 0), (0.7, l, 2.9), frame, 0.3)
    g = group(make)
    g.scale = (scale / H,) * 3
    return g


def stand(g, at, height, turn, lean, roll=0):
    """Stellt das Telefon auf den Tisch, nach hinten gelehnt."""
    g.rotation_mode = "QUATERNION"
    g.rotation_quaternion = (Matrix.Rotation(rad(turn), 3, "Z") @ Matrix.Rotation(rad(90 - lean), 3, "X") @ Matrix.Rotation(rad(roll), 3, "Z")).to_quaternion()
    g.location = (at[0], at[1], (at[2] if len(at) > 2 else 0) + height / 2 * math.cos(rad(lean)) + 0.12 * math.sin(rad(lean)))


def catcher():
    """Unterlage: fängt nur Schatten. Verlauf und Licht dahinter kommen aus grund.py, so lassen sie sich ohne neues Rendern ändern."""
    m = material("4A9468", 0.95)
    bpy.ops.mesh.primitive_plane_add(size=120)
    o = bpy.context.object; o.data.materials.append(m); o.is_shadow_catcher = True


def frosted(tint="F2FBEF", rough=0.3, milk=0.5):
    """Milchglas: lässt Licht durch, streut es, wirft nur einen zarten Schatten."""
    m = bpy.data.materials.new("glass"); m.use_nodes = True
    nodes, links = m.node_tree.nodes, m.node_tree.links
    s = nodes["Principled BSDF"]
    s.inputs["Base Color"].default_value = color(tint); s.inputs["Roughness"].default_value = rough
    s.inputs["IOR"].default_value = 1.18; s.inputs["Transmission Weight"].default_value = 1 - milk
    s.inputs["Coat Weight"].default_value, s.inputs["Coat Roughness"].default_value = 0.6, 0.06
    # Oben milchig, nach unten klarer: So stehen die Figuren sichtbar auf etwas, und der Verlauf scheint trotzdem durch.
    at, split, ramp = nodes.new("ShaderNodeTexCoord"), nodes.new("ShaderNodeSeparateXYZ"), nodes.new("ShaderNodeMapRange")
    links.new(at.outputs["Generated"], split.inputs[0]); links.new(split.outputs["Z"], ramp.inputs["Value"])
    for key, value in (("From Min", 0.3), ("From Max", 0.95), ("To Min", 0.97), ("To Max", 1 - milk)): ramp.inputs[key].default_value = value
    links.new(ramp.outputs[0], s.inputs["Transmission Weight"])
    path, clear, mix = nodes.new("ShaderNodeLightPath"), nodes.new("ShaderNodeBsdfTransparent"), nodes.new("ShaderNodeMixShader")
    clear.inputs[0].default_value = (0.8, 0.86, 0.8, 1)
    links.new(path.outputs["Is Shadow Ray"], mix.inputs[0]); links.new(s.outputs[0], mix.inputs[1]); links.new(clear.outputs[0], mix.inputs[2])
    links.new(mix.outputs[0], nodes["Material Output"].inputs["Surface"])
    return m


def glass_block(center, size, bevel):
    """Feiner gerundet als `box` und glatt schattiert: Im Glas sieht man sonst jede Stufe der Rundung als hartes Band."""
    block = box(center, size, GLASS, bevel)
    edges = block.modifiers[-1]
    edges.segments, edges.harden_normals = 24, True
    for face in block.data.polygons: face.use_smooth = True


def light(kind, at, toward, energy, size, tint=(1, 0.95, 0.88)):
    data = bpy.data.lights.new("l", kind)
    data.energy, data.color = energy, tint
    if kind == "AREA": data.size = size
    else: data.angle = rad(size)
    o = bpy.data.objects.new("l", data); scene.collection.objects.link(o)
    o.location = at
    o.rotation_euler = (Vector(toward) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    return o


def world(strength=0.42):
    scene.world = bpy.data.worlds.new("w"); scene.world.use_nodes = True
    sky = scene.world.node_tree.nodes["Background"].inputs
    sky[0].default_value, sky[1].default_value = (1, 0.98, 0.95, 1), strength


def camera(look, turn, tilt, distance, width_units, size, shift=(0, 0)):
    """Lange Brennweite, nur wenig Perspektive. `width_units` ist die Breite des Bilds am Blickpunkt."""
    data = bpy.data.cameras.new("c"); data.sensor_fit = "HORIZONTAL"
    data.angle = 2 * math.atan(width_units / 2 / distance); data.shift_x, data.shift_y = shift; data.clip_end = 500
    o = scene.camera = bpy.data.objects.new("c", data); scene.collection.objects.link(o)
    a, b = rad(turn), rad(tilt)
    d = Vector((math.sin(a) * math.cos(b), -math.cos(a) * math.cos(b), math.sin(b)))
    o.location = Vector(look) + d * distance
    o.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    r = scene.render
    r.resolution_x, r.resolution_y = size[0] * 3, size[1] * 3
    r.resolution_percentage = 50 if QUICK else 100
    r.engine, r.filter_size = "CYCLES", 1.3
    c = scene.cycles
    c.samples, c.use_denoising, c.seed = (24 if QUICK else 320 if card == "gegner" else 72), True, 1
    c.use_adaptive_sampling, c.adaptive_threshold = True, 0.03
    scene.view_settings.view_transform = "Standard"
    r.image_settings.color_mode = "RGBA"; r.film_transparent = True
    c.film_transparent_glass, c.film_transparent_roughness = True, 1.0
    return o


def lamp(k=1.0, at=(0, 0, 0), reach=1.0):
    """Eine warme Lampe von links oben, deren Schein zum Rand hin abfällt, wenig Licht von rechts, ein Streifen von hinten für die Kanten."""
    x, y, z = at
    light("AREA", (x - 9 * reach, y + 5 * reach, z + 15 * reach), at, 5200 * k * reach ** 2, 5 * reach, (1, 0.94, 0.86))
    light("SUN", (8, -6, 6), (0, 0, 0), 0.35 * k, 60, (0.9, 0.95, 1))
    light("AREA", (x + 5, y + 14, z + 7), (x, y, z + 1), 420 * k, 7, (1, 0.93, 0.82))


def backdrop(y, gap=None):
    """`gap` (x, y) spart die Unterlage unter gläsernen Blöcken aus, sonst schienen dort die Schatten der Figuren durch.
    Die Unterlage steigt hinten in einem weiten Bogen auf, so gibt es keinen Horizont."""
    m = bpy.context.scene.collection.objects
    ground = next(o for o in m if o.type == "MESH" and o.dimensions.x > 100)
    pts, r = [(-60, -40 if not gap else gap[1], 0), (60, -40 if not gap else gap[1], 0)], 6
    for i in range(25):
        a = rad(90 * i / 24); pts += [(-60, y + r * math.sin(a), r - r * math.cos(a)), (60, y + r * math.sin(a), r - r * math.cos(a))]
    pts += [(-60, y + r, 60), (60, y + r, 60)]
    faces = [(i, i + 1, i + 3, i + 2) for i in range(0, len(pts) - 2, 2)]
    if gap:
        x, d = gap; n = len(pts)
        pts += [(-60, -40, 0), (60, -40, 0), (60, -d, 0), (-60, -d, 0), (x, -d, 0), (60, d, 0), (x, d, 0), (-x, -d, 0), (-x, d, 0), (-60, d, 0)]
        faces += [(n, n + 1, n + 2, n + 3), (n + 4, n + 2, n + 5, n + 6), (n + 3, n + 7, n + 8, n + 9)]
    data = bpy.data.meshes.new("b"); data.from_pydata(pts, [], faces); data.materials.append(ground.data.materials[0])
    for f in data.polygons: f.use_smooth = True
    o = bpy.data.objects.new("b", data); scene.collection.objects.link(o); o.is_shadow_catcher = True; bpy.data.objects.remove(ground, do_unlink=True)


SCAND = "rnb1kbnr/ppp1pppp/8/3q4/8/2N5/PPPP1PPP/R1BQKBNR"
START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR"
catcher(); world(0.34)
exec((HERE / "karten.py").read_text())
scene.render.filepath = str(target)
bpy.ops.render.render(write_still=True)
# Reine Schatten etwas aufhellen: An der Bildkante stießen sie sonst als schwarze Fläche an die Karte. Bei „online“ liegt der Schatten hinter dem Pfeil.
import numpy as np
from PIL import Image
im = np.array(Image.open(target)).astype(float)
shade = np.clip((10 - im[..., :3].max(-1)) / 10, 0, 1) * (im[..., 3] < 250)
im[..., 3] *= 1 - (0.5 if card == "online" else 0.25) * shade
Image.fromarray(im.round().astype("uint8")).save(target)
