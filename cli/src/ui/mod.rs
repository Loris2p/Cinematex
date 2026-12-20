//! Interface TUI interactive (`ratatui` + `crossterm`) à architecture découplée :
//! état pur synchrone (`state`, `input`, `events`), tâches réseau asynchrones (`worker`)
//! et rendu modulaire par onglet/modale (`render`), incluant l'aperçu jaquette (`ratatui-image`).

mod events;
mod input;
mod render;
pub mod state;
mod worker;

use std::collections::HashMap;

use crossterm::event::{Event, EventStream};
use futures_util::StreamExt;
use ratatui::DefaultTerminal;
use ratatui_image::{picker::Picker, protocol::StatefulProtocol};
use tokio::sync::mpsc;

use crate::{
    config::Settings,
    errors::Result,
    ui::{
        render::draw_with_posters,
        state::{AppEvent, AppState, UiCommand},
        worker::spawn_command,
    },
};

#[cfg(test)]
use crate::ui::{
    render::{draw, format_bytes},
    state::Tab,
};

pub async fn run() -> Result<()> {
    let mut terminal = ratatui::init();
    let res = run_loop(&mut terminal).await;
    ratatui::restore();
    res
}

async fn run_loop(terminal: &mut DefaultTerminal) -> Result<()> {
    let mut state = AppState::new();
    state.scan_path = Settings::load()
        .ok()
        .and_then(|s| s.freebox.media_root)
        .unwrap_or_else(|| "/Freebox".to_string());

    // Must be called before EventStream::new() so crossterm doesn't consume stdin replies.
    let picker = Picker::from_query_stdio().unwrap_or_else(|_| Picker::halfblocks());
    let mut poster_cache: HashMap<String, StatefulProtocol> = HashMap::new();

    let mut events = EventStream::new();
    let (tx, mut rx) = mpsc::unbounded_channel::<AppEvent>();

    state.loading = true;
    spawn_command(UiCommand::RefreshRequests, tx.clone());
    spawn_command(UiCommand::RefreshCatalog, tx.clone());
    spawn_command(UiCommand::RefreshUsers, tx.clone());
    spawn_command(UiCommand::RefreshStorage, tx.clone());

    loop {
        terminal.draw(|frame| draw_with_posters(frame, &state, &mut poster_cache))?;
        if state.should_quit {
            break;
        }

        tokio::select! {
            maybe_event = events.next() => {
                match maybe_event {
                    Some(Ok(Event::Key(key))) => {
                        match state.handle_key(key) {
                            Some(UiCommand::LoadPoster { url }) if poster_cache.contains_key(&url) => {
                                state.mark_poster_ready(&url);
                            }
                            Some(cmd) => spawn_command(cmd, tx.clone()),
                            None => {}
                        }
                    }
                    Some(Ok(_)) => {}
                    Some(Err(err)) => return Err(err.into()),
                    None => break,
                }
            }
            Some(app_event) = rx.recv() => {
                match app_event {
                    AppEvent::PosterLoaded { url, result: Ok(img) } => {
                        poster_cache.insert(url.clone(), picker.new_resize_protocol(img));
                        state.mark_poster_ready(&url);
                    }
                    other => state.apply_event(other),
                }
            }
            _ = tokio::signal::ctrl_c() => {
                state.should_quit = true;
            }
        }
    }

    Ok(())
}

#[cfg(test)]
#[path = "../tests/ui/mod.rs"]
mod tests;
