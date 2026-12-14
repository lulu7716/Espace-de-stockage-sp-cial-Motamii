# Motamii — Espace de stockage

Première version du site Motamii.

## Utilisation

Ouvre `index.html` dans un navigateur récent. Tu peux ajouter des fichiers et des notes, les rechercher, les télécharger et les supprimer.

## Stockage

Cette version conserve les éléments dans IndexedDB, dans le navigateur et sur l'appareil utilisé. Les éléments ne sont pas synchronisés entre appareils et ne sont pas envoyés vers un serveur.

## À prévoir pour une prochaine version

- Comptes utilisateurs et authentification côté serveur.
- Stockage cloud synchronisé entre appareils.
- Protection réelle des espaces privés.

Important : un simple code placé dans le JavaScript du site ne sécurise pas des données privées. La protection des comptes devra être gérée côté serveur avant d'y déposer des informations sensibles.
