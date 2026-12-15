# API officielle Motamii — v1

Cette API permet à une application externe de lire et gérer les éléments d'un compte Motamii connecté.

## Base URL

`https://okevhmzimpnwbxlcmeve.supabase.co/functions/v1/motamii-api`

## Authentification obligatoire

Chaque appel doit contenir :
- `Authorization: Bearer <JETON_UTILISATEUR_MOTAMII>` — jeton de session obtenu après connexion avec Supabase Auth.
- `apikey: <CLE_PUBLISHABLE_SUPABASE>` — clé publishable du projet Motamii.
- `Content-Type: application/json` pour les requêtes JSON.

Il n'existe **aucune clé API maître partagée**. Chaque développeur doit connecter un compte Motamii et utiliser le jeton de ce compte. Ne demande jamais le mot de passe Motamii à une autre application et ne publie jamais un jeton utilisateur. Les jetons sont personnels et doivent être conservés comme des mots de passe.

La fonction vérifie le jeton avec Supabase et utilise un client limité par les politiques RLS du compte. Elle ne contient pas de clé secrète/service-role. Un utilisateur ne peut donc pas accéder aux fichiers privés d'un autre compte.

## Routes

| Méthode | Route | Description |
|---|---|---|
| GET | `/v1/me` | Identité du compte connecté |
| GET | `/v1/items` | Éléments actifs visibles par le compte (maximum 500) |
| GET | `/v1/folders` | Dossiers personnels |
| GET | `/v1/quota` | Utilisation et limite du stockage |
| POST | `/v1/notes` | Créer une note |
| POST | `/v1/folders` | Créer un dossier |
| POST | `/v1/files/register` | Enregistrer les métadonnées d'un fichier déjà téléversé |
| GET | `/v1/items/{id}/download` | Obtenir un lien privé valable 60 secondes |
| POST | `/v1/items/{id}/trash` | Déplacer un élément personnel dans la corbeille |

## Téléverser un fichier

Les données binaires passent directement par l'API Storage Supabase pour éviter de faire transiter de gros fichiers dans une fonction serveur.

1. Appelle `GET /v1/me` pour obtenir l'identifiant du compte.
2. Crée un chemin unique, par exemple `<user_id>/<uuid>-mon-fichier.pdf`.
3. Envoie le binaire avec :
   - `POST https://okevhmzimpnwbxlcmeve.supabase.co/storage/v1/object/motamii-files/<user_id>/<uuid>-mon-fichier.pdf`
   - en-têtes `apikey`, `Authorization: Bearer <jeton>`, `Content-Type: application/pdf`
   - corps : contenu binaire du fichier.
4. Appelle `POST /v1/files/register` avec les métadonnées ci-dessous.

Le bucket `motamii-files` est privé. Les politiques Storage imposent que le premier dossier du chemin soit l'identifiant du compte connecté. Le plafond de taille et le contrôle de quota PostgreSQL restent actifs. Taille maximale configurée : 50 Mio par fichier.

Exemple de corps pour enregistrer le fichier :

```json
{
  "name": "Mon fichier.pdf",
  "folder": "Général",
  "area": "ideas",
  "category": "document",
  "mime_type": "application/pdf",
  "size_bytes": 12345,
  "storage_path": "<user_id>/<uuid>-mon-fichier.pdf"
}
```

Si l'enregistrement des métadonnées échoue après le téléversement, le fichier binaire peut rester orphelin. Il faudra le supprimer depuis le compte propriétaire avant de réessayer.

## Exemples

Créer une note :

```http
POST /v1/notes
Authorization: Bearer <JETON_UTILISATEUR>
apikey: <CLE_PUBLISHABLE>
Content-Type: application/json

{
  "name": "Idée de jeu",
  "content": "Un jeu de course avec plusieurs circuits.",
  "area": "ideas",
  "category": "scratch",
  "folder": "Général"
}
```

Créer un dossier :

```json
{
  "name": "Mes projets",
  "area": "games"
}
```

## Limites et sécurité

- Les fichiers privés ne deviennent jamais publics.
- Les liens de téléchargement sont temporaires (60 secondes).
- Le déplacement vers la corbeille n'est pas une suppression définitive.
- Les accès aux éléments partagés dépendent des règles RLS déjà installées.
- Les opérations directes sur le stockage restent soumises aux politiques Supabase et au plafond global Motamii.
- Ne désactive jamais RLS et ne mets jamais de clé `sb_secret_` ou `service_role` dans une application cliente.
- Cette première version n'émet pas de clés développeur indépendantes et ne fournit pas encore de quotas par application. Le contrôle de débit devra être ajouté avant une ouverture publique à grande échelle.

## État du déploiement

Le code source est conservé dans `supabase/functions/motamii-api/index.ts`. Le déploiement sur le projet Supabase et les tests avec deux comptes doivent être effectués avec le parent propriétaire du projet avant de partager l'API.
