use crate::{
    errors::{AppError, Result},
    firebase::FirebaseClient,
    freebox::FileType,
    models::{Episode, Media, MediaType},
    tmdb::TmdbClient,
};
use regex::Regex;
use std::{
    collections::{HashMap, HashSet, VecDeque},
    path::Path,
    sync::LazyLock,
};

use crate::{concurrency::run_bounded, config::IndexerSettings, freebox::FreeboxClient};
static EPISODE_RE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"(?i)\b(?:s(\d{1,2})e(\d{1,3})|(\d{1,2})x(\d{1,3}))\b")
        .expect("valid your episode regex")
});
static YEAR_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"\b(19\d{2}|20\d{2})\b").expect("valid your year regex"));
static NOISE_RE: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(r"(?i)\b(2160p|1080p|720p|480p|4k|uhd|bluray|bdrip|brrip|web[-.]?dl|webrip|hdrip|dvdrip|x264|x265|h\.?264|h\.?265|hevc|xvid|multi|french|truefrench|vff|vfq|vostfr)\b").expect("valid your noise regex")
});

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ParsedMedia {
    Movie {
        title: String,
        year: Option<u16>,
    },
    Episode {
        series_title: String,
        year: Option<u16>,
        season: u64,
        episode: u64,
    },
}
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
#[derive(Debug, Default, PartialEq, Eq)]
pub struct IndexReport {
    pub scanned: usize,
    pub skipped_existing: usize,
    pub indexed_movies: usize,
    pub indexed_episodes: usize,
    pub fallback_local: usize,
    pub unparsed: usize,
}
pub fn is_video_file(name: &str, allowed_extensions: &[String]) -> bool {
    if let Some(ext) = Path::new(&name).extension().and_then(|e| e.to_str()) {
        for e in allowed_extensions {
            if e.trim_matches('.').eq_ignore_ascii_case(ext) {
                return true;
            }
        }
    }
    false
}
fn extract_title_and_year(raw: &str) -> Option<(String, Option<u16>)> {
    let ys = YEAR_RE
        .captures_iter(raw)
        .filter_map(|c| c.get(1))
        .filter(|m| m.start() > 0)
        .last();
    let (title_slice, year) = match ys {
        Some(m) => (&raw[..m.start()], m.as_str().parse::<u16>().ok()),
        None => {
            if let Some(m) = NOISE_RE.find(raw) {
                (&raw[..m.start()], None)
            } else {
                (raw, None)
            }
        }
    };
    let replaced = title_slice.replace(['.', '_', '(', ')', '[', ']', ' '], " ");
    let trimmed = replaced.trim_end_matches(|c: char| c == '-' || c.is_whitespace());
    let title = trimmed.split_whitespace().collect::<Vec<_>>().join(" ");
    if title.is_empty() {
        None
    } else {
        Some((title, year))
    }
}
pub fn parse_filename(filename: &str) -> Option<ParsedMedia> {
    let stem = Path::new(filename).file_stem().and_then(|e| e.to_str())?;
    let stem = &stem.replace('_', " ");
    if let Some(caps) = EPISODE_RE.captures(stem) {
        let season = caps
            .get(1)
            .or_else(|| caps.get(3))?
            .as_str()
            .parse::<u64>()
            .ok()?;
        let episode = caps
            .get(2)
            .or_else(|| caps.get(4))?
            .as_str()
            .parse::<u64>()
            .ok()?;
        let start = caps.get(0)?.start();
        let (series_title, year) = extract_title_and_year(&stem[..start])?;
        Some(ParsedMedia::Episode {
            series_title,
            year,
            season,
            episode,
        })
    } else {
        let (title, year) = extract_title_and_year(stem)?;
        Some(ParsedMedia::Movie { title, year })
    }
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
async fn index_movie(
    video: &VideoFile,
    title: &str,
    year: Option<u16>,
    tmdb: &TmdbClient,
    allowed_profiles: &[String],
    firebase: &mut FirebaseClient,
) -> Result<(Media, bool)> {
    let media = if let Some(movie) = tmdb.search_movie(title, year).await?.into_iter().next() {
        Media {
            id: None,
            media_type: MediaType::Movie,
            title: movie.title,
            tmdb_id: Some(movie.id),
            overview: movie.overview,
            poster_url: tmdb.poster_url(movie.poster_path.as_deref()),
            backdrop_url: tmdb.backdrop_url(movie.backdrop_path.as_deref()),
            allowed_profiles: allowed_profiles.to_vec(),
            file_path: Some(video.path.clone()),
        }
    } else {
        Media {
            id: None,
            media_type: MediaType::Movie,
            title: title.into(),
            tmdb_id: None,
            overview: String::new(),
            poster_url: String::new(),
            backdrop_url: String::new(),
            allowed_profiles: allowed_profiles.to_vec(),
            file_path: Some(video.path.clone()),
        }
    };
    let saved = firebase
        .create_or_update_document("media", None, &media)
        .await?;
    Ok((saved, media.tmdb_id.is_none()))
}
async fn resolve_or_create_series(
    series_title: &str,
    year: Option<u16>,
    tmdb: &TmdbClient,
    firebase: &mut FirebaseClient,
    catalog: &mut ExistingCatalog,
    allowed_profiles: &[String],
) -> Result<(String, Option<u64>, bool)> {
    let key = series_title.to_lowercase();
    if let Some(id) = catalog.series_by_title.get(&key) {
        return Ok((
            id.clone(),
            catalog.series_tmdb_by_id.get(id).copied(),
            false,
        ));
    };
    let series = if let Some(show) = tmdb.search_tv(series_title, year).await?.into_iter().next() {
        if let Some(existing_id) = catalog.series_by_tmdb.get(&show.id).cloned() {
            catalog.series_by_title.insert(key, existing_id.clone());
            return Ok((existing_id, Some(show.id), false));
        }

        Media {
            id: None,
            media_type: MediaType::Series,
            title: show.name,
            tmdb_id: Some(show.id),
            overview: show.overview,
            poster_url: tmdb.poster_url(show.poster_path.as_deref()),
            backdrop_url: tmdb.backdrop_url(show.backdrop_path.as_deref()),
            allowed_profiles: allowed_profiles.to_vec(),
            file_path: None,
        }
    } else {
        Media {
            id: None,
            media_type: MediaType::Series,
            title: series_title.into(),
            tmdb_id: None,
            overview: String::new(),
            poster_url: String::new(),
            backdrop_url: String::new(),
            allowed_profiles: allowed_profiles.to_vec(),
            file_path: None,
        }
    };
    let saved = firebase
        .create_or_update_document("media", None, &series)
        .await?;
    let series_id = saved.id.ok_or_else(|| {
        AppError::Firestore("impossible de créer ou de modifier le document sur firebase".into())
    })?;
    catalog.series_by_title.insert(key, series_id.clone());
    catalog
        .series_by_title
        .insert(saved.title.to_lowercase(), series_id.clone());
    if let Some(tid) = saved.tmdb_id {
        catalog.series_by_tmdb.insert(tid, series_id.clone());
        catalog.series_tmdb_by_id.insert(series_id.clone(), tid);
    }
    Ok((series_id, saved.tmdb_id, saved.tmdb_id.is_none()))
}
pub struct EpisodeInfo<'a> {
    series_title: &'a str,
    year: Option<u16>,
    season: u64,
    episode: u64,
}
pub struct IndexContext<'a> {
    tmdb: &'a TmdbClient,
    firebase: &'a mut FirebaseClient,
    catalog: &'a mut ExistingCatalog,
    allowed_profiles: &'a [String],
}
pub async fn index_episode(
    video: &VideoFile,
    ep_infos: EpisodeInfo<'_>,
    context: &mut IndexContext<'_>,
) -> Result<(String, bool)> {
    let (series_id, tmdb_id, is_fallback) = resolve_or_create_series(
        ep_infos.series_title,
        ep_infos.year,
        context.tmdb,
        context.firebase,
        context.catalog,
        context.allowed_profiles,
    )
    .await?;
    let default_title = format!("S{:02}E{:02}", ep_infos.season, ep_infos.episode);
    let title = if let Some(tid) = tmdb_id {
        context
            .tmdb
            .get_season(tid, ep_infos.season)
            .await
            .ok()
            .and_then(|s| {
                s.episodes
                    .into_iter()
                    .find(|e| e.episode_number == ep_infos.episode && !e.name.is_empty())
                    .map(|e| e.name)
            })
            .unwrap_or(default_title)
    } else {
        default_title
    };
    let ep = Episode {
        id: None,
        season: ep_infos.season,
        episode: ep_infos.episode,
        title,
        file_path: video.path.clone(),
    };
    context
        .firebase
        .create_or_update_document(&format!("media/{series_id}/episodes"), None, &ep)
        .await?;
    context.catalog.known_path.insert(video.path.clone());
    Ok((series_id, is_fallback))
}
#[cfg(test)]
#[path = "tests/indexer.rs"]
mod tests;
