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

#[test]
fn draw_empty_error_and_detail_states_render_cleanly() {
    let mut state = AppState::new();

    // Home with Freebox error.
    state.apply_event(AppEvent::StorageLoaded(Err("timeout".into())));
    let home_err = render_to_string(&state, 100, 24);
    assert!(home_err.contains("Indisponible (timeout)"));
    assert!(home_err.contains("Impossible de lire le stockage Freebox"));

    // Home with yellow (>=75%) and red (>=90%) partition gauges + empty label fallback.
    state.apply_event(AppEvent::StorageLoaded(Ok(vec![
        PartitionInfo {
            label: String::new(),
            state: "mounted".into(),
            total_bytes: 1000,
            used_bytes: 800,
            free_bytes: 200,
        },
        PartitionInfo {
            label: "Plein".into(),
            state: "mounted".into(),
            total_bytes: 1000,
            used_bytes: 950,
            free_bytes: 50,
        },
    ])));
    let home_gauges = render_to_string(&state, 100, 24);
    assert!(home_gauges.contains("Disque"));
    assert!(home_gauges.contains("Plein"));

    // Profiles detail panel (without new_profile form) & empty profiles.
    state.active_tab = Tab::Profiles;
    let profiles_empty = render_to_string(&state, 100, 24);
    assert!(profiles_empty.contains("Aucun profil"));
    let mut prof = sample_profile("p1", "Loris", false);
    prof.avatar_url = "https://example.com/a.png".into();
    prof.preferred_audio_lang = Some("fr".into());
    prof.preferred_subtitle_lang = Some("en".into());
    state.apply_event(AppEvent::ProfilesLoaded(Ok(vec![prof])));
    let profiles_detail = render_to_string(&state, 100, 24);
    assert!(profiles_detail.contains("Détails profil"));
    assert!(profiles_detail.contains("https://example.com/a.png"));
    assert!(profiles_detail.contains("fr"));

    // Scan tab while loading and editing path.
    state.active_tab = Tab::Scan;
    state.status_message = None;
    state.editing_scan_path = true;
    state.loading = true;
    let scan_loading = render_to_string(&state, 100, 24);
    assert!(scan_loading.contains("Scan en cours"));
    assert!(scan_loading.contains("Édition chemin Freebox"));

    // Empty catalog and requests tabs.
    state.editing_scan_path = false;
    state.loading = false;
    state.active_tab = Tab::Catalog;
    let cat_empty = render_to_string(&state, 100, 24);
    assert!(cat_empty.contains("Aucun média indexé"));
    state.active_tab = Tab::Requests;
    let req_empty = render_to_string(&state, 100, 24);
    assert!(req_empty.contains("Aucune demande"));

    // Delete modal: loading episodes + empty seasons.
    state.delete_modal = Some(state::DeleteMediaModal {
        media_id: "s1".into(),
        title: "Dark".into(),
        is_series: true,
        seasons: vec![],
        selected_seasons: vec![],
        cursor: 0,
        loading_episodes: true,
    });
    assert!(render_to_string(&state, 100, 24).contains("Chargement des saisons"));
    state.delete_modal.as_mut().unwrap().loading_episodes = false;
    assert!(render_to_string(&state, 100, 24).contains("Aucun épisode trouvé"));
    state.delete_modal = None;

    // Poster modal: loaded without cached protocol shows fallback text.
    state.poster_modal = Some(state::PosterModal {
        title: "Inception".into(),
        url: "https://example.com/p.jpg".into(),
        loading: false,
        error: None,
    });
    assert!(render_to_string(&state, 100, 24).contains("Jaquette indisponible"));
}
