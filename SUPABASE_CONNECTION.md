# Connecter Motamii à Supabase

Ce guide prépare la connexion. Il ne faut pas inventer de clés ni les publier dans GitHub.

## 1. Créer le projet

1. Ouvre https://supabase.com/ et connecte-toi avec l'accord du titulaire du compte.
2. Crée un nouveau projet nommé `motamii`.
3. Choisis une région proche de tes utilisateurs.
4. Utilise un mot de passe unique et garde-le privé. Ne le colle jamais dans une conversation ni dans un fichier du dépôt.

## 2. Installer la base sécurisée

1. Dans le tableau de bord Supabase, ouvre **SQL Editor**.
2. Ouvre le fichier [SUPABASE_SETUP.sql](./SUPABASE_SETUP.sql) dans ce dépôt.
3. Copie son contenu dans une nouvelle requête SQL et exécute-la.
4. Dans **Storage**, vérifie que le bucket `motamii-files` existe et qu'il est privé.
5. Dans **Authentication**, laisse l'inscription désactivée tant que les règles de compte et les conditions d'utilisation ne sont pas prêtes.

## 3. Informations de connexion

Dans **Project Settings → API** (ou **Data API**, selon la version du tableau de bord), tu trouveras :
- l'URL du projet ;
- la clé publique `publishable` (ou l'ancienne clé `anon`).

Ces deux valeurs sont destinées à l'application cliente lorsque les politiques RLS sont correctement activées. Elles ne remplacent jamais les règles de sécurité.

**Ne copie jamais dans le site ni dans GitHub :**
- la clé `service_role` ;
- un secret Supabase ;
- le mot de passe du projet.

## 4. Avant d'activer la synchronisation

La connexion du site n'est pas encore activée. Il faudra ensuite :
- connecter l'authentification ;
- envoyer les fichiers dans le bucket privé sous un chemin commençant par l'identifiant de l'utilisateur ;
- enregistrer leurs métadonnées dans `motamii_items` ;
- gérer les erreurs et les transferts interrompus ;
- tester avec deux comptes distincts que chacun ne peut jamais consulter les fichiers de l'autre.

Ne téléverse pas de fichiers personnels ou sensibles avant la fin de ces vérifications.
