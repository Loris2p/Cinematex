use super::*;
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

    state.handle_key(press(KeyCode::Tab));
    assert_eq!(state.active_tab, Tab::Requests);

    state.handle_key(press(KeyCode::Left));
    assert_eq!(state.active_tab, Tab::Home);

    state.handle_key(press(KeyCode::BackTab));
    assert_eq!(state.active_tab, Tab::Torrents);

    state.handle_key(press(KeyCode::Char('3')));
    assert_eq!(state.active_tab, Tab::Catalog);

    // Release events must be ignored.
    let release_q = KeyEvent {
        code: KeyCode::Char('q'),
        modifiers: KeyModifiers::NONE,
        kind: KeyEventKind::Release,
        state: KeyEventState::NONE,
    };
    state.handle_key(release_q);
    assert!(!state.should_quit);

    state.handle_key(press(KeyCode::Char('q')));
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
fn draw_renders_header_body_and_footer_without_panic() {
    let backend = TestBackend::new(100, 20);
    let mut terminal = Terminal::new(backend).unwrap();
    let mut state = AppState::new();
    state.active_tab = Tab::Torrents;
    state.status_message = Some("Prêt".into());

    terminal.draw(|frame| draw(frame, &state)).unwrap();

    let buf = terminal.backend().buffer();
    let rendered: String = (0..buf.area.height)
        .map(|y| {
            (0..buf.area.width)
                .map(|x| buf[(x, y)].symbol())
                .collect::<String>()
        })
        .collect::<Vec<_>>()
        .join("\n");

    assert!(rendered.contains("Cinematex"));
    assert!(rendered.contains("Torrents"));
    assert!(rendered.contains("TODO"));
    assert!(rendered.contains("Prêt"));
}
