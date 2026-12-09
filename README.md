# Cinematex

Plateforme personnelle de médiathèque vidéo combinant une **Freebox** (stockage local), **Firebase / Firestore** (catalogue, profils, progression, demandes) et **TMDB** (métadonnées et jaquettes).

## Architecture du monorepo

Cinematex applique une séparation stricte entre l'administration et la lecture :

| Dossier | Rôle | Stack | APIs consommées |
| --- | --- | --- | --- |
| [`cli/`](cli/README.md) | **Admin CLI & TUI** : appairage Freebox, indexation vidéo, métadonnées TMDB, gestion des profils, droits d'accès et demandes | Rust (édition 2024), `clap`, `ratatui`, `tokio`, `reqwest` | Freebox OS v16, Firebase Auth / Firestore REST, TMDB v3 |
| `app/` *(à venir)* | **Lecteur multi-plateforme** (Desktop, Mobile, Android TV) : profils, catalogue filtré, lecture FTP local, reprise de lecture, demandes | Flutter / Dart, `media_kit` | Firebase Auth / Firestore REST, FTP local *(jamais d'API Freebox OS)* |
| [`docs/openapi.yaml`](docs/openapi.yaml) | **Contrat d'API OpenAPI 3.1** partagé entre `cli/` et `app/` | OpenAPI 3.1 | Schémas (`Profile`, `Media`, `Episode`, `Progress`, `MediaRequest`) & endpoints REST |

## Sécurité & principes

- `#![forbid(unsafe_code)]` sur l'ensemble du CLI Rust.
- Séparation stricte entre réglages non sensibles embarqués ([`cli/config.toml`](cli/config.toml)), variables d'instance injectées à la compilation (`.env`) et secrets locaux stockés dans `~/.config/cinematex/config.json` avec permissions Unix `0600` et effacement mémoire (`zeroize`).
- Opérations atomiques Firestore (`fieldTransforms` via `documents:commit`) pour éditer les droits `allowed_profiles` sans race condition.

## Démarrage rapide (Admin CLI / TUI)

Voir le guide détaillé dans [`cli/README.md`](cli/README.md) :

```bash
cd cli
cargo run -- auth      # Appairage Freebox OS + connexion Admin Firebase
cargo run -- ui        # Lancer l'interface TUI (comportement par défaut sans argument)
```

## Licence

Distribué sous licence **Apache-2.0** (`Copyright 2026 Loris2p`). Voir [`LICENSE`](LICENSE).
