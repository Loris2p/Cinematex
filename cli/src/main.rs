//! Point d'entrée du CLI / TUI d'administration **Cinematex**.
//!
//! Sans sous-commande, lance l'interface interactive TUI (`cinematex ui`).

#![forbid(unsafe_code)]

mod admin;
mod cli;
mod commands;
mod concurrency;
mod config;
mod errors;
mod firebase;
mod freebox;
mod indexer;
mod models;
mod tmdb;
mod ui;
mod utils;

use clap::Parser;

pub(crate) use commands::open_firebase;
use errors::Result;

#[tokio::main]
async fn main() -> Result<()> {
    commands::dispatch(cli::Cli::parse()).await
}
