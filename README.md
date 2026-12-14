# Motamii — espace de stockage

## Version actuelle

Ouvre `index.html` dans un navigateur récent. Tu peux ajouter des fichiers, des photos et des notes, les rechercher, les classer dans des dossiers, les prévisualiser, les télécharger, les renommer et les supprimer.

Motamii propose deux espaces distincts : un stockage local IndexedDB sur l'appareil et un espace cloud Supabase accessible après configuration et connexion. Les éléments locaux ne sont pas copiés automatiquement vers le cloud.

**Important sur les comptes et la capacité :** les comptes Motamii ont chacun leur bibliothèque privée, mais s'ils utilisent le même projet Supabase, ils partagent le quota de stockage de ce projet. Créer plusieurs comptes ne multiplie donc pas la capacité cloud et ne permet pas un stockage infini.



**Guide de mise en route :** [GUIDE_CONFIGURATION_SUPABASE.md](./GUIDE_CONFIGURATION_SUPABASE.md) — création du projet, installation du SQL, réglages du compte et tests à deux comptes. À suivre avec un parent avant d'utiliser le cloud.

**Liste de contrôle avant activation :** [TESTS_AVANT_ACTIVATION.md](./TESTS_AVANT_ACTIVATION.md) — essais d'envoi petit/gros fichier, quota partagé, corbeille, suppression définitive, concurrence et critères d'arrêt. À compléter avec un adulte avant d'utiliser de vrais fichiers.

**Mode sans paiement :** Motamii utilise Supabase Free pour le cloud. Le stockage R2 est désactivé dans l'application, car les dépassements de quotas R2 peuvent être facturés. Ne configure pas R2 si tu ne veux absolument rien payer. La capacité cloud reste limitée aux quotas gratuits Supabase.

**Protection de capacité :** Motamii prévoit un plafond applicatif commun de 700 Mio sur le bucket privé, une limite de 50 Mio par fichier, un compteur partagé et un blocage des envois lorsque la place manque. Le contrôle SQL doit être installé depuis `SUPABASE_SETUP.sql` avant tout usage cloud ; tant qu'il ne l'est pas, les envois sont bloqués. La suppression définitive d'un fichier (et non sa simple mise à la corbeille) est nécessaire pour libérer de l'espace. Détails et précautions dans le guide de configuration.

## Préparation du stockage cloud avec Supabase

Le fichier [SUPABASE_SETUP.sql](./SUPABASE_SETUP.sql) prépare :
- une table privée pour les métadonnées des fichiers et les notes ;
- les règles Row Level Security (RLS) pour isoler chaque bibliothèque, avec accès en lecture aux seuls éléments explicitement partagés ;
- les profils privés et codes d’invitation, ainsi que les autorisations révocables entre comptes ;
- un bucket Storage privé nommé `motamii-files` ;
- des règles de stockage qui isolent les fichiers dans un dossier portant l'identifiant du compte.

### Mise en place

1. Crée un projet Supabase depuis le tableau de bord officiel.
2. Ouvre **SQL Editor** dans ce projet.
3. Copie le contenu de `SUPABASE_SETUP.sql` et exécute-le.
4. Vérifie que le bucket `motamii-files` est privé et que les politiques sont actives.
5. Garde les clés secrètes côté serveur. Ne publie jamais de clé `service_role` dans le site et ne partage pas de mot de passe.

Le site dispose maintenant de la page de compte et de la couche cloud. Il faut toutefois configurer le projet, exécuter ce SQL et tester les opérations avant d’y déposer de vrais fichiers personnels.

## Stockage R2 : désactivé pour éviter toute facturation

Le code du Worker R2 est conservé dans le dépôt comme piste technique, mais l'interface et la couche cloud verrouillent actuellement son utilisation (`R2_ENABLED = false`). L'application supprime aussi toute ancienne adresse Worker enregistrée sur l'appareil. Les nouveaux fichiers cloud utilisent donc Supabase Storage uniquement.

R2 propose un quota mensuel gratuit, mais son usage au-delà de ce quota peut être facturé. Comme l'objectif est de ne rien payer, ne crée pas de bucket R2, ne déploie pas le Worker et n'ajoute pas de moyen de paiement pour cette fonctionnalité. Le guide R2 est conservé uniquement comme documentation technique.

## Sécurité

Un code ou mot de passe placé uniquement dans le JavaScript du navigateur ne protège pas un espace privé. Les règles d'accès doivent être appliquées par Supabase côté serveur. Le bucket est conçu pour rester privé. Motamii ne possède pas d'antivirus intégré : les aperçus sont limités aux images raster courantes, les autres formats sont servis en téléchargement, et chaque fichier doit rester considéré comme potentiellement dangereux tant qu'il n'a pas été vérifié par la protection de l'appareil. Les liens R2 signés expirent après 2 minutes ; un lien déjà délivré peut rester utilisable jusqu'à cette expiration, même après révocation d'un partage.


## Préparation de l'authentification

Deux fichiers de base sont disponibles :
- `supabase-config.example.js` : modèle de configuration sans aucune clé réelle ;
- `supabase-auth.js` : fonctions de connexion, déconnexion, lecture de session et inscription contrôlée.

Ce module est conservé comme base technique. La page `compte.html` utilise la configuration publique enregistrée sur l'appareil et gère la connexion et la création de compte. Ne publie jamais de clé secrète ou `service_role`.

N'utilise jamais de clé `service_role` dans le navigateur. Ne partage aucun mot de passe ou secret dans une conversation.


## Page de compte

La page `compte.html` fournit une interface de connexion et de création de compte Supabase. Le lien **Mon compte** est présent dans l'en-tête de `index.html`.

La page demande l'URL Supabase et la clé publique publishable/anon, puis les conserve dans le stockage local du navigateur. Le mot de passe n'est pas enregistré par cette page. La création de compte peut être soumise à la confirmation d'adresse e-mail selon les réglages Supabase.

La page de compte est reliée à l'authentification utilisée par l'espace cloud. La configuration Supabase doit être renseignée sur chaque appareil utilisé.

## Hébergement

L'hébergement envisagé est **Cloudflare Pages** (adresse gratuite en `pages.dev`), avec le dépôt GitHub comme source. Le site n'est pas encore déployé : la publication attendra l'accord explicite du propriétaire du projet et la configuration avec un adulte. Dans la version sans paiement, Supabase Free gère les comptes, les métadonnées et les fichiers via son bucket privé ; **R2 reste désactivé**. N'ajoute aucun moyen de paiement et ne passe à aucune offre payante. Les quotas gratuits peuvent évoluer et ne garantissent ni stockage illimité ni gratuité à vie.


## Couche de stockage cloud

Le fichier `motamii-cloud.js` ajoute les opérations Supabase privées :
- vérifier la session du compte connecté ;
- lister les métadonnées des éléments du compte ;
- ajouter des notes et téléverser des fichiers dans le bucket privé ;
- télécharger un fichier privé ;
- modifier le nom/le dossier d'un élément ;
- supprimer un élément et se déconnecter.

Le module applique les requêtes à l'utilisateur connecté et s'appuie sur les politiques RLS et Storage définies dans `SUPABASE_SETUP.sql`.

La partie cloud de `index.html` appelle désormais ce service. Le stockage IndexedDB local reste séparé et ne se copie pas automatiquement dans le cloud. Les opérations réelles restent à tester après configuration de Supabase.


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

La zone cloud accepte plusieurs fichiers dans une même sélection, affiche le nombre et le poids total, puis indique la progression fichier par fichier. Les cartes cloud affichent le type, le poids et la date. Seules les images raster courantes (PNG, JPEG, GIF, WebP et AVIF) peuvent être prévisualisées ; les PDF, sons, vidéos, SVG, archives et autres formats restent en téléchargement.

Sans Worker R2 configuré, les fichiers cloud utilisent Supabase Storage : envoi standard jusqu'à 6 MiB, puis envoi reprenable TUS par blocs de 6 MiB. Avec le Worker R2, les envois jusqu'à 6 MiB passent en une requête et les fichiers plus grands sont découpés en parties séquentielles de 8 MiB ; chaque partie est envoyée séparément. La taille maximale réelle dépend toujours des réglages et de l'offre active. Les quotas et limites Supabase s'appliquent aux fichiers qui y sont stockés ; R2 a ses propres quotas. Consulte les [limites de taille Supabase](https://supabase.com/docs/guides/storage/uploads/file-limits) et la [documentation des envois reprenables](https://supabase.com/docs/guides/storage/uploads/resumable-uploads). Les gros fichiers ne sont pas illimités : vérifie les quotas avant de stocker des jeux volumineux.


## Catégories, recherche et classement cloud

Les fichiers et notes du cloud peuvent être classés par catégorie : jeu complet, projet Scratch, images, sons, vidéos, textures, documents, archives ZIP ou autres. La bibliothèque propose une recherche dans les noms, dossiers et notes, un filtre par catégorie et un tri par date, nom ou taille. La colonne `category` doit être ajoutée à une base déjà créée en exécutant la migration à la fin de `SUPABASE_SETUP.sql`.


## Tableau de bord cloud

Le tableau de bord affiche le nombre d'éléments de l'Espace Idées, le nombre d'éléments de Fichiers de jeux, le nombre de fichiers et le volume total des fichiers cloud. Des liens rapides permettent d'ouvrir directement chacun des deux espaces. Les chiffres sont chargés depuis le compte connecté et se mettent à jour lors de l'actualisation de la bibliothèque.

## Sécurité du compte

La page `compte.html` vérifie que l'adresse du projet est une URL HTTPS Supabase standard et refuse les clés identifiées comme `service_role` ou `sb_secret`. Seule une clé publique publishable/anon doit être utilisée dans le navigateur. La page propose aussi une demande de réinitialisation du mot de passe et une déconnexion de la session sur l'appareil.

Le SQL active et force RLS sur la table, retire les privilèges SQL du rôle `anon`, accorde les opérations nécessaires au rôle `authenticated` et ajoute un index pour les listes par espace et catégorie. Les politiques RLS restent indispensables : ne les désactive jamais. Le bucket de fichiers doit rester privé.

Fais configurer et vérifier le projet Supabase avec un parent. Dans les réglages Auth de Supabase, garde la confirmation d'adresse e-mail activée et limite les inscriptions si l'espace doit rester privé. Pour la récupération du mot de passe, ajoute l'adresse de la page `compte.html` aux URL de redirection autorisées du projet. N'envoie jamais de mot de passe ni de clé secrète dans une conversation ou dans le dépôt GitHub.

Attention : ces changements de code et le SQL doivent encore être appliqués et testés dans le vrai projet Supabase avant de considérer le cloud comme opérationnel.

## Partage privé entre comptes

Chaque compte possède un code Motamii individuel généré par Supabase. Le propriétaire peut partager un élément précis en saisissant le code de l'autre compte depuis le bouton **Partager** de sa carte. Les fichiers et notes reçus apparaissent dans **Éléments partagés avec moi** ; le destinataire peut lire les notes et télécharger les fichiers. Seules les images raster courantes peuvent être prévisualisées ; les autres formats restent en téléchargement. Le destinataire ne peut pas modifier ni supprimer l'original.

Le propriétaire voit ses partages envoyés et peut utiliser **Retirer l'accès**. Le partage est limité à l'élément choisi : aucun lien public n'est créé et le bucket Storage reste privé. Le SQL crée les profils, les codes, la table de partages, les fonctions RPC contrôlées et les politiques RLS/Storage correspondantes. Les comptes existants reçoivent aussi un profil lors de l'exécution du script.

Pour activer cette fonction, exécute à nouveau l'intégralité de `SUPABASE_SETUP.sql` dans le SQL Editor Supabase. Le script utilise des créations conditionnelles et remplace les politiques/fonctions concernées. Les deux personnes doivent disposer de leur propre compte Motamii et avoir configuré le même projet Supabase sur leur appareil. Ne partage ton code qu'avec une personne de confiance : il sert à identifier ton compte pour les invitations.

**À vérifier avant usage réel :** créer deux comptes de test, copier le code du destinataire, partager un fichier et une note, vérifier que le second compte ne peut que les lire/télécharger, puis retirer l'accès et confirmer que le téléchargement échoue. Ces tests n'ont pas encore été exécutés sur un projet Supabase réel.

## Sauvegardes et récupération

Dans l'espace cloud, le bouton **Exporter mes notes et mon inventaire** télécharge un fichier JSON contenant les notes personnelles et la liste descriptive des fichiers. Ce manifeste ne contient pas les fichiers eux-mêmes. Pour une vraie copie des contenus, télécharge chaque fichier depuis Motamii et conserve les copies sur un autre appareil ou support. Vérifie que les copies s'ouvrent. Les fichiers partagés reçus ne sont pas inclus dans l'export personnel. Les téléchargements cloud comparent maintenant la taille reçue à la taille enregistrée. Les petits envois réessaient jusqu'à trois fois en cas d'erreur. Les gros envois Supabase utilisent TUS ; avec R2, ils passent par des parties multipart séquentielles.

La suppression définitive cloud vérifie à nouveau côté serveur que l'élément appartient au compte connecté et se trouve dans la corbeille. Pour un fichier, Motamii demande d'abord au stockage de supprimer le contenu, puis supprime sa fiche. Si le stockage refuse, la fiche et ses partages restent dans la corbeille. Si le contenu est supprimé mais que la suppression de la fiche échoue ensuite, la fiche reste dans la corbeille et Motamii affiche un message pour relancer l'opération. Cette protection réduit le risque de perte de métadonnées, mais ne remplace pas une sauvegarde indépendante.

### Reprise après un envoi échoué

Lors d'un envoi multiple, Motamii conserve maintenant dans le sélecteur les fichiers qui ont échoué, lorsque le navigateur autorise cette opération. Les fichiers déjà envoyés ne sont pas ajoutés à nouveau à cette sélection. L'utilisateur peut ainsi relancer l'envoi des seuls fichiers en échec sans devoir les rechercher. Si le navigateur ne permet pas de conserver la sélection, Motamii l'indique et il faut sélectionner à nouveau les fichiers concernés.

### Sauvegarde complète ZIP

Le bouton **Créer une sauvegarde complète ZIP** prépare une archive qui contient les notes au format texte, les fichiers cloud personnels téléchargés et un manifeste JSON. Les fichiers sont récupérés un par un ; les erreurs de téléchargement sont consignées dans `download_failures` du manifeste afin qu'une archive partielle ne soit pas confondue avec une sauvegarde complète. La taille réelle de chaque fichier téléchargé est comparée à celle enregistrée ; seuls les fichiers vérifiés sont inscrits dans la liste restaurable du manifeste. Les fichiers partagés reçus ne sont pas inclus. La création d'une archive peut demander beaucoup de mémoire au navigateur, surtout avec de gros jeux ; Motamii limite actuellement la sauvegarde ZIP à 100 Mio de fichiers cumulés et affiche un avertissement à partir de 40 Mio. Cette limite vise à réduire la charge sur l'appareil. Après chaque export, ouvre le ZIP, vérifie les fichiers et conserve une copie sur un autre support. Cette fonction n'est pas une sauvegarde automatique ni une garantie contre toute perte de données.

### Restaurer une sauvegarde ZIP

Dans **Protéger mes données**, sélectionne une archive créée par Motamii puis utilise **Vérifier et restaurer cette sauvegarde**. Avant de lire le manifeste ou d'extraire les fichiers, Motamii contrôle les tailles annoncées dans l'archive : le contenu décompressé total ne doit pas dépasser 100 Mio et le manifeste JSON ne doit pas dépasser 2 Mio. Une archive invalide ou au-delà de ces limites est refusée pour limiter les risques de surcharge mémoire. Motamii vérifie ensuite le format et l'identifiant du compte d'origine, puis ajoute les notes et les fichiers à ce compte sans supprimer les éléments déjà présents. Les éléments restaurés portent la mention « (restauré) » pour les distinguer. Si le manifeste indique des téléchargements échoués, Motamii affiche leur nombre et demande confirmation avant de commencer : tu peux annuler la restauration. Les fichiers manquants, altérés ou refusés par les limites du stockage sont signalés comme échecs ; une restauration partielle ne doit pas être considérée comme complète. Garde toujours le ZIP original jusqu'à avoir vérifié les éléments restaurés. Cette fonction doit encore être testée dans un navigateur avec un projet Supabase réel.

### Limites et gros fichiers

Sans Worker R2, l'envoi Supabase utilise l'envoi standard jusqu'à 6 Mio, puis TUS reprenable par morceaux. Avec le Worker R2, les fichiers jusqu'à 6 Mio passent en envoi standard et les plus gros sont découpés en parties de 8 Mio. Le formulaire avertit avant l'envoi des fichiers dépassant 50 Mo : c'est la limite habituelle par fichier du forfait gratuit Supabase, mais la limite réelle dépend de l'offre et des réglages du projet. Cette limite ne s'applique pas de la même façon aux fichiers stockés sur R2, qui a ses propres quotas et limites. Motamii ne promet donc pas un espace illimité.

### Protection de l'appareil pendant les grosses opérations

Motamii envoie les fichiers cloud un par un ; les gros envois Supabase utilisent des morceaux de 6 Mio, tandis que les envois R2 utilisent des parties de 8 Mio. La création d'une sauvegarde ZIP complète est volontairement limitée à 100 Mio de fichiers cumulés et affiche un avertissement dès 40 Mio. L'archive est assemblée sans recompression (mode STORE) pour éviter de solliciter inutilement le processeur, car les médias et archives sont généralement déjà compressés. La restauration accepte des ZIP de 100 Mio maximum et vérifie aussi la taille totale annoncée dans l'inventaire avant de commencer. Pour des bibliothèques plus volumineuses, préfère télécharger les fichiers individuellement et conserver une copie sur un autre support. Ces limites réduisent la charge, mais ne garantissent pas une température précise : ferme les autres applications et arrête si l'appareil devient anormalement chaud ou ralentit fortement.

L'envoi cloud propose aussi « Arrêter après le fichier en cours » : le transfert actuel se termine, puis les fichiers suivants restent sélectionnés au lieu de démarrer. Cela évite d'enchaîner de nombreux transferts si l'appareil chauffe ou ralentit ; ce bouton n'interrompt pas instantanément le transfert déjà commencé.

### Corbeille cloud

La suppression depuis la bibliothèque cloud déplace désormais l'élément dans la corbeille en renseignant `deleted_at`. La corbeille permet de restaurer un élément ou de le supprimer définitivement. Les fichiers restent dans le bucket privé et continuent donc à occuper du quota tant qu'ils ne sont pas supprimés définitivement. Il n'y a pas de purge automatique. Les destinataires d'un partage ne peuvent plus consulter ni télécharger un élément pendant qu'il est dans la corbeille ; la restauration réactive l'accès qui existait auparavant. Cette fonction concerne les éléments cloud, pas les éléments enregistrés uniquement dans le navigateur.

**Mise à jour d'un projet Supabase déjà configuré :** exécute à nouveau le fichier complet `SUPABASE_SETUP.sql` dans le SQL Editor afin d'ajouter la colonne `deleted_at` et les règles qui masquent les éléments supprimés aux personnes avec qui ils étaient partagés. Le script est prévu pour être réexécuté.

Pour les fichiers Supabase, les aperçus et téléchargements depuis la bibliothèque utilisent des liens signés temporaires du bucket privé, valables 10 minutes. Pour les fichiers R2, les liens signés par le Worker expirent après 2 minutes. Le navigateur peut ainsi lire ou télécharger directement le fichier au lieu de créer d'abord une copie Blob complète en mémoire dans la page. Un lien déjà créé peut rester utilisable jusqu'à son expiration, même si le partage est retiré entre-temps. Les sauvegardes ZIP restent une opération locale en mémoire, d'où leurs limites spécifiques.

### Vérifications automatiques du code

À chaque push ou pull request, GitHub Actions vérifie la syntaxe des fichiers JavaScript et des scripts intégrés à `index.html`. Cela aide à repérer les erreurs de syntaxe avant qu'elles arrivent sur le site. Ce contrôle ne remplace pas les essais réels dans un navigateur ni les tests de connexion à Supabase.
