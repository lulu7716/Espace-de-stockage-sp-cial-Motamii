# Configuration du stockage R2 de Motamii

> À effectuer avec un parent ou un adulte de confiance. Ne partage jamais un mot de passe, un jeton ou une clé secrète dans une conversation ou dans GitHub.

## Architecture

- Cloudflare Pages héberge les pages statiques.
- Cloudflare R2 conserve les fichiers binaires privés (images, sons, vidéos, archives et fichiers de jeux).
- Supabase conserve les comptes, notes, métadonnées, dossiers et autorisations de partage.
- Le Worker Cloudflare sert de passerelle : il vérifie la session Supabase avant chaque opération R2.

Le bucket R2 doit rester privé. Ne crée aucun domaine public pour le bucket.

## 1. Créer le bucket R2

1. Ouvrir le tableau de bord Cloudflare avec un adulte.
2. Aller dans **R2 Object Storage** et créer un bucket nommé `motamii-files`.
3. Ne pas activer l'accès public.

## 2. Déployer le Worker

Depuis le dossier `cloudflare-worker`, déployer le Worker avec Wrangler (ou créer un Worker et importer `src/index.js`).

Le fichier `wrangler.toml` déclare le binding `MOTAMII_BUCKET` vers `motamii-files`.

Configurer les variables/secrets du Worker :
- `SUPABASE_URL` : URL du projet Supabase.
- `SUPABASE_ANON_KEY` : clé publique publishable/anon Supabase. Jamais de clé service_role.
- `ALLOWED_ORIGIN` : origine exacte du site Motamii après déploiement, par exemple `https://motamii.pages.dev`.

Le Worker doit être accessible en HTTPS. Ne colle pas de jeton ou de clé dans GitHub.

## 3. Supabase reste nécessaire

Conserve le projet Supabase, ses tables, les politiques RLS et les fonctions de partage. Les métadonnées des fichiers restent dans `motamii_items`. Le Worker vérifie le jeton Supabase de l'utilisateur et interroge cette table avec ce jeton pour autoriser la lecture d'un fichier personnel ou partagé.

## 4. Limites et précautions

- Le stockage R2 gratuit est soumis aux quotas et aux conditions Cloudflare ; il n'est pas illimité ni garanti gratuit pour toujours.
- La taille maximale d'un fichier dépend aussi du navigateur, du Worker et de l'interface Motamii.
- Les fichiers déjà présents dans Supabase Storage ne sont pas déplacés automatiquement vers R2. Il faudra prévoir une migration contrôlée et vérifier chaque fichier avant suppression de l'ancienne copie.
- Les comptes, partages et données existants ne doivent pas être supprimés pendant la migration.
- Avant d'utiliser de vrais fichiers, tester avec deux comptes de démonstration : accès personnel, partage, révocation, corbeille, suppression définitive et refus d'accès entre comptes.

## État actuel

Le Worker de base et sa configuration sont présents dans le dépôt. Le raccordement complet de l'interface Motamii, le déploiement Cloudflare, les secrets et les tests réels restent à faire. Ne considère pas le stockage R2 comme actif tant que ces étapes ne sont pas terminées.
