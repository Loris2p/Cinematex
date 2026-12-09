use crate::{
    commands::{confirm_prompt, open_firebase, open_freebox_and_target},
    config::{self, IndexerSettings},
    errors::Result,
    firebase::FirebaseClient,
    freebox::FreeboxClient,
    indexer, tmdb,
};

pub(super) async fn run_scan(
    path: Option<String>,
    profiles: Vec<String>,
    clean: bool,
) -> Result<()> {
    let (settings, client, target) = open_freebox_and_target(path).await?;
    let mut fb = open_firebase()?;
    let tmdb_token = config::tmdb_token()?;
    let tmdb = tmdb::TmdbClient::new(tmdb_token, &settings.tmdb, &settings.http)?;
    let report = indexer::index_directory(
        &client,
        &tmdb,
        &mut fb,
        &target,
        &settings.indexer,
        &profiles,
    )
    .await?;
    println!(
        "Scan terminé : {} vidéo(s) trouvée(s), {} déjà indexée(s), {} film(s) et {} épisode(s) ajouté(s), {} fiche(s) locale(s), {} demande(s) mise(s) à jour, {} fichier(s) ignoré(s).",
        report.scanned,
        report.skipped_existing,
        report.indexed_movies,
        report.indexed_episodes,
        report.fallback_local,
        report.fulfilled_requests,
        report.unparsed,
    );
    handle_missing_cleanup(&client, &mut fb, &target, &settings.indexer, clean).await
}

pub(super) async fn run_media_clean(path: Option<String>, yes: bool) -> Result<()> {
    let (settings, client, target) = open_freebox_and_target(path).await?;
    let mut fb = open_firebase()?;
    handle_missing_cleanup(&client, &mut fb, &target, &settings.indexer, yes).await
}

async fn handle_missing_cleanup(
    client: &FreeboxClient,
    fb: &mut FirebaseClient,
    target: &str,
    indexer_settings: &IndexerSettings,
    auto_confirm: bool,
) -> Result<()> {
    let missing = indexer::find_missing_media(client, fb, target, indexer_settings).await?;
    if missing.is_empty() {
        println!("Aucun programme disparu détecté sous `{target}`.");
        return Ok(());
    }

    println!(
        "{} programme(s) disparu(s) détecté(s) sous `{target}` :",
        missing.len()
    );
    for (idx, item) in missing.iter().enumerate() {
        println!("  {}) {}", idx + 1, item.display_label());
    }

    let proceed = if auto_confirm {
        true
    } else {
        confirm_prompt("Voulez-vous nettoyer ces éléments de Firestore ?")?
    };

    if proceed {
        let deleted = indexer::clean_missing_items(fb, &missing).await?;
        println!("{deleted} élément(s) nettoyé(s) de Firestore.");
    } else {
        println!("Nettoyage annulé.");
    }
    Ok(())
}
