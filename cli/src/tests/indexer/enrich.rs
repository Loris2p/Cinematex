use super::*;

#[test]
fn index_report_defaults_to_zero() {
    let report = IndexReport::default();
    assert_eq!(report.scanned, 0);
    assert_eq!(report.skipped_existing, 0);
    assert_eq!(report.indexed_movies, 0);
    assert_eq!(report.indexed_episodes, 0);
    assert_eq!(report.fallback_local, 0);
    assert_eq!(report.fulfilled_requests, 0);
    assert_eq!(report.unparsed, 0);
}

#[tokio::test]
async fn index_movie_enriches_from_tmdb_and_saves_media() {
    let mut routes = HashMap::new();
    routes.insert(
        "/search/movie".to_string(),
        json!({
            "results": [
                {
                    "id": 27205,
                    "title": "Inception",
                    "overview": "Un voleur qui infiltre les rêves.",
                    "poster_path": "/p.jpg",
                    "backdrop_path": "/b.jpg",
                    "release_date": "2010-07-16"
                }
            ]
        }),
    );
    routes.insert(
        "/v1/token?key=fake-api-key".to_string(),
        json!({
            "id_token": "tok-1",
            "refresh_token": "ref-1",
            "expires_in": "3600"
        }),
    );
    routes.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/inception-1",
            "fields": {
                "type": { "stringValue": "movie" },
                "title": { "stringValue": "Inception" },
                "tmdb_id": { "integerValue": "27205" },
                "overview": { "stringValue": "Un voleur qui infiltre les rêves." },
                "poster_url": { "stringValue": "https://image.tmdb.org/t/p/w500/p.jpg" },
                "backdrop_url": { "stringValue": "https://image.tmdb.org/t/p/w1280/b.jpg" },
                "allowed_profiles": { "arrayValue": { "values": [{ "stringValue": "p1" }] } },
                "file_path": { "stringValue": "/Films/Inception.2010.mkv" }
            }
        }),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 3);
    let (tmdb, mut firebase) = test_clients_for_base(&base);
    let video = VideoFile {
        name: "Inception.2010.mkv".to_string(),
        path: "/Films/Inception.2010.mkv".to_string(),
        size: 1024,
    };
    let profiles = vec!["p1".to_string()];

    let (saved, is_fallback) = index_movie(
        &video,
        "Inception",
        Some(2010),
        &tmdb,
        &profiles,
        &mut firebase,
    )
    .await
    .expect("index_movie should succeed");

    assert!(!is_fallback);
    assert_eq!(saved.id.as_deref(), Some("inception-1"));
    assert_eq!(saved.tmdb_id, Some(27205));
    assert_eq!(saved.poster_url, "https://image.tmdb.org/t/p/w500/p.jpg");
    assert_eq!(saved.backdrop_url, "https://image.tmdb.org/t/p/w1280/b.jpg");

    let reqs = handle.join().unwrap();
    let media_post = reqs
        .iter()
        .find(|r| r.path == "/v1/projects/cinematex-test/databases/(default)/documents/media")
        .expect("POST /media expected");
    let posted_json: serde_json::Value = serde_json::from_str(&media_post.body).unwrap();
    assert_eq!(
        posted_json["fields"]["tmdb_id"]["integerValue"],
        json!("27205")
    );
    assert_eq!(
        posted_json["fields"]["file_path"]["stringValue"],
        json!("/Films/Inception.2010.mkv")
    );
    assert_eq!(
        posted_json["fields"]["allowed_profiles"]["arrayValue"]["values"][0]["stringValue"],
        json!("p1")
    );
}

#[tokio::test]
async fn index_movie_falls_back_to_local_metadata_when_tmdb_empty() {
    let mut routes = HashMap::new();
    routes.insert("/search/movie".to_string(), json!({ "results": [] }));
    routes.insert(
        "/v1/token?key=fake-api-key".to_string(),
        json!({
            "id_token": "tok-1",
            "refresh_token": "ref-1",
            "expires_in": "3600"
        }),
    );
    routes.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/local-1",
            "fields": {
                "type": { "stringValue": "movie" },
                "title": { "stringValue": "Film Perso" },
                "overview": { "stringValue": "" },
                "poster_url": { "stringValue": "" },
                "backdrop_url": { "stringValue": "" },
                "allowed_profiles": { "arrayValue": { "values": [] } },
                "file_path": { "stringValue": "/Films/Film.Perso.mp4" }
            }
        }),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 3);
    let (tmdb, mut firebase) = test_clients_for_base(&base);
    let video = VideoFile {
        name: "Film.Perso.mp4".to_string(),
        path: "/Films/Film.Perso.mp4".to_string(),
        size: 512,
    };

    let (saved, is_fallback) = index_movie(&video, "Film Perso", None, &tmdb, &[], &mut firebase)
        .await
        .expect("fallback movie indexing should succeed");

    assert!(is_fallback);
    assert_eq!(saved.tmdb_id, None);
    assert_eq!(saved.title, "Film Perso");

    let reqs = handle.join().unwrap();
    let media_post = reqs
        .iter()
        .find(|r| r.path == "/v1/projects/cinematex-test/databases/(default)/documents/media")
        .unwrap();
    let posted_json: serde_json::Value = serde_json::from_str(&media_post.body).unwrap();
    assert!(posted_json["fields"].get("tmdb_id").is_none());
}

#[tokio::test]
async fn index_episode_creates_series_fetches_season_and_reuses_cached_series() {
    let mut routes = HashMap::new();
    routes.insert(
        "/search/tv".to_string(),
        json!({
            "results": [
                {
                    "id": 1396,
                    "name": "Breaking Bad",
                    "overview": "Un prof de chimie.",
                    "poster_path": "/bb.jpg",
                    "backdrop_path": "/bb_bg.jpg",
                    "first_air_date": "2008-01-20"
                }
            ]
        }),
    );
    routes.insert(
        "/tv/1396/season/1".to_string(),
        json!({
            "season_number": 1,
            "name": "Saison 1",
            "episodes": [
                {
                    "season_number": 1,
                    "episode_number": 1,
                    "name": "Pilot",
                    "overview": "Intro"
                },
                {
                    "season_number": 1,
                    "episode_number": 2,
                    "name": "",
                    "overview": ""
                }
            ]
        }),
    );
    routes.insert(
        "/v1/token?key=fake-api-key".to_string(),
        json!({
            "id_token": "tok-1",
            "refresh_token": "ref-1",
            "expires_in": "3600"
        }),
    );
    routes.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/bb-1",
            "fields": {
                "type": { "stringValue": "series" },
                "title": { "stringValue": "Breaking Bad" },
                "tmdb_id": { "integerValue": "1396" },
                "overview": { "stringValue": "Un prof de chimie." },
                "poster_url": { "stringValue": "https://image.tmdb.org/t/p/w500/bb.jpg" },
                "backdrop_url": { "stringValue": "https://image.tmdb.org/t/p/w1280/bb_bg.jpg" },
                "allowed_profiles": { "arrayValue": { "values": [] } }
            }
        }),
    );
    routes.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media/bb-1/episodes".to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/bb-1/episodes/ep-1",
            "fields": {
                "season": { "integerValue": "1" },
                "episode": { "integerValue": "1" },
                "title": { "stringValue": "Pilot" },
                "file_path": { "stringValue": "/Series/BB/S01E01.mkv" }
            }
        }),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 7);
    let (tmdb, mut firebase) = test_clients_for_base(&base);
    let mut catalog = ExistingCatalog::default();
    let profiles = vec!["p1".to_string()];

    let mut ctx = IndexContext {
        tmdb: &tmdb,
        firebase: &mut firebase,
        catalog: &mut catalog,
        allowed_profiles: &profiles,
    };

    let ep1 = VideoFile {
        name: "Breaking.Bad.S01E01.mkv".to_string(),
        path: "/Series/BB/S01E01.mkv".to_string(),
        size: 500,
    };
    let (series_id_1, fallback_1) = index_episode(
        &ep1,
        EpisodeInfo {
            series_title: "Breaking Bad",
            year: Some(2008),
            season: 1,
            episode: 1,
        },
        &mut ctx,
    )
    .await
    .expect("ep1 should succeed");
    assert_eq!(series_id_1, "bb-1");
    assert!(!fallback_1);

    let ep2 = VideoFile {
        name: "Breaking.Bad.S01E02.mkv".to_string(),
        path: "/Series/BB/S01E02.mkv".to_string(),
        size: 600,
    };
    let (series_id_2, fallback_2) = index_episode(
        &ep2,
        EpisodeInfo {
            series_title: "Breaking Bad",
            year: Some(2008),
            season: 1,
            episode: 2,
        },
        &mut ctx,
    )
    .await
    .expect("ep2 should succeed");
    assert_eq!(series_id_2, "bb-1");
    assert!(!fallback_2);

    assert!(catalog.known_path.contains("/Series/BB/S01E01.mkv"));
    assert!(catalog.known_path.contains("/Series/BB/S01E02.mkv"));
    assert_eq!(catalog.series_by_tmdb.get(&1396), Some(&"bb-1".to_string()));
    assert_eq!(catalog.series_tmdb_by_id.get("bb-1"), Some(&1396));

    let reqs = handle.join().unwrap();
    let media_posts: Vec<_> = reqs
        .iter()
        .filter(|r| r.path == "/v1/projects/cinematex-test/databases/(default)/documents/media")
        .collect();
    assert_eq!(media_posts.len(), 1, "series must only be created once");

    let ep_posts: Vec<_> = reqs
        .iter()
        .filter(|r| {
            r.path
                == "/v1/projects/cinematex-test/databases/(default)/documents/media/bb-1/episodes"
        })
        .collect();
    assert_eq!(ep_posts.len(), 2);
    let ep1_body: serde_json::Value = serde_json::from_str(&ep_posts[0].body).unwrap();
    assert_eq!(ep1_body["fields"]["title"]["stringValue"], json!("Pilot"));
    let ep2_body: serde_json::Value = serde_json::from_str(&ep_posts[1].body).unwrap();
    assert_eq!(ep2_body["fields"]["title"]["stringValue"], json!("S01E02"));
}

#[tokio::test]
async fn index_episode_handles_non_tmdb_fallback_and_existing_tmdb_id_reuse() {
    // Cas A : série introuvable sur TMDB -> fallback local sans tmdb_id ni appel get_season
    let mut routes_a = HashMap::new();
    routes_a.insert("/search/tv".to_string(), json!({ "results": [] }));
    routes_a.insert(
        "/v1/token?key=fake-api-key".to_string(),
        json!({
            "id_token": "tok-1",
            "refresh_token": "ref-1",
            "expires_in": "3600"
        }),
    );
    routes_a.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/local-show",
            "fields": {
                "type": { "stringValue": "series" },
                "title": { "stringValue": "Serie Perso" },
                "overview": { "stringValue": "" },
                "poster_url": { "stringValue": "" },
                "backdrop_url": { "stringValue": "" },
                "allowed_profiles": { "arrayValue": { "values": [] } }
            }
        }),
    );
    routes_a.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media/local-show/episodes"
            .to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/local-show/episodes/ep-3",
            "fields": {
                "season": { "integerValue": "1" },
                "episode": { "integerValue": "3" },
                "title": { "stringValue": "S01E03" },
                "file_path": { "stringValue": "/Series/Perso/S01E03.mkv" }
            }
        }),
    );

    let (base_a, handle_a) = spawn_routed_mock_with_bodies(routes_a, 4);
    let (tmdb_a, mut firebase_a) = test_clients_for_base(&base_a);
    let mut catalog_a = ExistingCatalog::default();
    let mut ctx_a = IndexContext {
        tmdb: &tmdb_a,
        firebase: &mut firebase_a,
        catalog: &mut catalog_a,
        allowed_profiles: &[],
    };
    let vid_a = VideoFile {
        name: "Serie.Perso.S01E03.mkv".to_string(),
        path: "/Series/Perso/S01E03.mkv".to_string(),
        size: 300,
    };
    let (sid_a, fallback_a) = index_episode(
        &vid_a,
        EpisodeInfo {
            series_title: "Serie Perso",
            year: None,
            season: 1,
            episode: 3,
        },
        &mut ctx_a,
    )
    .await
    .expect("non-tmdb series episode should succeed");
    assert_eq!(sid_a, "local-show");
    assert!(fallback_a);
    assert!(catalog_a.known_path.contains("/Series/Perso/S01E03.mkv"));
    assert_eq!(
        catalog_a.series_by_title.get("serie perso"),
        Some(&"local-show".to_string())
    );
    let reqs_a = handle_a.join().unwrap();
    assert!(!reqs_a.iter().any(|r| r.path.starts_with("/tv/")));

    // Cas B : nom de fichier différent, mais TMDB ID déjà présent dans catalog.series_by_tmdb
    let mut routes_b = HashMap::new();
    routes_b.insert(
        "/search/tv".to_string(),
        json!({
            "results": [
                {
                    "id": 42,
                    "name": "Official Name",
                    "overview": "Desc",
                    "poster_path": null,
                    "backdrop_path": null,
                    "first_air_date": "2020-01-01"
                }
            ]
        }),
    );
    routes_b.insert(
        "/tv/42/season/2".to_string(),
        json!({
            "season_number": 2,
            "name": "Saison 2",
            "episodes": [
                {
                    "season_number": 2,
                    "episode_number": 5,
                    "name": "Episode Five",
                    "overview": ""
                }
            ]
        }),
    );
    routes_b.insert(
        "/v1/token?key=fake-api-key".to_string(),
        json!({
            "id_token": "tok-1",
            "refresh_token": "ref-1",
            "expires_in": "3600"
        }),
    );
    routes_b.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media/existing-show/episodes"
            .to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/existing-show/episodes/ep-5",
            "fields": {
                "season": { "integerValue": "2" },
                "episode": { "integerValue": "5" },
                "title": { "stringValue": "Episode Five" },
                "file_path": { "stringValue": "/Series/Alias/S02E05.mkv" }
            }
        }),
    );

    let (base_b, handle_b) = spawn_routed_mock_with_bodies(routes_b, 4);
    let (tmdb_b, mut firebase_b) = test_clients_for_base(&base_b);
    let mut catalog_b = ExistingCatalog::default();
    catalog_b
        .series_by_tmdb
        .insert(42, "existing-show".to_string());
    let mut ctx_b = IndexContext {
        tmdb: &tmdb_b,
        firebase: &mut firebase_b,
        catalog: &mut catalog_b,
        allowed_profiles: &[],
    };
    let vid_b = VideoFile {
        name: "Mon.Alias.S02E05.mkv".to_string(),
        path: "/Series/Alias/S02E05.mkv".to_string(),
        size: 450,
    };
    let (sid_b, fallback_b) = index_episode(
        &vid_b,
        EpisodeInfo {
            series_title: "Mon Alias",
            year: None,
            season: 2,
            episode: 5,
        },
        &mut ctx_b,
    )
    .await
    .expect("existing tmdb_id reuse should succeed");
    assert_eq!(sid_b, "existing-show");
    assert!(!fallback_b);
    assert_eq!(
        catalog_b.series_by_title.get("mon alias"),
        Some(&"existing-show".to_string())
    );
    let reqs_b = handle_b.join().unwrap();
    assert!(
        !reqs_b
            .iter()
            .any(|r| r.path == "/v1/projects/cinematex-test/databases/(default)/documents/media")
    );
}
