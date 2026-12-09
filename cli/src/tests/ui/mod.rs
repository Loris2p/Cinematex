mod modals;
mod navigation;
mod render;
mod worker;

use super::*;
use crate::models::{Media, MediaRequest, MediaType, Profile, RequestStatus};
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
