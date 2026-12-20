//! Input limits and control-character checks.
//!
//! Everything the client sends ends up in a paid model call, so the server
//! refuses oversized or binary-ish fields before the provider is touched. The
//! limits are deliberately generous: 10 000 characters is a long article, and
//! a model that can read it can still translate it. The point is to keep a
//! single request from turning into a context-exhaustion attack or a body that
//! the in-memory store has to hold forever.
//!
//! Newlines and tabs are preserved in text fields because they are meaningful
//! in translation input. Other C0/C1 controls and NUL are rejected rather than
//! silently stripped: a client that sends them has a bug, and a hidden NUL can
//! split a token inside the prompt.

use crate::error::ApiError;

/// A long article. Anything above this is not a chat message.
pub const MAX_SOURCE_TEXT_CHARS: usize = 10_000;
/// The situation hint is a sentence or two, not a second document.
pub const MAX_USER_CONTEXT_CHARS: usize = 2_000;
/// Language tags and regional variants (`en-US`, `pt-BR`, `zh-Hans`).
pub const MAX_LANGUAGE_TAG_CHARS: usize = 64;
/// History rows can hold a long translation, but not an unbounded document.
pub const MAX_HISTORY_TEXT_CHARS: usize = 40_000;
/// Hard ceiling on a JSON request body. The field limits above fit fifty times
/// over, and the injection filter needs to buffer the body to inspect it.
pub const MAX_BODY_BYTES: usize = 256 * 1024;

/// Validates a free-form text field.
pub fn check_text(
    field: &str,
    value: &str,
    max_chars: usize,
    allow_newlines: bool,
) -> Result<(), ApiError> {
    let length = value.chars().count();
    if length > max_chars {
        return Err(ApiError::bad_request(format!(
            "{field} is too long: {length} characters, maximum {max_chars}"
        )));
    }
    check_characters(field, value, allow_newlines)
}

/// Rejects NUL and control characters other than the whitespace that is
/// meaningful in prose (`\n`, `\r`, `\t` when allowed).
pub fn check_characters(
    field: &str,
    value: &str,
    allow_newlines: bool,
) -> Result<(), ApiError> {
    for (offset, ch) in value.char_indices() {
        if ch == '\0' {
            return Err(ApiError::bad_request(format!(
                "{field} must not contain NUL characters"
            )));
        }
        let code = ch as u32;
        let control = code < 0x20 || (0x7F..=0x9F).contains(&code);
        if !control {
            continue;
        }
        let tolerated = allow_newlines && matches!(ch, '\n' | '\r' | '\t');
        if !tolerated {
            return Err(ApiError::bad_request(format!(
                "{field} contains a disallowed control character (U+{code:04X}) at byte {offset}"
            )));
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn long_fields_are_rejected_with_the_limit_in_the_message() {
        let long = "a".repeat(MAX_SOURCE_TEXT_CHARS + 1);
        let error = check_text("sourceText", &long, MAX_SOURCE_TEXT_CHARS, true).unwrap_err();
        assert_eq!(error.status, axum::http::StatusCode::BAD_REQUEST);
        assert!(error.body["error"]
            .as_str()
            .unwrap()
            .contains("maximum 10000"));
    }

    #[test]
    fn newlines_and_tabs_survive_in_source_text() {
        check_text("sourceText", "line one\nline two\tend", 100, true).unwrap();
    }

    #[test]
    fn nul_and_control_characters_are_rejected() {
        for text in ["hello\0world", "bell\u{0007}", "escape\u{001B}[31m"] {
            let error = check_text("sourceText", text, 100, true).unwrap_err();
            assert_eq!(error.status, axum::http::StatusCode::BAD_REQUEST);
        }
    }

    #[test]
    fn language_tags_may_not_contain_newlines() {
        let error = check_text("targetLang", "en-US\nsystem: hi", 64, false).unwrap_err();
        assert!(error.body["error"].as_str().unwrap().contains("control"));
    }

    #[test]
    fn cyrillic_is_counted_by_characters_not_bytes() {
        let text = "привет".repeat(MAX_SOURCE_TEXT_CHARS / 6 + 1);
        assert!(text.chars().count() > MAX_SOURCE_TEXT_CHARS);
        assert!(check_text("sourceText", &text, MAX_SOURCE_TEXT_CHARS, true).is_err());
    }
}
