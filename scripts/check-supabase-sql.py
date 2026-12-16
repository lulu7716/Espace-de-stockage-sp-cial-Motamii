#!/usr/bin/env python3
"""Vérifications structurelles et syntaxiques PostgreSQL du SQL Motamii."""
from pathlib import Path
import re
import sys

path = Path("SUPABASE_SETUP.sql")
if not path.is_file():
    sys.exit("ERREUR : SUPABASE_SETUP.sql introuvable.")

sql = path.read_text(encoding="utf-8")
errors = []

def require(fragment, label):
    if fragment.lower() not in sql.lower():
        errors.append(f"Élément absent : {label}.")

def exactly_one(pattern, label):
    count = len(re.findall(pattern, sql, flags=re.IGNORECASE))
    if count != 1:
        errors.append(f"{label} : trouvé {count}, attendu exactement 1.")

migrations = [
    ("migration area", "alter table public.motamii_items add column if not exists area"),
    ("migration category", "alter table public.motamii_items add column if not exists category"),
    ("migration deleted_at", "alter table public.motamii_items add column if not exists deleted_at"),
    ("migration storage_provider", "alter table public.motamii_items add column if not exists storage_provider"),
]
for label, fragment in migrations:
    require(fragment, label)

for index_name in ("motamii_items_library_browse_idx", "motamii_items_user_area_category_idx"):
    index_pos = sql.lower().find(("create index if not exists " + index_name).lower())
    if index_pos >= 0:
        for label, fragment in migrations[:3]:
            if sql.lower().find(fragment) >= index_pos:
                errors.append(f"{index_name} est créé avant {label}.")

for fragment, label in [
    ("alter table public.motamii_items enable row level security", "RLS activé"),
    ("alter table public.motamii_items force row level security", "RLS forcé"),
    ("values ('motamii-files', 'motamii-files', false)", "bucket privé"),
    ("file_size_limit = 52428800", "limite individuelle de 50 Mio"),
    ("v_limit bigint := 734003200", "plafond partagé de 700 Mio"),
    ("pg_advisory_xact_lock(7340032, 1)", "verrou anti-concurrence"),
    ("before insert or update of metadata, bucket_id, name", "déclencheur au niveau Storage"),
    ("coalesce(coalesce(new.metadata->>'size', new.metadata->>'contentLength'), '') !~", "refus des tailles NULL pour un nouvel objet"),
    ("coalesce(coalesce(metadata->>'size', metadata->>'contentLength'), '') !~", "refus des tailles NULL pour les objets existants"),
    ('create policy "Recipients can read items shared with them"', "politique de lecture des partages"),
    ('create policy "Recipients can download shared Motamii files"', "politique de téléchargement des partages"),
]:
    require(fragment, label)

exactly_one(r"create\s+or\s+replace\s+function\s+public\.motamii_storage_usage\s*\(", "Fonction de lecture du quota")

# Le compteur affiché doit mesurer le même bucket partagé que le déclencheur SQL.
usage_start = sql.lower().find("create or replace function public.motamii_storage_usage")
usage_end = sql.lower().find("revoke all on function public.motamii_storage_usage", usage_start)
usage_function = sql[usage_start:usage_end] if usage_start >= 0 and usage_end > usage_start else ""
if usage_function.count("where bucket_id = 'motamii-files'") < 2:
    errors.append("Le compteur doit contrôler les tailles inconnues et sommer tout le bucket partagé.")
if "storage.foldername(name)" in usage_function:
    errors.append("Le compteur partagé ne doit pas filtrer les fichiers par compte utilisateur.")

exactly_one(r"create\s+or\s+replace\s+function\s+public\.motamii_enforce_storage_cap\s*\(", "Fonction de protection du quota")
exactly_one(r"create\s+trigger\s+motamii_storage_cap_guard\b", "Déclencheur de protection")

if sql.count("MOTAMII_STORAGE_SIZE_UNKNOWN:") < 3:
    errors.append("Les refus en cas de taille inconnue ne sont pas présents partout.")

if errors:
    for error in errors:
        print("ERREUR :", error)
    sys.exit(1)

try:
    from pglast import parse_sql
    parse_sql(sql)
except ImportError:
    sys.exit("ERREUR : pglast n'est pas installé.")
except Exception as exc:
    sys.exit(f"ERREUR de syntaxe SQL PostgreSQL : {exc}")

print("OK : syntaxe SQL PostgreSQL analysée.")
print("OK : migrations, RLS, bucket privé et quotas vérifiés.")
print("NOTE : les corps PL/pgSQL et le comportement Storage doivent encore être testés sur Supabase.")
