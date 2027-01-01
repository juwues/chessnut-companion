"""Form des Springers für `table-board.py`: ein Pferdekopf, als Abstandsfunktion modelliert und daraus vernetzt.

An der Drehbank entsteht er nicht, und eine ausgestanzte Silhouette sähe auf den großen Kacheln flach aus. So gehen Hals, Backe,
Maul und Ohren weich ineinander über, und Mähne, Auge und Nüstern sind geschnitzt. Ein Feld ist eine Einheit breit, das Maul zeigt nach +x.
"""
import numpy as np
from skimage.measure import marching_cubes

# Umriss von der Seite als (x, Höhe), im Uhrzeigersinn ab dem Fuß des Nackens. Ein dritter Wert heißt: Ecke.
OUTLINE = [(-.215, .2, 1), (-.252, .4), (-.25, .62), (-.2, .84), (-.115, 1), (-.045, 1.085), (-.02, 1.235, 1), (.055, 1.12), (.12, 1.06),
           (.19, .95), (.262, .82), (.325, .725), (.338, .66), (.305, .605), (.245, .6), (.19, .64), (.13, .66), (.085, .63), (.1, .55),
           (.17, .43), (.215, .3), (.215, .2, 1)]
STEPS = 14


def smooth_outline():
    """Kurve durch alle Punkte (Catmull-Rom)."""
    spots, count = np.array([point[:2] for point in OUTLINE]), len(OUTLINE)
    is_corner = [len(point) > 2 for point in OUTLINE]
    result = []
    for i in range(count):
        before, start, end, after = (spots[(i + k) % count] for k in (-1, 0, 1, 2))
        leave = (end - start) / 2 if is_corner[i] else (end - before) / 2
        arrive = (end - start) / 2 if is_corner[(i + 1) % count] else (after - start) / 2
        for t in np.arange(STEPS) / STEPS:
            result.append((2 * t**3 - 3 * t**2 + 1) * start + (t**3 - 2 * t**2 + t) * leave + (3 * t**2 - 2 * t**3) * end + (t**3 - t**2) * arrive)
    return np.array(result)


def to_path(path, x, z):
    """Abstand zu einem Linienzug und wie weit vorn auf ihm die nächste Stelle liegt."""
    nearest, along, run = np.full(x.shape, 1e9), np.zeros(x.shape), 0
    for a, b in zip(path[:-1], path[1:]):
        edge = b - a
        t = np.clip(((x - a[0]) * edge[0] + (z - a[1]) * edge[1]) / (edge @ edge), 0, 1)
        distance = np.hypot(x - a[0] - t * edge[0], z - a[1] - t * edge[1])
        along = np.where(distance < nearest, run + t * np.hypot(*edge), along)
        nearest = np.minimum(nearest, distance)
        run += np.hypot(*edge)
    return nearest, along


def to_outline(outline, x, z):
    """Abstand zum Umriss, innen negativ."""
    distance, _ = to_path(np.vstack([outline, outline[:1]]), x, z)
    inside = np.zeros(x.shape, bool)
    for a, b in zip(outline, np.roll(outline, -1, 0)):
        if a[1] != b[1]:
            inside ^= ((a[1] > z) != (b[1] > z)) & (x < (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1]) + a[0])
    return np.where(inside, -distance, distance)


def rise(value, start, end):
    t = np.clip((value - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def join(a, b, soft):
    h = np.clip(0.5 + (b - a) / (2 * soft), 0, 1)
    return b * (1 - h) + a * h - soft * h * (1 - h)


def carve(a, b, soft):
    return -join(-a, b, soft)


def knight(step):
    """Punkte und Dreiecke, `step` ist die Feinheit."""
    # Leicht versetzt, damit kein Gitterpunkt genau auf einer Ecke des Umrisses liegt.
    x, z, y = np.arange(-0.3413, 0.42, step), np.arange(0.1617, 1.3, step), np.arange(0, 0.28, step)
    flat_x, flat_z = np.meshgrid(x, z, indexing="ij")
    outline = smooth_outline()
    edge = to_outline(outline, flat_x, flat_z)
    # Halbe Dicke: unten der kräftige Hals, zu Maul und Ohren schmaler.
    thickness = 0.2 - 0.075 * rise(flat_z, 0.2, 0.7) - 0.035 * rise(flat_z, 0.85, 1.12) - 0.045 * rise(flat_x, 0.08, 0.3) * rise(flat_z, 0.5, 0.62)
    to_neck, along_neck = to_path(outline[4:STEPS * 6 - 2], flat_x, flat_z)
    mane = rise(-to_neck, -0.115, -0.07) * rise(flat_z, 0.24, 0.3)
    strands = np.abs(((along_neck + to_neck * 0.9) / 0.082) % 1 - 0.5) * 2

    def deep(values):
        return values[:, :, None]

    X, Z, Y = deep(flat_x), deep(flat_z), y[None, None, :]

    def ball(center, radii):
        return (np.sqrt(sum(((v - c) / r) ** 2 for v, c, r in zip((X, Y, Z), center, radii))) - 1) * min(radii)

    rounding = 0.085
    across, sideways = deep(edge) + rounding, Y - deep(thickness) + rounding
    shape = np.minimum(np.maximum(across, sideways), 0) + np.hypot(np.maximum(across, 0), np.maximum(sideways, 0)) - rounding
    # Der Hals wächst aus dem Sockel.
    shape = join(shape, np.maximum(np.hypot(X, Y) - 0.235, Z - 0.235), 0.05)
    shape = join(shape, ball((0.085, 0.065, 0.77), (0.12, 0.07, 0.115)), 0.04)  # Backe
    shape = join(shape, ball((0.285, 0.035, 0.675), (0.05, 0.045, 0.05)), 0.035)  # Maul
    shape = shape + deep(mane * 0.016 * (1.6 * np.clip((strands - 0.62) / 0.38, 0, 1) ** 1.5 - 1))
    shape = carve(shape, np.maximum(Y - 0.012 - 0.1 * np.clip(Z - 1.1, 0, 1), 1.1 - Z), 0.015)  # Spalt zwischen den Ohren
    shape = carve(shape, ball((0.118, 0.128, 0.905), (0.045, 0.035, 0.03)), 0.018)  # Augenhöhle
    shape = join(shape, ball((0.118, 0.098, 0.902), (0.024, 0.022, 0.02)), 0.004)
    shape = carve(shape, ball((0.305, 0.078, 0.69), (0.016, 0.022, 0.012)), 0.008)  # Nüster
    lips, _ = to_path(np.array([(0.235, 0.628), (0.335, 0.655)]), flat_x, flat_z)
    shape = carve(shape, deep(lips) - 0.006, 0.008)
    shape = np.maximum(shape, 0.2 - Z)
    # Beide Seiten sind gleich, gerechnet wird eine.
    points, faces, _, _ = marching_cubes(np.concatenate([shape[:, :, :0:-1], shape], 2), 0, spacing=(step,) * 3)
    points += (x[0], z[0], -y[-1])
    # Mit den vertauschten Achsen zeigten die Flächen nach innen, RealityKit ließe sie weg.
    return points[:, (0, 2, 1)].tolist(), faces[:, ::-1].tolist()
