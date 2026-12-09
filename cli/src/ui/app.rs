use crossterm::event::{KeyCode, KeyEvent, KeyEventKind, KeyModifiers};

use crate::{
    freebox::PartitionInfo,
    indexer::IndexReport,
    models::{Media, MediaRequest, Profile},
};

#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
pub enum Tab {
    #[default]
    Home,
    Requests,
    Catalog,
    Profiles,
    Scan,
    Torrents,
}
impl Tab {
    pub const ALL: [Self; 6] = [
        Self::Home,
        Self::Requests,
        Self::Catalog,
        Self::Profiles,
        Self::Scan,
        Self::Torrents,
    ];

    pub fn title(self) -> &'static str {
        match self {
            Tab::Home => "Accueil",
            Tab::Requests => "Demandes",
            Tab::Catalog => "Catalogue",
            Tab::Profiles => "Profils",
            Tab::Scan => "Scan",
            Tab::Torrents => "Torrents",
        }
    }
    pub fn index(self) -> usize {
        match self {
            Tab::Home => 0,
            Tab::Requests => 1,
            Tab::Catalog => 2,
            Tab::Profiles => 3,
            Tab::Scan => 4,
            Tab::Torrents => 5,
        }
    }
    pub fn next(self) -> Self {
        Self::ALL[(self.index() + 1) % Self::ALL.len()]
    }

    pub fn prev(self) -> Self {
        Self::ALL[(self.index() + Self::ALL.len() - 1) % Self::ALL.len()]
    }
}
#[derive(Default, Debug)]
pub struct AppState {
    pub active_tab: Tab,
    pub should_quit: bool,
    pub loading: bool,
    pub status_message: Option<String>,
    pub requests: Vec<MediaRequest>,
    pub selected_request: usize,
    pub media: Vec<Media>,
    pub selected_media: usize,
    pub catalog_focus_profiles: bool,
    pub selected_catalog_profile: usize,
    pub profiles: Vec<Profile>,
    pub selected_profile: usize,
    pub new_profile: Option<NewProfileForm>,
    pub partitions: Vec<PartitionInfo>,
    pub freebox_error: Option<String>,
    pub scan_path: String,
    pub editing_scan_path: bool,
    pub last_scan: Option<IndexReport>,
    pub scan_logs: Vec<String>,
    pub selected_scan_log: usize,
}
impl AppState {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn handle_key(&mut self, key: KeyEvent) -> Option<UiCommand> {
        if key.kind != KeyEventKind::Press {
            return None;
        }
        if key.modifiers.contains(KeyModifiers::CONTROL) && key.code == KeyCode::Char('c') {
            self.should_quit = true;
            return None;
        }

        if let Some(form) = self.new_profile.as_mut() {
            match key.code {
                KeyCode::Esc => {
                    self.new_profile = None;
                }
                KeyCode::Tab => {
                    form.is_kid = !form.is_kid;
                }
                KeyCode::Backspace => {
                    form.name.pop();
                }
                KeyCode::Char(c) => {
                    form.name.push(c);
                }
                KeyCode::Enter => {
                    let name = form.name.trim().to_string();
                    let is_kid = form.is_kid;
                    if !name.is_empty() {
                        self.new_profile = None;
                        self.loading = true;
                        return Some(UiCommand::AddProfile { name, is_kid });
                    }
                }
                _ => {}
            }
            return None;
        }

        if self.editing_scan_path {
            match key.code {
                KeyCode::Esc | KeyCode::Enter => {
                    self.editing_scan_path = false;
                }
                KeyCode::Backspace => {
                    self.scan_path.pop();
                }
                KeyCode::Char(c) => {
                    self.scan_path.push(c);
                }
                _ => {}
            }
            return None;
        }

        match key.code {
            KeyCode::Char('q') | KeyCode::Esc => {
                self.should_quit = true;
                return None;
            }
            KeyCode::Tab | KeyCode::Right => {
                self.active_tab = self.active_tab.next();
                return None;
            }
            KeyCode::BackTab | KeyCode::Left => {
                self.active_tab = self.active_tab.prev();
                return None;
            }
            KeyCode::Char(c @ '1'..='6') => {
                self.active_tab = Tab::ALL[(c as usize) - ('1' as usize)];
                return None;
            }
            _ => {}
        }

        match self.active_tab {
            Tab::Requests => match key.code {
                KeyCode::Down | KeyCode::Char('j') => {
                    if self.selected_request + 1 < self.requests.len() {
                        self.selected_request += 1;
                    }
                }
                KeyCode::Up | KeyCode::Char('k') => {
                    self.selected_request = self.selected_request.saturating_sub(1);
                }
                KeyCode::Char('r') => {
                    self.loading = true;
                    return Some(UiCommand::RefreshRequests);
                }
                KeyCode::Char('a') => {
                    if let Some(id) = self.selected_request().and_then(|r| r.id.clone()) {
                        self.loading = true;
                        return Some(UiCommand::ApproveRequest(id));
                    }
                }
                KeyCode::Char('x') => {
                    if let Some(id) = self.selected_request().and_then(|r| r.id.clone()) {
                        self.loading = true;
                        return Some(UiCommand::RejectRequest(id));
                    }
                }
                _ => {}
            },
            Tab::Catalog => match key.code {
                KeyCode::Down | KeyCode::Char('j') => {
                    if self.catalog_focus_profiles {
                        if self.selected_catalog_profile + 1 < self.profiles.len() {
                            self.selected_catalog_profile += 1;
                        }
                    } else if self.selected_media + 1 < self.media.len() {
                        self.selected_media += 1;
                    }
                }
                KeyCode::Up | KeyCode::Char('k') => {
                    if self.catalog_focus_profiles {
                        self.selected_catalog_profile =
                            self.selected_catalog_profile.saturating_sub(1);
                    } else {
                        self.selected_media = self.selected_media.saturating_sub(1);
                    }
                }
                KeyCode::Char('p') => {
                    self.catalog_focus_profiles = !self.catalog_focus_profiles;
                }
                KeyCode::Char(' ') | KeyCode::Enter if self.catalog_focus_profiles => {
                    if let (Some(media), Some(profile)) = (
                        self.selected_media(),
                        self.profiles.get(self.selected_catalog_profile),
                    ) && let (Some(media_id), Some(profile_id)) =
                        (media.id.clone(), profile.id.clone())
                    {
                        let is_allowed = media.allowed_profiles.contains(&profile_id);
                        self.loading = true;
                        if is_allowed {
                            return Some(UiCommand::RevokeAccess {
                                media_id,
                                profile_id,
                            });
                        }
                        return Some(UiCommand::GrantAccess {
                            media_id,
                            profile_id,
                        });
                    }
                }
                KeyCode::Char('r') => {
                    self.loading = true;
                    return Some(UiCommand::RefreshCatalog);
                }
                _ => {}
            },
            Tab::Profiles => match key.code {
                KeyCode::Down | KeyCode::Char('j') => {
                    if self.selected_profile + 1 < self.profiles.len() {
                        self.selected_profile += 1;
                    }
                }
                KeyCode::Up | KeyCode::Char('k') => {
                    self.selected_profile = self.selected_profile.saturating_sub(1);
                }
                KeyCode::Char('n') => {
                    self.new_profile = Some(NewProfileForm::default());
                }
                KeyCode::Char('x') => {
                    if let Some(id) = self.selected_profile().and_then(|p| p.id.clone()) {
                        self.loading = true;
                        return Some(UiCommand::RemoveProfile(id));
                    }
                }
                KeyCode::Char('r') => {
                    self.loading = true;
                    return Some(UiCommand::RefreshProfiles);
                }
                _ => {}
            },
            Tab::Home => {
                if key.code == KeyCode::Char('r') {
                    self.loading = true;
                    return Some(UiCommand::RefreshStorage);
                }
            }
            Tab::Scan => match key.code {
                KeyCode::Down | KeyCode::Char('j') => {
                    if self.selected_scan_log + 1 < self.scan_logs.len() {
                        self.selected_scan_log += 1;
                    }
                }
                KeyCode::Up | KeyCode::Char('k') => {
                    self.selected_scan_log = self.selected_scan_log.saturating_sub(1);
                }
                KeyCode::Char('e') => {
                    self.editing_scan_path = true;
                }
                KeyCode::Char('s') | KeyCode::Enter => {
                    let path = self.scan_path.trim().to_string();
                    if !path.is_empty() {
                        self.scan_logs.clear();
                        self.selected_scan_log = 0;
                        self.loading = true;
                        return Some(UiCommand::RunScan { path });
                    }
                }
                _ => {}
            },
            _ => {}
        }

        None
    }
    pub fn selected_request(&self) -> Option<&MediaRequest> {
        self.requests.get(self.selected_request)
    }
    pub fn selected_media(&self) -> Option<&Media> {
        self.media.get(self.selected_media)
    }
    pub fn selected_profile(&self) -> Option<&Profile> {
        self.profiles.get(self.selected_profile)
    }
    pub fn apply_event(&mut self, event: AppEvent) {
        self.loading = false;
        match event {
            AppEvent::RequestsLoaded(Ok(list)) => {
                self.requests = list;
                self.selected_request = self
                    .selected_request
                    .min(self.requests.len().saturating_sub(1));
                self.status_message = Some(format!("{} messages chargés", self.requests.len()))
            }
            AppEvent::ActionFinished(Ok(msg)) => self.status_message = Some(msg),

            AppEvent::MediaLoaded(Ok(list)) => {
                self.media = list;
                self.selected_media = self.selected_media.min(self.media.len().saturating_sub(1));
                self.status_message = Some(format!("{} media(s) chargé(s)", self.media.len()))
            }
            AppEvent::ProfilesLoaded(Ok(profiles)) => {
                self.profiles = profiles;
                self.selected_profile = self
                    .selected_profile
                    .min(self.profiles.len().saturating_sub(1));
                self.selected_catalog_profile = self
                    .selected_catalog_profile
                    .min(self.profiles.len().saturating_sub(1));
                self.status_message = Some(format!("{} profile(s) chargé(s)", self.profiles.len()))
            }
            AppEvent::StorageLoaded(Ok(partition_infos)) => {
                self.partitions = partition_infos;
                self.freebox_error = None;
                self.status_message =
                    Some(format!("{} partition(s) chargée(s)", self.partitions.len()))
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
            | AppEvent::ScanFinished(Err(e)) => {
                self.status_message = Some(format!("Erreur : {e}"));
            }
            AppEvent::StorageLoaded(Err(e)) => self.freebox_error = Some(e),
        }
    }
}
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UiCommand {
    RefreshRequests,
    ApproveRequest(String),
    RejectRequest(String),
    RefreshCatalog,
    GrantAccess {
        media_id: String,
        profile_id: String,
    },
    RevokeAccess {
        media_id: String,
        profile_id: String,
    },
    RefreshProfiles,
    AddProfile {
        name: String,
        is_kid: bool,
    },
    RemoveProfile(String),
    RefreshStorage,
    RunScan {
        path: String,
    },
}

#[derive(Debug)]
pub enum AppEvent {
    RequestsLoaded(Result<Vec<MediaRequest>, String>),
    ActionFinished(Result<String, String>),
    MediaLoaded(Result<Vec<Media>, String>),
    ProfilesLoaded(Result<Vec<Profile>, String>),
    StorageLoaded(Result<Vec<PartitionInfo>, String>),
    ScanLog(String),
    ScanFinished(Result<IndexReport, String>),
}
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct NewProfileForm {
    pub name: String,
    pub is_kid: bool,
}
