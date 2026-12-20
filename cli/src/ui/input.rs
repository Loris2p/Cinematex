use crossterm::event::{KeyCode, KeyEvent, KeyEventKind, KeyModifiers};

use crate::{
    indexer::MissingItem,
    models::MediaType,
    ui::state::{
        AppState, DeleteMediaModal, NewProfileForm, NewUserForm, PosterModal, Tab, UiCommand,
    },
};

impl AppState {
    pub fn handle_key(&mut self, key: KeyEvent) -> Option<UiCommand> {
        if key.kind != KeyEventKind::Press {
            return None;
        }
        if key.modifiers.contains(KeyModifiers::CONTROL) && key.code == KeyCode::Char('c') {
            self.should_quit = true;
            return None;
        }

        if self.new_profile.is_some() {
            return self.handle_new_profile_key(key.code);
        }
        if self.new_user.is_some() {
            return self.handle_new_user_key(key.code);
        }
        if self.editing_scan_path {
            self.handle_scan_path_key(key.code);
            return None;
        }
        if self.missing_modal.is_some() {
            return self.handle_missing_modal_key(key.code);
        }
        if self.delete_modal.is_some() {
            return self.handle_delete_modal_key(key.code);
        }
        if self.poster_modal.is_some() {
            if matches!(
                key.code,
                KeyCode::Esc | KeyCode::Char('q') | KeyCode::Char('i')
            ) {
                self.poster_modal = None;
            }
            return None;
        }

        if self.handle_global_key(key.code) {
            return None;
        }

        match self.active_tab {
            Tab::Home => self.handle_home_key(key.code),
            Tab::Requests => self.handle_requests_key(key.code),
            Tab::Catalog => self.handle_catalog_key(key.code),
            Tab::Profiles => self.handle_profiles_key(key.code),
            Tab::Scan => self.handle_scan_key(key.code),
            Tab::Torrents => None,
            Tab::Users => self.handle_users_key(key.code),
        }
    }

    fn handle_new_user_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        let form = self.new_user.as_mut()?;
        match code {
            KeyCode::Esc => {
                self.new_user = None;
            }
            KeyCode::Tab | KeyCode::Down => {
                form.field = (form.field + 1) % 3;
            }
            KeyCode::BackTab | KeyCode::Up => {
                form.field = (form.field + 2) % 3;
            }
            KeyCode::Backspace => match form.field {
                0 => {
                    form.email.pop();
                }
                1 => {
                    form.password.pop();
                }
                _ => {
                    form.label.pop();
                }
            },
            KeyCode::Char(c) => match form.field {
                0 => form.email.push(c),
                1 => form.password.push(c),
                _ => form.label.push(c),
            },
            KeyCode::Enter => {
                let email = form.email.trim().to_string();
                let password = form.password.clone();
                let label = form.label.trim().to_string();
                if email.is_empty() || !email.contains('@') {
                    self.status_message = Some("Adresse e-mail invalide.".into());
                    return None;
                }
                if password.len() < 6 {
                    self.status_message =
                        Some("Le mot de passe doit contenir au moins 6 caractères.".into());
                    return None;
                }
                self.new_user = None;
                self.loading = true;
                return Some(UiCommand::CreateUser {
                    email,
                    password,
                    label,
                });
            }
            _ => {}
        }
        None
    }

    fn handle_new_profile_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        let form = self.new_profile.as_mut()?;
        match code {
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
        None
    }

    fn handle_scan_path_key(&mut self, code: KeyCode) {
        match code {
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
    }

    fn handle_missing_modal_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        let modal = self.missing_modal.as_mut()?;
        match code {
            KeyCode::Esc | KeyCode::Char('q') => {
                self.missing_modal = None;
            }
            KeyCode::Down | KeyCode::Char('j') => {
                if modal.cursor + 1 < modal.items.len() {
                    modal.cursor += 1;
                }
            }
            KeyCode::Up | KeyCode::Char('k') => {
                modal.cursor = modal.cursor.saturating_sub(1);
            }
            KeyCode::Char(' ') => {
                if let Some(flag) = modal.selected.get_mut(modal.cursor) {
                    *flag = !*flag;
                }
            }
            KeyCode::Char('a') => {
                let all_selected = modal.selected.iter().all(|&s| s);
                modal.selected.fill(!all_selected);
            }
            KeyCode::Enter => {
                let chosen: Vec<MissingItem> = modal
                    .items
                    .iter()
                    .zip(modal.selected.iter())
                    .filter(|&(_, &checked)| checked)
                    .map(|(item, _)| item.clone())
                    .collect();
                if !chosen.is_empty() {
                    self.missing_modal = None;
                    self.loading = true;
                    return Some(UiCommand::CleanMissing(chosen));
                }
            }
            _ => {}
        }
        None
    }

    fn handle_delete_modal_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        let modal = self.delete_modal.as_mut()?;
        if modal.loading_episodes {
            if matches!(code, KeyCode::Esc | KeyCode::Char('q')) {
                self.delete_modal = None;
            }
            return None;
        }
        if !modal.is_series {
            match code {
                KeyCode::Enter | KeyCode::Char('y') | KeyCode::Char('o') => {
                    let media_id = modal.media_id.clone();
                    self.delete_modal = None;
                    self.loading = true;
                    return Some(UiCommand::RemoveMedia(media_id));
                }
                KeyCode::Esc | KeyCode::Char('q') | KeyCode::Char('n') => {
                    self.delete_modal = None;
                }
                _ => {}
            }
            return None;
        }
        match code {
            KeyCode::Esc | KeyCode::Char('q') => {
                self.delete_modal = None;
            }
            KeyCode::Down | KeyCode::Char('j') => {
                if modal.cursor + 1 < modal.seasons.len() {
                    modal.cursor += 1;
                }
            }
            KeyCode::Up | KeyCode::Char('k') => {
                modal.cursor = modal.cursor.saturating_sub(1);
            }
            KeyCode::Char(' ') => {
                if let Some(flag) = modal.selected_seasons.get_mut(modal.cursor) {
                    *flag = !*flag;
                }
            }
            KeyCode::Char('a') => {
                let all_selected = modal.selected_seasons.iter().all(|&s| s);
                modal.selected_seasons.fill(!all_selected);
            }
            KeyCode::Enter => {
                let media_id = modal.media_id.clone();
                if modal.seasons.is_empty() || modal.selected_seasons.iter().all(|&s| s) {
                    self.delete_modal = None;
                    self.loading = true;
                    return Some(UiCommand::RemoveMedia(media_id));
                }
                let chosen_seasons: Vec<u64> = modal
                    .seasons
                    .iter()
                    .zip(modal.selected_seasons.iter())
                    .filter_map(|((season, _), &checked)| checked.then_some(*season))
                    .collect();
                if !chosen_seasons.is_empty() {
                    self.delete_modal = None;
                    self.loading = true;
                    return Some(UiCommand::RemoveSeasons {
                        series_id: media_id,
                        seasons: chosen_seasons,
                    });
                }
            }
            _ => {}
        }
        None
    }

    fn handle_global_key(&mut self, code: KeyCode) -> bool {
        match code {
            KeyCode::Char('q') | KeyCode::Esc => {
                self.should_quit = true;
                true
            }
            KeyCode::Tab | KeyCode::Right => {
                self.active_tab = self.active_tab.next();
                true
            }
            KeyCode::BackTab | KeyCode::Left => {
                self.active_tab = self.active_tab.prev();
                true
            }
            KeyCode::Char(c @ '1'..='7') => {
                self.active_tab = Tab::ALL[(c as usize) - ('1' as usize)];
                true
            }
            _ => false,
        }
    }

    fn handle_home_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        if code == KeyCode::Char('r') {
            self.loading = true;
            return Some(UiCommand::RefreshStorage);
        }
        None
    }

    fn handle_requests_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        match code {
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
            KeyCode::Char('i') => {
                if let Some(req) = self.selected_request() {
                    match req.poster_url.as_deref() {
                        Some(url) if !url.is_empty() => {
                            let url = url.to_string();
                            self.poster_modal = Some(PosterModal {
                                title: req.title.clone(),
                                url: url.clone(),
                                loading: true,
                                error: None,
                            });
                            return Some(UiCommand::LoadPoster { url });
                        }
                        _ => {
                            self.status_message =
                                Some("Aucune jaquette disponible pour cette demande.".into());
                        }
                    }
                }
            }
            _ => {}
        }
        None
    }

    fn handle_catalog_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        match code {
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
                    self.selected_catalog_profile = self.selected_catalog_profile.saturating_sub(1);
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
            KeyCode::Char('x') => {
                if let Some(media) = self.selected_media()
                    && let Some(media_id) = media.id.clone()
                {
                    let title = media.title.clone();
                    let is_series = media.media_type == MediaType::Series;
                    self.delete_modal = Some(DeleteMediaModal {
                        media_id: media_id.clone(),
                        title: title.clone(),
                        is_series,
                        seasons: Vec::new(),
                        selected_seasons: Vec::new(),
                        cursor: 0,
                        loading_episodes: is_series,
                    });
                    if is_series {
                        self.loading = true;
                        return Some(UiCommand::LoadEpisodesForDelete { media_id, title });
                    }
                }
            }
            KeyCode::Char('i') => {
                if let Some(media) = self.selected_media() {
                    if media.poster_url.is_empty() {
                        self.status_message =
                            Some("Aucune jaquette disponible pour ce média.".into());
                    } else {
                        let url = media.poster_url.clone();
                        self.poster_modal = Some(PosterModal {
                            title: media.title.clone(),
                            url: url.clone(),
                            loading: true,
                            error: None,
                        });
                        return Some(UiCommand::LoadPoster { url });
                    }
                }
            }
            KeyCode::Char('r') => {
                self.loading = true;
                return Some(UiCommand::RefreshCatalog);
            }
            _ => {}
        }
        None
    }

    fn handle_profiles_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        match code {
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
        }
        None
    }

    fn handle_users_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        match code {
            KeyCode::Down | KeyCode::Char('j') => {
                if self.selected_user + 1 < self.users.len() {
                    self.selected_user += 1;
                }
            }
            KeyCode::Up | KeyCode::Char('k') => {
                self.selected_user = self.selected_user.saturating_sub(1);
            }
            KeyCode::Char('n') => {
                self.new_user = Some(NewUserForm::default());
            }
            KeyCode::Char('e') | KeyCode::Char(' ') => {
                if let Some(user) = self.selected_user()
                    && let Some(uid) = user.id.clone()
                {
                    let next_active = !user.active;
                    self.loading = true;
                    return Some(UiCommand::SetUserActive {
                        uid,
                        active: next_active,
                    });
                }
            }
            KeyCode::Char('x') => {
                if let Some(uid) = self.selected_user().and_then(|u| u.id.clone()) {
                    self.loading = true;
                    return Some(UiCommand::RemoveUser(uid));
                }
            }
            KeyCode::Char('r') => {
                self.loading = true;
                return Some(UiCommand::RefreshUsers);
            }
            _ => {}
        }
        None
    }

    fn handle_scan_key(&mut self, code: KeyCode) -> Option<UiCommand> {
        match code {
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
            KeyCode::Char('c') => {
                let path = self.scan_path.trim().to_string();
                if !path.is_empty() {
                    self.loading = true;
                    return Some(UiCommand::CheckMissing { path });
                }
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
        }
        None
    }
}
