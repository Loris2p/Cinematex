use ratatui::{
    Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, List, ListItem, ListState, Paragraph, Wrap},
};

use crate::ui::state::AppState;

pub(super) fn draw_requests(frame: &mut Frame, area: Rect, state: &AppState) {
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
             Actions : [a] Approuver  [x] Rejeter  [i] Jaquette  [r] Rafraîchir",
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
