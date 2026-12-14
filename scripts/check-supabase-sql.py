#!/usr/bin/env python3
"""Vérifications structurelles du SQL Motamii (ne remplace pas un test PostgreSQL)."""
from pathlib import Path
import sys

path = Path("SUPABASE_SETUP.sql")
if not path.is_file():
    print("ERREUR : SUPABASE_SETUP.sql introuvable.")
    sys.exit(1)

sql = path.read_text(encoding="utf-8")
errors = []

if r"\\n" in sql:
    errors.append("Le SQL contient une séquence \\n littérale : un bloc a peut-être été collé sur une seule ligne.")

def position(fragment):
    return sql.find(fragment)

checks = [
    ("migration area", "alter table public.motamii_items add column if not exists area"),
    ("migration category", "alter table public.motamii_items add column if not exists category"),
    ("migration deleted_at", "alter table public.motamii_items add column if not exists deleted_at"),
    ("migration storage_provider", "alter table public.motamii_items add column if not exists storage_provider"),
]
for label, fragment in checks:
    if position(fragment) < 0:
        errors.append(f"Migration manquante : {label}.")

for index_name in ("motamii_items_library_browse_idx", "motamii_items_user_area_category_idx"):
    index_pos = position("create index if not exists " + index_name)
    if index_pos < 0:
        errors.append(f"Index manquant : {index_name}.")
        continue
    for label, fragment in checks[:3]:
        migration_pos = position(fragment)
        if migration_pos >= index_pos:
            errors.append(f"{index_name} est créé avant {label}.")

required = [
    "alter table public.motamii_items enable row level security",
    "alter table public.motamii_items force row level security",
    "values ('motamii-files', 'motamii-files', false)",
    "create policy \"Recipients can read items shared with them\"",
    "create policy \"Recipients can download shared Motamii files\"",
]
for fragment in required:
    if fragment not in sql:
        errors.append("Élément de sécurité SQL absent : " + fragment)

if errors:
    for error in errors:
        print("ERREUR :", error)
    sys.exit(1)

print("SQL Motamii : contrôles structurels réussis.")
