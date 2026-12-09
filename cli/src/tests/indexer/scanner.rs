use super::*;
use crate::errors::AppError;

#[tokio::test]
async fn scan_video_files_recurses_filters_extensions_and_decodes_paths() {
    let mut dir_routes = HashMap::new();
    dir_routes.insert(
        "/Films".to_string(),
        json!({
            "success": true,
            "result": {
                "entries": [
                    dir_entry(".", "/Films"),
                    dir_entry("..", "/"),
                    file_entry("Inception.2010.mkv", "/Films/Inception.2010.mkv", 1000, false),
                    file_entry("Inception.srt", "/Films/Inception.srt", 50, false),
                    file_entry(".hidden.mkv", "/Films/.hidden.mkv", 999, true),
                    dir_entry("SciFi", "/Films/SciFi"),
                    dir_entry("Series", "/Films/Series"),
                ]
            }
        }),
    );
    dir_routes.insert(
        "/Films/SciFi".to_string(),
        json!({
            "success": true,
            "result": {
                "entries": [
                    file_entry("Dune.MP4", "/Films/SciFi/Dune.MP4", 2000, false),
                    file_entry("readme.txt", "/Films/SciFi/readme.txt", 10, false),
                ]
            }
        }),
    );
    dir_routes.insert(
        "/Films/Series".to_string(),
        json!({
            "success": true,
            "result": {
                "entries": [dir_entry("BB", "/Films/Series/BB")]
            }
        }),
    );
    dir_routes.insert(
        "/Films/Series/BB".to_string(),
        json!({
            "success": true,
            "result": {
                "entries": [
                    file_entry("Breaking.Bad.S01E01.avi", "/Films/Series/BB/Breaking.Bad.S01E01.avi", 500, false)
                ]
            }
        }),
    );

    let (base, handle) = spawn_routed_freebox_mock(dir_routes, 7);
    let client = connected_client(&base).await;
    let settings = test_indexer_settings(2);

    let mut videos = scan_video_files(&client, "/Films", &settings)
        .await
        .expect("scan should succeed");
    videos.sort_by(|a, b| a.path.cmp(&b.path));

    assert_eq!(
        videos,
        vec![
            VideoFile {
                name: "Inception.2010.mkv".to_string(),
                path: "/Films/Inception.2010.mkv".to_string(),
                size: 1000,
            },
            VideoFile {
                name: "Dune.MP4".to_string(),
                path: "/Films/SciFi/Dune.MP4".to_string(),
                size: 2000,
            },
            VideoFile {
                name: "Breaking.Bad.S01E01.avi".to_string(),
                path: "/Films/Series/BB/Breaking.Bad.S01E01.avi".to_string(),
                size: 500,
            },
        ]
    );

    let seen = handle.join().unwrap();
    assert_eq!(seen.len(), 7);
}

#[tokio::test]
async fn scan_video_files_avoids_cycles_via_visited_set() {
    let mut dir_routes = HashMap::new();
    dir_routes.insert(
        "/Films".to_string(),
        json!({
            "success": true,
            "result": {
                "entries": [
                    dir_entry("Sub", "/Films/Sub"),
                    file_entry("Movie.mkv", "/Films/Movie.mkv", 100, false),
                ]
            }
        }),
    );
    dir_routes.insert(
        "/Films/Sub".to_string(),
        json!({
            "success": true,
            "result": {
                "entries": [
                    dir_entry("BackToRoot", "/Films"),
                    dir_entry("SelfRef", "/Films/Sub"),
                    file_entry("SubMovie.mp4", "/Films/Sub/SubMovie.mp4", 200, false),
                ]
            }
        }),
    );

    let (base, handle) = spawn_routed_freebox_mock(dir_routes, 5);
    let client = connected_client(&base).await;
    let settings = test_indexer_settings(2);

    let mut videos = scan_video_files(&client, "/Films", &settings)
        .await
        .expect("scan should avoid cycles");
    videos.sort_by(|a, b| a.path.cmp(&b.path));

    assert_eq!(
        videos,
        vec![
            VideoFile {
                name: "Movie.mkv".to_string(),
                path: "/Films/Movie.mkv".to_string(),
                size: 100,
            },
            VideoFile {
                name: "SubMovie.mp4".to_string(),
                path: "/Films/Sub/SubMovie.mp4".to_string(),
                size: 200,
            },
        ]
    );

    let seen = handle.join().unwrap();
    let ls_calls: Vec<&String> = seen
        .iter()
        .filter(|p| p.starts_with("/api/v16/fs/ls/"))
        .collect();
    assert_eq!(ls_calls.len(), 2);
}

#[tokio::test]
async fn scan_video_files_propagates_freebox_api_error() {
    let mut dir_routes = HashMap::new();
    dir_routes.insert(
        "/Films".to_string(),
        json!({
            "success": true,
            "result": {
                "entries": [dir_entry("Broken", "/Films/Broken")]
            }
        }),
    );
    dir_routes.insert(
        "/Films/Broken".to_string(),
        json!({
            "success": false,
            "error_code": "noent",
            "msg": "No such directory"
        }),
    );

    let (base, handle) = spawn_routed_freebox_mock(dir_routes, 5);
    let client = connected_client(&base).await;
    let settings = test_indexer_settings(2);

    let err = scan_video_files(&client, "/Films", &settings)
        .await
        .unwrap_err();
    assert!(matches!(err, AppError::FreeboxApi(msg) if msg.contains("noent")));

    handle.join().unwrap();
}

#[test]
fn filter_new_videos_excludes_known_paths_and_keeps_new_ones() {
    let videos = vec![
        VideoFile {
            name: "Inception.2010.mkv".to_string(),
            path: "/Films/Inception.2010.mkv".to_string(),
            size: 1000,
        },
        VideoFile {
            name: "Dune.2021.mkv".to_string(),
            path: "/Films/Dune.2021.mkv".to_string(),
            size: 2000,
        },
        VideoFile {
            name: "Breaking.Bad.S01E01.mkv".to_string(),
            path: "/Series/BB/S01E01.mkv".to_string(),
            size: 500,
        },
    ];

    let all = filter_new_videos(videos.clone(), &HashSet::new());
    assert_eq!(all.len(), 3);

    let known = HashSet::from([
        "/Films/Inception.2010.mkv".to_string(),
        "/Series/BB/S01E01.mkv".to_string(),
    ]);
    let filtered = filter_new_videos(videos, &known);
    assert_eq!(
        filtered,
        vec![VideoFile {
            name: "Dune.2021.mkv".to_string(),
            path: "/Films/Dune.2021.mkv".to_string(),
            size: 2000,
        }]
    );
}

#[tokio::test]
async fn collect_existing_catalog_loads_movies_series_and_episodes() {
    let mut routes = HashMap::new();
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
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/inception",
                    "fields": {
                        "type": { "stringValue": "movie" },
                        "title": { "stringValue": "Inception" },
                        "tmdb_id": { "integerValue": "27205" },
                        "overview": { "stringValue": "Rêves" },
                        "poster_url": { "stringValue": "https://img/p.jpg" },
                        "backdrop_url": { "stringValue": "https://img/b.jpg" },
                        "allowed_profiles": { "arrayValue": { "values": [] } },
                        "file_path": { "stringValue": "/Films/Inception.2010.mkv" }
                    }
                },
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/bb",
                    "fields": {
                        "type": { "stringValue": "series" },
                        "title": { "stringValue": "Breaking Bad" },
                        "tmdb_id": { "integerValue": "1396" },
                        "overview": { "stringValue": "Chimie" },
                        "poster_url": { "stringValue": "https://img/bb.jpg" },
                        "backdrop_url": { "stringValue": "https://img/bb_bg.jpg" },
                        "allowed_profiles": { "arrayValue": { "values": [] } }
                    }
                },
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/home-show",
                    "fields": {
                        "type": { "stringValue": "series" },
                        "title": { "stringValue": "Vacances Famille" },
                        "overview": { "stringValue": "Perso" },
                        "poster_url": { "stringValue": "" },
                        "backdrop_url": { "stringValue": "" },
                        "allowed_profiles": { "arrayValue": { "values": [] } }
                    }
                }
            ]
        }),
    );
    routes.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media/bb/episodes".to_string(),
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/bb/episodes/s01e01",
                    "fields": {
                        "season": { "integerValue": "1" },
                        "episode": { "integerValue": "1" },
                        "title": { "stringValue": "Pilot" },
                        "file_path": { "stringValue": "/Series/BB/S01E01.mkv" }
                    }
                },
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/bb/episodes/s01e02",
                    "fields": {
                        "season": { "integerValue": "1" },
                        "episode": { "integerValue": "2" },
                        "title": { "stringValue": "Cat's in the Bag..." },
                        "file_path": { "stringValue": "/Series/BB/S01E02.mkv" }
                    }
                }
            ]
        }),
    );
    routes.insert(
        "/v1/projects/cinematex-test/databases/(default)/documents/media/home-show/episodes"
            .to_string(),
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/home-show/episodes/s01e01",
                    "fields": {
                        "season": { "integerValue": "1" },
                        "episode": { "integerValue": "1" },
                        "title": { "stringValue": "Jour 1" },
                        "file_path": { "stringValue": "/Series/Home/S01E01.mp4" }
                    }
                }
            ]
        }),
    );

    let (base, handle) = spawn_routed_json_mock(routes, 4);
    let firebase_cfg = FirebaseSettings {
        auth_base_url: "http://127.0.0.1:1".to_string(),
        token_base_url: base.clone(),
        firestore_base_url: base,
    };
    let http_cfg = HttpSettings {
        connect_timeout_secs: 2,
        request_timeout_secs: 5,
    };
    let mut client =
        FirebaseClient::new("cinematex-test", "fake-api-key", &firebase_cfg, &http_cfg)
            .unwrap()
            .with_refresh_token("test-refresh");

    let catalog = collect_existing_catalog(&mut client)
        .await
        .expect("collect catalog should succeed");

    assert_eq!(
        catalog.known_path,
        HashSet::from([
            "/Films/Inception.2010.mkv".to_string(),
            "/Series/BB/S01E01.mkv".to_string(),
            "/Series/BB/S01E02.mkv".to_string(),
            "/Series/Home/S01E01.mp4".to_string(),
        ])
    );
    assert_eq!(catalog.series_by_tmdb.len(), 1);
    assert_eq!(catalog.series_by_tmdb.get(&1396), Some(&"bb".to_string()));
    assert_eq!(
        catalog.series_by_title.get("breaking bad"),
        Some(&"bb".to_string())
    );
    assert_eq!(
        catalog.series_by_title.get("vacances famille"),
        Some(&"home-show".to_string())
    );

    let seen = handle.join().unwrap();
    assert_eq!(seen.len(), 4);
}
