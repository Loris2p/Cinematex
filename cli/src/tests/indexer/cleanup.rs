use super::*;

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
