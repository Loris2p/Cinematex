use zeroize::Zeroizing;

use crate::{
    admin::{
        accept_request, add_profile, allow_existing_user, create_client_user, grant_access,
        list_allowed_users, list_profile, list_requests, reject_request, remove_allowed_user,
        remove_media, remove_profile, remove_seasons, revoke_access, set_user_active,
    },
    cli::{AccessAction, ProfileAction, RequestAction, UserAction},
    commands::open_firebase,
    errors::{AppError, Result},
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

pub(super) async fn run_user(action: UserAction) -> Result<()> {
    let mut fb = open_firebase()?;
    match action {
        UserAction::Create { email, label } => {
            let password = Zeroizing::new(rpassword::prompt_password("Mot de passe du compte : ")?);
            let confirm =
                Zeroizing::new(rpassword::prompt_password("Confirmer le mot de passe : ")?);
            if password.as_str() != confirm.as_str() {
                return Err(AppError::Config(
                    "les mots de passe ne correspondent pas".into(),
                ));
            }
            let user = create_client_user(&mut fb, &email, password.as_str(), &label).await?;
            println!(
                "Compte créé et autorisé : uid=`{}` email=`{}`",
                user.id.as_deref().unwrap_or("-"),
                user.email
            );
        }
        UserAction::Allow { uid, email, label } => {
            let user = allow_existing_user(&mut fb, &uid, &email, &label).await?;
            println!(
                "Compte autorisé dans la whitelist : uid=`{}`",
                user.id.as_deref().unwrap_or(&uid)
            );
        }
        UserAction::List => {
            let users = list_allowed_users(&mut fb).await?;
            for (idx, u) in users.iter().enumerate() {
                let status = if u.active { "[Actif]" } else { "[Désactivé]" };
                let uid = u.id.as_deref().unwrap_or("-");
                let label = if u.label.is_empty() {
                    String::new()
                } else {
                    format!(" ({})", u.label)
                };
                println!("{}) {uid} — {status} {}{label}", idx + 1, u.email);
            }
            println!("{} compte(s)", users.len());
        }
        UserAction::Enable { uid } => {
            set_user_active(&mut fb, &uid, true).await?;
            println!("Compte `{uid}` réactivé.");
        }
        UserAction::Disable { uid } => {
            set_user_active(&mut fb, &uid, false).await?;
            println!("Compte `{uid}` désactivé (accès Firestore révoqué).");
        }
        UserAction::Rm { uid } => {
            remove_allowed_user(&mut fb, &uid).await?;
            println!("Compte `{uid}` retiré de la whitelist.");
        }
    }
    Ok(())
}
