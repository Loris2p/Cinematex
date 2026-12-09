#![forbid(unsafe_code)]
mod admin;
#[expect(dead_code)]
mod cli;
mod concurrency;
mod config;
mod errors;
mod firebase;
mod freebox;
#[cfg_attr(not(test), expect(dead_code))]
mod indexer;
#[expect(dead_code)]
mod models;
#[expect(dead_code)]
mod tmdb;
mod ui;
mod utils;
use crate::admin::{
    accept_request, add_profile, grant_access, list_profile, list_requests, reject_request,
    remove_media, remove_profile, remove_seasons, revoke_access,
};
use crate::cli::Commands;
use crate::config::{FileSecretStore, SecretStore, Settings};
use crate::errors::{AppError, Result};
use crate::firebase::FirebaseClient;
use crate::freebox::FreeboxClient;
use clap::Parser;
use std::io::{self, Write};
pub(crate) fn open_firebase() -> Result<FirebaseClient> {
    let settings = Settings::load()?;
    let secrets = FileSecretStore::default_store()?.load()?;
    let Some(refresh_token) = secrets.firebase_refresh_token.as_deref() else {
        return Err(AppError::Config(
            "session Firebase invalide ou manquante, merci de de relancer cinematex auth".into(),
        ));
    };
    let (project_id, api_key) = config::firebase_env()?;
    Ok(
        FirebaseClient::new(project_id, api_key, &settings.firebase, &settings.http)?
            .with_refresh_token(refresh_token),
    )
}
fn confirm_prompt(question: &str) -> Result<bool> {
    print!("{question} [o/N] : ");
    io::stdout().flush()?;
    let mut answer = String::new();
    io::stdin().read_line(&mut answer)?;
    Ok(matches!(
        answer.trim().to_ascii_lowercase().as_str(),
        "o" | "oui" | "y" | "yes"
    ))
}

async fn handle_missing_cleanup(
    client: &FreeboxClient,
    fb: &mut FirebaseClient,
    target: &str,
    indexer_settings: &config::IndexerSettings,
    auto_confirm: bool,
) -> Result<()> {
    let missing = indexer::find_missing_media(client, fb, target, indexer_settings).await?;
    if missing.is_empty() {
        println!("Aucun programme disparu détecté sous `{target}`.");
        return Ok(());
    }

    println!(
        "{} programme(s) disparu(s) détecté(s) sous `{target}` :",
        missing.len()
    );
    for (idx, item) in missing.iter().enumerate() {
        println!("  {}) {}", idx + 1, item.display_label());
    }

    let proceed = if auto_confirm {
        true
    } else {
        confirm_prompt("Voulez-vous nettoyer ces éléments de Firestore ?")?
    };

    if proceed {
        let deleted = indexer::clean_missing_items(fb, &missing).await?;
        println!("{deleted} élément(s) nettoyé(s) de Firestore.");
    } else {
        println!("Nettoyage annulé.");
    }
    Ok(())
}

#[tokio::main]
async fn main() -> Result<()> {
    let args = cli::Cli::parse();
    match args.command {
        None | Some(Commands::Ui) => {
            ui::run().await?;
        }
        Some(Commands::Auth) => {
            let settings = Settings::load()?;
            let store = FileSecretStore::default_store()?;
            let mut secrets = store.load()?;
            if secrets.app_token.is_none() {
                let client = FreeboxClient::connect(&settings.freebox, &settings.http).await?;
                let token = client.authorize("Cinematex CLI").await?;
                secrets.app_token = Some(token);
                store.save(&secrets)?;
                println!(
                    "Appairage Freebox réussi !\nPensez à activer les droits « Accès aux fichiers » et «Téléchargements » dans Freebox OS."
                );
            } else {
                println!("Freebox déjà appareillée !")
            }
            print!("Email admin Firebase :");
            io::stdout().flush()?;
            let mut email = String::new();
            io::stdin().read_line(&mut email)?;
            let email = email.trim();
            if email.is_empty() || !utils::is_valid_email(email) {
                return Err(AppError::FirebaseAuth("email invalide".to_string()));
            }
            let password = rpassword::prompt_password("Mot de passe admin Firebase")?;
            let (project_id, api_key) = config::firebase_env()?;
            let mut fb =
                FirebaseClient::new(project_id, api_key, &settings.firebase, &settings.http)?;
            let refresh_token = fb.sign_in(email, &password).await?;
            secrets.firebase_refresh_token = Some(refresh_token);
            store.save(&secrets)?;
            println!("Connecté à Firebase avec succès !");
        }
        Some(Commands::Torrent { .. }) => {
            todo!()
        }
        Some(Commands::Scan {
            path,
            profiles,
            clean,
        }) => {
            let secrets = FileSecretStore::default_store()?.load()?;
            let settings = Settings::load()?;

            let Some(app_token) = secrets.app_token.as_deref() else {
                return Err(AppError::Config("token d'application invalide".to_string()));
            };
            let Some(target) = path.or(settings.freebox.media_root.clone()) else {
                return Err(AppError::Config("chemin cible invalide".to_string()));
            };
            let mut fb = open_firebase()?;
            let tmdb_token = config::tmdb_token()?;
            let mut client = FreeboxClient::connect(&settings.freebox, &settings.http).await?;
            client.open_session(app_token).await?;
            let tmdb = tmdb::TmdbClient::new(tmdb_token, &settings.tmdb, &settings.http)?;
            let report = indexer::index_directory(
                &client,
                &tmdb,
                &mut fb,
                &target,
                &settings.indexer,
                &profiles,
            )
            .await?;
            println!(
                "Scan terminé : {} vidéo(s) trouvée(s), {} déjà indexée(s), {} film(s) et {} épisode(s) ajouté(s), {} fiche(s) locale(s), {} demande(s) mise(s) à jour, {} fichier(s) ignoré(s).",
                report.scanned,
                report.skipped_existing,
                report.indexed_movies,
                report.indexed_episodes,
                report.fallback_local,
                report.fulfilled_requests,
                report.unparsed,
            );
            handle_missing_cleanup(&client, &mut fb, &target, &settings.indexer, clean).await?;
        }
        Some(Commands::Media { action }) => match action {
            cli::MediaAction::Rm { id, seasons } => {
                let mut fb = open_firebase()?;
                if seasons.is_empty() {
                    let deleted_eps = remove_media(&mut fb, &id).await?;
                    println!(
                        "Média `{id}` supprimé ({deleted_eps} épisode(s) supprimé(s) récursivement)."
                    );
                } else {
                    let (deleted_eps, series_deleted) =
                        remove_seasons(&mut fb, &id, &seasons).await?;
                    if series_deleted {
                        println!(
                            "{deleted_eps} épisode(s) supprimé(s) — la série `{id}` (désormais vide) a aussi été supprimée."
                        );
                    } else {
                        println!(
                            "{deleted_eps} épisode(s) supprimé(s) pour la/les saison(s) {:?} de `{id}`.",
                            seasons
                        );
                    }
                }
            }
            cli::MediaAction::Clean { path, yes } => {
                let secrets = FileSecretStore::default_store()?.load()?;
                let settings = Settings::load()?;
                let Some(app_token) = secrets.app_token.as_deref() else {
                    return Err(AppError::Config("token d'application invalide".to_string()));
                };
                let Some(target) = path.or(settings.freebox.media_root.clone()) else {
                    return Err(AppError::Config("chemin cible invalide".to_string()));
                };
                let mut fb = open_firebase()?;
                let mut client = FreeboxClient::connect(&settings.freebox, &settings.http).await?;
                client.open_session(app_token).await?;
                handle_missing_cleanup(&client, &mut fb, &target, &settings.indexer, yes).await?;
            }
        },
        Some(Commands::Profile { action }) => {
            let mut fb = open_firebase()?;
            match action {
                cli::ProfileAction::Add {
                    name,
                    avatar_url,
                    is_kid,
                } => {
                    add_profile(&mut fb, &name, &avatar_url, is_kid).await?;
                    println!("profil créé avec succès");
                }
                cli::ProfileAction::List => {
                    let res = list_profile(&mut fb).await?;
                    let mut count = 0;
                    for p in res {
                        count += 1;
                        println!(
                            "{}) {} - {} - {}",
                            count,
                            p.id.as_deref().unwrap_or(""),
                            p.name,
                            if p.is_kid { "[Enfant]" } else { "" }
                        )
                    }
                    println!("{} résultat(s)", count)
                }
                cli::ProfileAction::Rm { id } => {
                    remove_profile(&mut fb, &id).await?;
                    println!("Suppression du profil d'id `{}` effectuée avec succès", id);
                }
            }
        }
        Some(Commands::Access { action }) => {
            let mut fb = open_firebase()?;
            match action {
                cli::AccessAction::Grant {
                    media_id,
                    profile_id,
                } => {
                    grant_access(&mut fb, &media_id, &profile_id).await?;
                    println!("accès accordé");
                }
                cli::AccessAction::Revoke {
                    media_id,
                    profile_id,
                } => {
                    revoke_access(&mut fb, &media_id, &profile_id).await?;
                    println!("accès révoqué");
                }
            }
        }
        Some(Commands::Request { action }) => {
            let mut fb = open_firebase()?;
            match action {
                cli::RequestAction::List => {
                    let res = list_requests(&mut fb).await?;
                    let mut count = 0;
                    for req in res {
                        count += 1;
                        let id = req.id.as_deref().unwrap_or("-");
                        let progress = req
                            .progress_percent
                            .map(|p| format!(" ({p}%)"))
                            .unwrap_or_default();
                        println!(
                            "{count}) {id} — [{}{progress}] ({}) {} (profil: {})",
                            req.status, req.media_type, req.title, req.profile_id
                        );
                    }
                    println!("{count} résultat(s)");
                }
                cli::RequestAction::Reject { id } => {
                    reject_request(&mut fb, &id).await?;
                }
                cli::RequestAction::Accept { id } => accept_request(&mut fb, &id).await?,
            }
        }
    }
    Ok(())
}
