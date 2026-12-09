use super::*;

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

#[tokio::test]
async fn index_directory_with_log_handles_episodes_fallback_and_emits_log_lines() {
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
        json!({ "success": true, "result": { "session_token": "tok" } }),
    );
    routes.insert(
        fs_ls_route("/Series"),
        json!({
            "success": true,
            "result": {
                "entries": [
                    file_entry("UnknownShow.S01E01.mkv", "/Series/UnknownShow.S01E01.mkv", 100, false),
                    file_entry("1080p.mkv", "/Series/1080p.mkv", 50, false)
                ]
            }
        }),
    );
    routes.insert(
        "POST /v1/token".to_string(),
        json!({ "id_token": "tok", "expires_in": "3600", "refresh_token": "test-refresh" }),
    );
    routes.insert(
        "GET /v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({}),
    );
    routes.insert(
        "GET /v1/projects/cinematex-test/databases/(default)/documents/requests".to_string(),
        json!({}),
    );
    routes.insert("GET /search/tv".to_string(), json!({ "results": [] }));
    routes.insert(
        "POST /v1/projects/cinematex-test/databases/(default)/documents/media".to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/s-local",
            "fields": {
                "type": { "stringValue": "series" },
                "title": { "stringValue": "UnknownShow" },
                "overview": { "stringValue": "" },
                "poster_url": { "stringValue": "" },
                "backdrop_url": { "stringValue": "" },
                "allowed_profiles": { "arrayValue": { "values": [] } }
            }
        }),
    );
    routes.insert(
        "POST /v1/projects/cinematex-test/databases/(default)/documents/media/s-local/episodes"
            .to_string(),
        json!({
            "name": "projects/cinematex-test/databases/(default)/documents/media/s-local/episodes/e-1",
            "fields": {
                "season": { "integerValue": "1" },
                "episode": { "integerValue": "1" },
                "title": { "stringValue": "S01E01" },
                "file_path": { "stringValue": "/Series/UnknownShow.S01E01.mkv" }
            }
        }),
    );

    let (base, handle) = spawn_routed_mock_with_bodies(routes, 10);
    let freebox = connected_client(&base).await;
    let (tmdb, mut firebase) = test_clients_for_base(&base);
    let settings = test_indexer_settings(2);

    let mut logs = Vec::new();
    let report = index_directory_with_log(
        &freebox,
        &tmdb,
        &mut firebase,
        "/Series",
        &settings,
        &[],
        |line| logs.push(line),
    )
    .await
    .expect("episode scan should succeed");

    assert_eq!(report.indexed_episodes, 1);
    assert_eq!(report.fallback_local, 1);
    assert_eq!(report.unparsed, 1);
    assert!(logs.iter().any(|l| l.contains("épisode indexé (local)")));
    assert!(
        logs.iter()
            .any(|l| l.contains("nom de fichier non reconnu"))
    );
    let _ = handle.join();
}
