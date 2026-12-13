# Politique de confidentialité — Cinematex (`app.cinematex`)

*Dernière mise à jour : 13 décembre 2026*  
*English version below.*

## 1. Présentation
**Cinematex** (`app.cinematex`) est une application de lecture multimédia personnelle destinée à accéder au catalogue vidéo d'un foyer privé sur réseau local (Freebox).  
Responsable du développement : **Loris2p** — Contact : `loris2pdev@gmail.com`.

## 2. Données collectées et finalités
Cinematex collecte uniquement les données strictement nécessaires à son fonctionnement :

- **Authentification (Firebase Authentication)** : adresse e-mail et identifiant technique utilisateur utilisés uniquement pour sécuriser l'accès au catalogue privé du foyer.
- **Profils et progression de lecture (Google Cloud Firestore)** : nom de profil du foyer, position de lecture des films et séries (reprise de lecture, état « vu ») et liste des demandes de programmes.
- **Préférences locales de l'appareil** : thème visuel, langue, mode d'affichage HDR/SDR et jeton de session, stockés localement sur l'appareil.
- **Lecture vidéo locale** : les flux vidéo sont lus directement depuis le serveur local du foyer (FTP sur réseau local) sans transiter par des serveurs externes.

## 3. Services tiers et partage des données
Cinematex ne contient **aucune publicité**, **aucun traceur marketing** et **ne vend ni ne partage aucune donnée personnelle** à des tiers.

Les seuls services externes techniques sollicités sont :
- **Google Firebase (Authentication & Cloud Firestore)** : hébergement sécurisé de l'authentification et des métadonnées de progression du foyer.
- **TMDB (The Movie Database)** : chargement d'images publiques (affiches et fonds d'écran) associées aux médias du catalogue.

## 4. Conservation et suppression des données
Les données de compte, de profils et de progression sont conservées tant que le compte est actif.  
Vous pouvez demander la **suppression complète de votre compte et de toutes les données associées** à tout moment en écrivant à **`loris2pdev@gmail.com`**. La suppression est effectuée sous 7 jours ouvrés.

## 5. Sécurité
Les échanges avec Firebase s'effectuent exclusivement via HTTPS chiffré (TLS) et l'accès aux données est protégé par des règles de sécurité Firestore restreintes aux comptes autorisés.

---

# Privacy Policy — Cinematex (`app.cinematex`)

*Last updated: December 13, 2026*

## 1. Overview
**Cinematex** (`app.cinematex`) is a personal media player application designed to browse and stream a private household video library over a local network (Freebox).  
Developer: **Loris2p** — Contact: `loris2pdev@gmail.com`.

## 2. Data Collected and Purpose
Cinematex only collects data strictly required for the application to function:

- **Authentication (Firebase Authentication)**: email address and user ID used solely to authenticate access to the private household library.
- **Profiles and Playback Progress (Google Cloud Firestore)**: household profile name, playback positions for movies and episodes (resume / watched state), and media requests.
- **Local Device Preferences**: UI theme preset, language, HDR/SDR preference, and session token stored locally on the device.
- **Local Video Streaming**: video files are streamed directly from the household's local network storage (local FTP) and never pass through external streaming servers.

## 3. Third-Party Services and Data Sharing
Cinematex contains **no advertisements**, **no analytics/advertising trackers**, and **never sells or shares personal data** with third parties.

The only external technical services used are:
- **Google Firebase (Authentication & Cloud Firestore)**: secure authentication and storage of household playback metadata.
- **TMDB (The Movie Database)**: fetching public movie/series artwork (posters and backdrops).

## 4. Data Retention and Deletion
Account, profile, and playback progress data are retained while the account remains active.  
You may request **complete deletion of your account and all associated data** at any time by emailing **`loris2pdev@gmail.com`**. Requests are processed within 7 business days.

## 5. Security
All communication with Firebase uses encrypted HTTPS (TLS), and database access is enforced by Firestore security rules limited to authorized accounts.
