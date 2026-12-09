use super::*;
use crate::config::{FirebaseSettings, HttpSettings};
use crate::models::MediaType;
use serde_json::{Value, json};
use std::io::{Read, Write};
use std::net::TcpListener;
use std::thread;
use std::time::Duration;

struct RecordedRequest {
    method: String,
    path: String,
    body: String,
}

fn parse_http_request(raw: &str) -> RecordedRequest {
    let (head, body) = raw.split_once("\r\n\r\n").unwrap_or((raw, ""));
    let first_line = head.lines().next().unwrap_or("");
    let mut parts = first_line.split_whitespace();
    let method = parts.next().unwrap_or("").to_string();
    let path = parts.next().unwrap_or("").to_string();
    RecordedRequest {
        method,
        path,
        body: body.to_string(),
    }
}

fn spawn_mock_firebase(
    responses: Vec<Value>,
) -> (String, thread::JoinHandle<Vec<RecordedRequest>>) {
    let listener = TcpListener::bind("127.0.0.1:0").expect("bind mock firebase");
    let addr = listener.local_addr().unwrap();

    let handle = thread::spawn(move || {
        // First request is always the OAuth token refresh.
        let mut all_responses = Vec::with_capacity(responses.len() + 1);
        all_responses.push(json!({
            "id_token": "tok-admin",
            "refresh_token": "ref-admin",
            "expires_in": "3600"
        }));
        all_responses.extend(responses);

        let mut recorded = Vec::with_capacity(all_responses.len());
        for resp_val in all_responses {
            let (mut stream, _) = listener.accept().expect("accept connection");
            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
            let mut buf = [0_u8; 8192];
            let n = stream.read(&mut buf).unwrap_or(0);
            let raw = String::from_utf8_lossy(&buf[..n]).into_owned();
            recorded.push(parse_http_request(&raw));

            let body = resp_val.to_string();
            let raw_resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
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

fn test_firebase_client(base_url: &str) -> FirebaseClient {
    let settings = FirebaseSettings {
        auth_base_url: base_url.to_string(),
        token_base_url: base_url.to_string(),
        firestore_base_url: base_url.to_string(),
    };
    let http = HttpSettings {
        connect_timeout_secs: 5,
        request_timeout_secs: 15,
    };
    FirebaseClient::new("cinematex-test", "fake-api-key", &settings, &http)
        .unwrap()
        .with_refresh_token("ref-0")
}

#[tokio::test]
async fn add_profile_rejects_empty_or_whitespace_name() {
    let mut fb = test_firebase_client("http://127.0.0.1:1");
    let err = add_profile(&mut fb, "   ", "", false).await.unwrap_err();
    assert!(matches!(err, AppError::Config(_)));
}

#[tokio::test]
async fn add_profile_trims_name_and_posts_to_profiles_collection() {
    let (base, handle) = spawn_mock_firebase(vec![json!({
        "name": "projects/cinematex-test/databases/(default)/documents/profiles/p-new",
        "fields": {
            "name": { "stringValue": "Léo" },
            "avatar_url": { "stringValue": "https://img/leo.png" },
            "is_kid": { "booleanValue": true }
        }
    })]);
    let mut fb = test_firebase_client(&base);

    let created = add_profile(&mut fb, "  Léo  ", "https://img/leo.png", true)
        .await
        .unwrap();

    assert_eq!(created.id.as_deref(), Some("p-new"));
    assert_eq!(created.name, "Léo");
    assert_eq!(created.avatar_url, "https://img/leo.png");
    assert!(created.is_kid);

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "POST");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/profiles"
    );
    let body: Value = serde_json::from_str(&reqs[1].body).unwrap();
    assert_eq!(body["fields"]["name"]["stringValue"], "Léo");
    assert_eq!(
        body["fields"]["avatar_url"]["stringValue"],
        "https://img/leo.png"
    );
    assert_eq!(body["fields"]["is_kid"]["booleanValue"], true);
}

#[tokio::test]
async fn list_profile_decodes_profiles_from_firestore() {
    let (base, handle) = spawn_mock_firebase(vec![json!({
        "documents": [
            {
                "name": "projects/cinematex-test/databases/(default)/documents/profiles/p1",
                "fields": {
                    "name": { "stringValue": "Loris" },
                    "avatar_url": { "stringValue": "" },
                    "is_kid": { "booleanValue": false }
                }
            },
            {
                "name": "projects/cinematex-test/databases/(default)/documents/profiles/p2",
                "fields": {
                    "name": { "stringValue": "Léo" },
                    "avatar_url": { "stringValue": "https://img/leo.png" },
                    "is_kid": { "booleanValue": true }
                }
            }
        ]
    })]);
    let mut fb = test_firebase_client(&base);

    let profiles = list_profile(&mut fb).await.unwrap();

    assert_eq!(profiles.len(), 2);
    assert_eq!(profiles[0].id.as_deref(), Some("p1"));
    assert_eq!(profiles[0].name, "Loris");
    assert!(!profiles[0].is_kid);
    assert_eq!(profiles[1].id.as_deref(), Some("p2"));
    assert_eq!(profiles[1].name, "Léo");
    assert!(profiles[1].is_kid);

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "GET");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/profiles?pageSize=300"
    );
}

#[tokio::test]
async fn remove_profile_deletes_profile_document() {
    let (base, handle) = spawn_mock_firebase(vec![json!({})]);
    let mut fb = test_firebase_client(&base);

    remove_profile(&mut fb, "p42").await.unwrap();

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "DELETE");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/profiles/p42"
    );
}

#[tokio::test]
async fn grant_access_sends_array_union_transform_on_media() {
    let (base, handle) = spawn_mock_firebase(vec![json!({
        "commitTime": "2026-01-01T00:00:00Z"
    })]);
    let mut fb = test_firebase_client(&base);

    grant_access(&mut fb, "m1", "p1").await.unwrap();

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "POST");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents:commit"
    );
    let body: Value = serde_json::from_str(&reqs[1].body).unwrap();
    let transform = &body["writes"][0]["transform"];
    assert_eq!(
        transform["document"],
        "projects/cinematex-test/databases/(default)/documents/media/m1"
    );
    let ft = &transform["fieldTransforms"][0];
    assert_eq!(ft["fieldPath"], "allowed_profiles");
    assert_eq!(
        ft["appendMissingElements"]["values"][0]["stringValue"],
        "p1"
    );
}

#[tokio::test]
async fn revoke_access_sends_array_remove_transform_on_media() {
    let (base, handle) = spawn_mock_firebase(vec![json!({
        "commitTime": "2026-01-01T00:00:00Z"
    })]);
    let mut fb = test_firebase_client(&base);

    revoke_access(&mut fb, "m1", "p1").await.unwrap();

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "POST");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents:commit"
    );
    let body: Value = serde_json::from_str(&reqs[1].body).unwrap();
    let transform = &body["writes"][0]["transform"];
    assert_eq!(
        transform["document"],
        "projects/cinematex-test/databases/(default)/documents/media/m1"
    );
    let ft = &transform["fieldTransforms"][0];
    assert_eq!(ft["fieldPath"], "allowed_profiles");
    assert_eq!(ft["removeAllFromArray"]["values"][0]["stringValue"], "p1");
}

#[tokio::test]
async fn list_requests_decodes_media_requests() {
    let (base, handle) = spawn_mock_firebase(vec![json!({
        "documents": [
            {
                "name": "projects/cinematex-test/databases/(default)/documents/requests/r1",
                "fields": {
                    "profile_id": { "stringValue": "p1" },
                    "tmdb_id": { "integerValue": "27205" },
                    "type": { "stringValue": "movie" },
                    "title": { "stringValue": "Inception" },
                    "status": { "stringValue": "in_progress" },
                    "progress_percent": { "integerValue": "45" }
                }
            }
        ]
    })]);
    let mut fb = test_firebase_client(&base);

    let req_list = list_requests(&mut fb).await.unwrap();

    assert_eq!(req_list.len(), 1);
    assert_eq!(req_list[0].id.as_deref(), Some("r1"));
    assert_eq!(req_list[0].profile_id, "p1");
    assert_eq!(req_list[0].media_type, MediaType::Movie);
    assert_eq!(req_list[0].title, "Inception");
    assert_eq!(req_list[0].status, RequestStatus::InProgress);
    assert_eq!(req_list[0].progress_percent, Some(45));

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "GET");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/requests?pageSize=300"
    );
}

#[tokio::test]
async fn reject_request_patches_status_to_rejected() {
    let (base, handle) = spawn_mock_firebase(vec![json!({
        "name": "projects/cinematex-test/databases/(default)/documents/requests/r9",
        "fields": {
            "status": { "stringValue": "rejected" }
        }
    })]);
    let mut fb = test_firebase_client(&base);

    reject_request(&mut fb, "r9").await.unwrap();

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "PATCH");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/requests/r9?updateMask.fieldPaths=status"
    );
    let body: Value = serde_json::from_str(&reqs[1].body).unwrap();
    assert_eq!(body["fields"]["status"]["stringValue"], "rejected");
}

#[tokio::test]
async fn accept_request_patches_status_to_approved() {
    let (base, handle) = spawn_mock_firebase(vec![json!({
        "name": "projects/cinematex-test/databases/(default)/documents/requests/r9",
        "fields": {
            "status": { "stringValue": "approved" }
        }
    })]);
    let mut fb = test_firebase_client(&base);

    accept_request(&mut fb, "r9").await.unwrap();

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "PATCH");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/requests/r9?updateMask.fieldPaths=status"
    );
    let body: Value = serde_json::from_str(&reqs[1].body).unwrap();
    assert_eq!(body["fields"]["status"]["stringValue"], "approved");
}

#[tokio::test]
async fn list_media_decodes_media_from_firestore() {
    let (base, handle) = spawn_mock_firebase(vec![json!({
        "documents": [
            {
                "name": "projects/cinematex-test/databases/(default)/documents/media/m1",
                "fields": {
                    "type": { "stringValue": "movie" },
                    "title": { "stringValue": "Inception" },
                    "tmdb_id": { "integerValue": "27205" },
                    "overview": { "stringValue": "Rêves" },
                    "poster_url": { "stringValue": "" },
                    "backdrop_url": { "stringValue": "" },
                    "allowed_profiles": { "arrayValue": { "values": [{ "stringValue": "p1" }] } },
                    "file_path": { "stringValue": "/Films/Inception.mkv" }
                }
            }
        ]
    })]);
    let mut fb = test_firebase_client(&base);

    let items = list_media(&mut fb).await.unwrap();

    assert_eq!(items.len(), 1);
    assert_eq!(items[0].id.as_deref(), Some("m1"));
    assert_eq!(items[0].title, "Inception");
    assert_eq!(items[0].allowed_profiles, vec!["p1"]);

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 2);
    assert_eq!(reqs[1].method, "GET");
    assert_eq!(
        reqs[1].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/media?pageSize=300"
    );
}

#[tokio::test]
async fn remove_media_deletes_episodes_then_parent_document() {
    let (base, handle) = spawn_mock_firebase(vec![
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/s1/episodes/ep1",
                    "fields": {
                        "season": { "integerValue": "1" },
                        "episode": { "integerValue": "1" },
                        "title": { "stringValue": "Pilot" },
                        "file_path": { "stringValue": "/Series/S01E01.mkv" }
                    }
                }
            ]
        }),
        json!({}),
        json!({}),
    ]);
    let mut fb = test_firebase_client(&base);

    let deleted_eps = remove_media(&mut fb, "s1").await.unwrap();
    assert_eq!(deleted_eps, 1);

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 4);
    assert_eq!(reqs[2].method, "DELETE");
    assert_eq!(
        reqs[2].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/media/s1/episodes/ep1"
    );
    assert_eq!(reqs[3].method, "DELETE");
    assert_eq!(
        reqs[3].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/media/s1"
    );
}

#[tokio::test]
async fn remove_seasons_deletes_only_targeted_season_and_keeps_series_when_others_remain() {
    let (base, handle) = spawn_mock_firebase(vec![
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/s1/episodes/ep1",
                    "fields": {
                        "season": { "integerValue": "1" },
                        "episode": { "integerValue": "1" },
                        "title": { "stringValue": "S1E1" },
                        "file_path": { "stringValue": "/Series/S01E01.mkv" }
                    }
                },
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/s1/episodes/ep2",
                    "fields": {
                        "season": { "integerValue": "2" },
                        "episode": { "integerValue": "1" },
                        "title": { "stringValue": "S2E1" },
                        "file_path": { "stringValue": "/Series/S02E01.mkv" }
                    }
                }
            ]
        }),
        json!({}),
    ]);
    let mut fb = test_firebase_client(&base);

    let (deleted, series_deleted) = remove_seasons(&mut fb, "s1", &[1]).await.unwrap();
    assert_eq!(deleted, 1);
    assert!(!series_deleted);

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 3);
    assert_eq!(reqs[2].method, "DELETE");
    assert_eq!(
        reqs[2].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/media/s1/episodes/ep1"
    );
}

#[tokio::test]
async fn remove_seasons_deletes_series_when_all_seasons_removed() {
    let (base, handle) = spawn_mock_firebase(vec![
        json!({
            "documents": [
                {
                    "name": "projects/cinematex-test/databases/(default)/documents/media/s1/episodes/ep1",
                    "fields": {
                        "season": { "integerValue": "1" },
                        "episode": { "integerValue": "1" },
                        "title": { "stringValue": "S1E1" },
                        "file_path": { "stringValue": "/Series/S01E01.mkv" }
                    }
                }
            ]
        }),
        json!({}),
        json!({}),
    ]);
    let mut fb = test_firebase_client(&base);

    let (deleted, series_deleted) = remove_seasons(&mut fb, "s1", &[1]).await.unwrap();
    assert_eq!(deleted, 1);
    assert!(series_deleted);

    let reqs = handle.join().unwrap();
    assert_eq!(reqs.len(), 4);
    assert_eq!(reqs[3].method, "DELETE");
    assert_eq!(
        reqs[3].path,
        "/v1/projects/cinematex-test/databases/(default)/documents/media/s1"
    );
}
