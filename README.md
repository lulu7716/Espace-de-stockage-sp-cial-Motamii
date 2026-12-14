# Motamii — espace de stockage

## Version actuelle

Ouvre `index.html` dans un navigateur récent. Tu peux ajouter des fichiers, des photos et des notes, les rechercher, les classer dans des dossiers, les prévisualiser, les télécharger, les renommer et les supprimer.

La version actuelle conserve les éléments dans IndexedDB, sur l'appareil utilisé. Elle ne synchronise pas encore les données entre appareils.

## Préparation du stockage cloud avec Supabase

Le fichier [SUPABASE_SETUP.sql](./SUPABASE_SETUP.sql) prépare :
- une table privée pour les métadonnées des fichiers et les notes ;
- les règles Row Level Security (RLS) pour que chaque compte ne puisse lire et modifier que ses propres éléments ;
- un bucket Storage privé nommé `motamii-files` ;
- des règles de stockage qui isolent les fichiers dans un dossier portant l'identifiant du compte.

### Mise en place

1. Crée un projet Supabase depuis le tableau de bord officiel.
2. Ouvre **SQL Editor** dans ce projet.
3. Copie le contenu de `SUPABASE_SETUP.sql` et exécute-le.
4. Vérifie que le bucket `motamii-files` est privé et que les politiques sont actives.
5. Garde les clés secrètes côté serveur. Ne publie jamais de clé `service_role` dans le site et ne partage pas de mot de passe.

Cette étape prépare la base sécurisée, mais ne connecte pas encore le site à Supabase. L'intégration nécessitera ensuite l'URL du projet et la clé publique `anon`/publishable, ainsi qu'un système d'authentification correctement configuré. Ne dépose pas de fichiers personnels ou sensibles tant que l'intégration et les tests de sécurité ne sont pas terminés.

## Sécurité

Un code ou mot de passe placé uniquement dans le JavaScript du navigateur ne protège pas un espace privé. Les règles d'accès doivent être appliquées par Supabase côté serveur. Le bucket est conçu pour rester privé.
