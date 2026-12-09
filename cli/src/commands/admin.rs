use crate::{
    admin::{
        accept_request, add_profile, grant_access, list_profile, list_requests, reject_request,
        remove_media, remove_profile, remove_seasons, revoke_access,
    },
    cli::{AccessAction, ProfileAction, RequestAction},
    commands::open_firebase,
    errors::Result,
};

pub(super) async fn run_media_rm(id: String, seasons: Vec<u64>) -> Result<()> {
    let mut fb = open_firebase()?;
    if seasons.is_empty() {
        let deleted_eps = remove_media(&mut fb, &id).await?;
        println!("Média `{id}` supprimé ({deleted_eps} épisode(s) supprimé(s) récursivement).");
    } else {
        let (deleted_eps, series_deleted) = remove_seasons(&mut fb, &id, &seasons).await?;
        if series_deleted {
            println!(
                "{deleted_eps} épisode(s) supprimé(s) — la série `{id}` (désormais vide) a aussi été supprimée."
            );
        } else {
            println!(
                "{deleted_eps} épisode(s) supprimé(s) pour la/les saison(s) {seasons:?} de `{id}`."
            );
        }
    }
    Ok(())
}

pub(super) async fn run_profile(action: ProfileAction) -> Result<()> {
    let mut fb = open_firebase()?;
    match action {
        ProfileAction::Add {
            name,
            avatar_url,
            is_kid,
        } => {
            add_profile(&mut fb, &name, &avatar_url, is_kid).await?;
            println!("profil créé avec succès");
        }
        ProfileAction::List => {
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
                );
            }
            println!("{count} résultat(s)");
        }
        ProfileAction::Rm { id } => {
            remove_profile(&mut fb, &id).await?;
            println!("Suppression du profil d'id `{id}` effectuée avec succès");
        }
    }
    Ok(())
}

pub(super) async fn run_access(action: AccessAction) -> Result<()> {
    let mut fb = open_firebase()?;
    match action {
        AccessAction::Grant {
            media_id,
            profile_id,
        } => {
            grant_access(&mut fb, &media_id, &profile_id).await?;
            println!("accès accordé");
        }
        AccessAction::Revoke {
            media_id,
            profile_id,
        } => {
            revoke_access(&mut fb, &media_id, &profile_id).await?;
            println!("accès révoqué");
        }
    }
    Ok(())
}

pub(super) async fn run_request(action: RequestAction) -> Result<()> {
    let mut fb = open_firebase()?;
    match action {
        RequestAction::List => {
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
        RequestAction::Reject { id } => reject_request(&mut fb, &id).await?,
        RequestAction::Accept { id } => accept_request(&mut fb, &id).await?,
    }
    Ok(())
}
