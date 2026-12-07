pub mod app;

use crate::errors::Result;
use app::{AppState, Tab};
use crossterm::event::{Event, EventStream};
use futures_util::StreamExt;
use ratatui::{
    DefaultTerminal, Frame,
    layout::{Constraint, Layout},
    style::{Color, Modifier, Style},
    widgets::{Block, Paragraph, Tabs},
};

pub async fn run() -> Result<()> {
    let mut terminal = ratatui::init();
    let res = run_loop(&mut terminal).await;
    ratatui::restore();
    res
}

async fn run_loop(terminal: &mut DefaultTerminal) -> Result<()> {
    let mut state = AppState::new();
    let mut events = EventStream::new();

    loop {
        terminal.draw(|frame| draw(frame, &state))?;
        if state.should_quit {
            break;
        }

        tokio::select! {
            maybe_event = events.next() => {
                match maybe_event {
                    Some(Ok(Event::Key(key))) => state.handle_key(key),
                    Some(Ok(_)) => {}
                    Some(Err(err)) => return Err(err.into()),
                    None => break,
                }
            }
            _ = tokio::signal::ctrl_c() => {
                state.should_quit = true;
            }
        }
    }

    Ok(())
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

    let body_text = match state.active_tab {
        Tab::Home => concat!(
            "Bienvenue dans Cinematex Admin TUI.\n\n",
            "Raccourcis clavier :\n",
            "  Tab / →        Onglet suivant\n",
            "  Shift+Tab / ←  Onglet précédent\n",
            "  1 .. 6         Aller directement à un onglet\n",
            "  q / Esc / ^C   Quitter",
        ),
        Tab::Requests => "Onglet Demandes — chargement des demandes à brancher (étape 5.2).",
        Tab::Catalog => "Onglet Catalogue & Droits — à brancher (étape 5.3).",
        Tab::Profiles => "Onglet Profils — à brancher (étape 5.3).",
        Tab::Scan => "Onglet Scan — à brancher (étape 5.3).",
        Tab::Torrents => "TODO — Gestion des torrents (Phase 6, après Flutter).",
    };

    let body_widget = Paragraph::new(body_text)
        .block(Block::bordered().title(format!(" {} ", state.active_tab.title())));
    frame.render_widget(body_widget, body);

    let footer_text = state
        .status_message
        .as_deref()
        .unwrap_or("Tab/←/→ ou 1-6 : onglets | q/Esc : quitter");
    let footer_widget = Paragraph::new(footer_text).block(Block::bordered());
    frame.render_widget(footer_widget, footer);
}

#[cfg(test)]
#[path = "../tests/ui.rs"]
mod tests;
