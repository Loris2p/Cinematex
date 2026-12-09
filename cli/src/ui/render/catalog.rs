use ratatui::{
    Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, List, ListItem, ListState, Paragraph, Wrap},
};

use crate::ui::state::AppState;

pub(super) fn draw_catalog(frame: &mut Frame, area: Rect, state: &AppState) {
    let [list_area, right_area] =
        Layout::horizontal([Constraint::Percentage(50), Constraint::Percentage(50)]).areas(area);
    let [info_area, rights_area] =
        Layout::vertical([Constraint::Length(8), Constraint::Min(0)]).areas(right_area);

    let active_border = Style::default().fg(Color::Yellow);
    let media_block = Block::bordered()
        .title(format!(" Catalogue ({}) ", state.media.len()))
        .border_style(if !state.catalog_focus_profiles {
            active_border
        } else {
            Style::default()
        });

    if state.media.is_empty() {
        let empty = Paragraph::new("Aucun média indexé. Appuyez sur `r` pour rafraîchir.")
            .block(media_block);
        frame.render_widget(empty, list_area);
    } else {
        let items: Vec<ListItem> = state
            .media
            .iter()
            .map(|m| {
                ListItem::new(format!(
                    "[{}] {} ({} profil(s))",
                    m.media_type,
                    m.title,
                    m.allowed_profiles.len()
                ))
            })
            .collect();
        let list = List::new(items)
            .block(media_block)
            .highlight_style(
                Style::default()
                    .fg(Color::Yellow)
                    .add_modifier(Modifier::BOLD),
            )
            .highlight_symbol("▸ ");
        let mut list_state = ListState::default().with_selected(Some(state.selected_media));
        frame.render_stateful_widget(list, list_area, &mut list_state);
    }

    let info_text = match state.selected_media() {
        Some(m) => format!(
            "ID      : {}\n\
             Titre   : {}\n\
             Type    : {}\n\
             TMDB ID : {}\n\
             Fichier : {}",
            m.id.as_deref().unwrap_or("-"),
            m.title,
            m.media_type,
            m.tmdb_id
                .map(|id| id.to_string())
                .unwrap_or_else(|| "-".into()),
            m.file_path.as_deref().unwrap_or("(série)"),
        ),
        None => "Sélectionnez un média.".to_string(),
    };
    let info = Paragraph::new(info_text)
        .wrap(Wrap { trim: false })
        .block(Block::bordered().title(" Détails média "));
    frame.render_widget(info, info_area);

    let rights_block = Block::bordered()
        .title(" Droits d'accès ([p] focus, [Espace] basculer) ")
        .border_style(if state.catalog_focus_profiles {
            active_border
        } else {
            Style::default()
        });

    if state.profiles.is_empty() {
        let empty = Paragraph::new("Aucun profil disponible.").block(rights_block);
        frame.render_widget(empty, rights_area);
    } else {
        let allowed = state
            .selected_media()
            .map(|m| m.allowed_profiles.as_slice())
            .unwrap_or(&[]);
        let items: Vec<ListItem> = state
            .profiles
            .iter()
            .map(|p| {
                let checked =
                    p.id.as_deref()
                        .is_some_and(|id| allowed.iter().any(|a| a == id));
                let mark = if checked { "[x]" } else { "[ ]" };
                let kid = if p.is_kid { " [Enfant]" } else { "" };
                ListItem::new(format!("{mark} {}{kid}", p.name))
            })
            .collect();
        let list = List::new(items)
            .block(rights_block)
            .highlight_style(
                Style::default()
                    .fg(Color::Yellow)
                    .add_modifier(Modifier::BOLD),
            )
            .highlight_symbol("▸ ");
        let mut list_state =
            ListState::default().with_selected(Some(state.selected_catalog_profile));
        frame.render_stateful_widget(list, rights_area, &mut list_state);
    }
}
