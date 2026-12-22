use hilody_text::{ko, read_lines, Cancel, Lang, LineReadingOut};

const KO_RR_TSV: &str = include_str!("fixtures/ko_rr.tsv");

#[test]
fn ko_rr_tsv_scores_45_of_45() {
    let rows: Vec<(&str, &str)> = KO_RR_TSV
        .lines()
        .filter(|l| !l.trim().is_empty())
        .map(|l| {
            let mut parts = l.split('\t');
            let src = parts.next().expect("source column");
            let want = parts.next().expect("expected RR column");
            (src, want)
        })
        .collect();

    assert_eq!(rows.len(), 45, "ko_rr.tsv must contain 45 entries");

    let mut mismatches = Vec::new();
    for (src, want) in &rows {
        let got = ko::romanize(src);
        if got != *want {
            mismatches.push(format!("{src}: got `{got}`, want `{want}`"));
        }
    }
    assert!(
        mismatches.is_empty(),
        "ko_rr.tsv mismatches ({}/{} failed):\n{}",
        mismatches.len(),
        rows.len(),
        mismatches.join("\n")
    );
}

#[test]
fn self_authored_korean_lyrics_sentences_match_rr_and_valid_utf16_segments() {
    let cases: &[(&str, &str)] = &[
        ("사랑해 너를 영원히", "saranghae neoreul yeongwonhi"),
        ("오늘 밤 하늘에 별이 빛나", "oneul bam haneure byeori binna"),
        (
            "너의 눈물이 내 마음을 적셔",
            "neoui nunmuri nae maeumeul jeoksyeo",
        ),
        ("괜찮아 다 잘 될 거야", "gwaenchana da jal doel geoya"),
        (
            "어떻게 너를 잊을 수 있을까",
            "eotteoke neoreul ijeul su isseulkka",
        ),
        (
            "함께 걸었던 그 길 위에서",
            "hamkke georeotdeon geu gil wieseo",
        ),
        (
            "비가 오는 날엔 네가 보고 싶어",
            "biga oneun naren nega bogo sipeo",
        ),
        ("꽃잎이 바람에 흩날려", "kkonnipi barame heunnallyeo"),
        (
            "차디찬 겨울이 지나고 봄이 와",
            "chadichan gyeouri jinago bomi wa",
        ),
        ("아무 말도 하지 말고 안아줘", "amu maldo haji malgo anajwo"),
        ("웃는 얼굴이 너무 예뻐", "unneun eolguri neomu yeppeo"),
        ("끝나지 않는 우리의 노래", "kkeunnaji anneun uriui norae"),
        ("첫눈이 내리던 밤에", "cheonnuni naerideon bame"),
        ("달빛 아래 춤을 추며", "dalbit arae chumeul chumyeo"),
        ("기억 속에 남아 있는 너", "gieok soge nama inneun neo"),
        ("굳힌 마음이 열렸어", "guchin maeumi yeollyeosseo"),
        ("별빛이 쏟아지는 밤하늘", "byeolbichi ssodajineun bamhaneul"),
        (
            "나는 여전히 너를 기다려",
            "naneun yeojeonhi neoreul gidaryeo",
        ),
        (
            "행복했던 시간들이 그리워",
            "haengbokaetdeon sigandeuri geuriwo",
        ),
        ("거짓말처럼 사라지지 마", "geojinmalcheoreom sarajiji ma"),
        ("진심이 닿기를 바래", "jinsimi dakireul barae"),
        ("손을 잡고 함께 걸어가자", "soneul japgo hamkke georeogaja"),
        ("아프지 말고 건강해야 해", "apeuji malgo geonganghaeya hae"),
        ("잊지 못할 추억을 남겨줘", "itji motal chueogeul namgyeojwo"),
        (
            "꿈속에서도 너를 찾아 헤매",
            "kkumsogeseodo neoreul chaja hemae",
        ),
        (
            "설레는 마음에 잠 못 들어",
            "seolleneun maeume jam mot deureo",
        ),
        ("햇살이 창문에 스며들어", "haetsari changmune seumyeodeureo"),
        (
            "신뢰와 믿음으로 지켜줄게",
            "silloewa mideumeuro jikyeojulge",
        ),
        ("한여름 밤의 꿈처럼", "hannyeoreum bamui kkumcheoreom"),
        ("독립된 세상으로 달려가", "dongnipdoen sesangeuro dallyeoga"),
        ("놓지 않을게 이 손을", "nochi aneulge i soneul"),
        (
            "읽고 또 읽었던 너의 편지",
            "ilgo tto ilgeotdeon neoui pyeonji",
        ),
        (
            "없는 줄 알았던 빛을 찾았어",
            "eomneun jul aratdeon bicheul chajasseo",
        ),
        (
            "같이 걸을래 이 밤이 끝나기 전에",
            "gachi georeullae i bami kkeunnagi jeone",
        ),
        (
            "고마워 정말 많이 사랑했어",
            "gomawo jeongmal mani saranghaesseo",
        ),
    ];
    assert!(cases.len() >= 30);

    let inputs: Vec<String> = cases.iter().map(|(s, _)| (*s).to_string()).collect();
    let results = read_lines(&inputs, Lang::Ko, &Cancel::new()).lines;
    assert_eq!(results.len(), cases.len());

    for ((src, want), reading) in cases.iter().zip(results) {
        let reading = reading.unwrap_or_else(|| panic!("expected reading for `{src}`"));
        assert!(
            reading.ruby.is_empty(),
            "Korean must not emit ruby: `{src}`"
        );
        assert_eq!(
            reading.text.as_deref(),
            Some(*want),
            "RR mismatch for `{src}`"
        );
        assert_valid_utf16_segments(src, &reading);
    }
}

#[test]
fn read_lines_ko_handles_mixed_english_and_non_hangul_lines() {
    let texts = vec![
        "Baby 사랑해 forever".to_string(),
        "Oh yeah, tonight!".to_string(),
        "   ".to_string(),
        "🌙 밤하늘".to_string(),
    ];
    let out = read_lines(&texts, Lang::Ko, &Cancel::new()).lines;
    assert_eq!(out.len(), 4);

    let line0 = out[0].as_ref().expect("mixed line produces reading");
    assert_eq!(line0.text.as_deref(), Some("Baby saranghae forever"));
    assert_valid_utf16_segments(&texts[0], line0);

    assert!(out[1].is_none(), "English-only line returns None");
    assert!(out[2].is_none(), "Whitespace-only line returns None");

    let line3 = out[3]
        .as_ref()
        .expect("emoji + hangul line produces reading");
    assert_eq!(line3.text.as_deref(), Some("🌙 bamhaneul"));
    assert_valid_utf16_segments(&texts[3], line3);
}

fn assert_valid_utf16_segments(src: &str, reading: &LineReadingOut) {
    let read_text = reading.text.as_deref().expect("reading text");
    let src_u16: Vec<u16> = src.encode_utf16().collect();
    let read_u16: Vec<u16> = read_text.encode_utf16().collect();

    assert!(
        !reading.segments.is_empty(),
        "expected non-empty segments for `{src}`"
    );

    let mut prev_src_end = 0u32;
    let mut prev_read_end = 0u32;
    for seg in &reading.segments {
        assert!(seg.src_start >= prev_src_end);
        assert!(seg.src_end > seg.src_start);
        assert!((seg.src_end as usize) <= src_u16.len());

        assert!(seg.read_start >= prev_read_end);
        assert!(seg.read_end > seg.read_start);
        assert!((seg.read_end as usize) <= read_u16.len());

        let src_slice = String::from_utf16(&src_u16[seg.src_start as usize..seg.src_end as usize])
            .expect("valid UTF-16 src slice");
        let read_slice =
            String::from_utf16(&read_u16[seg.read_start as usize..seg.read_end as usize])
                .expect("valid UTF-16 read slice");
        assert_eq!(
            ko::romanize(&src_slice),
            read_slice,
            "segment slice mismatch for `{src_slice}` in `{src}`"
        );

        prev_src_end = seg.src_end;
        prev_read_end = seg.read_end;
    }
}
