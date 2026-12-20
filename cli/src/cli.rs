//! Définition des commandes et options CLI avec `clap` (`derive`).

use clap::{Parser, Subcommand};

#[derive(Debug, Parser)]
#[command(
    name = "cinematex",
    version,
    about = "Outil d'administration Cinematex (Freebox OS, TMDB et Firestore)"
)]
pub struct Cli {
    #[command(subcommand)]
    pub command: Option<Commands>,
}

#[derive(Debug, Subcommand)]
pub enum Commands {
    /// Appairage Freebox OS et connexion Admin Firebase
    Auth,
    /// Gestion des téléchargements torrents sur la Freebox
    Torrent {
        #[command(subcommand)]
        action: TorrentAction,
    },
    /// Scanner un dossier de la Freebox et indexer les vidéos dans Firestore
    Scan {
        /// Chemin du dossier sur la Freebox (ex: /Freebox/Films)
        path: Option<String>,
        /// Profil pour le scan
        #[arg(long = "profile")]
        profiles: Vec<String>,
        /// Nettoyer automatiquement les programmes disparus sous ce dossier
        #[arg(long = "clean")]
        clean: bool,
    },
    /// Gestion du catalogue médias (suppression récursive / saisons, nettoyage des disparus)
    Media {
        #[command(subcommand)]
        action: MediaAction,
    },
    /// Gestion des profils utilisateurs
    Profile {
        #[command(subcommand)]
        action: ProfileAction,
    },
    /// Gestion des comptes clients autorisés (Firebase Auth + whitelist Firestore)
    User {
        #[command(subcommand)]
        action: UserAction,
    },
    /// Gestion des droits d'accès aux programmes par profil
    Access {
        #[command(subcommand)]
        action: AccessAction,
    },
    /// Gestion des demandes d'ajout de programmes
    Request {
        #[command(subcommand)]
        action: RequestAction,
    },
    /// Ouvrir l'interface interactive dans le terminal (TUI)
    Ui,
}
#[derive(Debug, Subcommand)]
#[cfg_attr(
    not(test),
    expect(dead_code, reason = "Phase 6 : gestion des torrents")
)]
pub enum TorrentAction {
    /// Ajouter un lien magnet ou un fichier .torrent
    Add {
        /// Lien magnet ou chemin local vers un fichier .torrent
        target: String,
    },
    /// Lister les téléchargements en cours et terminés
    List,
    /// Supprimer un téléchargement par son ID Freebox
    Rm { id: usize },
}
#[derive(Debug, Subcommand)]
pub enum ProfileAction {
    /// Créer un nouveau profil
    Add {
        name: String,
        #[arg(long = "avatar", default_value = "")]
        avatar_url: String,
        #[arg(long = "kid")]
        is_kid: bool,
    },
    /// Lister les profils existants
    List,
    /// Supprimer un profil par son ID Firestore
    Rm { id: String },
}
#[derive(Debug, Subcommand)]
pub enum UserAction {
    /// Créer un compte client Firebase Auth et l'ajouter à la whitelist Firestore
    Create {
        /// Adresse e-mail du nouveau compte
        email: String,
        /// Libellé descriptif (ex: "TV Salon", "Famille")
        #[arg(long = "label", default_value = "")]
        label: String,
    },
    /// Autoriser un UID Firebase Auth existant dans la whitelist Firestore
    Allow {
        /// UID Firebase Auth du compte existant
        uid: String,
        /// Adresse e-mail associée au compte
        #[arg(long = "email", default_value = "")]
        email: String,
        /// Libellé descriptif
        #[arg(long = "label", default_value = "")]
        label: String,
    },
    /// Lister les comptes de la whitelist Firestore
    List,
    /// Réactiver un compte dans la whitelist
    Enable { uid: String },
    /// Désactiver un compte dans la whitelist (révoque l'accès Firestore)
    Disable { uid: String },
    /// Supprimer un compte de la whitelist Firestore
    Rm { uid: String },
}
#[derive(Debug, Subcommand)]
pub enum AccessAction {
    /// Autoriser un profil à accéder à un programme
    Grant {
        media_id: String,
        profile_id: String,
    },
    /// Retirer l'accès d'un profil à un programme
    Revoke {
        media_id: String,
        profile_id: String,
    },
}
#[derive(Debug, Subcommand)]
pub enum RequestAction {
    /// Lister les demandes de programmes en attente
    List,
    /// Rejeter une demande par son ID Firestore
    Reject { id: String },
    /// Accepter une demande par son ID Firestore
    Accept { id: String },
}
#[derive(Debug, Subcommand)]
pub enum MediaAction {
    /// Supprimer un média (ou uniquement certaines saisons d'une série) de Firestore
    Rm {
        id: String,
        /// Numéro(s) de saison à supprimer (répétable, ex: --season 1 --season 2)
        #[arg(long = "season")]
        seasons: Vec<u64>,
    },
    /// Détecter et nettoyer les programmes disparus de la Freebox
    Clean {
        /// Chemin du dossier sur la Freebox (défaut: freebox.media_root)
        path: Option<String>,
        /// Supprimer sans demander de confirmation interactive
        #[arg(long = "yes", short = 'y')]
        yes: bool,
    },
}

#[cfg(test)]
#[path = "tests/cli.rs"]
mod tests;
