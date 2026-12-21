//! Feed one original line per stdin line. Supply the unpacked IPADIC
//! directory as the first argument, or omit it for the kana-only RSS baseline.
//! Time only the batch. Pipe stdout to an external scorer, keeping song data
//! out of the repository. Measure maxRSS on the release executable itself.
use std::io::{self, BufRead, Write};
use std::path::Path;
use std::time::Instant;

use hilody_text::{ja, read_lines, Cancel, Lang};

fn main() -> Result<(), String> {
    let lines: Vec<_> = io::stdin()
        .lock()
        .lines()
        .collect::<io::Result<_>>()
        .map_err(|e| e.to_string())?;
    let start = Instant::now();
    if let Some(path) = std::env::args_os().nth(1) {
        ja::load_dictionary(Path::new(&path)).map_err(|err| format!("{err:?}"))?;
    }
    let load = start.elapsed();
    let start = Instant::now();
    let out = read_lines(&lines, Lang::Ja, &Cancel::new()).lines;
    let elapsed = start.elapsed();
    let mut stdout = io::stdout().lock();
    for (source, reading) in lines.iter().zip(out) {
        let text = reading.and_then(|r| r.text);
        writeln!(stdout, "{}", text.as_deref().unwrap_or(source)).map_err(|e| e.to_string())?;
    }
    eprintln!(
        "load={load:?} lines={} run={elapsed:?} {:.0} lines/s",
        lines.len(),
        lines.len() as f64 / elapsed.as_secs_f64()
    );
    Ok(())
}
