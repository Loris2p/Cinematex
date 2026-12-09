use super::*;
use crate::indexer::MissingItem;
use crate::models::Episode;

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
