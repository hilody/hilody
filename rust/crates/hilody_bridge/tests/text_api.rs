use hilody_bridge::api::error::NativeErrorKind;
use hilody_bridge::api::native_info::native_versions;
use hilody_bridge::api::text::{romanize_lines, verify_catalog, RomanizeJob, TextLangDto};

#[test]
fn native_versions_includes_hilody_text() {
    let versions = native_versions();
    let expected = format!("text {}", hilody_text::CRATE_VERSION);
    assert!(
        versions.contains(&expected),
        "expected `{expected}` in `{versions}`"
    );
}

#[test]
fn bridge_romanize_lines_ko_and_cancel() {
    let job = RomanizeJob::new();
    let lines = vec![
        "신라".to_string(),
        "꽃잎".to_string(),
        "괜찮아".to_string(),
        "Just English".to_string(),
    ];
    let out = romanize_lines(lines, TextLangDto::Ko, &job)
        .expect("ko romanize")
        .lines;
    assert_eq!(out.len(), 4);
    assert_eq!(
        out[0].as_ref().and_then(|r| r.text.as_deref()),
        Some("silla")
    );
    assert_eq!(
        out[1].as_ref().and_then(|r| r.text.as_deref()),
        Some("kkonnip")
    );
    assert_eq!(
        out[2].as_ref().and_then(|r| r.text.as_deref()),
        Some("gwaenchana")
    );
    assert!(out[3].is_none());

    let cancelled = RomanizeJob::new();
    cancelled.cancel();
    let err = romanize_lines(vec!["사랑해".into()], TextLangDto::Ko, &cancelled).unwrap_err();
    assert_eq!(err.kind, NativeErrorKind::Cancelled);
    assert!(err.transient);
}

#[test]
fn verify_catalog_rejects_invalid_and_wrong_length_signatures() {
    let payload = br#"{"dicts":[]}"#.to_vec();
    assert!(!verify_catalog(payload.clone(), vec![]));
    assert!(!verify_catalog(payload.clone(), vec![0u8; 63]));
    assert!(!verify_catalog(payload.clone(), vec![0u8; 64]));
    assert!(!verify_catalog(payload, vec![0u8; 65]));
}
