use super::*;
use crate::config::{FirebaseSettings, FreeboxSettings, HttpSettings, TmdbSettings};
use crate::errors::AppError;
use crate::tmdb::TmdbClient;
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

#[derive(Debug, Clone)]
struct RecordedRequest {
    method: String,
    path: String,
    body: String,
}

fn read_http_request(stream: &mut std::net::TcpStream) -> RecordedRequest {
    let mut raw = Vec::new();
    let mut buf = [0_u8; 4096];
    let mut header_end = None;
    loop {
        let n = stream.read(&mut buf).unwrap_or(0);
        if n == 0 {
            break;
        }
        raw.extend_from_slice(&buf[..n]);
        if header_end.is_none()
            && let Some(pos) = raw.windows(4).position(|w| w == b"\r\n\r\n")
        {
            header_end = Some(pos + 4);
        }
        if let Some(end) = header_end {
            let headers = String::from_utf8_lossy(&raw[..end]);
            let content_length = headers
                .lines()
                .find_map(|line| {
                    let (k, v) = line.split_once(':')?;
                    if k.eq_ignore_ascii_case("content-length") {
                        v.trim().parse::<usize>().ok()
                    } else {
                        None
                    }
                })
                .unwrap_or(0);
            if raw.len() >= end + content_length {
                let mut parts = headers.lines().next().unwrap_or("").split_whitespace();
                let method = parts.next().unwrap_or("").to_string();
                let req_path = parts.next().unwrap_or("").to_string();
                let body = String::from_utf8_lossy(&raw[end..end + content_length]).into_owned();
                return RecordedRequest {
                    method,
                    path: req_path,
                    body,
                };
            }
        }
    }
    let raw_str = String::from_utf8_lossy(&raw);
    let mut parts = raw_str.lines().next().unwrap_or("").split_whitespace();
    let method = parts.next().unwrap_or("").to_string();
    let req_path = parts.next().unwrap_or("").to_string();
    RecordedRequest {
        method,
        path: req_path,
        body: String::new(),
    }
}

fn spawn_routed_mock_with_bodies(
    routes: HashMap<String, serde_json::Value>,
    expected_requests: usize,
) -> (String, thread::JoinHandle<Vec<RecordedRequest>>) {
    let listener = TcpListener::bind("127.0.0.1:0").expect("bind mock server");
    let addr = listener.local_addr().unwrap();
    let handle = thread::spawn(move || {
        let mut recorded = Vec::with_capacity(expected_requests);
        for _ in 0..expected_requests {
            let (mut stream, _) = listener.accept().expect("accept connection");
            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
            let req = read_http_request(&mut stream);
            let base_path = req.path.split('?').next().unwrap_or(&req.path);
            let method_full = format!("{} {}", req.method, req.path);
            let method_base = format!("{} {base_path}", req.method);
            let matched = routes
                .get(&method_full)
                .or_else(|| routes.get(&method_base))
                .or_else(|| routes.get(&req.path))
                .or_else(|| routes.get(base_path));
            let (status, body) = match matched {
                Some(val) => ("200 OK", val.to_string()),
                None => (
                    "404 Not Found",
                    json!({
                        "success": false,
                        "error_code": "not_found",
                        "msg": format!("unexpected route: {} {}", req.method, req.path)
                    })
                    .to_string(),
                ),
            };
            recorded.push(req);
            let raw_resp = format!(
                "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            stream
                .write_all(raw_resp.as_bytes())
                .expect("write response");
            let _ = stream.flush();
        }
        recorded
    });
    (format!("http://{addr}"), handle)
}

fn spawn_routed_json_mock(
    routes: HashMap<String, serde_json::Value>,
    expected_requests: usize,
) -> (String, thread::JoinHandle<Vec<String>>) {
    let (base, handle) = spawn_routed_mock_with_bodies(routes, expected_requests);
    let paths_handle =
        thread::spawn(move || handle.join().unwrap().into_iter().map(|r| r.path).collect());
    (base, paths_handle)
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

fn test_clients_for_base(base: &str) -> (TmdbClient, FirebaseClient) {
    let http_cfg = HttpSettings {
        connect_timeout_secs: 2,
        request_timeout_secs: 5,
    };
    let tmdb_cfg = TmdbSettings {
        base_url: base.to_string(),
        image_base_url: "https://image.tmdb.org/t/p".to_string(),
        language: "fr-FR".to_string(),
    };
    let firebase_cfg = FirebaseSettings {
        auth_base_url: "http://127.0.0.1:1".to_string(),
        token_base_url: base.to_string(),
        firestore_base_url: base.to_string(),
    };
    let tmdb = TmdbClient::new("tmdb-test-token", &tmdb_cfg, &http_cfg).unwrap();
    let firebase = FirebaseClient::new("cinematex-test", "fake-api-key", &firebase_cfg, &http_cfg)
        .unwrap()
        .with_refresh_token("test-refresh");
    (tmdb, firebase)
}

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

#[tokio::test]
async fn fulfill_matching_requests_patches_by_tmdb_or_title_and_skips_closed_or_mismatched() {
    let mut routes = HashMap::new();
    routes.insert(
        "POST /v1/token?key=fake-api-key".to_string(),
        json!({
            "id_token": "tok-1",
            "refresh_token": "ref-1",
            "expires_in": "3600"
        }),
    );
    routes.insert(
        "PATCH /v1/projects/cinematex-test/databases/(default)/documents/requests/req-1"
            .to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/requests/req-1",
            "fields": {
                "profile_id": { "stringValue": "p1" },
                "tmdb_id": { "integerValue": "27205" },
                "type": { "stringValue": "movie" },
                "title": { "stringValue": "Inception (VF)" },
                "status": { "stringValue": "available" }
            }
        }),
    );
    routes.insert(
        "PATCH /v1/projects/cinematex-test/databases/(default)/documents/requests/req-2"
            .to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/requests/req-2",
            "fields": {
                "profile_id": { "stringValue": "p2" },
                "type": { "stringValue": "movie" },
                "title": { "stringValue": "  inception  " },
                "status": { "stringValue": "available" }
            }
        }),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 3);
    let (_tmdb, mut firebase) = test_clients_for_base(&base);

    let mut requests = vec![
        MediaRequest {
            id: Some("req-1".to_string()),
            profile_id: "p1".to_string(),
            tmdb_id: Some(27205),
            media_type: MediaType::Movie,
            title: "Inception (VF)".to_string(),
            poster_url: None,
            status: RequestStatus::Pending,
            created_at: None,
            progress_percent: None,
        },
        MediaRequest {
            id: Some("req-2".to_string()),
            profile_id: "p2".to_string(),
            tmdb_id: None,
            media_type: MediaType::Movie,
            title: "  inception  ".to_string(),
            poster_url: None,
            status: RequestStatus::InProgress,
            created_at: None,
            progress_percent: Some(80),
        },
        MediaRequest {
            id: Some("req-3".to_string()),
            profile_id: "p3".to_string(),
            tmdb_id: Some(27205),
            media_type: MediaType::Movie,
            title: "Inception".to_string(),
            poster_url: None,
            status: RequestStatus::Available,
            created_at: None,
            progress_percent: None,
        },
        MediaRequest {
            id: Some("req-4".to_string()),
            profile_id: "p4".to_string(),
            tmdb_id: Some(27205),
            media_type: MediaType::Movie,
            title: "Inception".to_string(),
            poster_url: None,
            status: RequestStatus::Rejected,
            created_at: None,
            progress_percent: None,
        },
        MediaRequest {
            id: Some("req-5".to_string()),
            profile_id: "p5".to_string(),
            tmdb_id: Some(27205),
            media_type: MediaType::Series,
            title: "Inception".to_string(),
            poster_url: None,
            status: RequestStatus::Pending,
            created_at: None,
            progress_percent: None,
        },
    ];

    let count = fulfill_matching_requests(
        &mut firebase,
        &mut requests,
        MediaType::Movie,
        Some(27205),
        &["Inception"],
    )
    .await
    .expect("fulfill should succeed");
    assert_eq!(count, 2);
    assert_eq!(requests[0].status, RequestStatus::Available);
    assert_eq!(requests[1].status, RequestStatus::Available);
    assert_eq!(requests[3].status, RequestStatus::Rejected);
    assert_eq!(requests[4].status, RequestStatus::Pending);

    // Second pass on already-updated in-memory requests must perform zero HTTP calls.
    let second = fulfill_matching_requests(
        &mut firebase,
        &mut requests,
        MediaType::Movie,
        Some(27205),
        &["Inception"],
    )
    .await
    .expect("second pass should succeed");
    assert_eq!(second, 0);

    let reqs = handle.join().unwrap();
    let patches: Vec<_> = reqs.iter().filter(|r| r.method == "PATCH").collect();
    assert_eq!(patches.len(), 2);
    assert!(patches[0].path.contains("updateMask.fieldPaths=status"));
    let body0: serde_json::Value = serde_json::from_str(&patches[0].body).unwrap();
    assert_eq!(body0["fields"]["status"]["stringValue"], json!("available"));
}

#[tokio::test]
async fn index_directory_short_circuits_when_no_new_videos() {
    let mut routes = HashMap::new();
    routes.insert(
        "GET /api_version".to_string(),
        json!({ "api_version": "16.1", "api_base_url": "/api/" }),
    );
    routes.insert(
        "GET /api/v16/login/".to_string(),
        json!({ "success": true, "result": { "challenge": "c" } }),
    );
    routes.insert(
        "POST /api/v16/login/session/".to_string(),
        json!({ "success": true, "result": { "session_token": "s" } }),
    );
    routes.insert(
        format!("GET {}", fs_ls_route("/Films")),
        json!({
            "success": true,
            "result": {
                "entries": [
                    file_entry("Already.2019.mkv", "/Films/Already.2019.mkv", 100, false)
                ]
            }
        }),
    );
    routes.insert(
        "POST /v1/token?key=fake-api-key".to_string(),
        json!({ "id_token": "tok", "refresh_token": "ref", "expires_in": "3600" }),
    );
    routes.insert(
        "GET /v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/m1",
                    "fields": {
                        "type": { "stringValue": "movie" },
                        "title": { "stringValue": "Already" },
                        "tmdb_id": { "integerValue": "100" },
                        "overview": { "stringValue": "" },
                        "poster_url": { "stringValue": "" },
                        "backdrop_url": { "stringValue": "" },
                        "allowed_profiles": { "arrayValue": { "values": [] } },
                        "file_path": { "stringValue": "/Films/Already.2019.mkv" }
                    }
                }
            ]
        }),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 6);
    let freebox = connected_client(&base).await;
    let (tmdb, mut firebase) = test_clients_for_base(&base);
    let settings = test_indexer_settings(2);

    let report = index_directory(&freebox, &tmdb, &mut firebase, "/Films", &settings, &[])
        .await
        .expect("short-circuit scan should succeed");

    assert_eq!(
        report,
        IndexReport {
            scanned: 1,
            skipped_existing: 1,
            ..IndexReport::default()
        }
    );

    let reqs = handle.join().unwrap();
    assert!(!reqs.iter().any(|r| r.path.contains("/requests")));
    assert!(!reqs.iter().any(|r| r.path.starts_with("/search/")));
}

#[tokio::test]
async fn index_directory_end_to_end_dedups_indexes_and_fulfills_requests() {
    let mut routes = HashMap::new();
    routes.insert(
        "GET /api_version".to_string(),
        json!({ "api_version": "16.1", "api_base_url": "/api/" }),
    );
    routes.insert(
        "GET /api/v16/login/".to_string(),
        json!({ "success": true, "result": { "challenge": "c" } }),
    );
    routes.insert(
        "POST /api/v16/login/session/".to_string(),
        json!({ "success": true, "result": { "session_token": "s" } }),
    );
    routes.insert(
        format!("GET {}", fs_ls_route("/Films")),
        json!({
            "success": true,
            "result": {
                "entries": [
                    file_entry("Already.2019.mkv", "/Films/Already.2019.mkv", 100, false),
                    file_entry("Inception.2010.1080p.mkv", "/Films/Inception.2010.1080p.mkv", 2000, false),
                    file_entry("Film.Perso.mp4", "/Films/Film.Perso.mp4", 500, false),
                    file_entry("S01E01.mkv", "/Films/S01E01.mkv", 300, false)
                ]
            }
        }),
    );
    routes.insert(
        "POST /v1/token?key=fake-api-key".to_string(),
        json!({ "id_token": "tok", "refresh_token": "ref", "expires_in": "3600" }),
    );
    routes.insert(
        "GET /v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/already-1",
                    "fields": {
                        "type": { "stringValue": "movie" },
                        "title": { "stringValue": "Already" },
                        "tmdb_id": { "integerValue": "100" },
                        "overview": { "stringValue": "" },
                        "poster_url": { "stringValue": "" },
                        "backdrop_url": { "stringValue": "" },
                        "allowed_profiles": { "arrayValue": { "values": [] } },
                        "file_path": { "stringValue": "/Films/Already.2019.mkv" }
                    }
                }
            ]
        }),
    );
    routes.insert(
        "GET /v1/projects/cinematex-test/databases/(default)/documents/requests".to_string(),
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/requests/req-1",
                    "fields": {
                        "profile_id": { "stringValue": "p1" },
                        "tmdb_id": { "integerValue": "27205" },
                        "type": { "stringValue": "movie" },
                        "title": { "stringValue": "Inception" },
                        "status": { "stringValue": "pending" }
                    }
                }
            ]
        }),
    );
    routes.insert(
        "GET /search/movie?query=Inception&language=fr-FR&year=2010".to_string(),
        json!({
            "results": [
                {
                    "id": 27205,
                    "title": "Inception",
                    "overview": "Rêves.",
                    "poster_path": "/p.jpg",
                    "backdrop_path": "/b.jpg",
                    "release_date": "2010-07-16"
                }
            ]
        }),
    );
    routes.insert("GET /search/movie".to_string(), json!({ "results": [] }));
    routes.insert(
        "POST /v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/created-1",
            "fields": {
                "type": { "stringValue": "movie" },
                "title": { "stringValue": "Created" },
                "overview": { "stringValue": "" },
                "poster_url": { "stringValue": "" },
                "backdrop_url": { "stringValue": "" },
                "allowed_profiles": { "arrayValue": { "values": [{ "stringValue": "p1" }] } },
                "file_path": { "stringValue": "/Films/any" }
            }
        }),
    );
    routes.insert(
        "PATCH /v1/projects/cinematex-test/databases/(default)/documents/requests/req-1"
            .to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/requests/req-1",
            "fields": {
                "profile_id": { "stringValue": "p1" },
                "tmdb_id": { "integerValue": "27205" },
                "type": { "stringValue": "movie" },
                "title": { "stringValue": "Inception" },
                "status": { "stringValue": "available" }
            }
        }),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 12);
    let freebox = connected_client(&base).await;
    let (tmdb, mut firebase) = test_clients_for_base(&base);
    let settings = test_indexer_settings(2);
    let profiles = vec!["p1".to_string()];

    let report = index_directory(
        &freebox,
        &tmdb,
        &mut firebase,
        "/Films",
        &settings,
        &profiles,
    )
    .await
    .expect("end-to-end scan should succeed");

    assert_eq!(
        report,
        IndexReport {
            scanned: 4,
            skipped_existing: 1,
            indexed_movies: 2,
            indexed_episodes: 0,
            fallback_local: 1,
            fulfilled_requests: 1,
            unparsed: 1,
        }
    );

    let reqs = handle.join().unwrap();
    let media_posts: Vec<_> = reqs
        .iter()
        .filter(|r| {
            r.method == "POST"
                && r.path == "/v1/projects/cinematex-test/databases/(default)/documents/media"
        })
        .collect();
    assert_eq!(media_posts.len(), 2);
}

#[test]
fn is_under_root_handles_trailing_slashes_and_prefix_boundaries() {
    assert!(is_under_root("/Freebox/Films/Matrix.mkv", "/Freebox/Films"));
    assert!(is_under_root(
        "/Freebox/Films/Matrix.mkv",
        "/Freebox/Films/"
    ));
    assert!(is_under_root("/Freebox/Films/Matrix.mkv", "/"));
    assert!(!is_under_root(
        "/Freebox/Films2/Matrix.mkv",
        "/Freebox/Films"
    ));
    assert!(!is_under_root(
        "/Freebox/Series/S01E01.mkv",
        "/Freebox/Films"
    ));
}

#[tokio::test]
async fn find_missing_media_detects_missing_under_root_and_ignores_other_roots() {
    let mut routes = HashMap::new();
    // Freebox: only Inception.mkv is still present under /Freebox/Films
    routes.insert(
        "/api_version".to_string(),
        json!({ "api_version": "16.1", "api_base_url": "/api/" }),
    );
    routes.insert(
        "/api/v16/login/".to_string(),
        json!({ "success": true, "result": { "challenge": "c" } }),
    );
    routes.insert(
        "/api/v16/login/session/".to_string(),
        json!({ "success": true, "result": { "session_token": "s" } }),
    );
    routes.insert(
        fs_ls_route("/Freebox/Films"),
        json!({
            "success": true,
            "result": {
                "entries": [file_entry("Inception.mkv", "/Freebox/Films/Inception.mkv", 100, false)]
            }
        }),
    );

    // Firebase auth + media + episodes
    routes.insert(
        "/v1/token?key=fake-api-key".to_string(),
        json!({ "id_token": "tok", "refresh_token": "ref", "expires_in": "3600" }),
    );
    routes.insert(
        "GET /v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/m-ok",
                    "fields": {
                        "type": { "stringValue": "movie" },
                        "title": { "stringValue": "Inception" },
                        "overview": { "stringValue": "" },
                        "poster_url": { "stringValue": "" },
                        "backdrop_url": { "stringValue": "" },
                        "allowed_profiles": { "arrayValue": { "values": [] } },
                        "file_path": { "stringValue": "/Freebox/Films/Inception.mkv" }
                    }
                },
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/m-gone",
                    "fields": {
                        "type": { "stringValue": "movie" },
                        "title": { "stringValue": "Matrix" },
                        "overview": { "stringValue": "" },
                        "poster_url": { "stringValue": "" },
                        "backdrop_url": { "stringValue": "" },
                        "allowed_profiles": { "arrayValue": { "values": [] } },
                        "file_path": { "stringValue": "/Freebox/Films/Matrix.mkv" }
                    }
                },
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/m-other-dir",
                    "fields": {
                        "type": { "stringValue": "movie" },
                        "title": { "stringValue": "Autre" },
                        "overview": { "stringValue": "" },
                        "poster_url": { "stringValue": "" },
                        "backdrop_url": { "stringValue": "" },
                        "allowed_profiles": { "arrayValue": { "values": [] } },
                        "file_path": { "stringValue": "/Freebox/Archives/Autre.mkv" }
                    }
                },
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/s1",
                    "fields": {
                        "type": { "stringValue": "series" },
                        "title": { "stringValue": "Lost" },
                        "overview": { "stringValue": "" },
                        "poster_url": { "stringValue": "" },
                        "backdrop_url": { "stringValue": "" },
                        "allowed_profiles": { "arrayValue": { "values": [] } }
                    }
                }
            ]
        }),
    );
    routes.insert(
        "GET /v1/projects/cinematex-test/databases/(default)/documents/media/s1/episodes"
            .to_string(),
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/s1/episodes/ep1",
                    "fields": {
                        "season": { "integerValue": "1" },
                        "episode": { "integerValue": "1" },
                        "title": { "stringValue": "Pilot" },
                        "file_path": { "stringValue": "/Freebox/Films/Lost.S01E01.mkv" }
                    }
                }
            ]
        }),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 7);
    let freebox = connected_client(&base).await;
    let (_, mut firebase) = test_clients_for_base(&base);
    let settings = test_indexer_settings(2);

    let missing = find_missing_media(&freebox, &mut firebase, "/Freebox/Films", &settings)
        .await
        .unwrap();

    assert_eq!(missing.len(), 2);
    assert!(missing.contains(&MissingItem::Movie {
        media_id: "m-gone".into(),
        title: "Matrix".into(),
        file_path: "/Freebox/Films/Matrix.mkv".into(),
    }));
    assert!(missing.contains(&MissingItem::Episode {
        series_id: "s1".into(),
        series_title: "Lost".into(),
        episode_id: "ep1".into(),
        season: 1,
        episode: 1,
        file_path: "/Freebox/Films/Lost.S01E01.mkv".into(),
    }));
    handle.join().unwrap();
}

#[tokio::test]
async fn clean_missing_items_deletes_selected_and_removes_emptied_series() {
    let mut routes = HashMap::new();
    routes.insert(
        "/v1/token?key=fake-api-key".to_string(),
        json!({ "id_token": "tok", "refresh_token": "ref", "expires_in": "3600" }),
    );
    routes.insert(
        "DELETE /v1/projects/cinematex-test/databases/(default)/documents/media/m1".to_string(),
        json!({}),
    );
    routes.insert(
        "DELETE /v1/projects/cinematex-test/databases/(default)/documents/media/s1/episodes/ep1"
            .to_string(),
        json!({}),
    );
    routes.insert(
        "GET /v1/projects/cinematex-test/databases/(default)/documents/media/s1/episodes"
            .to_string(),
        json!({ "documents": [] }),
    );
    routes.insert(
        "DELETE /v1/projects/cinematex-test/databases/(default)/documents/media/s1".to_string(),
        json!({}),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 5);
    let (_, mut firebase) = test_clients_for_base(&base);

    let deleted = clean_missing_items(
        &mut firebase,
        &[
            MissingItem::Movie {
                media_id: "m1".into(),
                title: "Matrix".into(),
                file_path: "/Films/Matrix.mkv".into(),
            },
            MissingItem::Episode {
                series_id: "s1".into(),
                series_title: "Lost".into(),
                episode_id: "ep1".into(),
                season: 1,
                episode: 1,
                file_path: "/Series/Lost.S01E01.mkv".into(),
            },
        ],
    )
    .await
    .unwrap();

    assert_eq!(deleted, 2);
    let reqs = handle.join().unwrap();
    assert!(reqs.iter().any(|r| {
        r.method == "DELETE"
            && r.path == "/v1/projects/cinematex-test/databases/(default)/documents/media/s1"
    }));
}
