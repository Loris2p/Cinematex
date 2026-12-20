use std::collections::BTreeMap;

use crate::ui::state::{AppEvent, AppState, MissingCleanModal};

impl AppState {
    pub fn apply_event(&mut self, event: AppEvent) {
        self.loading = false;
        match event {
            AppEvent::RequestsLoaded(Ok(list)) => {
                self.requests = list;
                self.selected_request = self
                    .selected_request
                    .min(self.requests.len().saturating_sub(1));
                self.status_message = Some(format!("{} messages chargés", self.requests.len()));
            }
            AppEvent::ActionFinished(Ok(msg)) => self.status_message = Some(msg),
            AppEvent::MediaLoaded(Ok(list)) => {
                self.media = list;
                self.selected_media = self.selected_media.min(self.media.len().saturating_sub(1));
                self.status_message = Some(format!("{} media(s) chargé(s)", self.media.len()));
            }
            AppEvent::ProfilesLoaded(Ok(profiles)) => {
                self.profiles = profiles;
                self.selected_profile = self
                    .selected_profile
                    .min(self.profiles.len().saturating_sub(1));
                self.selected_catalog_profile = self
                    .selected_catalog_profile
                    .min(self.profiles.len().saturating_sub(1));
                self.status_message = Some(format!("{} profile(s) chargé(s)", self.profiles.len()));
            }
            AppEvent::UsersLoaded(Ok(users)) => {
                self.users = users;
                self.selected_user = self.selected_user.min(self.users.len().saturating_sub(1));
                self.status_message = Some(format!("{} compte(s) chargé(s)", self.users.len()));
            }
            AppEvent::StorageLoaded(Ok(partition_infos)) => {
                self.partitions = partition_infos;
                self.freebox_error = None;
                self.status_message =
                    Some(format!("{} partition(s) chargée(s)", self.partitions.len()));
            }
            AppEvent::ScanLog(line) => {
                self.loading = true;
                self.scan_logs.push(line);
                self.selected_scan_log = self.scan_logs.len().saturating_sub(1);
            }
            AppEvent::ScanFinished(Ok(index_report)) => {
                self.status_message = Some(format!(
                    "Scan terminé : {} film(s), {} épisode(s) ajouté(s)",
                    index_report.indexed_movies, index_report.indexed_episodes
                ));
                self.last_scan = Some(index_report);
            }
            AppEvent::RequestsLoaded(Err(e))
            | AppEvent::ActionFinished(Err(e))
            | AppEvent::MediaLoaded(Err(e))
            | AppEvent::ProfilesLoaded(Err(e))
            | AppEvent::UsersLoaded(Err(e))
            | AppEvent::ScanFinished(Err(e))
            | AppEvent::MissingFound(Err(e)) => {
                self.status_message = Some(format!("Erreur : {e}"));
            }
            AppEvent::StorageLoaded(Err(e)) => self.freebox_error = Some(e),
            AppEvent::MissingFound(Ok(items)) => {
                if items.is_empty() {
                    self.status_message = Some("Aucun programme disparu détecté.".into());
                } else {
                    let count = items.len();
                    self.missing_modal = Some(MissingCleanModal {
                        selected: vec![false; count],
                        items,
                        cursor: 0,
                    });
                    self.status_message =
                        Some(format!("{count} programme(s) disparu(s) détecté(s)."));
                }
            }
            AppEvent::EpisodesForDeleteLoaded { media_id, result } => match result {
                Ok(episodes) => {
                    if let Some(modal) = self.delete_modal.as_mut()
                        && modal.media_id == media_id
                    {
                        let mut counts: BTreeMap<u64, usize> = BTreeMap::new();
                        for ep in episodes {
                            *counts.entry(ep.season).or_insert(0) += 1;
                        }
                        let seasons: Vec<(u64, usize)> = counts.into_iter().collect();
                        modal.selected_seasons = vec![false; seasons.len()];
                        modal.seasons = seasons;
                        modal.cursor = 0;
                        modal.loading_episodes = false;
                    }
                }
                Err(e) => {
                    self.delete_modal = None;
                    self.status_message = Some(format!("Erreur : {e}"));
                }
            },
            AppEvent::PosterLoaded { url, result } => match result {
                Ok(_) => self.mark_poster_ready(&url),
                Err(e) => {
                    if let Some(modal) = self.poster_modal.as_mut()
                        && modal.url == url
                    {
                        modal.loading = false;
                        modal.error = Some(e);
                    }
                }
            },
        }
    }
}
