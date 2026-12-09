pub mod app;

use crate::{
    admin::{
        accept_request, add_profile, grant_access, list_episodes, list_media, list_profile,
        list_requests, reject_request, remove_media, remove_profile, remove_seasons, revoke_access,
    },
    config::{self, FileSecretStore, SecretStore, Settings},
    errors::{AppError, Result},
    freebox::FreeboxClient,
    indexer,
    models::{MediaType, RequestStatus},
    open_firebase,
    tmdb::TmdbClient,
    ui::app::{AppEvent, AppState, Tab, UiCommand},
};
use crossterm::event::{Event, EventStream};
use futures_util::StreamExt;
use ratatui::{
    DefaultTerminal, Frame,
    layout::{Constraint, Layout, Rect},
    style::{Color, Modifier, Style},
    widgets::{Block, Clear, LineGauge, List, ListItem, ListState, Paragraph, Tabs, Wrap},
};
use ratatui_image::{StatefulImage, picker::Picker, protocol::StatefulProtocol};
use std::{collections::HashMap, time::Duration};
use tokio::sync::mpsc;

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

async fn fetch_poster(url: &str) -> std::result::Result<image::DynamicImage, String> {
    let http_cfg = Settings::load().ok().map(|s| s.http);
    let connect_timeout =
        Duration::from_secs(http_cfg.as_ref().map_or(5, |h| h.connect_timeout_secs));
    let request_timeout =
        Duration::from_secs(http_cfg.as_ref().map_or(15, |h| h.request_timeout_secs));
    let client = reqwest::Client::builder()
        .connect_timeout(connect_timeout)
        .timeout(request_timeout)
        .build()
        .map_err(|e| format!("Client HTTP : {e}"))?;
    let bytes = client
        .get(url)
        .send()
        .await
        .map_err(|e| format!("Téléchargement : {e}"))?
        .error_for_status()
        .map_err(|e| format!("Réponse HTTP : {e}"))?
        .bytes()
        .await
        .map_err(|e| format!("Lecture corps : {e}"))?;
    tokio::task::spawn_blocking(move || {
        image::load_from_memory(&bytes).map_err(|e| format!("Décodage image : {e}"))
    })
    .await
    .map_err(|e| format!("Tâche décodage : {e}"))?
}

async fn open_freebox() -> Result<(Settings, FreeboxClient)> {
    let settings = Settings::load()?;
    let secrets = FileSecretStore::default_store()?.load()?;
    let Some(app_token) = secrets.app_token.as_deref() else {
        return Err(AppError::Config(
            "Freebox non appairée, lancez `cinematex auth`".into(),
        ));
    };
    let mut client = FreeboxClient::connect(&settings.freebox, &settings.http).await?;
    client.open_session(app_token).await?;
    Ok((settings, client))
}

fn spawn_command(cmd: UiCommand, tx: mpsc::UnboundedSender<AppEvent>) {
    tokio::spawn(async move {
        match cmd {
            UiCommand::RefreshStorage => {
                let res = async {
                    let (_, client) = open_freebox().await?;
                    client.list_partitions().await
                }
                .await
                .map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::StorageLoaded(res));
                return;
            }
            UiCommand::RunScan { path } => {
                let res = async {
                    let (settings, client) = open_freebox().await?;
                    let mut fb = open_firebase()?;
                    let tmdb_token = config::tmdb_token()?;
                    let tmdb = TmdbClient::new(tmdb_token, &settings.tmdb, &settings.http)?;
                    let log_tx = tx.clone();
                    let report = indexer::index_directory_with_log(
                        &client,
                        &tmdb,
                        &mut fb,
                        &path,
                        &settings.indexer,
                        &[],
                        move |line| {
                            let _ = log_tx.send(AppEvent::ScanLog(line));
                        },
                    )
                    .await?;
                    let media_res = list_media(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::MediaLoaded(media_res));
                    let req_res = list_requests(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::RequestsLoaded(req_res));
                    if let Ok(missing) =
                        indexer::find_missing_media(&client, &mut fb, &path, &settings.indexer)
                            .await
                        && !missing.is_empty()
                    {
                        let _ = tx.send(AppEvent::MissingFound(Ok(missing)));
                    }
                    Ok::<_, AppError>(report)
                }
                .await
                .map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::ScanFinished(res));
                return;
            }
            UiCommand::CheckMissing { path } => {
                let res = async {
                    let (settings, client) = open_freebox().await?;
                    let mut fb = open_firebase()?;
                    indexer::find_missing_media(&client, &mut fb, &path, &settings.indexer).await
                }
                .await
                .map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::MissingFound(res));
                return;
            }
            UiCommand::LoadPoster { url } => {
                let result = fetch_poster(&url).await;
                let _ = tx.send(AppEvent::PosterLoaded { url, result });
                return;
            }
            _ => {}
        }

        let mut fb = match open_firebase() {
            Ok(fb) => fb,
            Err(err) => {
                let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                return;
            }
        };

        match cmd {
            UiCommand::RefreshRequests => {
                let res = list_requests(&mut fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::RequestsLoaded(res));
            }
            UiCommand::ApproveRequest(id) => match accept_request(&mut fb, &id).await {
                Ok(()) => {
                    let res = list_requests(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::RequestsLoaded(res));
                    let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                        "Demande `{id}` approuvée."
                    ))));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            },
            UiCommand::RejectRequest(id) => match reject_request(&mut fb, &id).await {
                Ok(()) => {
                    let res = list_requests(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::RequestsLoaded(res));
                    let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                        "Demande `{id}` rejetée."
                    ))));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            },
            UiCommand::RefreshCatalog => {
                let media_res = list_media(&mut fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::MediaLoaded(media_res));
                let profiles_res = list_profile(&mut fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::ProfilesLoaded(profiles_res));
            }
            UiCommand::GrantAccess {
                media_id,
                profile_id,
            } => match grant_access(&mut fb, &media_id, &profile_id).await {
                Ok(()) => {
                    let res = list_media(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::MediaLoaded(res));
                    let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                        "Accès accordé ({profile_id} → {media_id})."
                    ))));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            },
            UiCommand::RevokeAccess {
                media_id,
                profile_id,
            } => match revoke_access(&mut fb, &media_id, &profile_id).await {
                Ok(()) => {
                    let res = list_media(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::MediaLoaded(res));
                    let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                        "Accès révoqué ({profile_id} ↛ {media_id})."
                    ))));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            },
            UiCommand::RefreshProfiles => {
                let res = list_profile(&mut fb).await.map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::ProfilesLoaded(res));
            }
            UiCommand::AddProfile { name, is_kid } => {
                match add_profile(&mut fb, &name, "", is_kid).await {
                    Ok(_) => {
                        let res = list_profile(&mut fb).await.map_err(|e| e.to_string());
                        let _ = tx.send(AppEvent::ProfilesLoaded(res));
                        let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                            "Profil `{name}` créé."
                        ))));
                    }
                    Err(err) => {
                        let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                    }
                }
            }
            UiCommand::RemoveProfile(id) => match remove_profile(&mut fb, &id).await {
                Ok(()) => {
                    let res = list_profile(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::ProfilesLoaded(res));
                    let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                        "Profil `{id}` supprimé."
                    ))));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            },
            UiCommand::CleanMissing(items) => {
                match indexer::clean_missing_items(&mut fb, &items).await {
                    Ok(deleted) => {
                        let res = list_media(&mut fb).await.map_err(|e| e.to_string());
                        let _ = tx.send(AppEvent::MediaLoaded(res));
                        let _ = tx.send(AppEvent::ActionFinished(Ok(format!(
                            "{deleted} élément(s) disparu(s) nettoyé(s)."
                        ))));
                    }
                    Err(err) => {
                        let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                    }
                }
            }
            UiCommand::LoadEpisodesForDelete { media_id, .. } => {
                let res = list_episodes(&mut fb, &media_id)
                    .await
                    .map_err(|e| e.to_string());
                let _ = tx.send(AppEvent::EpisodesForDeleteLoaded {
                    media_id,
                    result: res,
                });
            }
            UiCommand::RemoveMedia(id) => match remove_media(&mut fb, &id).await {
                Ok(deleted_eps) => {
                    let res = list_media(&mut fb).await.map_err(|e| e.to_string());
                    let _ = tx.send(AppEvent::MediaLoaded(res));
                    let msg = if deleted_eps > 0 {
                        format!("Média `{id}` et ses {deleted_eps} épisode(s) supprimés.")
                    } else {
                        format!("Média `{id}` supprimé.")
                    };
                    let _ = tx.send(AppEvent::ActionFinished(Ok(msg)));
                }
                Err(err) => {
                    let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                }
            },
            UiCommand::RemoveSeasons { series_id, seasons } => {
                match remove_seasons(&mut fb, &series_id, &seasons).await {
                    Ok((deleted_eps, series_deleted)) => {
                        let res = list_media(&mut fb).await.map_err(|e| e.to_string());
                        let _ = tx.send(AppEvent::MediaLoaded(res));
                        let msg = if series_deleted {
                            format!(
                                "{deleted_eps} épisode(s) supprimé(s) — série `{series_id}` supprimée (vide)."
                            )
                        } else {
                            format!(
                                "{deleted_eps} épisode(s) supprimé(s) (saison(s) {:?}).",
                                seasons
                            )
                        };
                        let _ = tx.send(AppEvent::ActionFinished(Ok(msg)));
                    }
                    Err(err) => {
                        let _ = tx.send(AppEvent::ActionFinished(Err(err.to_string())));
                    }
                }
            }
            UiCommand::RefreshStorage
            | UiCommand::RunScan { .. }
            | UiCommand::CheckMissing { .. }
            | UiCommand::LoadPoster { .. } => unreachable!(),
        }
    });
}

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
        Tab::Home => draw_home(frame, body, state),
        Tab::Requests => draw_requests(frame, body, state),
        Tab::Catalog => draw_catalog(frame, body, state),
        Tab::Profiles => draw_profiles(frame, body, state),
        Tab::Scan => draw_scan(frame, body, state),
        Tab::Torrents => draw_placeholder(
            frame,
            body,
            state.active_tab.title(),
            "TODO — Gestion des torrents (Phase 6, après Flutter).",
        ),
    }

    let default_hint = if state.poster_modal.is_some() {
        "Jaquette : Esc / q / i fermer"
    } else if state.missing_modal.is_some() {
        "Disparus : ↑/↓ naviguer | Espace cocher | a tout sélectionner | Entrée nettoyer | Esc fermer"
    } else if state.delete_modal.is_some() {
        "Suppression : Espace cocher saison | a tout sélectionner | Entrée confirmer | Esc annuler"
    } else if state.new_profile.is_some() {
        "Saisie profil : Tab = enfant | Entrée = créer | Esc = annuler"
    } else if state.editing_scan_path {
        "Édition chemin Freebox : Entrée/Esc = valider la saisie"
    } else {
        match state.active_tab {
            Tab::Home => "Tab/←/→ ou 1-6 : onglets | r : rafraîchir Freebox | q/Esc : quitter",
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
            Tab::Torrents => "Tab/←/→ ou 1-6 : onglets | q/Esc : quitter",
        }
    };
    let footer_text = state.status_message.as_deref().unwrap_or(default_hint);
    let footer_widget = Paragraph::new(footer_text).block(Block::bordered());
    frame.render_widget(footer_widget, footer);

    if let Some(modal) = &state.missing_modal {
        draw_missing_modal(frame, body, modal);
    } else if let Some(modal) = &state.delete_modal {
        draw_delete_modal(frame, body, modal);
    } else if let Some(modal) = &state.poster_modal {
        draw_poster_modal(frame, body, modal, poster_cache.get_mut(&modal.url));
    }
}

fn draw_poster_modal(
    frame: &mut Frame,
    area: Rect,
    modal: &app::PosterModal,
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

fn centered_rect(percent_x: u16, percent_y: u16, area: Rect) -> Rect {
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

fn draw_missing_modal(frame: &mut Frame, area: Rect, modal: &app::MissingCleanModal) {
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

fn draw_delete_modal(frame: &mut Frame, area: Rect, modal: &app::DeleteMediaModal) {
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

fn draw_home(frame: &mut Frame, area: Rect, state: &AppState) {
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

fn draw_scan(frame: &mut Frame, area: Rect, state: &AppState) {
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

fn draw_requests(frame: &mut Frame, area: Rect, state: &AppState) {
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
             Actions : [a] Approuver  [x] Rejeter  [r] Rafraîchir",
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

fn draw_catalog(frame: &mut Frame, area: Rect, state: &AppState) {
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

fn draw_profiles(frame: &mut Frame, area: Rect, state: &AppState) {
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

#[cfg(test)]
#[path = "../tests/ui.rs"]
mod tests;
