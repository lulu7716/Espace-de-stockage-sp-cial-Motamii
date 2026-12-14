# Documentation technique R2 de Motamii — fonctionnalité désactivée

> **Ne suis pas ce guide pour la configuration actuelle.** R2 est désactivé dans l'application afin de respecter l'objectif zéro paiement. Les dépassements du quota R2 peuvent être facturés. Ne crée pas de bucket, ne déploie pas ce Worker et n'ajoute aucun moyen de paiement pour Motamii. Cette page est conservée comme note technique uniquement.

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

Le fichier `wrangler.toml` déclare le binding `MOTAMII_BUCKET` vers `motamii-files`. Le Worker contient les routes de téléversement simple, de téléchargement protégé, de suppression définitive et de téléversement multipart fractionné. Les parties sont envoyées séquentiellement par blocs de 8 Mio.

Configurer les variables/secrets du Worker :
- `SUPABASE_URL` : URL du projet Supabase.
- `SUPABASE_ANON_KEY` : clé publique publishable/anon Supabase. Jamais de clé service_role.
- `ALLOWED_ORIGIN` : origine exacte du site Motamii après déploiement, par exemple `https://motamii.pages.dev`.
- `DOWNLOAD_SIGNING_SECRET` : secret aléatoire d'au moins 32 caractères, à enregistrer comme secret Worker (par exemple avec `wrangler secret put DOWNLOAD_SIGNING_SECRET`). Ne le mets jamais dans GitHub, le navigateur ou une conversation.

Le Worker doit être accessible sur une adresse HTTPS `*.workers.dev`. Après le déploiement, copie cette adresse dans **Mon compte → Adresse du Worker Cloudflare** sur chaque appareil utilisé. L’application refuse les autres domaines afin de ne pas transmettre ton jeton de connexion à un serveur non vérifié. Ne colle pas de jeton ou de clé dans GitHub.

Avant d'activer le Worker, exécuter la version à jour de `SUPABASE_SETUP.sql`. Elle ajoute `storage_provider` avec la valeur par défaut `supabase` : les fichiers existants restent donc identifiés comme anciens fichiers Supabase. Les nouveaux fichiers R2 seront marqués `r2` par l'application après son raccordement.

## 3. Supabase reste nécessaire

Conserve le projet Supabase, ses tables, les politiques RLS et les fonctions de partage. Les métadonnées des fichiers restent dans `motamii_items`. Le Worker vérifie le jeton Supabase de l'utilisateur et interroge cette table avec ce jeton pour autoriser la lecture d'un fichier personnel ou partagé.

## 4. Limites et précautions

- Le quota R2 gratuit est soumis aux conditions Cloudflare ; au-delà, des frais peuvent s'appliquer. C'est la raison pour laquelle R2 est désactivé dans la version sans paiement.
- Le Worker utilise des blocs de 8 Mio. R2 impose au moins 5 Mio pour chaque partie multipart sauf la dernière.
- Les envois simples sont limités à 6 Mio ; les envois plus gros passent par des blocs multipart plafonnés à 8 Mio chacun. Le Worker limite aussi la taille des données JSON de finalisation.
- Cloudflare Free limite chaque requête entrante vers un Worker à 100 Mo : les blocs séparés évitent de dépasser cette limite pour un fichier complet, mais chaque bloc reste soumis à la limite de requête.
- R2 multipart peut techniquement aller jusqu'à 5 Tio par objet, mais cela ne signifie pas que l'offre gratuite fournit cette capacité : les quotas gratuits restent limités.
- Les fichiers déjà présents dans Supabase Storage ne sont pas déplacés automatiquement vers R2. Il faudra prévoir une migration contrôlée et vérifier chaque fichier avant suppression de l'ancienne copie.
- Les comptes, partages et données existants ne doivent pas être supprimés pendant la migration.
- Avant d'utiliser de vrais fichiers, tester avec deux comptes de démonstration : accès personnel, partage, révocation, corbeille, suppression définitive et refus d'accès entre comptes.
- Motamii ne contient pas d'antivirus. Les aperçus sont limités aux images raster courantes ; les autres fichiers sont téléchargés comme pièces jointes. Cette précaution ne garantit pas qu'un fichier soit sans danger : n'ouvre que les fichiers de confiance et utilise la protection à jour de l'appareil.

## État actuel

Le Worker et sa configuration restent dans le dépôt, mais l'interface et `motamii-cloud.js` verrouillent R2 avec `R2_ENABLED = false`. Toute adresse Worker précédemment enregistrée est supprimée du stockage local de l'appareil. La version actuelle utilise Supabase Storage uniquement. Ne déploie pas le Worker et ne configure pas R2 tant que l'objectif est de ne rien payer.
