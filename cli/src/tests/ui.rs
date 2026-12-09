use super::*;
use crate::freebox::PartitionInfo;
use crate::indexer::{IndexReport, MissingItem};
use crate::models::{Episode, Media, MediaRequest, MediaType, Profile, RequestStatus};
use crossterm::event::{KeyCode, KeyEvent, KeyEventKind, KeyEventState, KeyModifiers};
use ratatui::{Terminal, backend::TestBackend};

fn press(code: KeyCode) -> KeyEvent {
    KeyEvent {
        code,
        modifiers: KeyModifiers::NONE,
        kind: KeyEventKind::Press,
        state: KeyEventState::NONE,
    }
}

fn sample_request(id: &str, title: &str, status: RequestStatus) -> MediaRequest {
    MediaRequest {
        id: Some(id.to_string()),
        profile_id: "p1".to_string(),
        tmdb_id: Some(27205),
        media_type: MediaType::Movie,
        title: title.to_string(),
        poster_url: None,
        status,
        created_at: Some("2026-12-08T12:00:00Z".to_string()),
        progress_percent: None,
    }
}

fn render_to_string(state: &AppState, width: u16, height: u16) -> String {
    let backend = TestBackend::new(width, height);
    let mut terminal = Terminal::new(backend).unwrap();
    terminal.draw(|frame| draw(frame, state)).unwrap();

    let buf = terminal.backend().buffer();
    (0..buf.area.height)
        .map(|y| {
            (0..buf.area.width)
                .map(|x| buf[(x, y)].symbol())
                .collect::<String>()
        })
        .collect::<Vec<_>>()
        .join("\n")
}

#[test]
fn tab_next_and_prev_wrap_around() {
    assert_eq!(Tab::Home.prev(), Tab::Torrents);
    assert_eq!(Tab::Torrents.next(), Tab::Home);

    let mut tab = Tab::Home;
    for expected in Tab::ALL {
        assert_eq!(tab, expected);
        tab = tab.next();
    }
    assert_eq!(tab, Tab::Home);
}

#[test]
fn handle_key_switches_tabs_and_quits() {
    let mut state = AppState::new();
    assert_eq!(state.active_tab, Tab::Home);
    assert!(!state.should_quit);

    assert_eq!(state.handle_key(press(KeyCode::Tab)), None);
    assert_eq!(state.active_tab, Tab::Requests);

    assert_eq!(state.handle_key(press(KeyCode::Left)), None);
    assert_eq!(state.active_tab, Tab::Home);

    assert_eq!(state.handle_key(press(KeyCode::BackTab)), None);
    assert_eq!(state.active_tab, Tab::Torrents);

    assert_eq!(state.handle_key(press(KeyCode::Char('3'))), None);
    assert_eq!(state.active_tab, Tab::Catalog);

    // Release events must be ignored.
    let release_q = KeyEvent {
        code: KeyCode::Char('q'),
        modifiers: KeyModifiers::NONE,
        kind: KeyEventKind::Release,
        state: KeyEventState::NONE,
    };
    assert_eq!(state.handle_key(release_q), None);
    assert!(!state.should_quit);

    assert_eq!(state.handle_key(press(KeyCode::Char('q'))), None);
    assert!(state.should_quit);
}

#[test]
fn handle_key_quits_on_esc_and_ctrl_c() {
    let mut state = AppState::new();
    state.handle_key(press(KeyCode::Esc));
    assert!(state.should_quit);

    let mut state = AppState::new();
    state.handle_key(KeyEvent {
        code: KeyCode::Char('c'),
        modifiers: KeyModifiers::CONTROL,
        kind: KeyEventKind::Press,
        state: KeyEventState::NONE,
    });
    assert!(state.should_quit);
}

#[test]
fn requests_tab_navigation_and_commands() {
    let mut state = AppState::new();
    state.active_tab = Tab::Requests;
    state.apply_event(AppEvent::RequestsLoaded(Ok(vec![
        sample_request("r1", "Inception", RequestStatus::Pending),
        sample_request("r2", "Dune", RequestStatus::InProgress),
    ])));

    assert!(!state.loading);
    assert_eq!(state.selected_request, 0);

    // Move down and clamp at end.
    assert_eq!(state.handle_key(press(KeyCode::Down)), None);
    assert_eq!(state.selected_request, 1);
    assert_eq!(state.handle_key(press(KeyCode::Char('j'))), None);
    assert_eq!(state.selected_request, 1);

    // Approve selected request (r2).
    assert_eq!(
        state.handle_key(press(KeyCode::Char('a'))),
        Some(UiCommand::ApproveRequest("r2".into()))
    );
    assert!(state.loading);

    // Move up and reject r1.
    assert_eq!(state.handle_key(press(KeyCode::Char('k'))), None);
    assert_eq!(state.selected_request, 0);
    assert_eq!(
        state.handle_key(press(KeyCode::Char('x'))),
        Some(UiCommand::RejectRequest("r1".into()))
    );

    // Refresh.
    assert_eq!(
        state.handle_key(press(KeyCode::Char('r'))),
        Some(UiCommand::RefreshRequests)
    );
}

#[test]
fn apply_event_clamps_selection_and_handles_errors() {
    let mut state = AppState::new();
    state.selected_request = 5;
    state.loading = true;

    state.apply_event(AppEvent::RequestsLoaded(Ok(vec![sample_request(
        "r1",
        "Inception",
        RequestStatus::Pending,
    )])));
    assert!(!state.loading);
    assert_eq!(state.selected_request, 0);

    state.apply_event(AppEvent::RequestsLoaded(Ok(vec![])));
    assert_eq!(state.selected_request, 0);
    assert!(state.selected_request().is_none());

    state.apply_event(AppEvent::ActionFinished(Err("boom".into())));
    assert_eq!(state.status_message.as_deref(), Some("Erreur : boom"));
}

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

fn sample_media(id: &str, title: &str, allowed: Vec<&str>) -> Media {
    Media {
        id: Some(id.to_string()),
        media_type: MediaType::Movie,
        title: title.to_string(),
        tmdb_id: Some(27205),
        overview: String::new(),
        poster_url: String::new(),
        backdrop_url: String::new(),
        allowed_profiles: allowed.into_iter().map(String::from).collect(),
        file_path: Some(format!("/Films/{title}.mkv")),
    }
}

fn sample_profile(id: &str, name: &str, is_kid: bool) -> Profile {
    Profile {
        id: Some(id.to_string()),
        name: name.to_string(),
        avatar_url: String::new(),
        is_kid,
        preferred_audio_lang: None,
        preferred_subtitle_lang: None,
    }
}

#[test]
fn catalog_tab_focus_toggle_and_grant_revoke_commands() {
    let mut state = AppState::new();
    state.active_tab = Tab::Catalog;
    state.apply_event(AppEvent::MediaLoaded(Ok(vec![
        sample_media("m1", "Inception", vec!["p1"]),
        sample_media("m2", "Dune", vec![]),
    ])));
    state.apply_event(AppEvent::ProfilesLoaded(Ok(vec![
        sample_profile("p1", "Loris", false),
        sample_profile("p2", "Léo", true),
    ])));

    assert!(!state.catalog_focus_profiles);
    assert_eq!(state.selected_media, 0);

    // Switch focus to profiles panel (`p`).
    assert_eq!(state.handle_key(press(KeyCode::Char('p'))), None);
    assert!(state.catalog_focus_profiles);

    // p1 is allowed on m1 -> Space revokes.
    assert_eq!(
        state.handle_key(press(KeyCode::Char(' '))),
        Some(UiCommand::RevokeAccess {
            media_id: "m1".into(),
            profile_id: "p1".into(),
        })
    );

    // Move to p2 (not allowed on m1) -> Enter grants.
    assert_eq!(state.handle_key(press(KeyCode::Down)), None);
    assert_eq!(state.selected_catalog_profile, 1);
    assert_eq!(
        state.handle_key(press(KeyCode::Enter)),
        Some(UiCommand::GrantAccess {
            media_id: "m1".into(),
            profile_id: "p2".into(),
        })
    );

    // Refresh catalog.
    assert_eq!(
        state.handle_key(press(KeyCode::Char('r'))),
        Some(UiCommand::RefreshCatalog)
    );
}

#[test]
fn profiles_tab_form_input_prevents_global_quit_and_submits() {
    let mut state = AppState::new();
    state.active_tab = Tab::Profiles;
    state.apply_event(AppEvent::ProfilesLoaded(Ok(vec![sample_profile(
        "p1", "Loris", false,
    )])));

    // Open creation form (`n`).
    assert_eq!(state.handle_key(press(KeyCode::Char('n'))), None);
    assert!(state.new_profile.is_some());

    // Typing 'q' inside the name must NOT quit the app!
    for ch in ['Q', 'u', 'i', 'n', 'n'] {
        assert_eq!(state.handle_key(press(KeyCode::Char(ch))), None);
    }
    assert!(!state.should_quit);

    // Backspace + retype + Tab toggles kid flag.
    assert_eq!(state.handle_key(press(KeyCode::Backspace)), None);
    assert_eq!(state.handle_key(press(KeyCode::Char('n'))), None);
    assert_eq!(state.handle_key(press(KeyCode::Tab)), None);

    // Submit with Enter.
    assert_eq!(
        state.handle_key(press(KeyCode::Enter)),
        Some(UiCommand::AddProfile {
            name: "Quinn".into(),
            is_kid: true,
        })
    );
    assert!(state.new_profile.is_none());

    // Remove selected profile.
    assert_eq!(
        state.handle_key(press(KeyCode::Char('x'))),
        Some(UiCommand::RemoveProfile("p1".into()))
    );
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
fn home_and_scan_tabs_commands_and_path_editing() {
    let mut state = AppState::new();
    state.scan_path = "/Disque dur".to_string();

    // Home: `r` refreshes Freebox storage.
    assert_eq!(
        state.handle_key(press(KeyCode::Char('r'))),
        Some(UiCommand::RefreshStorage)
    );

    // Switch to Scan tab (`5`).
    assert_eq!(state.handle_key(press(KeyCode::Char('5'))), None);
    assert_eq!(state.active_tab, Tab::Scan);

    // Edit scan path (`e`): typing 'q' must not quit.
    assert_eq!(state.handle_key(press(KeyCode::Char('e'))), None);
    assert!(state.editing_scan_path);
    for ch in ['/', 'q'] {
        assert_eq!(state.handle_key(press(KeyCode::Char(ch))), None);
    }
    assert!(!state.should_quit);
    assert_eq!(state.handle_key(press(KeyCode::Backspace)), None);
    for ch in ['F', 'i', 'l', 'm', 's'] {
        assert_eq!(state.handle_key(press(KeyCode::Char(ch))), None);
    }
    assert_eq!(state.handle_key(press(KeyCode::Enter)), None);
    assert!(!state.editing_scan_path);
    assert_eq!(state.scan_path, "/Disque dur/Films");

    // Launch scan (`s`).
    assert_eq!(
        state.handle_key(press(KeyCode::Char('s'))),
        Some(UiCommand::RunScan {
            path: "/Disque dur/Films".into(),
        })
    );
    assert!(state.loading);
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
fn missing_modal_supports_select_all_toggle_and_clean_command() {
    let mut state = AppState::new();
    let item1 = MissingItem::Movie {
        media_id: "m1".into(),
        title: "Matrix".into(),
        file_path: "/Freebox/Matrix.mkv".into(),
    };
    let item2 = MissingItem::Episode {
        series_id: "s1".into(),
        series_title: "Lost".into(),
        episode_id: "ep1".into(),
        season: 1,
        episode: 1,
        file_path: "/Freebox/Lost.S01E01.mkv".into(),
    };
    state.apply_event(AppEvent::MissingFound(Ok(vec![
        item1.clone(),
        item2.clone(),
    ])));
    assert!(state.missing_modal.is_some());

    // Enter with nothing selected does nothing.
    assert_eq!(state.handle_key(press(KeyCode::Enter)), None);
    assert!(state.missing_modal.is_some());

    // `a` selects all; `a` again deselects all; Space toggles item 0.
    assert_eq!(state.handle_key(press(KeyCode::Char('a'))), None);
    assert_eq!(
        state.missing_modal.as_ref().unwrap().selected,
        vec![true, true]
    );
    assert_eq!(state.handle_key(press(KeyCode::Char('a'))), None);
    assert_eq!(
        state.missing_modal.as_ref().unwrap().selected,
        vec![false, false]
    );
    assert_eq!(state.handle_key(press(KeyCode::Char(' '))), None);
    assert_eq!(
        state.missing_modal.as_ref().unwrap().selected,
        vec![true, false]
    );

    // Render modal cleanly.
    let rendered = render_to_string(&state, 120, 24);
    assert!(rendered.contains("Programmes disparus (1/2"));
    assert!(rendered.contains("Matrix"));

    // Enter emits CleanMissing with only checked item.
    assert_eq!(
        state.handle_key(press(KeyCode::Enter)),
        Some(UiCommand::CleanMissing(vec![item1]))
    );
    assert!(state.missing_modal.is_none());
}

#[test]
fn delete_modal_handles_movie_and_series_seasons_or_full_delete() {
    let mut state = AppState::new();
    state.active_tab = Tab::Catalog;
    let mut series = sample_media("s1", "Agents", vec![]);
    series.media_type = MediaType::Series;
    series.file_path = None;
    state.apply_event(AppEvent::MediaLoaded(Ok(vec![
        sample_media("m1", "Inception", vec![]),
        series,
    ])));

    // Movie: `x` opens confirmation, Enter emits RemoveMedia.
    assert_eq!(state.handle_key(press(KeyCode::Char('x'))), None);
    assert!(state.delete_modal.is_some());
    let rendered_movie = render_to_string(&state, 120, 24);
    assert!(rendered_movie.contains("Supprimer : Inception"));
    assert_eq!(
        state.handle_key(press(KeyCode::Enter)),
        Some(UiCommand::RemoveMedia("m1".into()))
    );
    assert!(state.delete_modal.is_none());

    // Series: `x` requests episodes.
    assert_eq!(state.handle_key(press(KeyCode::Down)), None);
    assert_eq!(
        state.handle_key(press(KeyCode::Char('x'))),
        Some(UiCommand::LoadEpisodesForDelete {
            media_id: "s1".into(),
            title: "Agents".into(),
        })
    );
    state.apply_event(AppEvent::EpisodesForDeleteLoaded {
        media_id: "s1".into(),
        result: Ok(vec![
            Episode {
                id: Some("e1".into()),
                season: 1,
                episode: 1,
                title: "Pilot".into(),
                file_path: "/S1E1.mkv".into(),
            },
            Episode {
                id: Some("e2".into()),
                season: 2,
                episode: 1,
                title: "S2".into(),
                file_path: "/S2E1.mkv".into(),
            },
        ]),
    });

    // Check only season 1 -> RemoveSeasons([1]).
    assert_eq!(state.handle_key(press(KeyCode::Char(' '))), None);
    let rendered_series = render_to_string(&state, 120, 24);
    assert!(rendered_series.contains("Saison 01"));
    assert!(rendered_series.contains("Saison 02"));
    assert_eq!(
        state.handle_key(press(KeyCode::Enter)),
        Some(UiCommand::RemoveSeasons {
            series_id: "s1".into(),
            seasons: vec![1],
        })
    );

    // Re-open and press `a` (all seasons) -> RemoveMedia("s1").
    let _ = state.handle_key(press(KeyCode::Char('x')));
    state.apply_event(AppEvent::EpisodesForDeleteLoaded {
        media_id: "s1".into(),
        result: Ok(vec![Episode {
            id: Some("e2".into()),
            season: 2,
            episode: 1,
            title: "S2".into(),
            file_path: "/S2E1.mkv".into(),
        }]),
    });
    assert_eq!(state.handle_key(press(KeyCode::Char('a'))), None);
    assert_eq!(
        state.handle_key(press(KeyCode::Enter)),
        Some(UiCommand::RemoveMedia("s1".into()))
    );
}

#[test]
fn catalog_poster_modal_lifecycle_and_render() {
    let mut state = AppState::new();
    state.active_tab = Tab::Catalog;
    let url = "https://image.tmdb.org/t/p/w500/inception.jpg".to_string();
    state.apply_event(AppEvent::MediaLoaded(Ok(vec![
        Media {
            id: Some("m1".into()),
            media_type: MediaType::Movie,
            title: "Sans Jaquette".into(),
            tmdb_id: None,
            overview: String::new(),
            poster_url: String::new(),
            backdrop_url: String::new(),
            allowed_profiles: vec![],
            file_path: Some("/Films/a.mkv".into()),
        },
        Media {
            id: Some("m2".into()),
            media_type: MediaType::Movie,
            title: "Inception".into(),
            tmdb_id: Some(27205),
            overview: String::new(),
            poster_url: url.clone(),
            backdrop_url: String::new(),
            allowed_profiles: vec![],
            file_path: Some("/Films/Inception.mkv".into()),
        },
    ])));

    // Media without poster_url -> no modal, informative status message.
    assert_eq!(state.handle_key(press(KeyCode::Char('i'))), None);
    assert!(state.poster_modal.is_none());
    assert!(
        state
            .status_message
            .as_deref()
            .is_some_and(|m| m.contains("Aucune jaquette"))
    );

    // Move to media with poster_url and press `i` -> opens modal + LoadPoster.
    assert_eq!(state.handle_key(press(KeyCode::Down)), None);
    assert_eq!(
        state.handle_key(press(KeyCode::Char('i'))),
        Some(UiCommand::LoadPoster { url: url.clone() })
    );
    assert!(state.poster_modal.as_ref().is_some_and(|m| m.loading));

    let loading_screen = render_to_string(&state, 100, 30);
    assert!(loading_screen.contains("Jaquette : Inception"));
    assert!(loading_screen.contains("Chargement de la jaquette"));

    // Keys behind modal are blocked.
    assert_eq!(state.handle_key(press(KeyCode::Tab)), None);
    assert_eq!(state.active_tab, Tab::Catalog);

    // Outdated URL event is ignored.
    state.apply_event(AppEvent::PosterLoaded {
        url: "https://example.com/other.jpg".into(),
        result: Err("boom".into()),
    });
    assert!(state.poster_modal.as_ref().is_some_and(|m| m.loading));

    // Error event updates modal.
    state.apply_event(AppEvent::PosterLoaded {
        url: url.clone(),
        result: Err("404 Not Found".into()),
    });
    let err_screen = render_to_string(&state, 100, 30);
    assert!(err_screen.contains("404 Not Found"));

    // Success event + cached halfblocks protocol renders cleanly.
    let img = image::DynamicImage::new_rgb8(4, 4);
    let picker = ratatui_image::picker::Picker::halfblocks();
    let mut cache = HashMap::new();
    cache.insert(url.clone(), picker.new_resize_protocol(img.clone()));
    state.apply_event(AppEvent::PosterLoaded {
        url: url.clone(),
        result: Ok(img),
    });
    assert!(
        state
            .poster_modal
            .as_ref()
            .is_some_and(|m| !m.loading && m.error.is_none())
    );

    let backend = TestBackend::new(100, 30);
    let mut terminal = Terminal::new(backend).unwrap();
    terminal
        .draw(|frame| draw_with_posters(frame, &state, &mut cache))
        .unwrap();
    let buf = terminal.backend().buffer();
    let rendered: String = (0..buf.area.height)
        .map(|y| {
            (0..buf.area.width)
                .map(|x| buf[(x, y)].symbol())
                .collect::<String>()
        })
        .collect::<Vec<_>>()
        .join("\n");
    assert!(rendered.contains("Jaquette : Inception"));

    // Close with Esc.
    assert_eq!(state.handle_key(press(KeyCode::Esc)), None);
    assert!(state.poster_modal.is_none());
    assert!(!state.should_quit);
}

#[test]
fn requests_poster_modal_opens_when_url_present() {
    let mut state = AppState::new();
    state.active_tab = Tab::Requests;
    let url = "https://image.tmdb.org/t/p/w500/dune.jpg".to_string();
    let mut req_with_poster = sample_request("r2", "Dune", RequestStatus::Pending);
    req_with_poster.poster_url = Some(url.clone());

    state.apply_event(AppEvent::RequestsLoaded(Ok(vec![
        sample_request("r1", "Sans Poster", RequestStatus::Pending),
        req_with_poster,
    ])));

    assert_eq!(state.handle_key(press(KeyCode::Char('i'))), None);
    assert!(state.poster_modal.is_none());

    assert_eq!(state.handle_key(press(KeyCode::Down)), None);
    assert_eq!(
        state.handle_key(press(KeyCode::Char('i'))),
        Some(UiCommand::LoadPoster { url })
    );
    assert!(state.poster_modal.is_some());

    // Close with `i`.
    assert_eq!(state.handle_key(press(KeyCode::Char('i'))), None);
    assert!(state.poster_modal.is_none());
}
