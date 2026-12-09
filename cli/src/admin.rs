//! Opérations métier d'administration sur Firestore (profils, droits d'accès,
//! demandes de programmes et suppression récursive ou par saison de médias).

use crate::{
    errors::{AppError, Result},
    firebase::{
        FirebaseClient,
        firestore::{FirestoreFields, FirestoreValue},
    },
    models::{Episode, Media, MediaRequest, Profile, RequestStatus},
};
pub async fn list_profile(firebase: &mut FirebaseClient) -> Result<Vec<Profile>> {
    firebase.list_documents("profiles").await
}
pub async fn add_profile(
    firebase: &mut FirebaseClient,
    name: &str,
    avatar_url: &str,
    is_kid: bool,
) -> Result<Profile> {
    if name.trim().is_empty() {
        return Err(AppError::Config("nom vide".into()));
    }
    let p = Profile {
        id: None,
        name: name.trim().to_owned(),
        avatar_url: avatar_url.to_owned(),
        is_kid,
        preferred_audio_lang: None,
        preferred_subtitle_lang: None,
    };
    firebase
        .create_or_update_document("profiles", None, &p)
        .await
}
pub async fn remove_profile(firebase: &mut FirebaseClient, id: &str) -> Result<()> {
    firebase.delete_document(&format!("profiles/{id}")).await
}
pub async fn grant_access(
    firebase: &mut FirebaseClient,
    media_id: &str,
    profile_id: &str,
) -> Result<()> {
    firebase
        .array_union(
            &format!("media/{media_id}"),
            "allowed_profiles",
            &[profile_id],
        )
        .await
}
pub async fn revoke_access(
    firebase: &mut FirebaseClient,
    media_id: &str,
    profile_id: &str,
) -> Result<()> {
    firebase
        .array_remove(
            &format!("media/{media_id}"),
            "allowed_profiles",
            &[profile_id],
        )
        .await
}
pub async fn list_requests(firebase: &mut FirebaseClient) -> Result<Vec<MediaRequest>> {
    firebase.list_documents("requests").await
}

pub async fn reject_request(firebase: &mut FirebaseClient, id: &str) -> Result<()> {
    let fields = FirestoreFields::from([(
        "status".into(),
        FirestoreValue::string(RequestStatus::Rejected.as_str()),
    )]);
    firebase
        .patch_fields(&format!("requests/{id}"), fields)
        .await?;
    Ok(())
}
pub async fn accept_request(firebase: &mut FirebaseClient, id: &str) -> Result<()> {
    let fields = FirestoreFields::from([(
        "status".into(),
        FirestoreValue::string(RequestStatus::Approved.as_str()),
    )]);
    firebase
        .patch_fields(&format!("requests/{id}"), fields)
        .await?;
    Ok(())
}
pub async fn list_media(firebase: &mut FirebaseClient) -> Result<Vec<Media>> {
    firebase.list_documents("media").await
}

pub async fn list_episodes(firebase: &mut FirebaseClient, series_id: &str) -> Result<Vec<Episode>> {
    firebase
        .list_documents(&format!("media/{series_id}/episodes"))
        .await
}

pub async fn remove_media(firebase: &mut FirebaseClient, media_id: &str) -> Result<usize> {
    let episodes = list_episodes(firebase, media_id).await?;
    let mut deleted_episodes = 0;
    for ep in episodes {
        if let Some(ep_id) = ep.id {
            firebase
                .delete_document(&format!("media/{media_id}/episodes/{ep_id}"))
                .await?;
            deleted_episodes += 1;
        }
    }
    firebase
        .delete_document(&format!("media/{media_id}"))
        .await?;
    Ok(deleted_episodes)
}

pub async fn remove_seasons(
    firebase: &mut FirebaseClient,
    series_id: &str,
    seasons: &[u64],
) -> Result<(usize, bool)> {
    let episodes = list_episodes(firebase, series_id).await?;
    let mut deleted = 0;
    let mut remaining = 0;
    for ep in episodes {
        if seasons.contains(&ep.season) {
            if let Some(ep_id) = ep.id {
                firebase
                    .delete_document(&format!("media/{series_id}/episodes/{ep_id}"))
                    .await?;
                deleted += 1;
            }
        } else {
            remaining += 1;
        }
    }

    let series_deleted = if deleted > 0 && remaining == 0 {
        firebase
            .delete_document(&format!("media/{series_id}"))
            .await?;
        true
    } else {
        false
    };

    Ok((deleted, series_deleted))
}
#[cfg(test)]
#[path = "tests/admin.rs"]
mod tests;
