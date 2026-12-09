# Cinematex CLI / TUI Admin (`cli/`)

Outil d'administration en **Rust (édition 2024)** pour gérer la médiathèque **Cinematex** en ligne de commande (`clap`) ou via une interface interactive dans le terminal (`ratatui` + `crossterm`).

---

## Prérequis & compilation

- Toolchain Rust stable (édition 2024)
- Fichier `.env` (ou variables d'environnement au moment de la compilation) contenant :
  - `FIREBASE_PROJECT_ID` : identifiant du projet Firebase
  - `FIREBASE_WEB_API_KEY` : clé Web API Firebase
  - `TMDB_READING_TOKEN` : jeton de lecture Bearer TMDB v3

```bash
cd cli
cargo build --release
```

---

## Configuration & secrets

Cinematex sépare strictement la configuration non sensible des secrets :

1. **Réglages embarqués ([`config.toml`](config.toml))** : compilé dans le binaire via `include_str!`. Contient les timeouts HTTP (`[http]`), les URLs de base (`[freebox]`, `[firebase]`, `[tmdb]`), les extensions vidéo et le parallélisme de l'indexeur (`[indexer]`).
2. **Secrets locaux (`~/.config/cinematex/config.json`)** : créés automatiquement lors de `cinematex auth` avec les permissions Unix **`0600`** et effacés de la RAM à la destruction (`zeroize` / `ZeroizeOnDrop`) :
   - `app_token` : jeton d'application Freebox OS
   - `firebase_refresh_token` : jeton de rafraîchissement Admin Firebase

---

## Référence des commandes CLI

Lancer `cinematex` **sans argument** ouvre directement l'interface TUI (`cinematex ui`).

### Authentification
```bash
cinematex auth
```
Appaire le CLI auprès de la Freebox (validation physique sur l'afficheur Freebox) puis demande l'email et le mot de passe Admin Firebase (saisie masquée via `rpassword`).

### Indexation & nettoyage du catalogue
```bash
cinematex scan [CHEMIN] [--profile <PROFILE_ID>]... [--clean]
cinematex media clean [CHEMIN] [--yes | -y]
cinematex media rm <MEDIA_ID> [--season <N>]...
```
- `scan` : parcourt récursivement le dossier Freebox (parallélisme borné), filtre les extensions vidéo, déduplique par rapport à Firestore, extrait titre/année/`SxxExx`/`NxNN`, enrichit via TMDB (avec fallback local si absent), satisfait automatiquement les demandes correspondantes (`requests` → `available`) et signale les fichiers disparus (`--clean` supprime sans confirmation).
- `media clean` : détecte les films/épisodes présents dans Firestore mais absents du disque Freebox et propose leur suppression (supprime aussi automatiquement une série dont tous les épisodes ont disparu).
- `media rm` : supprime un film, une série complète (suppression récursive de la sous-collection `episodes` avant le document parent) ou uniquement certaines saisons (`--season 1 --season 2`).

### Profils, droits d'accès & demandes
```bash
cinematex profile add <NOM> [--avatar <URL>] [--kid]
cinematex profile list
cinematex profile rm <PROFILE_ID>

cinematex access grant <MEDIA_ID> <PROFILE_ID>
cinematex access revoke <MEDIA_ID> <PROFILE_ID>

cinematex request list
cinematex request accept <REQUEST_ID>
cinematex request reject <REQUEST_ID>
```

### Torrents *(Phase 6 — après Flutter)*
```bash
cinematex torrent add <MAGNET|FICHIER>
cinematex torrent list
cinematex torrent rm <ID>
```

---

## Interface TUI (`cinematex` / `cinematex ui`)

### Raccourcis globaux
| Touche | Action |
| --- | --- |
| `Tab` / `→` | Onglet suivant |
| `Shift+Tab` / `←` | Onglet précédent |
| `1` .. `6` | Accès direct à un onglet |
| `q` / `Esc` / `Ctrl+C` | Quitter proprement (restaure le terminal) |

### Onglets & raccourcis contextuels
| Onglet | Raccourcis |
| --- | --- |
| **1. Accueil** | `r` rafraîchir les partitions Freebox (jauges d'espace disque + compteurs) |
| **2. Demandes** | `↑`/`↓` (`j`/`k`) naviguer · `a` approuver · `x` rejeter · `i` aperçu jaquette · `r` rafraîchir |
| **3. Catalogue** | `↑`/`↓` naviguer · `p` basculer focus liste/droits · `Espace`/`Entrée` accorder/révoquer l'accès · `i` aperçu jaquette · `x` supprimer (film ou sélection de saisons) · `r` rafraîchir |
| **4. Profils** | `↑`/`↓` naviguer · `n` nouveau profil (`Tab` enfant, `Entrée` créer, `Esc` annuler) · `x` supprimer · `r` rafraîchir |
| **5. Scan** | `e` éditer le chemin Freebox · `s`/`Entrée` lancer le scan · `c` vérifier/nettoyer les disparus · `↑`/`↓` parcourir le journal |
| **6. Torrents** | Placeholder *(Phase 6)* |

> **Aperçu jaquette (`i`)** : téléchargé à la demande avec cache mémoire (`HashMap<String, StatefulProtocol>`), compatible Kitty / Sixel / iTerm2 avec fallback automatique `halfblocks` (`ratatui-image` v12 sans dépendance système `libchafa`).

---

## Architecture interne (`cli/src/`)

```text
cli/src/
├── main.rs            # Point d'entrée minimal (#![forbid(unsafe_code)])
├── cli.rs             # Définition des commandes clap (derive)
├── commands/          # Dispatch CLI (auth, scan, admin)
├── admin.rs           # Opérations métier Firestore (profils, droits, demandes, suppression)
├── config.rs          # Settings (config.toml), Secrets (0600 + zeroize), env compile-time
├── concurrency.rs     # Parallélisme borné (Semaphore / buffer_unordered)
├── errors.rs          # Enum AppError typé (thiserror)
├── models.rs          # Types métier partagés (Profile, Media, Episode, MediaRequest)
├── tmdb.rs            # Client API TMDB v3
├── utils.rs           # Utilitaires (validation email)
├── freebox/           # Client API Freebox OS v16 (HMAC-SHA1, fs/ls, storage/partition)
├── firebase/          # Auth REST + sérialisation Firestore + CRUD paginé + fieldTransforms
├── indexer/           # Pipeline d'indexation (parser, scanner, enrich, cleanup)
├── ui/                # TUI ratatui découplée (state, input, events, worker, render/*)
└── tests/             # Tests unitaires isolés avec mocks HTTP locaux (TcpListener)
```

---

## Développement, qualité & tests

```bash
cd cli

# Vérifications complètes (identiques à la CI GitHub Actions)
cargo fmt --all -- --check
cargo clippy --all-targets -- -D warnings
cargo test --all-targets

# Documentation Rust (0 warning)
RUSTDOCFLAGS="-D warnings" cargo doc --no-deps

# Couverture de tests (nécessite llvm-tools-preview + cargo-llvm-cov)
cargo llvm-cov --all-targets --summary-only
```
