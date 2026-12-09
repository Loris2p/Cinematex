use std::{
    io::{Cursor, Read, Write},
    net::TcpListener,
    thread,
    time::Duration,
};

use image::{DynamicImage, ImageFormat};
use tokio::sync::mpsc;

use crate::{
    config::{FirebaseSettings, HttpSettings},
    firebase::FirebaseClient,
    indexer::MissingItem,
    ui::{
        state::{AppEvent, UiCommand},
        worker::{fetch_poster, handle_firebase_command},
    },
};

fn spawn_binary_server(status: &str, content_type: &str, body: Vec<u8>) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").expect("bind mock server");
    let addr = listener.local_addr().expect("local addr");
    let status = status.to_string();
    let content_type = content_type.to_string();
    thread::spawn(move || {
        if let Ok((mut stream, _)) = listener.accept() {
            let mut buf = [0u8; 1024];
            let _ = stream.read(&mut buf);
            let header = format!(
                "HTTP/1.1 {status}\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                body.len()
            );
            let _ = stream.write_all(header.as_bytes());
            let _ = stream.write_all(&body);
        }
    });
    format!("http://{addr}/poster.png")
}

#[tokio::test]
async fn fetch_poster_decodes_valid_png_and_handles_http_and_decode_errors() {
    let img = DynamicImage::new_rgb8(2, 2);
    let mut png_bytes = Vec::new();
    img.write_to(&mut Cursor::new(&mut png_bytes), ImageFormat::Png)
        .expect("encode png");

    let ok_url = spawn_binary_server("200 OK", "image/png", png_bytes);
    let decoded = fetch_poster(&ok_url)
        .await
        .expect("valid png should decode");
    assert_eq!(decoded.width(), 2);
    assert_eq!(decoded.height(), 2);

    let err_url = spawn_binary_server("404 Not Found", "text/plain", b"missing".to_vec());
    let http_err = fetch_poster(&err_url).await.expect_err("404 should fail");
    assert!(http_err.contains("Réponse HTTP"));

    let bad_url = spawn_binary_server("200 OK", "image/png", b"not-an-image".to_vec());
    let decode_err = fetch_poster(&bad_url)
        .await
        .expect_err("invalid image bytes should fail");
    assert!(decode_err.contains("Décodage image"));
}

fn spawn_firestore_mock(status: &'static str, body: &'static str, max_requests: usize) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").expect("bind mock firestore");
    let addr = listener.local_addr().expect("local addr");
    listener.set_nonblocking(false).expect("blocking listener");
    thread::spawn(move || {
        for _ in 0..max_requests {
            let Ok((mut stream, _)) = listener.accept() else {
                break;
            };
            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
            let mut buf = [0u8; 4096];
            let n = stream.read(&mut buf).unwrap_or(0);
            let req = String::from_utf8_lossy(&buf[..n]);
            let (resp_status, resp_body) = if req.starts_with("POST /v1/token") {
                (
                    "200 OK",
                    r#"{"id_token":"tok","expires_in":"3600","refresh_token":"refresh-tok"}"#,
                )
            } else {
                (status, body)
            };
            let resp = format!(
                "HTTP/1.1 {resp_status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{resp_body}",
                resp_body.len()
            );
            let _ = stream.write_all(resp.as_bytes());
        }
    });
    format!("http://{addr}")
}

fn mock_firebase(base: &str) -> FirebaseClient {
    let fb_cfg = FirebaseSettings {
        auth_base_url: base.into(),
        token_base_url: base.into(),
        firestore_base_url: base.into(),
    };
    let http_cfg = HttpSettings {
        connect_timeout_secs: 2,
        request_timeout_secs: 5,
    };
    FirebaseClient::new("proj", "key", &fb_cfg, &http_cfg)
        .expect("firebase client")
        .with_refresh_token("refresh-tok")
}

#[tokio::test]
async fn handle_firebase_command_emits_expected_events_on_ok_and_error() {
    // 1. Success paths (empty JSON `{}` satisfies list/delete/commit/patch endpoints).
    let base = spawn_firestore_mock("200 OK", "{}", 25);
    let mut fb = mock_firebase(&base);
    let (tx, mut rx) = mpsc::unbounded_channel();

    for cmd in [
        UiCommand::RefreshRequests,
        UiCommand::ApproveRequest("r1".into()),
        UiCommand::RejectRequest("r1".into()),
        UiCommand::RefreshCatalog,
        UiCommand::GrantAccess {
            media_id: "m1".into(),
            profile_id: "p1".into(),
        },
        UiCommand::RevokeAccess {
            media_id: "m1".into(),
            profile_id: "p1".into(),
        },
        UiCommand::RefreshProfiles,
        UiCommand::RemoveProfile("p1".into()),
        UiCommand::CleanMissing(vec![MissingItem::Movie {
            media_id: "m1".into(),
            title: "Film".into(),
            file_path: "/Films/a.mkv".into(),
        }]),
        UiCommand::LoadEpisodesForDelete {
            media_id: "s1".into(),
            title: "Dark".into(),
        },
        UiCommand::RemoveMedia("m1".into()),
        UiCommand::RemoveSeasons {
            series_id: "s1".into(),
            seasons: vec![1],
        },
    ] {
        handle_firebase_command(cmd, &mut fb, &tx).await;
    }

    let mut events = Vec::new();
    while let Ok(ev) = rx.try_recv() {
        events.push(ev);
    }
    assert!(
        events
            .iter()
            .any(|e| matches!(e, AppEvent::RequestsLoaded(Ok(_))))
    );
    assert!(
        events
            .iter()
            .any(|e| matches!(e, AppEvent::MediaLoaded(Ok(_))))
    );
    assert!(
        events
            .iter()
            .any(|e| matches!(e, AppEvent::ProfilesLoaded(Ok(_))))
    );
    assert!(
        events
            .iter()
            .any(|e| matches!(e, AppEvent::EpisodesForDeleteLoaded { result: Ok(_), .. }))
    );
    assert!(
        events
            .iter()
            .any(|e| matches!(e, AppEvent::ActionFinished(Ok(_))))
    );

    // 2. Error paths (HTTP 500 -> ActionFinished(Err(_))).
    let err_base = spawn_firestore_mock("500 Internal Server Error", "{}", 15);
    let mut err_fb = mock_firebase(&err_base);
    let (etx, mut erx) = mpsc::unbounded_channel();

    for cmd in [
        UiCommand::ApproveRequest("r1".into()),
        UiCommand::RejectRequest("r1".into()),
        UiCommand::GrantAccess {
            media_id: "m1".into(),
            profile_id: "p1".into(),
        },
        UiCommand::RevokeAccess {
            media_id: "m1".into(),
            profile_id: "p1".into(),
        },
        UiCommand::AddProfile {
            name: "Alice".into(),
            is_kid: false,
        },
        UiCommand::RemoveProfile("p1".into()),
        UiCommand::CleanMissing(vec![MissingItem::Movie {
            media_id: "m1".into(),
            title: "Film".into(),
            file_path: "/Films/a.mkv".into(),
        }]),
        UiCommand::RemoveMedia("m1".into()),
        UiCommand::RemoveSeasons {
            series_id: "s1".into(),
            seasons: vec![1],
        },
    ] {
        handle_firebase_command(cmd, &mut err_fb, &etx).await;
    }

    let mut err_count = 0;
    while let Ok(ev) = erx.try_recv() {
        if matches!(ev, AppEvent::ActionFinished(Err(_))) {
            err_count += 1;
        }
    }
    assert_eq!(err_count, 9);
}
