use std::collections::HashSet;

use crate::{
    config::IndexerSettings,
    errors::Result,
    firebase::FirebaseClient,
    freebox::FreeboxClient,
    indexer::scanner::scan_video_files,
    models::{Episode, Media, MediaType},
};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum MissingItem {
    Movie {
        media_id: String,
        title: String,
        file_path: String,
    },
    Episode {
        series_id: String,
        series_title: String,
        episode_id: String,
        season: u64,
        episode: u64,
        file_path: String,
    },
}

impl MissingItem {
    pub fn display_label(&self) -> String {
        match self {
            Self::Movie {
                title, file_path, ..
            } => format!("[Film] {title} ({file_path})"),
            Self::Episode {
                series_title,
                season,
                episode,
                file_path,
                ..
            } => format!("[Série] {series_title} S{season:02}E{episode:02} ({file_path})"),
        }
    }
}

pub fn is_under_root(path: &str, root: &str) -> bool {
    let trimmed_root = root.trim_end_matches('/');
    if trimmed_root.is_empty() {
        return path.starts_with('/');
    }
    path == trimmed_root
        || path
            .strip_prefix(trimmed_root)
            .is_some_and(|rest| rest.starts_with('/'))
}

pub async fn find_missing_media(
    freebox: &FreeboxClient,
    firebase: &mut FirebaseClient,
    root_path: &str,
    settings: &IndexerSettings,
) -> Result<Vec<MissingItem>> {
    let videos = scan_video_files(freebox, root_path, settings).await?;
    let present_paths: HashSet<String> = videos.into_iter().map(|v| v.path).collect();

    let medias = firebase.list_documents::<Media>("media").await?;
    let mut missing = Vec::new();

    for media in medias {
        let Some(media_id) = media.id else {
            continue;
        };
        match media.media_type {
            MediaType::Movie => {
                if let Some(file_path) = media.file_path
                    && is_under_root(&file_path, root_path)
                    && !present_paths.contains(&file_path)
                {
                    missing.push(MissingItem::Movie {
                        media_id,
                        title: media.title,
                        file_path,
                    });
                }
            }
            MediaType::Series => {
                let episodes = firebase
                    .list_documents::<Episode>(&format!("media/{media_id}/episodes"))
                    .await?;
                for ep in episodes {
                    if let Some(episode_id) = ep.id
                        && is_under_root(&ep.file_path, root_path)
                        && !present_paths.contains(&ep.file_path)
                    {
                        missing.push(MissingItem::Episode {
                            series_id: media_id.clone(),
                            series_title: media.title.clone(),
                            episode_id,
                            season: ep.season,
                            episode: ep.episode,
                            file_path: ep.file_path,
                        });
                    }
                }
            }
        }
    }

    Ok(missing)
}

pub async fn clean_missing_items(
    firebase: &mut FirebaseClient,
    items: &[MissingItem],
) -> Result<usize> {
    let mut deleted = 0;
    let mut touched_series = HashSet::new();

    for item in items {
        match item {
            MissingItem::Movie { media_id, .. } => {
                firebase
                    .delete_document(&format!("media/{media_id}"))
                    .await?;
                deleted += 1;
            }
            MissingItem::Episode {
                series_id,
                episode_id,
                ..
            } => {
                firebase
                    .delete_document(&format!("media/{series_id}/episodes/{episode_id}"))
                    .await?;
                touched_series.insert(series_id.clone());
                deleted += 1;
            }
        }
    }

    for series_id in touched_series {
        let remaining = firebase
            .list_documents::<Episode>(&format!("media/{series_id}/episodes"))
            .await?;
        if remaining.is_empty() {
            firebase
                .delete_document(&format!("media/{series_id}"))
                .await?;
        }
    }

    Ok(deleted)
}
