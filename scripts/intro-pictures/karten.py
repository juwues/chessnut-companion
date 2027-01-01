# Szenen der Einführung, ausgeführt von scene.py.
# Sichtbar sind auf dem 13 mini die mittleren 351 von 440 Punkten, breitere Geräte zeigen mehr. Rechts oben bis 50 Punkte liegt „Überspringen“.
WIDE = (440, 234)
if card in ("brett", "brett-an"):
    lamp(0.8)
    board(SCAND, [(3, 4), (0, 4)] if card == "brett-an" else [], at=(3.3, 0.5), turn=-28)
    stand(phone("spiel", 9.5, "B5AFA5"), (-5.5, -2.6), 9.5, 10, 16)
    camera((0, 0, 2.1), 0, 37, 60, 24.5, WIDE)
elif card == "gegner":
    backdrop(5, (5.2, 1.6)); lamp(0.9, (0, 0, 1.6))
    GLASS = frosted()
    light("AREA", (0, 7, 6), (0, 0, 1), 260, 9, (1, 1, 0.96))  # Streiflicht für die Glaskanten
    steps = ((-3.55, 1.6), (0, 2.1), (3.55, 2.6))
    for (x, h), (name, s, t) in zip(steps, (("P", 1.76, 0), ("N", 1.76, 30), ("K", 1.76, 0))):
        glass_block((x, 0, h / 2 - 0.4), (3.36, 3.2, h + 0.8), 0.3)  # Reicht unter den Bildrand, sonst sähe man seinen Boden.
        p = piece(name); p.scale = (s,) * 3; p.location = (x, 0.1, h); p.rotation_euler = (0, 0, rad(-20 if name == "N" else 0))
    camera((0, 0, 4.05), 0, 8, 70, 14.6, WIDE)
elif card == "zuzweit":
    lamp(0.8)
    board("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R", at=(3.5, 1.4), turn=-28)
    stand(phone("anna", 8.3, "B5AFA5"), (-6.3, -3.0), 8.3, 9, 16)
    stand(phone("ben", 8.3, "D8C9B0"), (-0.9, -4.6), 8.3, -4, 16)
    camera((0, 0, 2.1), 0, 37, 60, 24.5, WIDE)
elif card == "online":
    backdrop(2)
    # Licht von vorn links, damit die Schatten auf die Rückwand fallen und man sie im Ausschnitt sieht.
    light("AREA", (-13, -13, 24), (0, 0, 8), 5600, 11, (1, 0.94, 0.86))
    light("SUN", (8, -6, 6), (0, 0, 0), 0.3, 60, (0.9, 0.95, 1))
    stand(phone("online", 12.6, "B5AFA5"), (-4.6, 0), 12.6, 9, 10)
    # Etwas tiefer, sonst stünde unten eine halbe Überschrift.
    stand(phone("details", 12.6, "D8C9B0"), (4.2, -1.2, -0.5), 12.6, -7, 10)
    camera((0, 0, 9.0), 0, 12, 60, 24, WIDE)
elif card == "titel":
    lamp(0.62)
    board(START, at=(-1.2, 1.5), turn=-28)
    stand(phone("start", 10.6, "B5AFA5"), (4.3, -4.2), 10.6, -12, 14)
    camera((0, 0, 2.5), 0, 35, 60, 20.4, (440, 345))
