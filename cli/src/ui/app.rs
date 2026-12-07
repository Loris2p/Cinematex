use crossterm::event::{KeyCode, KeyEvent, KeyEventKind, KeyModifiers};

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
}
impl AppState {
    pub fn new() -> Self {
        Self::default()
    }
    pub fn handle_key(&mut self, key: KeyEvent) {
        if key.kind != KeyEventKind::Press {
            return;
        }
        if key.modifiers.contains(KeyModifiers::CONTROL) && key.code == KeyCode::Char('c') {
            self.should_quit = true;
            return;
        }
        match key.code {
            KeyCode::Char('q') | KeyCode::Esc => self.should_quit = true,
            KeyCode::Tab | KeyCode::Right => self.active_tab = self.active_tab.next(),
            KeyCode::BackTab | KeyCode::Left => self.active_tab = self.active_tab.prev(),
            KeyCode::Char(c @ '1'..='6') => {
                self.active_tab = Tab::ALL[(c as usize) - ('1' as usize)]
            }
            _ => {}
        }
    }
}
