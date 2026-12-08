pub mod app;

use crate::{
    admin::{accept_request, list_requests, reject_request},
    errors::Result,
    models::RequestStatus,
    open_firebase,
    ui::app::{AppEvent, AppState, Tab, UiCommand},
};
use crossterm::event::{Event, EventStream};
use futures_util::StreamExt;
use ratatui::{
    DefaultTerminal, Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, List, ListItem, ListState, Paragraph, Tabs, Wrap},
};
use tokio::sync::mpsc;

pub async fn run() -> Result<()> {
    let mut terminal = ratatui::init();
    let res = run_loop(&mut terminal).await;
    ratatui::restore();
    res
}

async fn run_loop(terminal: &mut DefaultTerminal) -> Result<()> {
    let mut state = AppState::new();
    let mut events = EventStream::new();
    let (tx, mut rx) = mpsc::unbounded_channel::<AppEvent>();

    state.loading = true;
    spawn_command(UiCommand::RefreshRequests, tx.clone());

    loop {
        terminal.draw(|frame| draw(frame, &state))?;
        if state.should_quit {
            break;
        }

        tokio::select! {
            maybe_event = events.next() => {
                match maybe_event {
                    Some(Ok(Event::Key(key))) => {
                        if let Some(cmd) = state.handle_key(key) {
                            spawn_command(cmd, tx.clone());
                        }
                    }
                    Some(Ok(_)) => {}
                    Some(Err(err)) => return Err(err.into()),
                    None => break,
                }
            }
            Some(app_event) = rx.recv() => {
                state.apply_event(app_event);
            }
            _ = tokio::signal::ctrl_c() => {
                state.should_quit = true;
            }
        }
    }

    Ok(())
}

fn spawn_command(cmd: UiCommand, tx: mpsc::UnboundedSender<AppEvent>) {
    tokio::spawn(async move {
        let mut fb = match open_firebase() {
            Ok(fb) => fb,
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                return;
            }
        };

        match cmd {
            UiCommand::RefreshRequests => {
                let res = list_requests(&mut fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::RequestsLoaded(res));
            }
            UiCommand::ApproveRequest(id) => match accept_request(&mut fb, &id).await {
                Ok(()) => {
                    let res = list_requests(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::RequestsLoaded(res));
                    let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                        "Demande `{id}` approuvée."
                    ))));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            },
            UiCommand::RejectRequest(id) => match reject_request(&mut fb, &id).await {
                Ok(()) => {
                    let res = list_requests(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::RequestsLoaded(res));
                    let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                        "Demande `{id}` rejetée."
                    ))));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            },
        }
    });
}

pub fn draw(frame: &mut Frame, state: &AppState) {
    let [header, body, footer] = Layout::vertical([
        Constraint::Length(3),
        Constraint::Min(0),
        Constraint::Length(3),
    ])
    .areas(frame.area());

    let titles: Vec<String> = Tab::ALL
        .iter()
        .enumerate()
        .map(|(i, tab)| format!(" {} {} ", i + 1, tab.title()))
        .collect();

    let header_title = if state.loading {
        " Cinematex [Chargement...] "
    } else {
        " Cinematex "
    };

    let tabs = Tabs::new(titles)
        .select(state.active_tab.index())
        .block(Block::bordered().title(header_title))
        .highlight_style(
            Style::default()
                .fg(Color::Yellow)
                .add_modifier(Modifier::BOLD),
        );
    frame.render_widget(tabs, header);

    match state.active_tab {
        Tab::Home => draw_home(frame, body, state),
        Tab::Requests => draw_requests(frame, body, state),
        Tab::Catalog => draw_placeholder(
            frame,
            body,
            state.active_tab.title(),
            "Onglet Catalogue & Droits — à brancher (étape 5.3).",
        ),
        Tab::Profiles => draw_placeholder(
            frame,
            body,
            state.active_tab.title(),
            "Onglet Profils — à brancher (étape 5.3).",
        ),
        Tab::Scan => draw_placeholder(
            frame,
            body,
            state.active_tab.title(),
            "Onglet Scan — à brancher (étape 5.3).",
        ),
        Tab::Torrents => draw_placeholder(
            frame,
            body,
            state.active_tab.title(),
            "TODO — Gestion des torrents (Phase 6, après Flutter).",
        ),
    }

    let default_hint = match state.active_tab {
        Tab::Requests => {
            "↑/↓ ou j/k : naviguer | a : approuver | x : rejeter | r : rafraîchir | q : quitter"
        }
        _ => "Tab/←/→ ou 1-6 : onglets | q/Esc : quitter",
    };
    let footer_text = state.status_message.as_deref().unwrap_or(default_hint);
    let footer_widget = Paragraph::new(footer_text).block(Block::bordered());
    frame.render_widget(footer_widget, footer);
}

fn draw_placeholder(frame: &mut Frame, area: Rect, title: &str, text: &str) {
    let widget = Paragraph::new(text).block(Block::bordered().title(format!(" {title} ")));
    frame.render_widget(widget, area);
}

fn draw_home(frame: &mut Frame, area: Rect, state: &AppState) {
    let pending = state
        .requests
        .iter()
        .filter(|r| r.status == RequestStatus::Pending)
        .count();
    let text = format!(
        "Bienvenue dans Cinematex Admin TUI.\n\n\
         Résumé :\n\
           Demandes : {} ({} en attente)\n\n\
         Raccourcis clavier :\n\
           Tab / →        Onglet suivant\n\
           Shift+Tab / ←  Onglet précédent\n\
           1 .. 6         Aller directement à un onglet\n\
           q / Esc / ^C   Quitter",
        state.requests.len(),
        pending,
    );
    let widget = Paragraph::new(text).block(Block::bordered().title(" Accueil "));
    frame.render_widget(widget, area);
}

fn draw_requests(frame: &mut Frame, area: Rect, state: &AppState) {
    let [list_area, detail_area] =
        Layout::horizontal([Constraint::Percentage(55), Constraint::Percentage(45)]).areas(area);

    if state.requests.is_empty() {
        let empty =
            Paragraph::new("Aucune demande pour le moment. Appuyez sur `r` pour rafraîchir.")
                .block(Block::bordered().title(" Demandes "));
        frame.render_widget(empty, list_area);
    } else {
        let items: Vec<ListItem> = state
            .requests
            .iter()
            .map(|req| {
                let progress = req
                    .progress_percent
                    .map(|p| format!(" {p}%"))
                    .unwrap_or_default();
                ListItem::new(format!(
                    "[{}{progress}] ({}) {}",
                    req.status, req.media_type, req.title
                ))
            })
            .collect();

        let list = List::new(items)
            .block(Block::bordered().title(format!(" Demandes ({}) ", state.requests.len())))
            .highlight_style(
                Style::default()
                    .fg(Color::Yellow)
                    .add_modifier(Modifier::BOLD),
            )
            .highlight_symbol("▸ ");

        let mut list_state = ListState::default().with_selected(Some(state.selected_request));
        frame.render_stateful_widget(list, list_area, &mut list_state);
    }

    let detail_text = match state.selected_request() {
        Some(req) => format!(
            "ID          : {}\n\
             Titre       : {}\n\
             Type        : {}\n\
             Statut      : {}\n\
             Profil      : {}\n\
             TMDB ID     : {}\n\
             Progression : {}\n\
             Créée le    : {}\n\n\
             Actions : [a] Approuver  [x] Rejeter  [r] Rafraîchir",
            req.id.as_deref().unwrap_or("-"),
            req.title,
            req.media_type,
            req.status,
            req.profile_id,
            req.tmdb_id
                .map(|id| id.to_string())
                .unwrap_or_else(|| "-".into()),
            req.progress_percent
                .map(|p| format!("{p}%"))
                .unwrap_or_else(|| "-".into()),
            req.created_at.as_deref().unwrap_or("-"),
        ),
        None => "Sélectionnez une demande pour afficher ses détails.".to_string(),
    };

    let detail = Paragraph::new(detail_text)
        .wrap(Wrap { trim: false })
        .block(Block::bordered().title(" Détails "));
    frame.render_widget(detail, detail_area);
}

#[cfg(test)]
#[path = "../tests/ui.rs"]
mod tests;
