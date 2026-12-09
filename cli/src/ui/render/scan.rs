use ratatui::{
    Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, List, ListItem, ListState, Paragraph, Wrap},
};

use crate::ui::state::AppState;

pub(super) fn draw_scan(frame: &mut Frame, area: Rect, state: &AppState) {
    let [path_area, content_area] =
        Layout::vertical([Constraint::Length(6), Constraint::Min(0)]).areas(area);
    let [report_area, logs_area] =
        Layout::horizontal([Constraint::Percentage(40), Constraint::Percentage(60)])
            .areas(content_area);

    let cursor = if state.editing_scan_path { "_" } else { "" };
    let path_border = if state.editing_scan_path {
        Style::default().fg(Color::Yellow)
    } else {
        Style::default()
    };
    let path_text = format!(
        "Dossier Freebox : {}{cursor}\n\n\
         Actions : [e] Éditer le chemin   [s / Entrée] Lancer le scan   [c] Vérifier les disparus",
        state.scan_path
    );
    let path_widget = Paragraph::new(path_text).block(
        Block::bordered()
            .title(" Paramètres du scan ")
            .border_style(path_border),
    );
    frame.render_widget(path_widget, path_area);

    let report_text = match &state.last_scan {
        Some(r) => format!(
            "Vidéos détectées        : {}\n\
             Déjà indexées (ignorées): {}\n\
             Films ajoutés           : {}\n\
             Épisodes ajoutés        : {}\n\
             Fiches locales (sans ID): {}\n\
             Demandes satisfaites    : {}\n\
             Fichiers non reconnus   : {}",
            r.scanned,
            r.skipped_existing,
            r.indexed_movies,
            r.indexed_episodes,
            r.fallback_local,
            r.fulfilled_requests,
            r.unparsed,
        ),
        None => {
            if state.loading {
                "Scan en cours…".to_string()
            } else {
                "Aucun scan lancé durant cette session. Appuyez sur `s` ou `Entrée` pour scanner."
                    .to_string()
            }
        }
    };
    let report_widget = Paragraph::new(report_text)
        .wrap(Wrap { trim: false })
        .block(Block::bordered().title(" Dernier rapport de scan "));
    frame.render_widget(report_widget, report_area);

    if state.scan_logs.is_empty() {
        let empty = Paragraph::new(if state.loading {
            "Scan en cours, en attente des premiers résultats…"
        } else {
            "Aucune entrée dans le journal."
        })
        .block(Block::bordered().title(" Journal d'indexation "));
        frame.render_widget(empty, logs_area);
    } else {
        let items: Vec<ListItem> = state
            .scan_logs
            .iter()
            .map(|line| ListItem::new(line.as_str()))
            .collect();
        let list = List::new(items)
            .block(Block::bordered().title(format!(
                " Journal d'indexation ({}) ",
                state.scan_logs.len()
            )))
            .highlight_style(
                Style::default()
                    .fg(Color::Yellow)
                    .add_modifier(Modifier::BOLD),
            )
            .highlight_symbol("▸ ");
        let mut list_state = ListState::default().with_selected(Some(state.selected_scan_log));
        frame.render_stateful_widget(list, logs_area, &mut list_state);
    }
}
