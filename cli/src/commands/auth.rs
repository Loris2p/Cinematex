use std::io::{self, Write};

use crate::{
    config::{self, FileSecretStore, SecretStore, Settings},
    errors::{AppError, Result},
    firebase::FirebaseClient,
    freebox::FreeboxClient,
    utils,
};

pub(super) async fn run_auth() -> Result<()> {
    let settings = Settings::load()?;
    let store = FileSecretStore::default_store()?;
    let mut secrets = store.load()?;
    if secrets.app_token.is_none() {
        let client = FreeboxClient::connect(&settings.freebox, &settings.http).await?;
        let token = client.authorize("Cinematex CLI").await?;
        secrets.app_token = Some(token);
        store.save(&secrets)?;
        println!(
            "Appairage Freebox réussi !\nPensez à activer les droits « Accès aux fichiers » et «Téléchargements » dans Freebox OS."
        );
    } else {
        println!("Freebox déjà appareillée !");
    }
    print!("Email admin Firebase :");
    io::stdout().flush()?;
    let mut email = String::new();
    io::stdin().read_line(&mut email)?;
    let email = email.trim();
    if email.is_empty() || !utils::is_valid_email(email) {
        return Err(AppError::FirebaseAuth("email invalide".to_string()));
    }
    let password = rpassword::prompt_password("Mot de passe admin Firebase")?;
    let (project_id, api_key) = config::firebase_env()?;
    let mut fb = FirebaseClient::new(project_id, api_key, &settings.firebase, &settings.http)?;
    let refresh_token = fb.sign_in(email, &password).await?;
    secrets.firebase_refresh_token = Some(refresh_token);
    store.save(&secrets)?;
    println!("Connecté à Firebase avec succès !");
    Ok(())
}
