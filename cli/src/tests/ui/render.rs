use super::*;
use crate::freebox::PartitionInfo;
use crate::indexer::IndexReport;

#[test]
fn draw_renders_header_body_and_footer_without_panic() {
    let mut state = AppState::new();
    state.active_tab = Tab::Torrents;
    state.status_message = Some("Prêt".into());

    let rendered = render_to_string(&state, 100, 20);
    assert!(rendered.contains("Cinematex"));
    assert!(rendered.contains("Torrents"));
    assert!(rendered.contains("TODO"));
    assert!(rendered.contains("Prêt"));
}

#[test]
fn draw_requests_tab_renders_list_and_detail_panel() {
    let mut state = AppState::new();
    state.active_tab = Tab::Requests;
    state.apply_event(AppEvent::RequestsLoaded(Ok(vec![sample_request(
        "r1",
        "Inception",
        RequestStatus::Pending,
    )])));

    let rendered = render_to_string(&state, 120, 24);
    assert!(rendered.contains("Demandes (1)"));
    assert!(rendered.contains("Inception"));
    assert!(rendered.contains("Détails"));
    assert!(rendered.contains("27205"));
}

#[test]
fn draw_catalog_and_profiles_tabs_render_cleanly() {
    let mut state = AppState::new();
    state.apply_event(AppEvent::MediaLoaded(Ok(vec![sample_media(
        "m1",
        "Inception",
        vec!["p1"],
    )])));
    state.apply_event(AppEvent::ProfilesLoaded(Ok(vec![
        sample_profile("p1", "Loris", false),
        sample_profile("p2", "Léo", true),
    ])));

    state.active_tab = Tab::Catalog;
    let catalog = render_to_string(&state, 120, 24);
    assert!(catalog.contains("Catalogue (1)"));
    assert!(catalog.contains("Inception"));
    assert!(catalog.contains("[x] Loris"));
    assert!(catalog.contains("[ ] Léo"));

    state.active_tab = Tab::Profiles;
    state.new_profile = Some(state::NewProfileForm {
        name: "Alice".into(),
        is_kid: true,
    });
    let profiles = render_to_string(&state, 120, 24);
    assert!(profiles.contains("Profils (2)"));
    assert!(profiles.contains("Nouveau profil"));
    assert!(profiles.contains("Alice_"));
}

#[test]
fn draw_home_with_storage_and_scan_report() {
    let mut state = AppState::new();
    state.scan_path = "/Disque dur/Films".to_string();
    state.apply_event(AppEvent::StorageLoaded(Ok(vec![PartitionInfo {
        label: "Disque dur".into(),
        state: "mounted".into(),
        total_bytes: 2 * 1024 * 1024 * 1024 * 1024,
        used_bytes: 512 * 1024 * 1024 * 1024,
        free_bytes: 1536 * 1024 * 1024 * 1024,
    }])));

    let home = render_to_string(&state, 120, 24);
    assert!(home.contains("Stockage Freebox"));
    assert!(home.contains("Disque dur"));
    assert!(home.contains("1.50 To libre"));

    state.active_tab = Tab::Scan;
    state.apply_event(AppEvent::ScanLog(
        "[INFO] film indexé (tmdb) : Inception (/Films/Inception.mkv)".into(),
    ));
    state.apply_event(AppEvent::ScanFinished(Ok(IndexReport {
        scanned: 10,
        skipped_existing: 7,
        indexed_movies: 2,
        indexed_episodes: 1,
        fallback_local: 0,
        fulfilled_requests: 1,
        unparsed: 0,
    })));
    let scan = render_to_string(&state, 120, 24);
    assert!(scan.contains("/Disque dur/Films"));
    assert!(scan.contains("Films ajoutés"));
    assert!(scan.contains("Demandes satisfaites"));
    assert!(scan.contains("Journal d'indexation (1)"));
    assert!(scan.contains("Inception"));
}

#[test]
fn format_bytes_formats_units() {
    assert_eq!(format_bytes(512), "512 o");
    assert_eq!(format_bytes(5 * 1024 * 1024), "5.0 Mo");
    assert_eq!(format_bytes(10 * 1024 * 1024 * 1024), "10.0 Go");
    assert_eq!(format_bytes(2 * 1024 * 1024 * 1024 * 1024), "2.00 To");
}
