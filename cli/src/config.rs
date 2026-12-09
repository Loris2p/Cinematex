//! Configuration non sensible embarquée (`config.toml`), variables d'instance
//! injectées à la compilation (`.env`) et stockage sécurisé des secrets (`0600` + `zeroize`).

use crate::errors::{AppError, Result};
use serde::{Deserialize, Serialize};
use std::fmt::Formatter;
use std::path::PathBuf;
use std::{env, fmt, fs};
use zeroize::{Zeroize, ZeroizeOnDrop};

const CONFIG_TOML: &str = include_str!("../config.toml");

#[derive(Debug, Clone, Deserialize)]
pub struct HttpSettings {
    pub connect_timeout_secs: u64,
    pub request_timeout_secs: u64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct FreeboxSettings {
    pub base_url: String,
    pub media_root: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct FirebaseSettings {
    pub auth_base_url: String,
    pub token_base_url: String,
    pub firestore_base_url: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct TmdbSettings {
    pub base_url: String,
    pub image_base_url: String,
    pub language: String,
}

#[derive(Debug, Clone, Deserialize)]
pub struct IndexerSettings {
    pub video_extensions: Vec<String>,
    pub max_concurrency: usize,
}

#[derive(Debug, Clone, Deserialize)]
#[cfg_attr(
    not(test),
    expect(dead_code, reason = "Phase 6 : i18n et rafraîchissement TUI")
)]
pub struct UiSettings {
    pub language: String,
    pub refresh_interval_ms: u64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Settings {
    pub http: HttpSettings,
    pub freebox: FreeboxSettings,
    pub firebase: FirebaseSettings,
    pub tmdb: TmdbSettings,
    pub indexer: IndexerSettings,
    #[cfg_attr(
        not(test),
        expect(dead_code, reason = "Phase 6 : i18n et rafraîchissement TUI")
    )]
    pub ui: UiSettings,
}

impl Settings {
    pub fn load() -> Result<Self> {
        Self::from_toml(CONFIG_TOML)
    }

    fn from_toml(raw: &str) -> Result<Self> {
        Ok(toml::from_str(raw)?)
    }
}

#[derive(Default, Serialize, Deserialize, Zeroize, ZeroizeOnDrop)]
pub struct Secrets {
    pub app_token: Option<String>,
    pub firebase_refresh_token: Option<String>,
}
pub trait SecretStore {
    fn load(&self) -> Result<Secrets>;
    fn save(&self, secrets: &Secrets) -> Result<()>;
}
impl fmt::Debug for Secrets {
    fn fmt(&self, f: &mut Formatter<'_>) -> fmt::Result {
        f.debug_struct("Secrets")
            .field(
                "app_token",
                &(self.app_token.as_ref().map(|_| "[REDACTED]")),
            )
            .field(
                "firebase_refresh_token",
                &(self.firebase_refresh_token.as_ref().map(|_| "[REDACTED]")),
            )
            .finish()
    }
}
pub struct FileSecretStore {
    path: PathBuf,
}
impl FileSecretStore {
    pub fn default_store() -> Result<Self> {
        let path = config_dir()?.join("config.json");
        Ok(Self::new(path))
    }
    pub fn new(path: PathBuf) -> Self {
        Self { path }
    }
}
impl SecretStore for FileSecretStore {
    fn load(&self) -> Result<Secrets> {
        if !self.path.exists() {
            Ok(Secrets::default())
        } else {
            let json_str = fs::read_to_string(&self.path)?;
            Ok(serde_json::from_str(&json_str)?)
        }
    }
    fn save(&self, secrets: &Secrets) -> Result<()> {
        if let Some(parent) = self.path.parent() {
            fs::create_dir_all(parent)?;
        }
        let json_str = serde_json::to_string_pretty(secrets)?;
        fs::write(&self.path, json_str)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&self.path, fs::Permissions::from_mode(0o600))?;
        }
        Ok(())
    }
}

pub fn firebase_env() -> Result<(&'static str, &'static str)> {
    resolve_firebase_env(
        option_env!("FIREBASE_PROJECT_ID"),
        option_env!("FIREBASE_WEB_API_KEY"),
    )
}

fn resolve_firebase_env(
    project_id: Option<&'static str>,
    api_key: Option<&'static str>,
) -> Result<(&'static str, &'static str)> {
    let Some(fb_project_id) = project_id.filter(|s| !s.is_empty()) else {
        return Err(AppError::Config(
            "Clef FIREBASE_PROJECT_ID manquante dans le .env".to_string(),
        ));
    };
    let Some(fb_api_key) = api_key.filter(|s| !s.is_empty()) else {
        return Err(AppError::Config(
            "Clef FIREBASE_WEB_API_KEY manquante dans le .env".to_string(),
        ));
    };
    Ok((fb_project_id, fb_api_key))
}

pub fn tmdb_token() -> Result<&'static str> {
    resolve_tmdb_token(option_env!("TMDB_READING_TOKEN"))
}

fn resolve_tmdb_token(token: Option<&'static str>) -> Result<&'static str> {
    let Some(res) = token.filter(|s| !s.is_empty()) else {
        return Err(AppError::Config(
            "Clef TMDB_READING_TOKEN manquante dans le .env".to_string(),
        ));
    };
    Ok(res)
}

fn config_dir() -> Result<PathBuf> {
    config_dir_from(env::var("HOME").ok(), env::var("USERPROFILE").ok())
}

fn config_dir_from(home: Option<String>, userprofile: Option<String>) -> Result<PathBuf> {
    let base = home.or(userprofile).ok_or_else(|| {
        AppError::Config("Variable d'environnement HOME OU USERPROFILE introuvables".to_string())
    })?;
    Ok(PathBuf::from(base).join(".config/cinematex"))
}
#[cfg(test)]
#[path = "tests/config.rs"]
mod tests;
