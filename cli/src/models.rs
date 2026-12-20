//! Modèles métier fortement typés partagés avec Firestore (`Profile`, `Media`, `Episode`, `MediaRequest`).

use crate::errors::{AppError, Result};
use serde::{Deserialize, Serialize};
use std::fmt::Formatter;
use std::str::FromStr;

#[derive(Debug, Clone, Copy, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum MediaType {
    Movie,
    Series,
}
impl MediaType {
    pub fn as_str(&self) -> &'static str {
        match self {
            MediaType::Series => "series",
            MediaType::Movie => "movie",
        }
    }
}
impl FromStr for MediaType {
    type Err = AppError;
    fn from_str(s: &str) -> Result<Self> {
        match s {
            "series" => Ok(Self::Series),
            "movie" => Ok(Self::Movie),
            other => Err(AppError::Firestore(format!("type media inconnu: {other}"))),
        }
    }
}
impl std::fmt::Display for MediaType {
    fn fmt(&self, f: &mut Formatter<'_>) -> std::fmt::Result {
        f.write_str(self.as_str())
    }
}

#[derive(Debug, Clone, Copy, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum RequestStatus {
    Pending,
    Approved,
    Available,
    Rejected,
    InProgress,
}
impl RequestStatus {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Pending => "pending",
            Self::Approved => "approved",
            Self::Available => "available",
            Self::Rejected => "rejected",
            Self::InProgress => "in_progress",
        }
    }
}
impl FromStr for RequestStatus {
    type Err = AppError;
    fn from_str(s: &str) -> Result<Self> {
        match s {
            "pending" => Ok(Self::Pending),
            "approved" => Ok(Self::Approved),
            "available" => Ok(Self::Available),
            "rejected" => Ok(Self::Rejected),
            "in_progress" => Ok(Self::InProgress),
            other => Err(AppError::Firestore(format!("status inconnu {other}"))),
        }
    }
}
impl std::fmt::Display for RequestStatus {
    fn fmt(&self, f: &mut Formatter<'_>) -> std::fmt::Result {
        f.write_str(self.as_str())
    }
}

#[derive(Debug, Clone, Eq, PartialEq, Serialize, Deserialize)]
pub struct Profile {
    pub id: Option<String>,
    pub name: String,
    pub avatar_url: String,
    pub is_kid: bool,
    pub preferred_audio_lang: Option<String>,
    pub preferred_subtitle_lang: Option<String>,
}

#[derive(Debug, Clone, Eq, PartialEq, Serialize, Deserialize)]
pub struct Media {
    pub id: Option<String>,
    #[serde(rename = "type")]
    pub media_type: MediaType,
    pub title: String,
    pub tmdb_id: Option<u64>,
    pub overview: String,
    pub poster_url: String,
    pub backdrop_url: String,
    pub allowed_profiles: Vec<String>,
    pub file_path: Option<String>,
}

#[derive(Debug, Clone, Eq, PartialEq, Serialize, Deserialize)]
pub struct Episode {
    pub id: Option<String>,
    pub season: u64,
    pub episode: u64,
    pub title: String,
    pub file_path: String,
}

#[derive(Debug, Clone, Eq, PartialEq, Serialize, Deserialize)]
pub struct MediaRequest {
    pub id: Option<String>,
    pub profile_id: String,
    pub tmdb_id: Option<u64>,
    #[serde(rename = "type")]
    pub media_type: MediaType,
    pub title: String,
    pub poster_url: Option<String>,
    pub status: RequestStatus,
    pub created_at: Option<String>,
    pub progress_percent: Option<u64>,
}

#[derive(Debug, Clone, Eq, PartialEq, Serialize, Deserialize)]
pub struct AllowedUser {
    pub id: Option<String>,
    pub email: String,
    pub label: String,
    pub active: bool,
}

#[cfg(test)]
#[path = "tests/models.rs"]
mod tests;
