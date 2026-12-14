# Guide de configuration de Motamii (Supabase)

> Fais cette configuration avec un parent ou un adulte de confiance. Ne partage jamais un mot de passe, un code de récupération ou une clé secrète dans une conversation.

## Avant de commencer

- Le dépôt Motamii contient le site, mais le stockage cloud n'est pas encore activé.
- Il faut un projet Supabase et deux comptes distincts si deux personnes veulent échanger des éléments.
- Le stockage gratuit a des limites : il n'est ni illimité ni garanti gratuit pour toujours. Motamii bloque volontairement les fichiers cloud de plus de 50 Mio pour éviter les envois qui dépasseraient la limite par fichier prévue pour le forfait gratuit.
- N'utilise pas encore de vrais documents importants : les tests de sécurité doivent d'abord réussir.

## 1. Créer le projet Supabase

1. Avec ton parent, ouvrez le tableau de bord Supabase : https://supabase.com/dashboard
2. Connectez-vous ou créez le compte du responsable adulte.
3. Choisissez **New project** et donnez-lui un nom, par exemple `motamii`.
4. Choisissez une région proche de vous et définissez un mot de passe de base de données solide. Gardez-le dans un gestionnaire de mots de passe : il ne sert pas dans Motamii et ne doit pas être collé dans le site.
5. Attendez que le projet soit prêt.

## 2. Installer la base de données et les règles privées

1. Ouvrez le projet Supabase, puis **SQL Editor**.
2. Dans GitHub, ouvrez le fichier `SUPABASE_SETUP.sql` du dépôt Motamii.
3. Copiez le fichier entier, du premier commentaire jusqu'à la dernière ligne.
4. Dans SQL Editor, créez une nouvelle requête, collez le script et cliquez sur **Run**.
5. Vérifiez que Supabase indique que la requête s'est terminée sans erreur.

Ce script prépare les deux espaces, les profils et codes Motamii, les règles RLS, les partages et le bucket privé `motamii-files`. Si une erreur apparaît, arrêtez-vous et faites-la vérifier par votre adulte avant de continuer. Ne désactivez pas RLS pour contourner une erreur.

## 3. Régler l'authentification

Dans le projet Supabase, ouvrez les réglages **Authentication** :

1. Gardez la confirmation d'adresse e-mail activée.
2. Dans les réglages URL, ajoutez l'adresse exacte de la page `compte.html` aux URL de redirection autorisées.
3. Si le site n'est pas encore publié, ne devinez pas l'adresse finale : attendez de connaître son URL réelle. Une fois publiée, utilisez l'adresse complète de la page de compte sur ce site.
4. Pour limiter les inscriptions, créez d'abord les deux comptes autorisés avec l'adulte, puis désactivez les nouvelles inscriptions publiques si le réglage de votre projet le permet. Les comptes existants doivent toujours pouvoir se connecter.

## 4. Configurer une seule fois le projet commun

Le projet Supabase est créé et administré par le propriétaire de Motamii. Les utilisateurs de Motamii ne créent pas de projet Supabase et ne saisissent aucune clé sur leur appareil.

Dans le projet Supabase, ouvrez **Project Settings > API Keys** (le nom peut varier), puis repérez uniquement :

- **Project URL** : l'adresse HTTPS du projet.
- **Publishable key** (ou ancienne clé publique **anon**) : la clé destinée à l'application dans le navigateur.

Dans le dépôt GitHub, le propriétaire renseigne ces deux valeurs une seule fois dans `supabase-config.js` :

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`

Le fichier est livré avec le site : tous les appareils utilisent donc le même projet. Ces valeurs sont publiques par conception et doivent toujours être protégées par les règles RLS.

**Ne placez jamais** une clé `service_role`, une clé `sb_secret_`, un mot de passe de base de données ou un jeton d'accès dans ce fichier, dans le navigateur ou dans GitHub. Une clé publishable n'est pas un mot de passe ; elle ne remplace jamais RLS.

## 5. Comptes Motamii et appareils

- Chaque personne peut créer son propre **compte Motamii** depuis la page de connexion. Ce compte est créé dans le projet Supabase commun, pas dans un nouveau projet.
- Chaque compte dispose d'une bibliothèque privée grâce à son identifiant utilisateur et aux règles RLS.
- Les utilisateurs n'ont pas à configurer Supabase sur leurs appareils : le site charge automatiquement la configuration commune.
- Le propriétaire peut fermer les inscriptions en réglant `ALLOW_SIGN_UP = false` dans `supabase-config.js`. Les utilisateurs déjà inscrits pourront toujours se connecter.
- Gardez la confirmation d'adresse e-mail activée. Configurez l'URL de redirection de la page `compte.html` dans les réglages Authentication avant les tests.

## 6. Tester le partage avant d'utiliser de vrais fichiers

Avec deux comptes de test autorisés :

1. Connectez le compte A et le compte B sur deux profils de navigateur ou appareils distincts.
2. Dans le compte B, ouvrez **Partages privés** et copiez son code Motamii.
3. Dans le compte A, ajoutez une note de test sans information personnelle et partagez-la avec le code du compte B.
4. Vérifiez que la note apparaît dans les éléments reçus du compte B, mais que B ne peut pas modifier ou supprimer l'original.
5. Refaites le test avec un petit fichier sans importance et vérifiez que B peut le télécharger.
6. Depuis A, utilisez **Retirer l'accès**. Vérifiez que le contenu partagé n'est plus accessible depuis B.
7. Vérifiez que chaque compte ne voit pas les éléments privés non partagés de l'autre.

Si un test échoue, arrêtez l'utilisation du cloud et demandez une vérification technique. Ne stockez pas de données sensibles avant validation.

## Comptes séparés et quota partagé

Chaque compte Motamii dispose de sa propre bibliothèque privée grâce à son identifiant utilisateur et aux règles RLS. Toutefois, plusieurs comptes créés dans **un même projet Supabase** utilisent le même bucket Storage et partagent donc le quota de stockage du projet. Ajouter des comptes ne crée pas d'espace cloud supplémentaire et ne rend pas le stockage illimité. N'essaie pas de contourner les quotas en multipliant les projets ou les comptes.

## Protection du quota Motamii

Le script SQL installe aussi une limite commune de **700 Mio** sur le bucket `motamii-files`, avec une limite de **50 Mio par fichier**. Cette réserve laisse de la marge par rapport au quota gratuit annoncé par Supabase ; elle ne remplace pas la vérification des quotas réels du fournisseur.

- Le site affiche l'espace utilisé et l'espace restant pour tous les comptes du même projet.
- Avant chaque envoi, Motamii vérifie la place disponible. Si le fichier ne rentre pas, l'envoi est bloqué et un message explique comment libérer de la place.
- Une règle PostgreSQL contrôle aussi les ajouts directement dans le stockage, y compris si plusieurs comptes envoient en même temps.
- Mettre un fichier dans la corbeille ne libère pas d'espace. Il faut le supprimer **définitivement** pour que le stockage soit réellement récupéré.
- Cette protection compte uniquement les objets du bucket Motamii. Le projet Supabase doit donc être réservé à Motamii et ne pas héberger d'autres fichiers dans d'autres buckets. Le quota du fournisseur peut aussi inclure d'autres usages du projet ou de l'organisation.

Après toute modification du fichier `SUPABASE_SETUP.sql`, le script entier doit être exécuté dans SQL Editor par l'adulte responsable. Tant que la fonction de quota n'est pas installée, Motamii bloque les envois cloud par sécurité.

## 7. Limite de taille appliquée par Motamii

Pour rester dans une configuration sans paiement, l'interface bloque tout fichier cloud de plus de 50 Mio avant de lancer l'envoi. Le fichier reste sur ton appareil : tu peux le conserver en stockage local si le navigateur dispose d'assez de place. Cette limite est une protection de l'application ; vérifie toujours les quotas et conditions affichés par Supabase, qui peuvent évoluer.

## 8. À retenir

- Les éléments enregistrés dans le stockage local du navigateur ne sont pas automatiquement transférés dans le cloud.
- Chaque compte a sa propre bibliothèque. Un élément n'est partagé que si son propriétaire le choisit.
- Un code Motamii doit être communiqué uniquement à la personne à qui tu souhaites partager un élément.
- Le propriétaire peut retirer un partage.
- Le bucket doit rester privé et les politiques RLS doivent rester actives.
- Le stockage cloud a des quotas et des limites de taille ; il n'est pas illimité.
- La création et la configuration du projet Supabase ne publient pas le site Motamii. La publication sur Cloudflare Pages est une étape séparée qui nécessite une autorisation explicite. Utilise uniquement l'offre gratuite, n'ajoute aucun moyen de paiement et demande l'aide d'un parent pour la configuration.
