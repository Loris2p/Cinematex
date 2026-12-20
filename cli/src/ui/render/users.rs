use ratatui::{
    Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, List, ListItem, ListState, Paragraph, Wrap},
};

use crate::ui::state::AppState;

pub(super) fn draw_users(frame: &mut Frame, area: Rect, state: &AppState) {
    let [list_area, detail_area] =
        Layout::horizontal([Constraint::Percentage(55), Constraint::Percentage(45)]).areas(area);

    if state.users.is_empty() {
        let empty = Paragraph::new(
            "Aucun compte dans la whitelist. Appuyez sur `n` pour créer un compte ou `r` pour rafraîchir.",
        )
        .block(Block::bordered().title(" Comptes autorisés "));
        frame.render_widget(empty, list_area);
    } else {
        let items: Vec<ListItem> = state
            .users
            .iter()
            .map(|u| {
                let status = if u.active { "[Actif]" } else { "[Désactivé]" };
                let display = if u.email.is_empty() {
                    u.id.as_deref().unwrap_or("-")
                } else {
                    u.email.as_str()
                };
                ListItem::new(format!("{status} {display}"))
            })
            .collect();
        let list = List::new(items)
            .block(Block::bordered().title(format!(" Comptes ({}) ", state.users.len())))
            .highlight_style(
                Style::default()
                    .fg(Color::Yellow)
                    .add_modifier(Modifier::BOLD),
            )
            .highlight_symbol("▸ ");
        let mut list_state = ListState::default().with_selected(Some(state.selected_user));
        frame.render_stateful_widget(list, list_area, &mut list_state);
    }

    if let Some(form) = &state.new_user {
        let masked_pwd = "*".repeat(form.password.chars().count());
        let cursor = |idx: usize| if form.field == idx { "_" } else { "" };
        let marker = |idx: usize| if form.field == idx { "▸ " } else { "  " };
        let form_text = format!(
            "Création d'un compte client (Firebase Auth + whitelist)\n\n\
             {}E-mail        : {}{}\n\
             {}Mot de passe  : {}{}\n\
             {}Libellé       : {}{}\n\n\
             [Tab/↑/↓] Champ   [Entrée] Créer   [Esc] Annuler",
            marker(0),
            form.email,
            cursor(0),
            marker(1),
            masked_pwd,
            cursor(1),
            marker(2),
            form.label,
            cursor(2),
        );
        let form_widget = Paragraph::new(form_text).wrap(Wrap { trim: false }).block(
            Block::bordered()
                .title(" Nouveau compte ")
                .border_style(Style::default().fg(Color::Yellow)),
        );
        frame.render_widget(form_widget, detail_area);
    } else {
        let detail_text = match state.selected_user() {
            Some(u) => format!(
                "UID     : {}\n\
                 E-mail  : {}\n\
                 Libellé : {}\n\
                 Statut  : {}\n\n\
                 Actions : [n] Nouveau  [e/Espace] Activer/Désactiver  [x] Retirer  [r] Rafraîchir",
                u.id.as_deref().unwrap_or("-"),
                if u.email.is_empty() { "-" } else { &u.email },
                if u.label.is_empty() { "-" } else { &u.label },
                if u.active { "Actif" } else { "Désactivé" },
            ),
            None => "Sélectionnez un compte ou appuyez sur `n` pour en créer un.".to_string(),
        };
        let detail = Paragraph::new(detail_text)
            .wrap(Wrap { trim: false })
            .block(Block::bordered().title(" Détails compte "));
        frame.render_widget(detail, detail_area);
    }
}
