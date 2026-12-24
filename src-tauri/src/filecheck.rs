//! ファイルカードの存在確認の順番待ち。調べる処理は 1 本のスレッドだけで動かし、
//! 同じカードを短いあいだに何度も調べない（検索で 1 文字打つたびに共有フォルダへ問い合わせないように）
use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::Mutex;
use std::time::{Duration, Instant};

/// 調べた結果を使い回す時間
const TTL: Duration = Duration::from_secs(30);

#[derive(Default)]
struct Inner {
    /// 最後に調べ終わった時刻
    checked: HashMap<i64, Instant>,
    queue: VecDeque<i64>,
    /// 順番待ちか、いま調べているカード
    pending: HashSet<i64>,
    running: bool,
}

#[derive(Default)]
pub struct FileChecks(Mutex<Inner>);

impl FileChecks {
    /// 調べるカードを追加する。true なら、呼び出し側が調べるスレッドを始める
    pub fn request(&self, ids: Vec<i64>) -> bool {
        let mut s = self.0.lock().unwrap();
        s.checked.retain(|_, at| at.elapsed() < TTL);
        // いま見えているカードを、前から待っているものより先に調べる
        for id in ids.into_iter().rev() {
            if s.checked.contains_key(&id) {
                continue;
            }
            if s.pending.insert(id) {
                s.queue.push_front(id);
            } else if let Some(i) = s.queue.iter().position(|x| *x == id) {
                s.queue.remove(i);
                s.queue.push_front(id);
            }
        }
        if s.running || s.queue.is_empty() {
            return false;
        }
        s.running = true;
        true
    }

    /// 次に調べるカード。None ならスレッドを終える
    pub fn next(&self) -> Option<i64> {
        let mut s = self.0.lock().unwrap();
        let id = s.queue.pop_front();
        s.running = id.is_some();
        id
    }

    pub fn done(&self, id: i64) {
        let mut s = self.0.lock().unwrap();
        s.pending.remove(&id);
        s.checked.insert(id, Instant::now());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn checks_once_and_newest_first() {
        let c = FileChecks::default();
        assert!(c.request(vec![1, 2]));
        assert_eq!(c.next(), Some(1));
        // 動いているあいだは 2 本目を始めない。調べている最中の 1 は重ねない
        assert!(!c.request(vec![1, 3, 2]));
        c.done(1);
        assert_eq!(c.next(), Some(3));
        c.done(3);
        assert_eq!(c.next(), Some(2));
        c.done(2);
        assert_eq!(c.next(), None);
        // 調べたばかりのものは調べ直さない。新しいものが来たらまた始める
        assert!(!c.request(vec![1, 2, 3]));
        assert!(c.request(vec![4]));
    }
}
