use crossterm::event::{KeyCode, KeyEvent, KeyEventKind, KeyModifiers};

use crate::{
    models::MediaRequest,
    ui::app::AppEvent::{ActionFinished, RequestsLoaded},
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

        if self.active_tab == Tab::Requests {
            match key.code {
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
            }
        }

        None
    }
    pub fn selected_request(&self) -> Option<&MediaRequest> {
        self.requests.get(self.selected_request)
    }
    pub fn apply_event(&mut self, event: AppEvent) {
        self.loading = false;
        match event {
            RequestsLoaded(Ok(list)) => {
                self.requests = list;
                self.selected_request = self
                    .selected_request
                    .min(self.requests.len().saturating_sub(1));
                self.status_message = Some(format!("{} messages chargés", self.requests.len()))
            }
            RequestsLoaded(Err(e)) | ActionFinished(Err(e)) => {
                self.status_message = Some(format!("Erreur : {e}"));
            }
            AppEvent::ActionFinished(Ok(msg)) => self.status_message = Some(msg),
        }
    }
}
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UiCommand {
    RefreshRequests,
    ApproveRequest(String),
    RejectRequest(String),
}
#[derive(Debug)]
pub enum AppEvent {
    RequestsLoaded(Result<Vec<MediaRequest>, String>),
    ActionFinished(Result<String, String>),
}
