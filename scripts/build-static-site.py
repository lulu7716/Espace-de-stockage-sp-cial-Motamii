#!/usr/bin/env python3
"""Prepare a minimal public static-site folder for Motamii."""
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
ASSETS = ("index.html", "compte.html", "motamii-cloud.js", "supabase-config.js")

if DIST.exists():
    shutil.rmtree(DIST)
DIST.mkdir(parents=True)

for name in ASSETS:
    source = ROOT / name
    if not source.is_file():
        raise SystemExit(f"Fichier nécessaire absent : {name}")
    shutil.copy2(source, DIST / name)

# Do not publish repository documentation, SQL setup, CI files or Worker source.
# The account page's repository README link is not part of the deployed site.
account = DIST / "compte.html"
html = account.read_text(encoding="utf-8")
html = html.replace('href="./README.md">Guide du projet', 'href="./index.html">Accueil du site')
account.write_text(html, encoding="utf-8")

expected = set(ASSETS)
actual = {p.name for p in DIST.iterdir() if p.is_file()}
if actual != expected:
    raise SystemExit(f"Contenu inattendu dans dist : {sorted(actual)}")
if (DIST / "SUPABASE_SETUP.sql").exists():
    raise SystemExit("Le script SQL ne doit jamais être publié dans dist.")

print("Site statique prêt dans dist/ avec la configuration Supabase commune.")
