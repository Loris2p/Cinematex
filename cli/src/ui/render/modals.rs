use ratatui::{
    Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, Clear, List, ListItem, ListState, Paragraph, Wrap},
};
use ratatui_image::{StatefulImage, protocol::StatefulProtocol};

use crate::ui::{
    render::centered_rect,
    state::{DeleteMediaModal, MissingCleanModal, PosterModal},
};

pub(super) fn draw_poster_modal(
    frame: &mut Frame,
    area: Rect,
    modal: &PosterModal,
    protocol: Option<&mut StatefulProtocol>,
) {
    let popup = centered_rect(50, 75, area);
    frame.render_widget(Clear, popup);

    let block = Block::bordered()
        .title(format!(" Jaquette : {} ", modal.title))
        .border_style(Style::default().fg(Color::Cyan));

    if modal.loading {
        let p = Paragraph::new("Chargement de la jaquette…").block(block);
        frame.render_widget(p, popup);
        return;
    }

    if let Some(err) = &modal.error {
        let p = Paragraph::new(format!(
            "Impossible de charger la jaquette :\n{err}\n\n[Esc / q / i] Fermer"
        ))
        .wrap(Wrap { trim: false })
        .block(block);
        frame.render_widget(p, popup);
        return;
    }

    let inner = block.inner(popup);
    frame.render_widget(block, popup);

    if let Some(protocol) = protocol {
        frame.render_stateful_widget(StatefulImage::default(), inner, protocol);
    } else {
        let p = Paragraph::new("Jaquette indisponible.\n\n[Esc / q / i] Fermer")
            .wrap(Wrap { trim: false });
        frame.render_widget(p, inner);
    }
}

pub(super) fn draw_missing_modal(frame: &mut Frame, area: Rect, modal: &MissingCleanModal) {
    let popup = centered_rect(82, 78, area);
    frame.render_widget(Clear, popup);

    let selected_count = modal.selected.iter().filter(|&&s| s).count();
    let title = format!(
        " Programmes disparus ({selected_count}/{} sélectionné(s)) ",
        modal.items.len()
    );

    let items: Vec<ListItem> = modal
        .items
        .iter()
        .zip(modal.selected.iter())
        .map(|(item, &checked)| {
            let mark = if checked { "[x]" } else { "[ ]" };
            ListItem::new(format!("{mark} {}", item.display_label()))
        })
        .collect();

    let [list_area, help_area] =
        Layout::vertical([Constraint::Min(0), Constraint::Length(3)]).areas(popup);

    let list = List::new(items)
        .block(
            Block::bordered()
                .title(title)
                .border_style(Style::default().fg(Color::Yellow)),
        )
        .highlight_style(
            Style::default()
                .fg(Color::Yellow)
                .add_modifier(Modifier::BOLD),
        )
        .highlight_symbol("▸ ");
    let mut list_state = ListState::default().with_selected(Some(modal.cursor));
    frame.render_stateful_widget(list, list_area, &mut list_state);

    let help = Paragraph::new(
        "[Espace] Cocher/décocher  [a] Tout sélectionner  [Entrée] Nettoyer  [Esc] Annuler",
    )
    .block(Block::bordered());
    frame.render_widget(help, help_area);
}

pub(super) fn draw_delete_modal(frame: &mut Frame, area: Rect, modal: &DeleteMediaModal) {
    let popup = centered_rect(65, 60, area);
    frame.render_widget(Clear, popup);

    let block = Block::bordered()
        .title(format!(" Supprimer : {} ", modal.title))
        .border_style(Style::default().fg(Color::Red));

    if modal.loading_episodes {
        let p = Paragraph::new("Chargement des saisons de la série…").block(block);
        frame.render_widget(p, popup);
        return;
    }

    if !modal.is_series {
        let text = format!(
            "Supprimer définitivement le film « {} » de Firestore ?\n\n\
             (Le fichier sur la Freebox ne sera pas supprimé.)\n\n\
             [Entrée / o] Confirmer la suppression   [Esc / n] Annuler",
            modal.title
        );
        let p = Paragraph::new(text).wrap(Wrap { trim: false }).block(block);
        frame.render_widget(p, popup);
        return;
    }

    if modal.seasons.is_empty() {
        let text = format!(
            "Aucun épisode trouvé pour « {} ».\n\n\
             [Entrée] Supprimer la série   [Esc] Annuler",
            modal.title
        );
        let p = Paragraph::new(text).wrap(Wrap { trim: false }).block(block);
        frame.render_widget(p, popup);
        return;
    }

    let [list_area, help_area] =
        Layout::vertical([Constraint::Min(0), Constraint::Length(3)]).areas(popup);

    let items: Vec<ListItem> = modal
        .seasons
        .iter()
        .zip(modal.selected_seasons.iter())
        .map(|((season, count), &checked)| {
            let mark = if checked { "[x]" } else { "[ ]" };
            ListItem::new(format!("{mark} Saison {season:02} ({count} épisode(s))"))
        })
        .collect();

    let all_checked = modal.selected_seasons.iter().all(|&s| s);
    let mode_label = if all_checked {
        "Suppression complète de la série"
    } else {
        "Suppression des saisons cochées"
    };

    let list = List::new(items)
        .block(
            Block::bordered()
                .title(format!(" Supprimer : {} — {mode_label} ", modal.title))
                .border_style(Style::default().fg(Color::Red)),
        )
        .highlight_style(
            Style::default()
                .fg(Color::Yellow)
                .add_modifier(Modifier::BOLD),
        )
        .highlight_symbol("▸ ");
    let mut list_state = ListState::default().with_selected(Some(modal.cursor));
    frame.render_stateful_widget(list, list_area, &mut list_state);

    let help = Paragraph::new(
        "[Espace] Cocher saison  [a] Toute la série  [Entrée] Supprimer  [Esc] Annuler",
    )
    .block(Block::bordered());
    frame.render_widget(help, help_area);
}
