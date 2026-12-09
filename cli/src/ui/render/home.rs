use ratatui::{
    Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Style},
    widgets::{Block, LineGauge, Paragraph, Wrap},
};

use crate::{
    models::{MediaType, RequestStatus},
    ui::{render::format_bytes, state::AppState},
};

pub(super) fn draw_home(frame: &mut Frame, area: Rect, state: &AppState) {
    let [top_area, storage_area] =
        Layout::vertical([Constraint::Length(10), Constraint::Min(0)]).areas(area);
    let [summary_area, help_area] =
        Layout::horizontal([Constraint::Percentage(50), Constraint::Percentage(50)])
            .areas(top_area);

    let pending = state
        .requests
        .iter()
        .filter(|r| r.status == RequestStatus::Pending)
        .count();
    let movies = state
        .media
        .iter()
        .filter(|m| m.media_type == MediaType::Movie)
        .count();
    let series = state
        .media
        .iter()
        .filter(|m| m.media_type == MediaType::Series)
        .count();

    let summary_text = format!(
        "Demandes  : {} ({} en attente)\n\
         Catalogue : {} ({} film(s), {} série(s))\n\
         Profils   : {}\n\
         Freebox   : {}",
        state.requests.len(),
        pending,
        state.media.len(),
        movies,
        series,
        state.profiles.len(),
        if let Some(err) = &state.freebox_error {
            format!("Indisponible ({err})")
        } else if state.partitions.is_empty() {
            "En attente / aucune partition".to_string()
        } else {
            format!("Connectée ({} partition(s))", state.partitions.len())
        }
    );
    let summary = Paragraph::new(summary_text)
        .wrap(Wrap { trim: false })
        .block(Block::bordered().title(" Résumé "));
    frame.render_widget(summary, summary_area);

    let help_text = concat!(
        "Tab / →        Onglet suivant\n",
        "Shift+Tab / ←  Onglet précédent\n",
        "1 .. 6         Aller directement à un onglet\n",
        "r              Rafraîchir l'onglet / Freebox\n",
        "q / Esc / ^C   Quitter",
    );
    let help = Paragraph::new(help_text).block(Block::bordered().title(" Raccourcis "));
    frame.render_widget(help, help_area);

    let storage_block = Block::bordered().title(" Stockage Freebox ");
    let inner = storage_block.inner(storage_area);
    frame.render_widget(storage_block, storage_area);

    if let Some(err) = &state.freebox_error {
        let msg = Paragraph::new(format!(
            "Impossible de lire le stockage Freebox : {err}\nAppuyez sur `r` pour réessayer."
        ))
        .wrap(Wrap { trim: false });
        frame.render_widget(msg, inner);
    } else if state.partitions.is_empty() {
        let msg =
            Paragraph::new("Aucune partition montée détectée. Appuyez sur `r` pour rafraîchir.");
        frame.render_widget(msg, inner);
    } else {
        let constraints: Vec<Constraint> = state
            .partitions
            .iter()
            .map(|_| Constraint::Length(3))
            .collect();
        let rows = Layout::vertical(constraints).split(inner);
        for (part, row) in state.partitions.iter().zip(rows.iter()) {
            let ratio = if part.total_bytes > 0 {
                (part.used_bytes as f64 / part.total_bytes as f64).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let label = format!(
                "{} — {} libre / {} ({:.0}% utilisé)",
                if part.label.is_empty() {
                    "Disque"
                } else {
                    &part.label
                },
                format_bytes(part.free_bytes),
                format_bytes(part.total_bytes),
                ratio * 100.0
            );
            let gauge_color = if ratio >= 0.9 {
                Color::Red
            } else if ratio >= 0.75 {
                Color::Yellow
            } else {
                Color::Green
            };
            let gauge = LineGauge::default()
                .block(Block::bordered().title(format!(" {label} ")))
                .filled_style(Style::default().fg(gauge_color))
                .ratio(ratio);
            frame.render_widget(gauge, *row);
        }
    }
}
