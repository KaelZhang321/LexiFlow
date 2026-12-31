use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::Arc;

use harper_core::linting::{LintGroup, Linter, Suggestion};
use harper_core::{Dialect, Document, FstDictionary};
use serde::Serialize;

#[derive(Serialize)]
struct FfiIssue {
    offset: usize,
    length: usize,
    original: String,
    kind: String,
    message: String,
    replacements: Vec<String>,
}

fn char_to_utf16_map(s: &str) -> Vec<usize> {
    let mut map = Vec::with_capacity(s.chars().count() + 1);
    let mut utf16_pos = 0usize;
    for ch in s.chars() {
        map.push(utf16_pos);
        utf16_pos += ch.len_utf16();
    }
    map.push(utf16_pos);
    map
}

#[no_mangle]
pub extern "C" fn harper_lint_json(input: *const c_char, dialect_code: i32) -> *mut c_char {
    if input.is_null() {
        return std::ptr::null_mut();
    }
    let c_str = unsafe { CStr::from_ptr(input) };
    let text = match c_str.to_str() {
        Ok(t) => t,
        Err(_) => return std::ptr::null_mut(),
    };

    let dict = FstDictionary::curated();
    let dialect = if dialect_code == 1 {
        Dialect::British
    } else {
        Dialect::American
    };

    let doc = Document::new_plain_english(text, &dict);
    let mut linter = LintGroup::new_curated(Arc::new(dict), dialect);
    let lints = linter.lint(&doc);

    let utf16_map = char_to_utf16_map(text);
    let chars: Vec<char> = text.chars().collect();
    let mut out: Vec<FfiIssue> = Vec::with_capacity(lints.len());

    for lint in lints {
        let start = lint.span.start.min(chars.len());
        let end = lint.span.end.min(chars.len());
        if end <= start {
            continue;
        }
        let u16_start = utf16_map[start];
        let u16_end = utf16_map[end];
        let original: String = chars[start..end].iter().collect();

        let mut replacements: Vec<String> = Vec::new();
        for sug in &lint.suggestions {
            match sug {
                Suggestion::ReplaceWith(rep) => {
                    let s: String = rep.iter().collect();
                    if !s.is_empty() && !replacements.contains(&s) {
                        replacements.push(s);
                    }
                }
                Suggestion::Remove => {
                    if !replacements.iter().any(|r| r.is_empty()) {
                        replacements.push(String::new());
                    }
                }
                Suggestion::InsertAfter(ins) => {
                    let mut s = original.clone();
                    s.extend(ins.iter());
                    if !replacements.contains(&s) {
                        replacements.push(s);
                    }
                }
            }
            if replacements.len() >= 5 {
                break;
            }
        }

        out.push(FfiIssue {
            offset: u16_start,
            length: u16_end.saturating_sub(u16_start),
            original,
            kind: format!("{:?}", lint.lint_kind),
            message: lint.message.clone(),
            replacements,
        });
    }

    let json = serde_json::to_string(&out).unwrap_or_else(|_| "[]".to_string());
    match CString::new(json) {
        Ok(cs) => cs.into_raw(),
        Err(_) => std::ptr::null_mut(),
    }
}

#[no_mangle]
pub extern "C" fn harper_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}
