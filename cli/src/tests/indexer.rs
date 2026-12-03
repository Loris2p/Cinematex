use super::*;
use crate::config::{FirebaseSettings, FreeboxSettings, HttpSettings};
use crate::errors::AppError;
use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde_json::json;
use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::thread;
use std::time::Duration;

#[test]
fn is_video_file_matches_extensions_case_insensitively_and_rejects_others() {
    let allowed = vec!["mkv".to_string(), ".mp4".to_string(), "AVI".to_string()];

    assert!(is_video_file("Inception.mkv", &allowed));
    assert!(is_video_file("FILM.MP4", &allowed));
    assert!(is_video_file("serie.s01e01.Avi", &allowed));
    assert!(is_video_file("/Disque dur/Films/Matrix.MKV", &allowed));

    assert!(!is_video_file("Inception.srt", &allowed));
    assert!(!is_video_file("README", &allowed));
    assert!(!is_video_file("notes.txt", &allowed));
    assert!(!is_video_file("", &allowed));
    assert!(!is_video_file("dossier/", &allowed));
}

#[test]
fn parse_filename_movies_with_year_tags_and_underscores() {
    assert_eq!(
        parse_filename("Inception.2010.1080p.MULTI.BluRay.x264.mkv"),
        Some(ParsedMedia::Movie {
            title: "Inception".to_string(),
            year: Some(2010),
        })
    );
    assert_eq!(
        parse_filename("Inception_2010_1080p_FRENCH.mkv"),
        Some(ParsedMedia::Movie {
            title: "Inception".to_string(),
            year: Some(2010),
        })
    );
    assert_eq!(
        parse_filename("Interstellar (2014) [2160p].mp4"),
        Some(ParsedMedia::Movie {
            title: "Interstellar".to_string(),
            year: Some(2014),
        })
    );
    assert_eq!(
        parse_filename("Spider-Man.2002.WEB-DL.mkv"),
        Some(ParsedMedia::Movie {
            title: "Spider-Man".to_string(),
            year: Some(2002),
        })
    );
    assert_eq!(
        parse_filename("2001.A.Space.Odyssey.1968.BluRay.mkv"),
        Some(ParsedMedia::Movie {
            title: "2001 A Space Odyssey".to_string(),
            year: Some(1968),
        })
    );
}

#[test]
fn parse_filename_movies_without_year() {
    assert_eq!(
        parse_filename("Matrix.1080p.FRENCH.WEB-DL.mkv"),
        Some(ParsedMedia::Movie {
            title: "Matrix".to_string(),
            year: None,
        })
    );
    assert_eq!(
        parse_filename("Amelie.mp4"),
        Some(ParsedMedia::Movie {
            title: "Amelie".to_string(),
            year: None,
        })
    );
    assert_eq!(
        parse_filename("Dune - 2160p.mkv"),
        Some(ParsedMedia::Movie {
            title: "Dune".to_string(),
            year: None,
        })
    );
}

#[test]
fn parse_filename_episodes_sxxexx_and_nxnn_formats() {
    assert_eq!(
        parse_filename("Breaking.Bad.S01E02.720p.mkv"),
        Some(ParsedMedia::Episode {
            series_title: "Breaking Bad".to_string(),
            year: None,
            season: 1,
            episode: 2,
        })
    );
    assert_eq!(
        parse_filename("Breaking_Bad_s02e10_FRENCH.mkv"),
        Some(ParsedMedia::Episode {
            series_title: "Breaking Bad".to_string(),
            year: None,
            season: 2,
            episode: 10,
        })
    );
    assert_eq!(
        parse_filename("Lost.1x02.FRENCH.avi"),
        Some(ParsedMedia::Episode {
            series_title: "Lost".to_string(),
            year: None,
            season: 1,
            episode: 2,
        })
    );
    assert_eq!(
        parse_filename("The.Office.2005.S01E01.1080p.mkv"),
        Some(ParsedMedia::Episode {
            series_title: "The Office".to_string(),
            year: Some(2005),
            season: 1,
            episode: 1,
        })
    );
}

#[test]
fn parse_filename_returns_none_for_unusable_names() {
    assert_eq!(parse_filename(""), None);
    assert_eq!(parse_filename("S01E01.mkv"), None);
    assert_eq!(parse_filename("1080p.BluRay.mkv"), None);
    assert_eq!(parse_filename("___.mkv"), None);
}

fn fs_ls_route(dir: &str) -> String {
    format!("/api/v16/fs/ls/{}", STANDARD.encode(dir))
}

fn dir_entry(name: &str, full_path: &str) -> serde_json::Value {
    json!({
        "name": name,
        "path": STANDARD.encode(full_path),
        "type": "dir",
    })
}

fn file_entry(name: &str, full_path: &str, size: u64, hidden: bool) -> serde_json::Value {
    json!({
        "name": name,
        "path": STANDARD.encode(full_path),
        "type": "file",
        "size": size,
        "hidden": hidden,
    })
}

fn spawn_routed_json_mock(
    routes: HashMap<String, serde_json::Value>,
    expected_requests: usize,
) -> (String, thread::JoinHandle<Vec<String>>) {
    let listener = TcpListener::bind("127.0.0.1:0").expect("bind mock server");
    let addr = listener.local_addr().unwrap();
    let handle = thread::spawn(move || {
        let mut seen_paths = Vec::with_capacity(expected_requests);
        for _ in 0..expected_requests {
            let (mut stream, _) = listener.accept().expect("accept connection");
            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
            let mut buf = [0_u8; 8192];
            let n = stream.read(&mut buf).unwrap_or(0);
            let raw_req = String::from_utf8_lossy(&buf[..n]);
            let req_path = raw_req
                .lines()
                .next()
                .and_then(|line| line.split_whitespace().nth(1))
                .unwrap_or("")
                .to_string();
            seen_paths.push(req_path.clone());

            let (status, body) = match routes.get(&req_path) {
                Some(val) => ("200 OK", val.to_string()),
                None => (
                    "404 Not Found",
                    json!({
                        "success": false,
                        "error_code": "not_found",
                        "msg": format!("unexpected route: {req_path}")
                    })
                    .to_string(),
                ),
            };
            let raw_resp = format!(
                "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            stream
                .write_all(raw_resp.as_bytes())
                .expect("write response");
            let _ = stream.flush();
        }
        seen_paths
    });
    (format!("http://{addr}"), handle)
}

fn spawn_routed_freebox_mock(
    dir_routes: HashMap<String, serde_json::Value>,
    expected_requests: usize,
) -> (String, thread::JoinHandle<Vec<String>>) {
    let mut routes = HashMap::new();
    routes.insert(
        "/api_version".to_string(),
        json!({
            "api_version": "16.1",
            "api_base_url": "/api/"
        }),
    );
    routes.insert(
        "/api/v16/login/".to_string(),
        json!({
            "success": true,
            "result": { "challenge": "test_challenge" }
        }),
    );
    routes.insert(
        "/api/v16/login/session/".to_string(),
        json!({
            "success": true,
            "result": { "session_token": "test_session_token" }
        }),
    );
    for (dir, payload) in dir_routes {
        routes.insert(fs_ls_route(&dir), payload);
    }
    spawn_routed_json_mock(routes, expected_requests)
}

async fn connected_client(base_url: &str) -> FreeboxClient {
    let freebox_cfg = FreeboxSettings {
        base_url: base_url.to_string(),
        media_root: None,
    };
    let http_cfg = HttpSettings {
        connect_timeout_secs: 2,
        request_timeout_secs: 5,
    };
    let mut client = FreeboxClient::connect(&freebox_cfg, &http_cfg)
        .await
        .expect("connect to mock freebox");
    client
        .open_session("test_app_token")
        .await
        .expect("open mock session");
    client
}

fn test_indexer_settings(max_concurrency: usize) -> IndexerSettings {
    IndexerSettings {
        video_extensions: vec!["mkv".to_string(), "mp4".to_string(), "avi".to_string()],
        max_concurrency,
    }
}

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
