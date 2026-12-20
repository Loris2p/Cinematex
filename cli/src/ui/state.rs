use crate::{
    freebox::PartitionInfo,
    indexer::{IndexReport, MissingItem},
    models::{AllowedUser, Episode, Media, MediaRequest, Profile},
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
    Users,
}

impl Tab {
    pub const ALL: [Self; 7] = [
        Self::Home,
        Self::Requests,
        Self::Catalog,
        Self::Profiles,
        Self::Scan,
        Self::Torrents,
        Self::Users,
    ];

    pub fn title(self) -> &'static str {
        match self {
            Tab::Home => "Accueil",
            Tab::Requests => "Demandes",
            Tab::Catalog => "Catalogue",
            Tab::Profiles => "Profils",
            Tab::Scan => "Scan",
            Tab::Torrents => "Torrents",
            Tab::Users => "Comptes",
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
            Tab::Users => 6,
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
    pub users: Vec<AllowedUser>,
    pub selected_user: usize,
    pub new_user: Option<NewUserForm>,
    pub partitions: Vec<PartitionInfo>,
    pub freebox_error: Option<String>,
    pub scan_path: String,
    pub editing_scan_path: bool,
    pub last_scan: Option<IndexReport>,
    pub scan_logs: Vec<String>,
    pub selected_scan_log: usize,
    pub missing_modal: Option<MissingCleanModal>,
    pub delete_modal: Option<DeleteMediaModal>,
    pub poster_modal: Option<PosterModal>,
}

impl AppState {
    pub fn new() -> Self {
        Self::default()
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

    pub fn selected_user(&self) -> Option<&AllowedUser> {
        self.users.get(self.selected_user)
    }

    pub fn mark_poster_ready(&mut self, url: &str) {
        if let Some(modal) = self.poster_modal.as_mut()
            && modal.url == url
        {
            modal.loading = false;
            modal.error = None;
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
    RefreshUsers,
    CreateUser {
        email: String,
        password: String,
        label: String,
    },
    SetUserActive {
        uid: String,
        active: bool,
    },
    RemoveUser(String),
    RefreshStorage,
    RunScan {
        path: String,
    },
    CheckMissing {
        path: String,
    },
    CleanMissing(Vec<MissingItem>),
    LoadEpisodesForDelete {
        media_id: String,
        title: String,
    },
    RemoveMedia(String),
    RemoveSeasons {
        series_id: String,
        seasons: Vec<u64>,
    },
    LoadPoster {
        url: String,
    },
}

#[derive(Debug)]
pub enum AppEvent {
    RequestsLoaded(Result<Vec<MediaRequest>, String>),
    ActionFinished(Result<String, String>),
    MediaLoaded(Result<Vec<Media>, String>),
    ProfilesLoaded(Result<Vec<Profile>, String>),
    UsersLoaded(Result<Vec<AllowedUser>, String>),
    StorageLoaded(Result<Vec<PartitionInfo>, String>),
    ScanLog(String),
    ScanFinished(Result<IndexReport, String>),
    MissingFound(Result<Vec<MissingItem>, String>),
    EpisodesForDeleteLoaded {
        media_id: String,
        result: Result<Vec<Episode>, String>,
    },
    PosterLoaded {
        url: String,
        result: Result<image::DynamicImage, String>,
    },
}

#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct NewProfileForm {
    pub name: String,
    pub is_kid: bool,
}

#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct NewUserForm {
    pub email: String,
    pub password: String,
    pub label: String,
    pub field: usize,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MissingCleanModal {
    pub items: Vec<MissingItem>,
    pub selected: Vec<bool>,
    pub cursor: usize,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeleteMediaModal {
    pub media_id: String,
    pub title: String,
    pub is_series: bool,
    pub seasons: Vec<(u64, usize)>,
    pub selected_seasons: Vec<bool>,
    pub cursor: usize,
    pub loading_episodes: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PosterModal {
    pub title: String,
    pub url: String,
    pub loading: bool,
    pub error: Option<String>,
}
