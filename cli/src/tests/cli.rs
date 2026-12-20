use super::*;
use clap::Parser;

#[test]
fn parses_no_subcommand_as_none() {
    let cli = Cli::try_parse_from(["cinematex"]).unwrap();
    assert!(cli.command.is_none());
}

#[test]
fn parses_ui_and_auth_commands() {
    let ui = Cli::try_parse_from(["cinematex", "ui"]).unwrap();
    assert!(matches!(ui.command, Some(Commands::Ui)));

    let auth = Cli::try_parse_from(["cinematex", "auth"]).unwrap();
    assert!(matches!(auth.command, Some(Commands::Auth)));
}

#[test]
fn parses_scan_with_and_without_path() {
    let without = Cli::try_parse_from(["cinematex", "scan"]).unwrap();
    assert!(matches!(
        without.command,
        Some(Commands::Scan {
            path: None,
            profiles,
            clean: false,
        }) if profiles.is_empty()
    ));

    let with = Cli::try_parse_from(["cinematex", "scan", "/Freebox/Films"]).unwrap();
    assert!(matches!(
        with.command,
        Some(Commands::Scan {
            path: Some(p),
            profiles,
            clean: false,
        }) if p == "/Freebox/Films" && profiles.is_empty()
    ));

    let with_profiles = Cli::try_parse_from([
        "cinematex",
        "scan",
        "/Freebox/Films",
        "--profile",
        "p1",
        "--profile",
        "p2",
        "--clean",
    ])
    .unwrap();
    assert!(matches!(
        with_profiles.command,
        Some(Commands::Scan {
            path: Some(p),
            profiles,
            clean: true,
        }) if p == "/Freebox/Films" && profiles == vec!["p1", "p2"]
    ));
}

#[test]
fn parses_media_rm_and_clean_subcommands() {
    let rm_all = Cli::try_parse_from(["cinematex", "media", "rm", "m1"]).unwrap();
    assert!(matches!(
        rm_all.command,
        Some(Commands::Media {
            action: MediaAction::Rm { id, seasons }
        }) if id == "m1" && seasons.is_empty()
    ));

    let rm_seasons = Cli::try_parse_from([
        "cinematex",
        "media",
        "rm",
        "s1",
        "--season",
        "1",
        "--season",
        "3",
    ])
    .unwrap();
    assert!(matches!(
        rm_seasons.command,
        Some(Commands::Media {
            action: MediaAction::Rm { id, seasons }
        }) if id == "s1" && seasons == vec![1, 3]
    ));

    let clean = Cli::try_parse_from(["cinematex", "media", "clean", "/Freebox", "-y"]).unwrap();
    assert!(matches!(
        clean.command,
        Some(Commands::Media {
            action: MediaAction::Clean {
                path: Some(p),
                yes: true,
            }
        }) if p == "/Freebox"
    ));
}

#[test]
fn parses_torrent_subcommands() {
    let add =
        Cli::try_parse_from(["cinematex", "torrent", "add", "magnet:?xt=urn:btih:123"]).unwrap();
    assert!(matches!(
        add.command,
        Some(Commands::Torrent {
            action: TorrentAction::Add { target }
        }) if target == "magnet:?xt=urn:btih:123"
    ));

    let list = Cli::try_parse_from(["cinematex", "torrent", "list"]).unwrap();
    assert!(matches!(
        list.command,
        Some(Commands::Torrent {
            action: TorrentAction::List
        })
    ));

    let rm = Cli::try_parse_from(["cinematex", "torrent", "rm", "42"]).unwrap();
    assert!(matches!(
        rm.command,
        Some(Commands::Torrent {
            action: TorrentAction::Rm { id: 42 }
        })
    ));
}

#[test]
fn parses_profile_access_and_request_subcommands() {
    let add = Cli::try_parse_from(["cinematex", "profile", "add", "Alice"]).unwrap();
    assert!(matches!(
        add.command,
        Some(Commands::Profile {
            action: ProfileAction::Add {
                name,
                avatar_url,
                is_kid,
            }
        }) if name == "Alice" && avatar_url.is_empty() && !is_kid
    ));

    let add_kid = Cli::try_parse_from([
        "cinematex",
        "profile",
        "add",
        "Léo",
        "--avatar",
        "https://img/leo.png",
        "--kid",
    ])
    .unwrap();
    assert!(matches!(
        add_kid.command,
        Some(Commands::Profile {
            action: ProfileAction::Add {
                name,
                avatar_url,
                is_kid,
            }
        }) if name == "Léo" && avatar_url == "https://img/leo.png" && is_kid
    ));

    let list = Cli::try_parse_from(["cinematex", "profile", "list"]).unwrap();
    assert!(matches!(
        list.command,
        Some(Commands::Profile {
            action: ProfileAction::List
        })
    ));

    let rm = Cli::try_parse_from(["cinematex", "profile", "rm", "p1"]).unwrap();
    assert!(matches!(
        rm.command,
        Some(Commands::Profile {
            action: ProfileAction::Rm { id }
        }) if id == "p1"
    ));

    let grant = Cli::try_parse_from(["cinematex", "access", "grant", "m1", "p1"]).unwrap();
    assert!(matches!(
        grant.command,
        Some(Commands::Access {
            action: AccessAction::Grant { media_id, profile_id }
        }) if media_id == "m1" && profile_id == "p1"
    ));

    let revoke = Cli::try_parse_from(["cinematex", "access", "revoke", "m1", "p1"]).unwrap();
    assert!(matches!(
        revoke.command,
        Some(Commands::Access {
            action: AccessAction::Revoke { media_id, profile_id }
        }) if media_id == "m1" && profile_id == "p1"
    ));

    let req_list = Cli::try_parse_from(["cinematex", "request", "list"]).unwrap();
    assert!(matches!(
        req_list.command,
        Some(Commands::Request {
            action: RequestAction::List
        })
    ));

    let req_reject = Cli::try_parse_from(["cinematex", "request", "reject", "r9"]).unwrap();
    assert!(matches!(
        req_reject.command,
        Some(Commands::Request {
            action: RequestAction::Reject { id }
        }) if id == "r9"
    ));

    let req_accept = Cli::try_parse_from(["cinematex", "request", "accept", "r9"]).unwrap();
    assert!(matches!(
        req_accept.command,
        Some(Commands::Request {
            action: RequestAction::Accept { id }
        }) if id == "r9"
    ));
}

#[test]
fn parses_user_subcommands() {
    let create = Cli::try_parse_from([
        "cinematex",
        "user",
        "create",
        "famille@exemple.fr",
        "--label",
        "TV Salon",
    ])
    .unwrap();
    assert!(matches!(
        create.command,
        Some(Commands::User {
            action: UserAction::Create { email, label }
        }) if email == "famille@exemple.fr" && label == "TV Salon"
    ));

    let allow = Cli::try_parse_from([
        "cinematex",
        "user",
        "allow",
        "uid-123",
        "--email",
        "a@b.fr",
        "--label",
        "Salon",
    ])
    .unwrap();
    assert!(matches!(
        allow.command,
        Some(Commands::User {
            action: UserAction::Allow { uid, email, label }
        }) if uid == "uid-123" && email == "a@b.fr" && label == "Salon"
    ));

    let list = Cli::try_parse_from(["cinematex", "user", "list"]).unwrap();
    assert!(matches!(
        list.command,
        Some(Commands::User {
            action: UserAction::List
        })
    ));

    let enable = Cli::try_parse_from(["cinematex", "user", "enable", "uid-123"]).unwrap();
    assert!(matches!(
        enable.command,
        Some(Commands::User {
            action: UserAction::Enable { uid }
        }) if uid == "uid-123"
    ));

    let disable = Cli::try_parse_from(["cinematex", "user", "disable", "uid-123"]).unwrap();
    assert!(matches!(
        disable.command,
        Some(Commands::User {
            action: UserAction::Disable { uid }
        }) if uid == "uid-123"
    ));

    let rm = Cli::try_parse_from(["cinematex", "user", "rm", "uid-123"]).unwrap();
    assert!(matches!(
        rm.command,
        Some(Commands::User {
            action: UserAction::Rm { uid }
        }) if uid == "uid-123"
    ));
}

#[test]
fn rejects_unknown_subcommand() {
    assert!(Cli::try_parse_from(["cinematex", "unknown"]).is_err());
}
