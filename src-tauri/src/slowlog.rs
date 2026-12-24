//! 遅かった処理の所要時間だけを slow.log（データフォルダ）に残す。
//! 検索した言葉・ファイル名・コピーした中身は書かない
use std::io::Write;
use std::path::Path;
use std::time::Duration;

const SLOW: Duration = Duration::from_millis(200);
/// これを超えたら最初から書き直す
const MAX_BYTES: u64 = 256 * 1024;

pub fn record(dir: &Path, took: Duration, line: impl FnOnce() -> String) {
    if took < SLOW {
        return;
    }
    let path = dir.join("slow.log");
    let restart = std::fs::metadata(&path).is_ok_and(|m| m.len() > MAX_BYTES);
    let file = std::fs::OpenOptions::new()
        .create(true)
        .write(true)
        .append(!restart)
        .truncate(restart)
        .open(path);
    if let Ok(mut f) = file {
        let _ = writeln!(f, "{} {}", chrono::Local::now().format("%Y-%m-%d %H:%M:%S"), line());
    }
}
