use crate::{errors::Result, freebox::FileType};
use regex::Regex;
use std::{
    collections::{HashSet, VecDeque},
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

#[cfg(test)]
#[path = "tests/indexer.rs"]
mod tests;
