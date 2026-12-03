use super::*;

#[test]
fn is_video_file_matches_extensions_case_insensitively_and_rejects_others() {
    let allowed = vec!["mkv".to_string(), ".mp4".to_string(), "AVI".to_string()];

    assert!(is_video_file("Inception.mkv", &allowed));
    assert!(is_video_file("FILM.MP4", &allowed));
    assert!(is_video_file("serie.s01e01.Avi", &allowed));
    assert!(is_video_file("/Disque dur/Films/Matrix.MKV", &allowed));

    assert!(!is_video_file("Inception.srt", &allowed));
    assert!(!is_video_file("README", &allowed));
    assert!(!is_video_file("notes.txt", &allowed));
    assert!(!is_video_file("", &allowed));
    assert!(!is_video_file("dossier/", &allowed));
}

#[test]
fn parse_filename_movies_with_year_tags_and_underscores() {
    assert_eq!(
        parse_filename("Inception.2010.1080p.MULTI.BluRay.x264.mkv"),
        Some(ParsedMedia::Movie {
            title: "Inception".to_string(),
            year: Some(2010),
        })
    );
    assert_eq!(
        parse_filename("Inception_2010_1080p_FRENCH.mkv"),
        Some(ParsedMedia::Movie {
            title: "Inception".to_string(),
            year: Some(2010),
        })
    );
    assert_eq!(
        parse_filename("Interstellar (2014) [2160p].mp4"),
        Some(ParsedMedia::Movie {
            title: "Interstellar".to_string(),
            year: Some(2014),
        })
    );
    assert_eq!(
        parse_filename("Spider-Man.2002.WEB-DL.mkv"),
        Some(ParsedMedia::Movie {
            title: "Spider-Man".to_string(),
            year: Some(2002),
        })
    );
    assert_eq!(
        parse_filename("2001.A.Space.Odyssey.1968.BluRay.mkv"),
        Some(ParsedMedia::Movie {
            title: "2001 A Space Odyssey".to_string(),
            year: Some(1968),
        })
    );
}

#[test]
fn parse_filename_movies_without_year() {
    assert_eq!(
        parse_filename("Matrix.1080p.FRENCH.WEB-DL.mkv"),
        Some(ParsedMedia::Movie {
            title: "Matrix".to_string(),
            year: None,
        })
    );
    assert_eq!(
        parse_filename("Amelie.mp4"),
        Some(ParsedMedia::Movie {
            title: "Amelie".to_string(),
            year: None,
        })
    );
    assert_eq!(
        parse_filename("Dune - 2160p.mkv"),
        Some(ParsedMedia::Movie {
            title: "Dune".to_string(),
            year: None,
        })
    );
}

#[test]
fn parse_filename_episodes_sxxexx_and_nxnn_formats() {
    assert_eq!(
        parse_filename("Breaking.Bad.S01E02.720p.mkv"),
        Some(ParsedMedia::Episode {
            series_title: "Breaking Bad".to_string(),
            year: None,
            season: 1,
            episode: 2,
        })
    );
    assert_eq!(
        parse_filename("Breaking_Bad_s02e10_FRENCH.mkv"),
        Some(ParsedMedia::Episode {
            series_title: "Breaking Bad".to_string(),
            year: None,
            season: 2,
            episode: 10,
        })
    );
    assert_eq!(
        parse_filename("Lost.1x02.FRENCH.avi"),
        Some(ParsedMedia::Episode {
            series_title: "Lost".to_string(),
            year: None,
            season: 1,
            episode: 2,
        })
    );
    assert_eq!(
        parse_filename("The.Office.2005.S01E01.1080p.mkv"),
        Some(ParsedMedia::Episode {
            series_title: "The Office".to_string(),
            year: Some(2005),
            season: 1,
            episode: 1,
        })
    );
}

#[test]
fn parse_filename_returns_none_for_unusable_names() {
    assert_eq!(parse_filename(""), None);
    assert_eq!(parse_filename("S01E01.mkv"), None);
    assert_eq!(parse_filename("1080p.BluRay.mkv"), None);
    assert_eq!(parse_filename("___.mkv"), None);
}
