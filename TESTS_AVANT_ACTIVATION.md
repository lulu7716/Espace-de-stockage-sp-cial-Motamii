# Tests Motamii avant activation du cloud

Ce document est une liste de vérification. Il ne remplace pas un test réel sur le projet Supabase et ne garantit pas à lui seul la sécurité du service.

> À faire avec le parent ou l'adulte responsable du projet Supabase. Ne collez jamais de mot de passe, de clé secrète ou de jeton dans GitHub ou dans une conversation.

## Avant tout test

- [ ] Le projet Supabase est réservé à Motamii.
- [ ] Le forfait et les quotas affichés dans Supabase ont été vérifiés par l'adulte.
- [ ] Le bucket `motamii-files` est privé.
- [ ] Le script complet `SUPABASE_SETUP.sql` a été exécuté sans erreur.
- [ ] La fonction `motamii_storage_usage()` répond lorsqu'un utilisateur connecté l'appelle.
- [ ] L'appel sans connexion est refusé.
- [ ] Le site affiche le quota partagé et les nombres sont cohérents avec le tableau de bord Supabase.

## Tests d'envoi

Utiliser uniquement des fichiers de test sans données personnelles.

- [ ] Envoyer un petit fichier de moins de 6 Mio (chemin d'envoi standard).
- [ ] Vérifier qu'il apparaît dans la bibliothèque et qu'il peut être téléchargé.
- [ ] Envoyer un fichier de plus de 6 Mio et de moins de 50 Mio (envoi reprenable TUS).
- [ ] Vérifier que le fichier apparaît, que son téléchargement est complet et que sa taille est correcte.
- [ ] Vérifier que le compteur d'espace utilisé augmente de la taille attendue.
- [ ] Refaire les tests depuis un second compte : le compteur doit être partagé, mais les bibliothèques privées doivent rester séparées.

## Tests de suppression et de quota

- [ ] Mettre un fichier à la corbeille : le compteur ne doit pas diminuer.
- [ ] Supprimer définitivement ce fichier : le compteur doit diminuer après actualisation.
- [ ] Vérifier le refus d'un envoi lorsque le quota est insuffisant.
- [ ] Vérifier que le message explique de supprimer définitivement un fichier.
- [ ] Vérifier le refus d'un envoi si la fonction RPC de quota est indisponible : le site doit bloquer l'envoi au lieu de continuer sans contrôle.

Pour tester le blocage serveur sans remplir réellement 700 Mio, l'adulte peut utiliser un projet Supabase de test séparé et temporaire, avec une limite de test volontairement basse. Ne changez pas la limite du projet utilisé pour les vrais fichiers. Supprimez le projet de test après validation si l'adulte n'en a plus besoin.

## Tests de concurrence et de reprise

- [ ] Sur le projet de test uniquement, lancer deux envois proches simultanément alors qu'il reste moins que leur taille cumulée.
- [ ] Vérifier que le plafond commun n'est pas dépassé.
- [ ] Interrompre puis reprendre un envoi TUS de test.
- [ ] Vérifier qu'aucun doublon ou fichier orphelin inattendu ne reste dans le bucket.

## Critères d'arrêt

Arrêter les tests et ne pas utiliser le cloud si :
- le compteur ne correspond pas à l'occupation réelle du bucket ;
- un fichier refusé semble malgré tout apparaître dans le stockage ;
- un compte voit des éléments privés d'un autre compte ;
- une suppression ou un partage ne fonctionne pas comme prévu ;
- Supabase affiche un avertissement de quota, de facturation ou de suspension.

## Limites connues

- Le plafond Motamii de 700 Mio est une limite applicative sur le bucket `motamii-files`, pas une mesure de tout le stockage du fournisseur.
- Le quota Supabase peut aussi inclure d'autres usages du projet ou de l'organisation.
- La façon dont Supabase renseigne les métadonnées de taille doit être confirmée par les tests, notamment pour les envois TUS et les remplacements.
- Les tests automatiques du dépôt ne prouvent pas que le SQL a été installé ni que les appels Storage réels fonctionnent.
- Ne pas publier le site ni inviter d'autres utilisateurs avant validation de ces contrôles.
