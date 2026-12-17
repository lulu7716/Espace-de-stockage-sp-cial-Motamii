# Motamii Drive — plan de migration vers le compte central

État : préparation uniquement. Ce document ne modifie aucune base Supabase et ne change aucune configuration de connexion.

## Objectif

Conserver Drive dans son dépôt séparé, conformément à l'architecture Motamii, tout en utilisant le même projet Supabase Auth que Studio et Word :

- Projet central : `cpfwenqcdpectkidqykd`
- Identité commune : `auth.users.id`
- Profil commun : `public.motamii_profiles`
- Application Drive : dépôt séparé, avec ses tables et son bucket privés.

Le projet configuré actuellement dans Drive est `okevhmzimpnwbxlcmeve`. Il n'a pas encore été inspecté car il n'est pas accessible dans l'espace Supabase connecté. Il faut donc considérer ses comptes, objets Storage et tables comme des données potentiellement existantes.

## Audit du SQL existant

Le fichier `SUPABASE_SETUP.sql` prévoit notamment :

- `public.motamii_items` pour les fichiers et notes ;
- le bucket privé `motamii-files` ;
- des politiques RLS basées sur `auth.uid()` ;
- le partage d'éléments entre comptes via `motamii_shares` ;
- une limite de taille et des contrôles sur Storage.

Ce SQL ne doit pas être exécuté tel quel sur le projet central.

### Incompatibilités et risques identifiés

1. **Collision du profil commun.** Le SQL recrée `public.motamii_profiles` avec une colonne `share_code`. La table centrale existe déjà et son schéma est celui du profil partagé. Le `CREATE TABLE IF NOT EXISTS` ne rajouterait pas cette colonne ; l'insertion et les fonctions qui attendent `share_code` échoueraient.
2. **Collision du déclencheur Auth.** Le SQL redéfinit `public.motamii_create_profile()` et remplace le déclencheur `motamii_auth_profile`. Il ne faut pas écraser le mécanisme central qui crée les profils.
3. **Politiques Storage trop globales pour être appliquées sans vérification.** Les politiques existantes sur `storage.objects` sont supprimées par leur nom avant d'être recréées. Il faut inventorier les politiques du projet central et utiliser des noms strictement propres à Drive.
4. **Quota global.** Les fonctions de quota calculent l'usage de tout le bucket et imposent une limite commune de 700 Mio, pas un quota individuel par compte. Cette règle doit être confirmée et conçue explicitement avant activation.
5. **Partage et fonctions privilégiées.** Les fonctions `SECURITY DEFINER` et leurs droits d'exécution doivent être revus avec des contrôles d'identité stricts, un `search_path` fixe et des permissions minimales.
6. **Migration des fichiers.** Les chemins Storage doivent être remappés vers les UUID des utilisateurs centraux ; il faut préserver les métadonnées et vérifier chaque fichier avant de basculer l'application.

## Architecture cible proposée

- Réutiliser exclusivement `auth.users.id` du projet central comme identifiant propriétaire.
- Garder `public.motamii_profiles` comme profil global, sans le redéfinir depuis Drive.
- Stocker les codes de partage dans une table Drive distincte, par exemple `public.motamii_drive_share_codes`, avec une relation 1:1 vers `auth.users`.
- Créer les tables Drive avec un préfixe propre à Drive lorsque cela évite les collisions ; conserver `motamii_items` seulement après vérification qu'elle n'existe pas déjà dans le projet central.
- Créer un bucket privé dédié à Drive et des politiques RLS/Storage nommées `drive_...`, limitées au propriétaire ou au partage explicitement autorisé.
- N'exposer aucune clé `service_role` ou clé secrète dans le navigateur.

## Ordre obligatoire avant bascule

1. Obtenir l'accès au véritable projet source `okevhmzimpnwbxlcmeve`.
2. Inventorier en lecture seule : utilisateurs Auth, tables, politiques RLS, buckets, objets, tailles et chemins.
3. Faire une sauvegarde vérifiable de la base et des fichiers ; conserver un relevé de correspondance des UUID.
4. Inventorier le projet central pour confirmer les tables, triggers, policies et buckets déjà présents.
5. Préparer une migration SQL Drive dédiée, sans modifier le profil central ni son trigger Auth.
6. Tester la migration sur un environnement de test, puis valider les accès avec deux comptes de test.
7. Migrer les fichiers et métadonnées, comparer les nombres et tailles, puis seulement basculer la configuration Drive.
8. Garder l'ancien projet intact jusqu'à validation complète et possibilité de retour arrière.

## État actuel

- Dépôt Drive : accessible en lecture/écriture.
- Projet source Supabase `okevhmzimpnwbxlcmeve` : accès non disponible.
- Projet central : profil partagé déjà présent ; aucune table Drive ni bucket Drive n'a été créée par cette étape.
- Migration, copie de fichiers, suppression et changement de configuration : **non effectués**.

## Prochaine action bloquante

Donner accès au projet Supabase `okevhmzimpnwbxlcmeve` dans l'espace connecté. Ne pas transmettre de mot de passe ni de clé secrète dans GitHub ou dans la conversation.
