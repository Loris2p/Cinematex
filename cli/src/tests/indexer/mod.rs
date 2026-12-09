mod cleanup;
mod enrich;
mod parser;
mod pipeline;
mod scanner;

use super::*;
use crate::config::{FirebaseSettings, FreeboxSettings, HttpSettings, TmdbSettings};
use crate::tmdb::TmdbClient;
use base64::{Engine as _, engine::general_purpose::STANDARD};
use serde_json::json;
use std::collections::HashMap;
use std::io::{Read, Write};
use std::net::TcpListener;
use std::thread;
use std::time::Duration;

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
