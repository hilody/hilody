//! Feed one original line per stdin line; the unpacked `zh-jieba` directory is
//! the first argument, omit it for the memory baseline. Prints the ruby
//! syllables of each line, a tab, then the pinyin line. Keep song data out of
//! the repository.
use std::io::{self, BufRead, Write};
use std::path::Path;
use std::time::Instant;

use hilody_text::{read_lines, zh, Cancel, Lang};

fn main() -> Result<(), String> {
    let lines: Vec<_> = io::stdin()
        .lock()
        .lines()
        .collect::<io::Result<_>>()
        .map_err(|e| e.to_string())?;
    let start = Instant::now();
    if let Some(path) = std::env::args_os().nth(1) {
        zh::load_dictionary(Path::new(&path)).map_err(|err| format!("{err:?}"))?;
    }
    let load = start.elapsed();
    let start = Instant::now();
    let out = read_lines(&lines, Lang::Zh, &Cancel::new()).lines;
    let elapsed = start.elapsed();
    let mut stdout = io::stdout().lock();
    for reading in out {
        let reading = reading.unwrap_or_default();
        let ruby: Vec<_> = reading.ruby.iter().map(|r| r.text.as_str()).collect();
        let text = reading.text.unwrap_or_default();
        writeln!(stdout, "{}\t{text}", ruby.join(" ")).map_err(|e| e.to_string())?;
    }
    eprintln!(
        "load={load:?} lines={} run={elapsed:?} {:.0} lines/s",
        lines.len(),
        lines.len() as f64 / elapsed.as_secs_f64()
    );
    let status = std::fs::read_to_string("/proc/self/status").unwrap_or_default();
    for line in status.lines() {
        if line.starts_with("VmHWM") || line.starts_with("RssAnon") || line.starts_with("RssFile") {
            eprintln!("{line}");
        }
    }
    Ok(())
}
