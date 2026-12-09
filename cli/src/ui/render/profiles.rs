use ratatui::{
    Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, List, ListItem, ListState, Paragraph, Wrap},
};

use crate::ui::state::AppState;

pub(super) fn draw_profiles(frame: &mut Frame, area: Rect, state: &AppState) {
    let [list_area, detail_area] =
        Layout::horizontal([Constraint::Percentage(55), Constraint::Percentage(45)]).areas(area);

    if state.profiles.is_empty() {
        let empty = Paragraph::new(
            "Aucun profil. Appuyez sur `n` pour en créer un ou `r` pour rafraîchir.",
        )
        .block(Block::bordered().title(" Profils "));
        frame.render_widget(empty, list_area);
    } else {
        let items: Vec<ListItem> = state
            .profiles
            .iter()
            .map(|p| {
                let kid = if p.is_kid { " [Enfant]" } else { "" };
                ListItem::new(format!("{}{kid}", p.name))
            })
            .collect();
        let list = List::new(items)
            .block(Block::bordered().title(format!(" Profils ({}) ", state.profiles.len())))
            .highlight_style(
                Style::default()
                    .fg(Color::Yellow)
                    .add_modifier(Modifier::BOLD),
            )
            .highlight_symbol("▸ ");
        let mut list_state = ListState::default().with_selected(Some(state.selected_profile));
        frame.render_stateful_widget(list, list_area, &mut list_state);
    }

    if let Some(form) = &state.new_profile {
        let kid_mark = if form.is_kid { "[x]" } else { "[ ]" };
        let form_text = format!(
            "Création d'un nouveau profil\n\n\
             Nom           : {}_\n\
             Profil enfant : {kid_mark}  (Tab pour basculer)\n\n\
             [Entrée] Créer   [Esc] Annuler",
            form.name
        );
        let form_widget = Paragraph::new(form_text).wrap(Wrap { trim: false }).block(
            Block::bordered()
                .title(" Nouveau profil ")
                .border_style(Style::default().fg(Color::Yellow)),
        );
        frame.render_widget(form_widget, detail_area);
    } else {
        let detail_text = match state.selected_profile() {
            Some(p) => format!(
                "ID          : {}\n\
                 Nom         : {}\n\
                 Enfant      : {}\n\
                 Avatar      : {}\n\
                 Audio préf. : {}\n\
                 Sous-titres : {}\n\n\
                 Actions : [n] Nouveau  [x] Supprimer  [r] Rafraîchir",
                p.id.as_deref().unwrap_or("-"),
                p.name,
                if p.is_kid { "Oui" } else { "Non" },
                if p.avatar_url.is_empty() {
                    "-"
                } else {
                    &p.avatar_url
                },
                p.preferred_audio_lang.as_deref().unwrap_or("-"),
                p.preferred_subtitle_lang.as_deref().unwrap_or("-"),
            ),
            None => "Sélectionnez un profil ou appuyez sur `n` pour en créer un.".to_string(),
        };
        let detail = Paragraph::new(detail_text)
            .wrap(Wrap { trim: false })
            .block(Block::bordered().title(" Détails profil "));
        frame.render_widget(detail, detail_area);
    }
}
