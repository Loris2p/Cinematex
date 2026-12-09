use super::is_affirmative;

#[test]
fn is_affirmative_accepts_french_and_english_yes_variants() {
    for yes in ["o", "O", "oui", "OUI", " y ", "YES\n", "Oui\r\n"] {
        assert!(is_affirmative(yes), "expected affirmative for {yes:?}");
    }
    for no in ["", "n", "non", "no", "maybe", "   "] {
        assert!(!is_affirmative(no), "expected negative for {no:?}");
    }
}
