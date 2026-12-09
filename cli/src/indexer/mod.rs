//! Pipeline d'indexation vidéo Freebox → TMDB → Firestore :
//! parsing regex des noms de fichiers, scan récursif borné, déduplication,
//! enrichissement TMDB (avec fallback local) et détection/nettoyage des médias disparus.

pub mod cleanup;
pub mod enrich;
pub mod parser;
pub mod scanner;

use crate::{
    config::IndexerSettings,
    errors::Result,
    firebase::{
        FirebaseClient,
        firestore::{FirestoreFields, FirestoreValue},
    },
    freebox::FreeboxClient,
    models::{MediaRequest, MediaType, RequestStatus},
    tmdb::TmdbClient,
};

pub use cleanup::{MissingItem, clean_missing_items, find_missing_media};
pub use enrich::{EpisodeInfo, IndexContext, index_episode};
pub use parser::{ParsedMedia, parse_filename};
pub use scanner::{collect_existing_catalog, filter_new_videos, scan_video_files};

#[cfg(test)]
use cleanup::is_under_root;
use enrich::index_movie;
#[cfg(test)]
use parser::is_video_file;
#[cfg(test)]
use scanner::{ExistingCatalog, VideoFile};
#[cfg(test)]
use std::collections::HashSet;

#[derive(Debug, Default, PartialEq, Eq)]
pub struct IndexReport {
    pub scanned: usize,
    pub skipped_existing: usize,
    pub indexed_movies: usize,
    pub indexed_episodes: usize,
    pub fallback_local: usize,
    pub unparsed: usize,
    pub fulfilled_requests: usize,
}

async fn fulfill_matching_requests(
    firebase: &mut FirebaseClient,
    requests: &mut [MediaRequest],
    media_type: MediaType,
    tmdb_id: Option<u64>,
    titles: &[&str],
) -> Result<usize> {
    let normalised_titles: Vec<String> = titles
        .iter()
        .map(|t| t.trim().to_lowercase())
        .filter(|t| !t.is_empty())
        .collect();
    let mut updated = 0;
    for req in requests.iter_mut() {
        if req.media_type != media_type
            || matches!(
                req.status,
                RequestStatus::Available | RequestStatus::Rejected
            )
        {
            continue;
        }
        let tmdb_matches = tmdb_id.is_some() && req.tmdb_id == tmdb_id;
        let req_title = req.title.trim().to_lowercase();
        let title_matches = normalised_titles.iter().any(|t| t == &req_title);
        if (tmdb_matches || title_matches)
            && let Some(id) = req.id.as_deref()
        {
            let fields = FirestoreFields::from([(
                "status".into(),
                FirestoreValue::string(RequestStatus::Available.as_str()),
            )]);
            firebase
                .patch_fields(&format!("requests/{id}"), fields)
                .await?;
            req.status = RequestStatus::Available;
            updated += 1;
        }
    }
    Ok(updated)
}

pub async fn index_directory(
    freebox: &FreeboxClient,
    tmdb: &TmdbClient,
    firebase: &mut FirebaseClient,
    root_path: &str,
    settings: &IndexerSettings,
    allowed_profiles: &[String],
) -> Result<IndexReport> {
    index_directory_with_log(
        freebox,
        tmdb,
        firebase,
        root_path,
        settings,
        allowed_profiles,
        |line| eprintln!("{line}"),
    )
    .await
}

pub async fn index_directory_with_log<F: FnMut(String)>(
    freebox: &FreeboxClient,
    tmdb: &TmdbClient,
    firebase: &mut FirebaseClient,
    root_path: &str,
    settings: &IndexerSettings,
    allowed_profiles: &[String],
    mut on_log: F,
) -> Result<IndexReport> {
    let mut report = IndexReport::default();
    let videos = scan_video_files(freebox, root_path, settings).await?;
    report.scanned = videos.len();
    let mut old_videos = collect_existing_catalog(firebase).await?;
    let new_videos = filter_new_videos(videos, &old_videos.known_path);
    report.skipped_existing = report.scanned - new_videos.len();
    if new_videos.is_empty() {
        return Ok(report);
    }
    let mut requests = firebase.list_documents::<MediaRequest>("requests").await?;
    for video in new_videos {
        if let Some(parsed) = parse_filename(&video.name) {
            match parsed {
                ParsedMedia::Episode {
                    series_title,
                    year,
                    season,
                    episode,
                } => {
                    let mut index = IndexContext {
                        tmdb,
                        firebase,
                        catalog: &mut old_videos,
                        allowed_profiles,
                    };
                    let ep_infos = EpisodeInfo {
                        series_title: &series_title,
                        year,
                        season,
                        episode,
                    };
                    let (series_id, is_fallback) =
                        index_episode(&video, ep_infos, &mut index).await?;
                    report.indexed_episodes += 1;
                    if is_fallback {
                        report.fallback_local += 1;
                    }
                    let source = if is_fallback { "local" } else { "tmdb" };
                    on_log(format!(
                        "[INFO] épisode indexé ({source}) : {series_title} S{season:02}E{episode:02} ({})",
                        video.path
                    ));
                    let tmdb_id = old_videos.series_tmdb_by_id.get(&series_id).copied();
                    report.fulfilled_requests += fulfill_matching_requests(
                        firebase,
                        &mut requests,
                        MediaType::Series,
                        tmdb_id,
                        &[&series_title],
                    )
                    .await?;
                }
                ParsedMedia::Movie { title, year } => {
                    let (saved, is_fallback) =
                        index_movie(&video, &title, year, tmdb, allowed_profiles, firebase).await?;
                    report.indexed_movies += 1;
                    if is_fallback {
                        report.fallback_local += 1;
                    }
                    old_videos.known_path.insert(video.path.clone());

                    let source = if is_fallback { "local" } else { "tmdb" };
                    on_log(format!(
                        "[INFO] film indexé ({source}) : {} ({})",
                        saved.title, video.path
                    ));
                    report.fulfilled_requests += fulfill_matching_requests(
                        firebase,
                        &mut requests,
                        MediaType::Movie,
                        saved.tmdb_id,
                        &[&title, &saved.title],
                    )
                    .await?;
                }
            }
        } else {
            report.unparsed += 1;
            on_log(format!(
                "[WARN] nom de fichier non reconnu : {}",
                video.name
            ));
        }
    }
    Ok(report)
}

#[cfg(test)]
#[path = "../tests/indexer/mod.rs"]
mod tests;
