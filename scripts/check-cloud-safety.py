#!/usr/bin/env python3
"""Tests statiques des garde-fous cloud Motamii (sans connexion réseau)."""
from pathlib import Path
import sys

source = Path("motamii-cloud.js").read_text(encoding="utf-8")
errors = []

def require(condition, message):
    if not condition:
        errors.append(message)

# Le stockage payant alternatif doit rester désactivé.
require("const R2_ENABLED = false;" in source, "Le stockage R2 doit rester désactivé.")

# Le quota doit être vérifié avant tout envoi de fichier.
add_start = source.find("export async function addCloudFile(")
add_end = source.find("\nexport async function getCloudFileUrl", add_start)
add_file = source[add_start:add_end] if add_start >= 0 and add_end > add_start else ""
quota_pos = add_file.find("const quota = await getCloudStorageUsage();")
upload_pos = add_file.find("await uploadCloudObject(")
r2_upload_pos = add_file.find("await uploadR2Object(")
require(quota_pos >= 0, "L'envoi doit lire le quota avant de commencer.")
require(upload_pos > quota_pos or upload_pos < 0, "L'envoi Supabase doit suivre le contrôle du quota.")
require(r2_upload_pos > quota_pos or r2_upload_pos < 0, "Tout envoi R2 éventuel doit suivre le contrôle du quota.")

# Une réponse de quota invalide doit bloquer les envois.
usage_start = source.find("export async function getCloudStorageUsage()")
usage_end = source.find("\nexport async function addCloudNote", usage_start)
usage = source[usage_start:usage_end] if usage_start >= 0 and usage_end > usage_start else ""
for fragment, label in [
    ("734003200", "plafond attendu de 700 Mio"),
    ("Number.isSafeInteger(used)", "validation de la taille utilisée"),
    ("Number.isSafeInteger(limit)", "validation de la limite"),
    ("Number.isSafeInteger(available)", "validation de l'espace disponible"),
    ("available !== Math.max(0, limit - used)", "cohérence de l'espace disponible"),
]:
    require(fragment in usage, label + " absente du contrôle de quota.")

# Les deux chemins d'envoi doivent expliquer clairement les refus SQL.
require(source.count("MOTAMII_STORAGE_LIMIT") >= 2, "Le refus de quota doit être traité pour petits et gros fichiers.")
require(source.count("MOTAMII_STORAGE_SIZE_UNKNOWN") >= 2, "La taille inconnue doit bloquer les petits et gros fichiers.")

# La suppression définitive doit confirmer le stockage avant d'effacer la fiche.
delete_start = source.find("export async function permanentlyDeleteCloudItem(")
delete_end = source.find("\nexport async function getMyShareCode", delete_start)
delete_fn = source[delete_start:delete_end] if delete_start >= 0 and delete_end > delete_start else ""
storage_pos = delete_fn.find(".remove([current.storage_path])")
row_delete_pos = delete_fn.find(".delete().eq(\"id\", current.id)")
require("!item.deleted_at" in delete_fn, "La suppression définitive doit exiger la corbeille.")
require("await api.from(\"motamii_items\")" in delete_fn and ".select(" in delete_fn, "La fiche doit être relue côté serveur.")
require(storage_pos >= 0 and row_delete_pos > storage_pos, "Le binaire doit être supprimé avant la fiche.")

# Un seul projet Supabase est configuré pour tous les utilisateurs.
config = Path("supabase-config.js").read_text(encoding="utf-8")
cloud = source
account = Path("compte.html").read_text(encoding="utf-8")
build = Path("scripts/build-static-site.py").read_text(encoding="utf-8")
require('from "./supabase-config.js" import' in cloud or 'from "./supabase-config.js";' in cloud,
        "Le client cloud doit importer la configuration commune.")
require("SUPABASE_URL" in cloud and "SUPABASE_PUBLISHABLE_KEY" in cloud,
        "Le client cloud doit utiliser les identifiants du projet commun.")
require("motamii-supabase-public-config" not in cloud,
        "La configuration cloud ne doit plus dépendre du stockage local de chaque appareil.")
require("motamii-supabase-public-config" not in account,
        "La page de compte ne doit plus demander une configuration individuelle.")
require('from "./supabase-config.js"' in account,
        "La page de compte doit utiliser la configuration commune.")
require("SUPABASE_URL" in config and "SUPABASE_PUBLISHABLE_KEY" in config,
        "Le fichier de configuration commun doit déclarer URL et clé publique.")
require("ALLOW_SIGN_UP" in config,
        "Le propriétaire doit pouvoir contrôler les inscriptions.")
require('"supabase-config.js"' in build,
        "Le fichier de configuration commun doit être inclus dans le site publié.")
require("sb_secret_" in config and "service_role" in config,
        "Le fichier de configuration doit rappeler de ne jamais publier une clé secrète.")

if errors:
    for error in errors:
        print("ÉCHEC :", error)
    sys.exit(1)

print("OK : R2 désactivé.")
print("OK : contrôle de quota avant envoi et validation des valeurs.")
print("OK : refus de quota et de taille inconnue traités.")
print("OK : suppression du binaire avant suppression de la fiche.")
print("NOTE : tests statiques uniquement ; Supabase réel reste à tester.")
