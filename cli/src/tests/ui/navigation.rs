use super::*;

#[test]
fn tab_next_and_prev_wrap_around() {
    assert_eq!(Tab::Home.prev(), Tab::Users);
    assert_eq!(Tab::Users.next(), Tab::Home);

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
    assert_eq!(state.active_tab, Tab::Users);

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

    // Check missing (`c`) and scroll scan logs (`j` / `k`).
    assert_eq!(
        state.handle_key(press(KeyCode::Char('c'))),
        Some(UiCommand::CheckMissing {
            path: "/Disque dur/Films".into(),
        })
    );
    state.apply_event(AppEvent::ScanLog("line 1".into()));
    state.apply_event(AppEvent::ScanLog("line 2".into()));
    assert_eq!(state.selected_scan_log, 1);
    assert_eq!(state.handle_key(press(KeyCode::Up)), None);
    assert_eq!(state.selected_scan_log, 0);
    assert_eq!(state.handle_key(press(KeyCode::Down)), None);
    assert_eq!(state.selected_scan_log, 1);

    // MissingFound empty & EpisodesForDeleteLoaded error.
    state.apply_event(AppEvent::MissingFound(Ok(vec![])));
    assert!(state.missing_modal.is_none());
    assert!(
        state
            .status_message
            .as_deref()
            .is_some_and(|m| m.contains("Aucun programme disparu"))
    );

    state.apply_event(AppEvent::EpisodesForDeleteLoaded {
        media_id: "s1".into(),
        result: Err("firestore down".into()),
    });
    assert!(state.delete_modal.is_none());
    assert!(
        state
            .status_message
            .as_deref()
            .is_some_and(|m| m.contains("firestore down"))
    );

    // Torrents tab ignores unknown keys.
    state.active_tab = Tab::Torrents;
    assert_eq!(state.handle_key(press(KeyCode::Char('r'))), None);
}

#[test]
fn users_tab_navigation_and_create_form() {
    let mut state = AppState::new();
    state.active_tab = Tab::Users;
    state.apply_event(AppEvent::UsersLoaded(Ok(vec![
        crate::models::AllowedUser {
            id: Some("uid-1".into()),
            email: "salon@cinematex.fr".into(),
            label: "TV Salon".into(),
            active: true,
        },
        crate::models::AllowedUser {
            id: Some("uid-2".into()),
            email: "chambre@cinematex.fr".into(),
            label: "Chambre".into(),
            active: false,
        },
    ])));

    assert_eq!(state.selected_user, 0);
    // Toggle active on uid-1 (true -> false)
    assert_eq!(
        state.handle_key(press(KeyCode::Char('e'))),
        Some(UiCommand::SetUserActive {
            uid: "uid-1".into(),
            active: false,
        })
    );

    // Move down to uid-2 and remove
    assert_eq!(state.handle_key(press(KeyCode::Down)), None);
    assert_eq!(state.selected_user, 1);
    assert_eq!(
        state.handle_key(press(KeyCode::Char('x'))),
        Some(UiCommand::RemoveUser("uid-2".into()))
    );

    // Open create user form
    assert_eq!(state.handle_key(press(KeyCode::Char('n'))), None);
    assert!(state.new_user.is_some());
    for c in "ami@test.fr".chars() {
        assert_eq!(state.handle_key(press(KeyCode::Char(c))), None);
    }
    assert_eq!(state.handle_key(press(KeyCode::Tab)), None);
    for c in "secret42".chars() {
        assert_eq!(state.handle_key(press(KeyCode::Char(c))), None);
    }
    assert_eq!(state.handle_key(press(KeyCode::Tab)), None);
    for c in "Ami".chars() {
        assert_eq!(state.handle_key(press(KeyCode::Char(c))), None);
    }
    assert_eq!(
        state.handle_key(press(KeyCode::Enter)),
        Some(UiCommand::CreateUser {
            email: "ami@test.fr".into(),
            password: "secret42".into(),
            label: "Ami".into(),
        })
    );
    assert!(state.new_user.is_none());
}
