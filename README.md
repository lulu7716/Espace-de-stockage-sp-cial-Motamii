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


## Préparation de l'authentification

Deux fichiers de base sont disponibles :
- `supabase-config.example.js` : modèle de configuration sans aucune clé réelle ;
- `supabase-auth.js` : fonctions de connexion, déconnexion, lecture de session et inscription contrôlée.

L'inscription est volontairement désactivée (`ALLOW_SIGN_UP = false`). Le module n'est pas encore relié à l'interface ni aux opérations de fichiers. Pour l'activer, il faudra créer un projet Supabase, copier le modèle en `supabase-config.js`, renseigner uniquement l'URL et la clé publique, puis vérifier les réglages d'authentification et les politiques de sécurité. Le fichier personnel `supabase-config.js` ne doit pas être publié dans GitHub.

N'utilise jamais de clé `service_role` dans le navigateur. Ne partage aucun mot de passe ou secret dans une conversation.


## Page de compte

La page `compte.html` fournit une interface de connexion et de création de compte Supabase. Le lien **Mon compte** est présent dans l'en-tête de `index.html`.

La page demande l'URL Supabase et la clé publique publishable/anon, puis les conserve dans le stockage local du navigateur. Le mot de passe n'est pas enregistré par cette page. La création de compte peut être soumise à la confirmation d'adresse e-mail selon les réglages Supabase.

**Limite actuelle :** l'authentification est une première brique indépendante. Elle n'a pas encore été reliée à l'affichage ni aux opérations de fichiers dans `index.html`. Les fichiers restent stockés localement sur l'appareil. Ne considère pas encore Motamii comme un coffre-fort cloud.

## Hébergement gratuit

Le site statique peut être publié gratuitement avec GitHub Pages si cette option est activée pour le dépôt. Supabase propose également une offre gratuite avec des quotas et conditions susceptibles d'évoluer. L'hébergement gratuit ne signifie pas stockage illimité : il faudra surveiller les limites de stockage et de trafic.


## Couche de stockage cloud (préparation)

Le fichier `motamii-cloud.js` ajoute les opérations Supabase privées :
- vérifier la session du compte connecté ;
- lister les métadonnées des éléments du compte ;
- ajouter des notes et téléverser des fichiers dans le bucket privé ;
- télécharger un fichier privé ;
- modifier le nom/le dossier d'un élément ;
- supprimer un élément et se déconnecter.

Le module applique les requêtes à l'utilisateur connecté et s'appuie sur les politiques RLS et Storage définies dans `SUPABASE_SETUP.sql`.

**À ne pas confondre avec une synchronisation déjà active :** cette couche est créée, mais l'interface principale utilise encore IndexedDB et n'appelle pas encore ces fonctions. La prochaine étape sera de relier les boutons et l'affichage à ce service, puis de tester les opérations avec deux comptes de test autorisés. N'utilise pas de vrais fichiers privés avant ces tests.


## Interface cloud reliée

L'interface principale contient maintenant un panneau **Mon espace cloud** relié à `motamii-cloud.js`. Après configuration de Supabase et connexion, elle permet :
- d'envoyer un fichier ou une photo dans le bucket privé ;
- d'ajouter et consulter des notes cloud ;
- de recharger la liste des éléments du compte ;
- de télécharger les fichiers cloud ;
- de modifier le nom et le dossier, ou de supprimer un élément.

Le stockage local existant reste séparé et n'est pas effacé ni transféré automatiquement. Le panneau cloud ne fonctionnera qu'une fois le projet Supabase créé, le script SQL exécuté et la configuration publique renseignée sur la page **Mon compte**. Cette liaison est une première intégration à tester : ne l'utilise pas encore pour des documents importants ou confidentiels.


## Deux espaces distincts : idées et jeux

L'interface cloud est organisée en deux bibliothèques séparées :
- **Espace Idées** : notes, images d'inspiration, captures et concepts de jeux ;
- **Fichiers de jeux** : projets, archives ZIP, ressources et autres fichiers de jeux.

Lors de l'ajout d'un fichier ou d'une note dans le cloud, choisis sa destination. Les éléments sont ensuite affichés dans le bon espace. Le champ `area` est ajouté à la table `motamii_items` ; pour un projet Supabase déjà créé, exécute la migration présente à la fin de `SUPABASE_SETUP.sql` dans le SQL Editor. Cette évolution ne supprime pas les éléments existants : ils sont classés par défaut dans **Fichiers de jeux** et peuvent ensuite être réorganisés.

Les limites de taille et de stockage restent celles du projet Supabase et du navigateur pour le stockage local. Le cloud n'est pas illimité ; vérifie les quotas de ton offre avant d'y envoyer de gros jeux. Le lancement direct d'un jeu depuis Motamii n'est pas encore implémenté : cette version sert à stocker et télécharger les fichiers.


## Bibliothèque de fichiers et gros envois

La zone cloud accepte plusieurs fichiers dans une même sélection, affiche le nombre et le poids total, puis indique la progression fichier par fichier. Les cartes cloud affichent le type, le poids et la date ; les images, PDF, sons et vidéos pris en charge peuvent être prévisualisés sans rendre le bucket public.

Pour les fichiers jusqu'à 6 MiB, Motamii utilise l'envoi standard. Au-delà, il utilise les envois reprenables TUS en morceaux de 6 MiB, avec tentatives automatiques en cas de coupure. La taille maximale réelle dépend toujours des réglages et de l'offre Supabase : le forfait Free limite actuellement la taille d'un fichier à 50 MB, et le stockage total est lui aussi soumis à quota. Consulte les [limites de taille officielles](https://supabase.com/docs/guides/storage/uploads/file-limits) et la [documentation des envois reprenables](https://supabase.com/docs/guides/storage/uploads/resumable-uploads). Les gros fichiers ne sont pas illimités et il faut vérifier les quotas avant de stocker des jeux volumineux.


## Catégories, recherche et classement cloud

Les fichiers et notes du cloud peuvent être classés par catégorie : jeu complet, projet Scratch, images, sons, vidéos, textures, documents, archives ZIP ou autres. La bibliothèque propose une recherche dans les noms, dossiers et notes, un filtre par catégorie et un tri par date, nom ou taille. La colonne `category` doit être ajoutée à une base déjà créée en exécutant la migration à la fin de `SUPABASE_SETUP.sql`.


## Tableau de bord cloud

Le tableau de bord affiche le nombre d'éléments de l'Espace Idées, le nombre d'éléments de Fichiers de jeux, le nombre de fichiers et le volume total des fichiers cloud. Des liens rapides permettent d'ouvrir directement chacun des deux espaces. Les chiffres sont chargés depuis le compte connecté et se mettent à jour lors de l'actualisation de la bibliothèque.

## Sécurité du compte

La page `compte.html` vérifie que l'adresse du projet est une URL HTTPS Supabase standard et refuse les clés identifiées comme `service_role` ou `sb_secret`. Seule une clé publique publishable/anon doit être utilisée dans le navigateur. La page propose aussi une demande de réinitialisation du mot de passe et une déconnexion de la session sur l'appareil.

Le SQL active et force RLS sur la table, retire les privilèges SQL du rôle `anon`, accorde les opérations nécessaires au rôle `authenticated` et ajoute un index pour les listes par espace et catégorie. Les politiques RLS restent indispensables : ne les désactive jamais. Le bucket de fichiers doit rester privé.

Fais configurer et vérifier le projet Supabase avec un parent. Dans les réglages Auth de Supabase, garde la confirmation d'adresse e-mail activée et limite les inscriptions si l'espace doit rester privé. Pour la récupération du mot de passe, ajoute l'adresse de la page `compte.html` aux URL de redirection autorisées du projet. N'envoie jamais de mot de passe ni de clé secrète dans une conversation ou dans le dépôt GitHub.

Attention : ces changements de code et le SQL doivent encore être appliqués et testés dans le vrai projet Supabase avant de considérer le cloud comme opérationnel.