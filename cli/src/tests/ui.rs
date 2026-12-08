use super::*;
use crate::models::{MediaRequest, MediaType, RequestStatus};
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
