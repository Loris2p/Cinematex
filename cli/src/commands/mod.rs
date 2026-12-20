//! Dispatch des sous-commandes CLI (`auth`, `scan`, `media`, `profile`, `access`, `request`, `ui`).

mod admin;
mod auth;
mod scan;

use std::io::{self, Write};

use crate::{
    cli::{Cli, Commands, MediaAction},
    config::{self, FileSecretStore, SecretStore, Settings},
    errors::{AppError, Result},
    firebase::FirebaseClient,
    freebox::FreeboxClient,
    ui,
};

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

pub(super) async fn open_freebox_and_target(
    path: Option<String>,
) -> Result<(Settings, FreeboxClient, String)> {
    let secrets = FileSecretStore::default_store()?.load()?;
    let settings = Settings::load()?;
    let Some(app_token) = secrets.app_token.as_deref() else {
        return Err(AppError::Config("token d'application invalide".to_string()));
    };
    let Some(target) = path.or(settings.freebox.media_root.clone()) else {
        return Err(AppError::Config("chemin cible invalide".to_string()));
    };
    let mut client = FreeboxClient::connect(&settings.freebox, &settings.http).await?;
    client.open_session(app_token).await?;
    Ok((settings, client, target))
}

pub(super) fn confirm_prompt(question: &str) -> Result<bool> {
    print!("{question} [o/N] : ");
    io::stdout().flush()?;
    let mut answer = String::new();
    io::stdin().read_line(&mut answer)?;
    Ok(is_affirmative(&answer))
}

pub(super) fn is_affirmative(answer: &str) -> bool {
    matches!(
        answer.trim().to_ascii_lowercase().as_str(),
        "o" | "oui" | "y" | "yes"
    )
}

pub async fn dispatch(args: Cli) -> Result<()> {
    match args.command {
        None | Some(Commands::Ui) => ui::run().await,
        Some(Commands::Auth) => auth::run_auth().await,
        Some(Commands::Torrent { .. }) => todo!(),
        Some(Commands::Scan {
            path,
            profiles,
            clean,
        }) => scan::run_scan(path, profiles, clean).await,
        Some(Commands::Media { action }) => match action {
            MediaAction::Rm { id, seasons } => admin::run_media_rm(id, seasons).await,
            MediaAction::Clean { path, yes } => scan::run_media_clean(path, yes).await,
        },
        Some(Commands::Profile { action }) => admin::run_profile(action).await,
        Some(Commands::User { action }) => admin::run_user(action).await,
        Some(Commands::Access { action }) => admin::run_access(action).await,
        Some(Commands::Request { action }) => admin::run_request(action).await,
    }
}

#[cfg(test)]
#[path = "../tests/commands.rs"]
mod tests;
