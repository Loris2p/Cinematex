use std::collections::{HashMap, HashSet, VecDeque};

use crate::{
    concurrency::run_bounded,
    config::IndexerSettings,
    errors::Result,
    firebase::FirebaseClient,
    freebox::{FileType, FreeboxClient},
    indexer::parser::is_video_file,
    models::{Episode, Media, MediaType},
};

#[derive(Debug, PartialEq, Eq, Clone)]
pub struct VideoFile {
    pub name: String,
    pub path: String,
    pub size: u64,
}

#[derive(Debug, Default)]
pub struct ExistingCatalog {
    pub known_path: HashSet<String>,
    pub series_by_tmdb: HashMap<u64, String>,
    pub series_by_title: HashMap<String, String>,
    pub series_tmdb_by_id: HashMap<String, u64>,
}

pub async fn scan_video_files(
    freebox: &FreeboxClient,
    root_path: &str,
    settings: &IndexerSettings,
) -> Result<Vec<VideoFile>> {
    let mut queue = VecDeque::from([root_path.to_owned()]);
    let mut visited = HashSet::from([root_path.to_owned()]);
    let mut videos = Vec::new();
    while !queue.is_empty() {
        let batch: Vec<String> = queue.drain(..).collect();
        let res = run_bounded(batch, settings.max_concurrency, |dir| async move {
            freebox.list_dir(&dir).await
        })
        .await;
        for dir_result in res {
            let entries = dir_result?;
            for e in entries {
                let decoded = e.decoded_path()?;
                match e.file_type {
                    FileType::File => {
                        if is_video_file(&e.name, &settings.video_extensions) {
                            videos.push(VideoFile {
                                name: e.name,
                                path: decoded,
                                size: e.size,
                            });
                        }
                    }
                    FileType::Dir => {
                        if visited.insert(decoded.clone()) {
                            queue.push_back(decoded);
                        }
                    }
                }
            }
        }
    }
    Ok(videos)
}

pub async fn collect_existing_catalog(firebase: &mut FirebaseClient) -> Result<ExistingCatalog> {
    let medias = firebase.list_documents::<Media>("media").await?;
    let mut catalog = ExistingCatalog::default();
    for media in medias {
        match media.media_type {
            MediaType::Movie => {
                if let Some(path) = media.file_path {
                    catalog.known_path.insert(path);
                }
            }
            MediaType::Series => {
                if let Some(id) = media.id.as_deref() {
                    if let Some(id_tmdb) = media.tmdb_id {
                        catalog.series_by_tmdb.insert(id_tmdb, id.into());
                        catalog.series_tmdb_by_id.insert(id.into(), id_tmdb);
                    }
                    catalog
                        .series_by_title
                        .insert(media.title.to_lowercase(), id.into());
                    let episodes = firebase
                        .list_documents::<Episode>(&format!("media/{id}/episodes"))
                        .await?;
                    for ep in episodes {
                        catalog.known_path.insert(ep.file_path);
                    }
                }
            }
        }
    }
    Ok(catalog)
}

pub fn filter_new_videos(video: Vec<VideoFile>, known_paths: &HashSet<String>) -> Vec<VideoFile> {
    video
        .into_iter()
        .filter(|v| !known_paths.contains(&v.path))
        .collect()
}
