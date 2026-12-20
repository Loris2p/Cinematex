mod catalog;
mod home;
mod modals;
mod profiles;
mod requests;
mod scan;
mod users;

use std::collections::HashMap;

use ratatui::{
    Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, Paragraph, Tabs},
};
use ratatui_image::protocol::StatefulProtocol;

use crate::ui::state::{AppState, Tab};

#[cfg(test)]
pub fn draw(frame: &mut Frame, state: &AppState) {
    let mut empty_cache = HashMap::new();
    draw_with_posters(frame, state, &mut empty_cache);
}

pub(crate) fn draw_with_posters(
    frame: &mut Frame,
    state: &AppState,
    poster_cache: &mut HashMap<String, StatefulProtocol>,
) {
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
        Tab::Home => home::draw_home(frame, body, state),
        Tab::Requests => requests::draw_requests(frame, body, state),
        Tab::Catalog => catalog::draw_catalog(frame, body, state),
        Tab::Profiles => profiles::draw_profiles(frame, body, state),
        Tab::Scan => scan::draw_scan(frame, body, state),
        Tab::Torrents => draw_placeholder(
            frame,
            body,
            state.active_tab.title(),
            "TODO — Gestion des torrents (Phase 6, après Flutter).",
        ),
        Tab::Users => users::draw_users(frame, body, state),
    }

    let default_hint = footer_hint(state);
    let footer_text = state.status_message.as_deref().unwrap_or(default_hint);
    let footer_widget = Paragraph::new(footer_text).block(Block::bordered());
    frame.render_widget(footer_widget, footer);

    if let Some(modal) = &state.missing_modal {
        modals::draw_missing_modal(frame, body, modal);
    } else if let Some(modal) = &state.delete_modal {
        modals::draw_delete_modal(frame, body, modal);
    } else if let Some(modal) = &state.poster_modal {
        modals::draw_poster_modal(frame, body, modal, poster_cache.get_mut(&modal.url));
    }
}

fn footer_hint(state: &AppState) -> &'static str {
    if state.poster_modal.is_some() {
        "Jaquette : Esc / q / i fermer"
    } else if state.missing_modal.is_some() {
        "Disparus : ↑/↓ naviguer | Espace cocher | a tout sélectionner | Entrée nettoyer | Esc fermer"
    } else if state.delete_modal.is_some() {
        "Suppression : Espace cocher saison | a tout sélectionner | Entrée confirmer | Esc annuler"
    } else if state.new_profile.is_some() {
        "Saisie profil : Tab = enfant | Entrée = créer | Esc = annuler"
    } else if state.new_user.is_some() {
        "Saisie compte : Tab/↑/↓ = champ | Entrée = créer | Esc = annuler"
    } else if state.editing_scan_path {
        "Édition chemin Freebox : Entrée/Esc = valider la saisie"
    } else {
        match state.active_tab {
            Tab::Home => "Tab/←/→ ou 1-7 : onglets | r : rafraîchir Freebox | q/Esc : quitter",
            Tab::Requests => {
                "↑/↓ ou j/k : naviguer | a : approuver | x : rejeter | i : jaquette | r : rafraîchir"
            }
            Tab::Catalog => {
                "↑/↓ : naviguer | p : panneau | Espace : accès | i : jaquette | x : supprimer | r : rafraîchir"
            }
            Tab::Profiles => {
                "↑/↓ ou j/k : naviguer | n : nouveau profil | x : supprimer | r : rafraîchir"
            }
            Tab::Scan => "↑/↓ : journal | e : chemin | s/Entrée : scanner | c : vérifier disparus",
            Tab::Torrents => "Tab/←/→ ou 1-7 : onglets | q/Esc : quitter",
            Tab::Users => {
                "↑/↓ ou j/k : naviguer | n : nouveau | e/Espace : activer/désactiver | x : retirer | r : rafraîchir"
            }
        }
    }
}

pub(super) fn centered_rect(percent_x: u16, percent_y: u16, area: Rect) -> Rect {
    let [_, vertical, _] = Layout::vertical([
        Constraint::Percentage((100 - percent_y) / 2),
        Constraint::Percentage(percent_y),
        Constraint::Percentage((100 - percent_y) / 2),
    ])
    .areas(area);
    let [_, horizontal, _] = Layout::horizontal([
        Constraint::Percentage((100 - percent_x) / 2),
        Constraint::Percentage(percent_x),
        Constraint::Percentage((100 - percent_x) / 2),
    ])
    .areas(vertical);
    horizontal
}

fn draw_placeholder(frame: &mut Frame, area: Rect, title: &str, text: &str) {
    let widget = Paragraph::new(text).block(Block::bordered().title(format!(" {title} ")));
    frame.render_widget(widget, area);
}

pub fn format_bytes(bytes: u64) -> String {
    const KIB: f64 = 1024.0;
    const MIB: f64 = KIB * 1024.0;
    const GIB: f64 = MIB * 1024.0;
    const TIB: f64 = GIB * 1024.0;

    let b = bytes as f64;
    if b >= TIB {
        format!("{:.2} To", b / TIB)
    } else if b >= GIB {
        format!("{:.1} Go", b / GIB)
    } else if b >= MIB {
        format!("{:.1} Mo", b / MIB)
    } else {
        format!("{bytes} o")
    }
}
