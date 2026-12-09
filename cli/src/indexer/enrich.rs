use crate::{
    errors::{AppError, Result},
    firebase::FirebaseClient,
    indexer::scanner::{ExistingCatalog, VideoFile},
    models::{Episode, Media, MediaType},
    tmdb::TmdbClient,
};

pub struct EpisodeInfo<'a> {
    pub(crate) series_title: &'a str,
    pub(crate) year: Option<u16>,
    pub(crate) season: u64,
    pub(crate) episode: u64,
}

pub struct IndexContext<'a> {
    pub(crate) tmdb: &'a TmdbClient,
    pub(crate) firebase: &'a mut FirebaseClient,
    pub(crate) catalog: &'a mut ExistingCatalog,
    pub(crate) allowed_profiles: &'a [String],
}

pub(crate) async fn index_movie(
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
