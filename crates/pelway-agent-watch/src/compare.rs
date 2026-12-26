//! 定期取得が見つけた変化と、T3 の OTel の合図を突き合わせる。
//! 時刻はすべて UNIX ミリ秒で、呼び出し側が渡す。

use std::collections::VecDeque;

use crate::parse::parse_utc_epoch;
use crate::signal::Signal;

/// 変化を見つけてから、遅れて届く合図を待つ時間。T3 は合図をまとめて送るため。
const GRACE_MS: i64 = 30_000;
/// 正しい要求がこれだけ届かなければ、合図が途切れたとみなす。
const SILENT_MS: i64 = 90_000;
/// 起動と受信の再開の後、比較から除く時間。
const WARMUP_MS: i64 = 5 * 60_000;
/// 合図の終了時刻が `updatedAt` よりこれだけ早くても、その更新の合図とみなす。
const UPDATED_SLACK_SECS: i64 = 2;
const KEEP_MS: i64 = 15 * 60_000;
const KEEP_MAX: usize = 20_000;

struct Received {
    signal: Signal,
    at_ms: i64,
}

/// 対応する合図を待っている変化。
struct Pending {
    thread_id: String,
    event: String,
    /// 対応する合図の終了時刻の下限。
    since_ms: i64,
    detected_ms: i64,
}

pub struct Comparator {
    started_ms: i64,
    /// 最後の正しい要求の時刻。まだ無ければ起動の時刻。
    last_request_ms: i64,
    resumed_ms: Option<i64>,
    silent_logged: bool,
    /// 受信順。
    signals: VecDeque<Received>,
    /// 捨てた合図の終了時刻の最大値。
    dropped_ended_ms: Option<i64>,
    pending: Vec<Pending>,
    lines: Vec<String>,
}

impl Comparator {
    pub fn new(started_ms: i64) -> Self {
        Self {
            started_ms,
            last_request_ms: started_ms,
            resumed_ms: None,
            silent_logged: false,
            signals: VecDeque::new(),
            dropped_ended_ms: None,
            pending: Vec::new(),
            lines: Vec::new(),
        }
    }

    /// 正しい要求を受け取った。合図が空でも、受信できている印として呼ぶ。
    pub fn on_request(&mut self, signals: Vec<Signal>, now_ms: i64) {
        self.check_silence(now_ms);
        if self.silent_logged {
            self.lines.push(format!(
                "SIGNAL active silent_secs={}",
                (now_ms - self.last_request_ms) / 1000
            ));
            self.silent_logged = false;
            self.resumed_ms = Some(now_ms);
        }
        self.last_request_ms = now_ms;
        self.signals
            .extend(signals.into_iter().map(|signal| Received {
                signal,
                at_ms: now_ms,
            }));
        // 古い合図を捨てる前に突き合わせる
        self.resolve(now_ms);
        self.prune(now_ms);
    }

    /// 定期取得がスレッドの変化を見つけた。`stalled` は更新が無いことの判定なので比べない。
    pub fn on_change(&mut self, thread_id: &str, event: &str, updated_at: &str, now_ms: i64) {
        if !matches!(event, "finished" | "failed" | "cancelled" | "waiting") {
            return;
        }
        self.check_silence(now_ms);
        let since_ms = parse_utc_epoch(updated_at).map(|s| (s - UPDATED_SLACK_SECS) * 1000);
        match (self.excluded(since_ms, now_ms), since_ms) {
            (None, Some(since_ms)) => {
                self.pending.push(Pending {
                    thread_id: thread_id.to_string(),
                    event: event.to_string(),
                    since_ms,
                    detected_ms: now_ms,
                });
                self.resolve(now_ms);
            }
            (reason, _) => self.lines.push(format!(
                "SIGNAL compare thread={thread_id} event={event} excluded={}",
                reason.unwrap_or("updated-at")
            )),
        }
    }

    /// 時間の経過を反映し、出すべきログの行を起きた順に返す。
    pub fn tick(&mut self, now_ms: i64) -> Vec<String> {
        self.check_silence(now_ms);
        self.resolve(now_ms);
        self.prune(now_ms);
        std::mem::take(&mut self.lines)
    }

    /// 比較から除く理由。合図の有無を確かめられない変化を、漏れと数えないため。
    fn excluded(&self, since_ms: Option<i64>, now_ms: i64) -> Option<&'static str> {
        if self.silent_logged {
            Some("silent")
        } else if now_ms - self.started_ms <= WARMUP_MS {
            Some("startup")
        } else if self.resumed_ms.is_some_and(|t| now_ms - t <= WARMUP_MS) {
            Some("resumed")
        } else if since_ms.is_none() {
            Some("updated-at")
        } else if self.dropped_ended_ms >= since_ms {
            Some("window")
        } else {
            None
        }
    }

    fn check_silence(&mut self, now_ms: i64) {
        if !self.silent_logged && now_ms - self.last_request_ms >= SILENT_MS {
            self.silent_logged = true;
            self.lines.push("SIGNAL silent".to_string());
        }
    }

    /// 待っている変化のうち、合図があったものと、待つ時間を過ぎたものを行にする。
    fn resolve(&mut self, now_ms: i64) {
        let Self {
            pending,
            signals,
            lines,
            ..
        } = self;
        pending.retain(|p| {
            let matched = signals.iter().find(|r| {
                r.signal.thread_id == p.thread_id
                    && r.signal.ended_ms >= p.since_ms
                    && r.at_ms <= p.detected_ms + GRACE_MS
            });
            let head = format!("SIGNAL compare thread={} event={}", p.thread_id, p.event);
            if let Some(r) = matched {
                // 表示のための変換で、差は小さい
                let lead = (p.detected_ms - r.at_ms) as f64 / 1000.0;
                lines.push(format!("{head} matched=true lead_secs={lead:.1}"));
                false
            } else if now_ms > p.detected_ms + GRACE_MS {
                lines.push(format!("{head} matched=false"));
                false
            } else {
                true
            }
        });
    }

    fn prune(&mut self, now_ms: i64) {
        while self.signals.len() > KEEP_MAX
            || self
                .signals
                .front()
                .is_some_and(|r| now_ms - r.at_ms > KEEP_MS)
        {
            if let Some(r) = self.signals.pop_front() {
                self.dropped_ended_ms = self.dropped_ended_ms.max(Some(r.signal.ended_ms));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::signal::Signal;

    const T: i64 = 1_798_266_600_000; // = 2026-12-26T06:30:00Z
    const UPDATED: &str = "2026-12-26T06:30:00.900Z";
    fn sig(id: &str, ended_ms: i64) -> Signal {
        Signal {
            thread_id: id.into(),
            ended_ms,
        }
    }
    /// 起動から 10 分たち、直前まで要求が届いている状態
    fn warm() -> Comparator {
        let mut c = Comparator::new(T - 600_000);
        for s in (0..=600).step_by(60) {
            c.on_request(vec![], T - 600_000 + s * 1000);
        }
        assert!(c.tick(T).is_empty());
        c
    }

    #[test]
    fn completion_signal_matches() {
        let mut c = warm();
        c.on_request(vec![sig("a", T + 900)], T + 5_000);
        c.on_change("a", "finished", UPDATED, T + 17_500);
        assert_eq!(
            c.tick(T + 17_500),
            ["SIGNAL compare thread=a event=finished matched=true lead_secs=12.5"]
        );
        assert!(c.tick(T + 60_000).is_empty());
    }
    #[test]
    fn mid_run_signal_does_not_match() {
        let mut c = warm();
        c.on_request(vec![sig("a", T - 2_001), sig("b", T + 900)], T + 1_000);
        c.on_change("a", "finished", UPDATED, T + 10_000);
        assert!(c.tick(T + 39_999).is_empty());
        assert_eq!(
            c.tick(T + 40_001),
            ["SIGNAL compare thread=a event=finished matched=false"]
        );
    }
    #[test]
    fn late_signal_matches_with_negative_lead() {
        let mut c = warm();
        c.on_change("a", "waiting", UPDATED, T + 2_000);
        c.on_request(vec![sig("a", T + 900)], T + 9_000);
        assert_eq!(
            c.tick(T + 50_000),
            ["SIGNAL compare thread=a event=waiting matched=true lead_secs=-7.0"]
        );
    }
    #[test]
    fn signal_after_grace_does_not_match() {
        let mut c = warm();
        c.on_change("a", "failed", UPDATED, T + 2_000);
        c.on_request(vec![sig("a", T + 900)], T + 32_001);
        assert_eq!(
            c.tick(T + 33_000),
            ["SIGNAL compare thread=a event=failed matched=false"]
        );
    }
    #[test]
    fn stalled_is_not_compared() {
        let mut c = warm();
        c.on_change("a", "stalled", UPDATED, T);
        assert!(c.tick(T + 40_000).is_empty());
    }
    #[test]
    fn startup_silent_and_resumed_are_excluded() {
        let mut c = Comparator::new(T);
        c.on_request(vec![], T + 1_000);
        c.on_change("a", "finished", UPDATED, T + 2_000);
        assert_eq!(
            c.tick(T + 2_000),
            ["SIGNAL compare thread=a event=finished excluded=startup"]
        );

        let mut c = warm();
        c.on_change("a", "finished", UPDATED, T + 90_000);
        assert_eq!(
            c.tick(T + 90_000),
            [
                "SIGNAL silent",
                "SIGNAL compare thread=a event=finished excluded=silent"
            ]
        );
        c.on_request(vec![], T + 120_000);
        c.on_change("b", "finished", UPDATED, T + 121_000);
        assert_eq!(
            c.tick(T + 121_000),
            [
                "SIGNAL active silent_secs=120",
                "SIGNAL compare thread=b event=finished excluded=resumed"
            ]
        );
    }
    #[test]
    fn gap_between_ticks_is_still_reported() {
        let mut c = warm();
        c.on_request(vec![], T + 95_000);
        assert_eq!(
            c.tick(T + 96_000),
            ["SIGNAL silent", "SIGNAL active silent_secs=95"]
        );
    }
    #[test]
    fn unreadable_updated_at_and_dropped_window_are_excluded() {
        let mut c = warm();
        c.on_change("a", "finished", "", T);
        assert_eq!(
            c.tick(T),
            ["SIGNAL compare thread=a event=finished excluded=updated-at"]
        );
        let mut c = warm();
        c.on_request((0..20_001).map(|_| sig("x", T + 900)).collect(), T + 1_000);
        c.on_change("a", "finished", UPDATED, T + 2_000);
        assert_eq!(
            c.tick(T + 2_000),
            ["SIGNAL compare thread=a event=finished excluded=window"]
        );
    }
}
