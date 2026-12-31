#!/usr/bin/env python3
"""Gibt jeder Datei im Repo ein Änderungsdatum, das nur von ihrem Inhalt abhängt.

Ein frischer Checkout trägt überall die Uhrzeit von eben, Xcode hielte dann alles für geändert und nutzte nichts aus einem
früheren Bau. So bleibt Gleiches gleich, und Geändertes fällt sicher auf.
"""
import os
import subprocess

listing = subprocess.run(["git", "ls-tree", "-r", "-t", "-z", "HEAD"], check=True, capture_output=True, text=True).stdout
# Ordner zuletzt und von innen nach außen.
for entry in sorted(filter(None, listing.split("\0")), key=lambda entry: (" tree " in entry, -entry.count("/"))):
    details, path = entry.split("\t")
    if not os.path.islink(path):
        time = 1_500_000_000 + int(details.split()[2][:7], 16)
        os.utime(path, (time, time))
