use std::time::Duration;
use tokio::sync::mpsc;

use crate::{
    admin::{
        accept_request, add_profile, create_client_user, grant_access, list_allowed_users,
        list_episodes, list_media, list_profile, list_requests, reject_request,
        remove_allowed_user, remove_media, remove_profile, remove_seasons, revoke_access,
        set_user_active,
    },
    config::{self, FileSecretStore, SecretStore, Settings},
    errors::{AppError, Result},
    freebox::FreeboxClient,
    indexer, open_firebase,
    tmdb::TmdbClient,
    ui::state::{AppEvent, UiCommand},
};

async fn open_freebox() -> Result<(Settings, FreeboxClient)> {
    let settings = Settings::load()?;
    let secrets = FileSecretStore::default_store()?.load()?;
    let Some(app_token) = secrets.app_token.as_deref() else {
        return Err(AppError::Config(
            "Freebox non appairée, lancez `cinematex auth`".into(),
        ));
    };
    let mut client = FreeboxClient::connect(&settings.freebox, &settings.http).await?;
    client.open_session(app_token).await?;
    Ok((settings, client))
}

pub(crate) async fn fetch_poster(url: &str) -> std::result::Result<image::DynamicImage, String> {
    let http_cfg = Settings::load().ok().map(|s| s.http);
    let connect_timeout =
        Duration::from_secs(http_cfg.as_ref().map_or(5, |h| h.connect_timeout_secs));
    let request_timeout =
        Duration::from_secs(http_cfg.as_ref().map_or(15, |h| h.request_timeout_secs));
    let client = reqwest::Client::builder()
        .connect_timeout(connect_timeout)
        .timeout(request_timeout)
        .build()
        .map_err(|e| format!("Client HTTP : {e}"))?;
    let bytes = client
        .get(url)
        .send()
        .await
        .map_err(|e| format!("Téléchargement : {e}"))?
        .error_for_status()
        .map_err(|e| format!("Réponse HTTP : {e}"))?
        .bytes()
        .await
        .map_err(|e| format!("Lecture corps : {e}"))?;
    tokio::task::spawn_blocking(move || {
        image::load_from_memory(&bytes).map_err(|e| format!("Décodage image : {e}"))
    })
    .await
    .map_err(|e| format!("Tâche décodage : {e}"))?
}

pub(crate) fn spawn_command(cmd: UiCommand, tx: mpsc::UnboundedSender<AppEvent>) {
    tokio::spawn(async move {
        match cmd {
            UiCommand::RefreshStorage => {
                let res = async {
                    let (_, client) = open_freebox().await?;
                    client.list_partitions().await
                }
                .await
                .map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::StorageLoaded(res));
                return;
            }
            UiCommand::RunScan { path } => {
                let res = async {
                    let (settings, client) = open_freebox().await?;
                    let mut fb = open_firebase()?;
                    let tmdb_token = config::tmdb_token()?;
                    let tmdb = TmdbClient::new(tmdb_token, &settings.tmdb, &settings.http)?;
                    let log_tx = tx.clone();
                    let report = indexer::index_directory_with_log(
                        &client,
                        &tmdb,
                        &mut fb,
                        &path,
                        &settings.indexer,
                        &[],
                        move |line| {
                            let _ = log_tx.send(AppEvent::ScanLog(line));
                        },
                    )
                    .await?;
                    let media_res = list_media(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::MediaLoaded(media_res));
                    let req_res = list_requests(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::RequestsLoaded(req_res));
                    if let Ok(missing) =
                        indexer::find_missing_media(&client, &mut fb, &path, &settings.indexer)
                            .await
                        && !missing.is_empty()
                    {
                        let _ = tx.send(AppEvent::MissingFound(Ok(missing)));
                    }
                    Ok::<_, AppError>(report)
                }
                .await
                .map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::ScanFinished(res));
                return;
            }
            UiCommand::CheckMissing { path } => {
                let res = async {
                    let (settings, client) = open_freebox().await?;
                    let mut fb = open_firebase()?;
                    indexer::find_missing_media(&client, &mut fb, &path, &settings.indexer).await
                }
                .await
                .map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::MissingFound(res));
                return;
            }
            UiCommand::LoadPoster { url } => {
                let result = fetch_poster(&url).await;
                let _ = tx.send(AppEvent::PosterLoaded { url, result });
                return;
            }
            _ => {}
        }

        let mut fb = match open_firebase() {
            Ok(fb) => fb,
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                return;
            }
        };

        handle_firebase_command(cmd, &mut fb, &tx).await;
    });
}

pub(crate) async fn handle_firebase_command(
    cmd: UiCommand,
    fb: &mut crate::firebase::FirebaseClient,
    tx: &mpsc::UnboundedSender<AppEvent>,
) {
    match cmd {
        UiCommand::RefreshRequests => {
            let res = list_requests(fb).await.map_err(|e| e.to_string());
            let _ = tx.send(AppEvent::RequestsLoaded(res));
        }
        UiCommand::ApproveRequest(id) => match accept_request(fb, &id).await {
            Ok(()) => {
                let res = list_requests(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::RequestsLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Demande `{id}` approuvée."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::RejectRequest(id) => match reject_request(fb, &id).await {
            Ok(()) => {
                let res = list_requests(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::RequestsLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Demande `{id}` rejetée."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::RefreshCatalog => {
            let media_res = list_media(fb).await.map_err(|e| e.to_string());
            let _ = tx.send(AppEvent::MediaLoaded(media_res));
            let profiles_res = list_profile(fb).await.map_err(|e| e.to_string());
            let _ = tx.send(AppEvent::ProfilesLoaded(profiles_res));
        }
        UiCommand::GrantAccess {
            media_id,
            profile_id,
        } => match grant_access(fb, &media_id, &profile_id).await {
            Ok(()) => {
                let res = list_media(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::MediaLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Accès accordé ({profile_id} → {media_id})."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::RevokeAccess {
            media_id,
            profile_id,
        } => match revoke_access(fb, &media_id, &profile_id).await {
            Ok(()) => {
                let res = list_media(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::MediaLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Accès révoqué ({profile_id} ↛ {media_id})."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::RefreshProfiles => {
            let res = list_profile(fb).await.map_err(|e| e.to_string());
            let _ = tx.send(AppEvent::ProfilesLoaded(res));
        }
        UiCommand::AddProfile { name, is_kid } => match add_profile(fb, &name, "", is_kid).await {
            Ok(_) => {
                let res = list_profile(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::ProfilesLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Profil `{name}` créé."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::RemoveProfile(id) => match remove_profile(fb, &id).await {
            Ok(()) => {
                let res = list_profile(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::ProfilesLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Profil `{id}` supprimé."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::CleanMissing(items) => match indexer::clean_missing_items(fb, &items).await {
            Ok(deleted) => {
                let res = list_media(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::MediaLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "{deleted} élément(s) disparu(s) nettoyé(s)."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::LoadEpisodesForDelete { media_id, .. } => {
            let res = list_episodes(fb, &media_id)
                .await
                .map_err(|e| e.to_string());
            let _ = tx.send(AppEvent::EpisodesForDeleteLoaded {
                media_id,
                result: res,
            });
        }
        UiCommand::RemoveMedia(id) => match remove_media(fb, &id).await {
            Ok(deleted_eps) => {
                let res = list_media(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::MediaLoaded(res));
                let msg = if deleted_eps > 0 {
                    format!("Média `{id}` et ses {deleted_eps} épisode(s) supprimés.")
                } else {
                    format!("Média `{id}` supprimé.")
                };
                let _ = tx.send(AppEvent::ActionFinished(Ok(msg)));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::RemoveSeasons { series_id, seasons } => {
            match remove_seasons(fb, &series_id, &seasons).await {
                Ok((deleted_eps, series_deleted)) => {
                    let res = list_media(fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::MediaLoaded(res));
                    let msg = if series_deleted {
                        format!(
                            "Série `{series_id}` entièrement supprimée ({deleted_eps} épisode(s))."
                        )
                    } else {
                        format!("{deleted_eps} épisode(s) supprimé(s) pour la série `{series_id}`.")
                    };
                    let _ = tx.send(AppEvent::ActionFinished(Ok(msg)));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            }
        }
        UiCommand::RefreshUsers => {
            let res = list_allowed_users(fb).await.map_err(|e| e.to_string());
            let _ = tx.send(AppEvent::UsersLoaded(res));
        }
        UiCommand::CreateUser {
            email,
            password,
            label,
        } => match create_client_user(fb, &email, &password, &label).await {
            Ok(user) => {
                let res = list_allowed_users(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::UsersLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Compte `{}` créé (uid: {}).",
                    user.email,
                    user.id.as_deref().unwrap_or("-")
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::SetUserActive { uid, active } => match set_user_active(fb, &uid, active).await {
            Ok(()) => {
                let res = list_allowed_users(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::UsersLoaded(res));
                let state_str = if active { "activé" } else { "désactivé" };
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Compte `{uid}` {state_str}."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::RemoveUser(uid) => match remove_allowed_user(fb, &uid).await {
            Ok(()) => {
                let res = list_allowed_users(fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::UsersLoaded(res));
                let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                    "Compte `{uid}` retiré de la whitelist."
                ))));
            }
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
            }
        },
        UiCommand::RefreshStorage
        | UiCommand::RunScan { .. }
        | UiCommand::CheckMissing { .. }
        | UiCommand::LoadPoster { .. } => unreachable!(),
    }
}
