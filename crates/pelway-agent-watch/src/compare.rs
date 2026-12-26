//! 定期取得が見つけた変化と、T3 の OTel の合図を突き合わせる。
//! 時刻はすべて UNIX ミリ秒で、呼び出し側が渡す。

use std::collections::{BTreeMap, VecDeque};

use crate::parse::parse_utc_epoch_ms;
use crate::signal::Signal;

/// 変化を見つけてから、遅れて届く合図を待つ時間。T3 は合図をまとめて送るため。
const GRACE_MS: i64 = 30_000;
/// 正しい要求がこれだけ届かなければ、合図が途切れたとみなす。
const SILENT_MS: i64 = 90_000;
/// 起動と受信の再開の後、比較から除く時間。
const WARMUP_MS: i64 = 5 * 60_000;
/// 合図の終了時刻が `updatedAt` よりこれだけ早くても、その更新の合図とみなす。
const UPDATED_SLACK_MS: i64 = 2_000;
/// 拒否した件数を出す間隔。T3 が誤った形で送り続けても、ログを埋めないため。
const REJECT_LOG_MS: i64 = 10 * 60_000;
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
    /// まだ出していない、拒否した要求の件数（HTTP ステータスごと）。
    rejected: BTreeMap<u16, u64>,
    reject_logged_ms: Option<i64>,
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
            rejected: BTreeMap::new(),
            reject_logged_ms: None,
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
        self.resolve();
        self.prune(now_ms);
    }

    /// 要求を拒否した。受信できている印には数えない。
    pub fn on_rejected(&mut self, status: u16) {
        *self.rejected.entry(status).or_default() += 1;
    }

    /// 定期取得がスレッドの変化を見つけた。`stalled` は更新が無いことの判定なので比べない。
    pub fn on_change(&mut self, thread_id: &str, event: &str, updated_at: &str, now_ms: i64) {
        if !matches!(event, "finished" | "failed" | "cancelled" | "waiting") {
            return;
        }
        self.check_silence(now_ms);
        let since_ms = parse_utc_epoch_ms(updated_at).map(|ms| ms - UPDATED_SLACK_MS);
        match (self.excluded(since_ms, now_ms), since_ms) {
            (None, Some(since_ms)) => {
                self.pending.push(Pending {
                    thread_id: thread_id.to_string(),
                    event: event.to_string(),
                    since_ms,
                    detected_ms: now_ms,
                });
                self.resolve();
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
        self.resolve();
        self.prune(now_ms);
        self.log_rejected(now_ms);
        std::mem::take(&mut self.lines)
    }

    fn log_rejected(&mut self, now_ms: i64) {
        let waiting = self
            .reject_logged_ms
            .is_some_and(|at| now_ms - at < REJECT_LOG_MS);
        if waiting || self.rejected.is_empty() {
            return;
        }
        self.reject_logged_ms = Some(now_ms);
        self.lines.extend(
            std::mem::take(&mut self.rejected)
                .into_iter()
                .map(|(status, count)| format!("SIGNAL rejected status={status} count={count}")),
        );
    }

    /// 比較から除く理由。合図の有無を確かめられない変化を、漏れと数えないため。
    fn excluded(&self, since_ms: Option<i64>, now_ms: i64) -> Option<&'static str> {
        // 直後に見つけた変化のほか、受信が始まる前に起きた変化も確かめられない
        let too_early =
            |from_ms: i64| now_ms - from_ms <= WARMUP_MS || since_ms.is_some_and(|s| s < from_ms);
        if self.silent_logged {
            Some("silent")
        } else if too_early(self.started_ms) {
            Some("startup")
        } else if self.resumed_ms.is_some_and(too_early) {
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
            // 途切れ始めてから途切れと決まるまでの変化は、合図が届かなかっただけかもしれない
            self.lines.extend(self.pending.drain(..).map(|p| {
                format!(
                    "SIGNAL compare thread={} event={} excluded=silent",
                    p.thread_id, p.event
                )
            }));
        }
    }

    /// 待っている変化のうち、合図があったものと、無かったと言えるものを行にする。
    /// 待つ時間の後に正しい要求が届くまでは、受信の途切れと区別できないので決めない。
    fn resolve(&mut self) {
        let Self {
            pending,
            signals,
            lines,
            last_request_ms,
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
                let ended = (r.signal.ended_ms - p.since_ms - UPDATED_SLACK_MS) as f64 / 1000.0;
                lines.push(format!(
                    "{head} matched=true lead_secs={lead:.1} ended_secs={ended:.1}"
                ));
                false
            } else if *last_request_ms > p.detected_ms + GRACE_MS {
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
            ["SIGNAL compare thread=a event=finished matched=true lead_secs=12.5 ended_secs=0.0"]
        );
        assert!(c.tick(T + 60_000).is_empty());
    }
    #[test]
    fn rejected_requests_are_totalled_at_intervals() {
        let mut c = warm();
        c.on_rejected(415);
        c.on_rejected(400);
        c.on_rejected(415);
        assert_eq!(
            c.tick(T),
            [
                "SIGNAL rejected status=400 count=1",
                "SIGNAL rejected status=415 count=2"
            ]
        );
        // 続けて届いても、間隔が明けるまではためて 1 行にする
        c.on_rejected(415);
        c.on_request(vec![], T + 60_000);
        assert!(c.tick(T + 60_000).is_empty());
        c.on_rejected(415);
        c.on_request(vec![], T + 120_000);
        for s in (180..600).step_by(60) {
            c.on_request(vec![], T + s * 1000);
        }
        assert!(c.tick(T + 599_999).is_empty());
        assert_eq!(c.tick(T + 600_000), ["SIGNAL rejected status=415 count=2"]);
        c.on_request(vec![], T + 620_000);
        assert!(c.tick(T + 620_000).is_empty());
    }
    #[test]
    fn mid_run_signal_does_not_match() {
        // `updatedAt` は T + 900。2 秒前ちょうどまでを、その更新の合図とみなす
        for (ended_ms, matched) in [
            (T - 1_101, "matched=false"),
            (T - 1_100, "matched=true lead_secs=9.0 ended_secs=-2.0"),
        ] {
            let mut c = warm();
            c.on_request(vec![sig("a", ended_ms), sig("b", T + 900)], T + 1_000);
            c.on_change("a", "finished", UPDATED, T + 10_000);
            if matched == "matched=false" {
                assert!(c.tick(T + 39_999).is_empty());
            }
            c.on_request(vec![], T + 40_001);
            let lines = c.tick(T + 40_001);
            assert_eq!(lines.len(), 1);
            assert!(lines[0].contains(matched), "{lines:?}");
        }
    }
    #[test]
    fn change_just_before_silence_is_excluded() {
        let silent = "SIGNAL compare thread=a event=finished excluded=silent";
        // 途切れたまま: 待つ時間を過ぎても、途切れと決まるまでは漏れと数えない
        let mut c = warm();
        c.on_change("a", "finished", UPDATED, T + 20_000);
        assert!(c.tick(T + 51_000).is_empty());
        assert_eq!(c.tick(T + 90_000), ["SIGNAL silent", silent]);
        // `tick` の間に途切れて戻った
        let mut c = warm();
        c.on_change("a", "finished", UPDATED, T + 40_000);
        c.on_request(vec![], T + 95_000);
        assert_eq!(
            c.tick(T + 96_000),
            ["SIGNAL silent", silent, "SIGNAL active silent_secs=95"]
        );
        // 途切れと決まる前に戻れば、漏れと数える
        let mut c = warm();
        c.on_change("a", "finished", UPDATED, T + 20_000);
        c.on_request(vec![], T + 80_000);
        assert_eq!(
            c.tick(T + 80_000),
            ["SIGNAL compare thread=a event=finished matched=false"]
        );
    }
    #[test]
    fn change_from_before_reception_is_excluded() {
        // 起動や再開から 5 分を過ぎて見つけても、変化が受信の始まる前なら確かめられない
        let steady = |c: &mut Comparator, from: i64| {
            for s in (0..=420).step_by(60) {
                c.on_request(vec![], from + s * 1000);
            }
        };
        let mut c = Comparator::new(T + 10_000);
        steady(&mut c, T + 10_000);
        c.on_change("a", "finished", UPDATED, T + 430_000);
        assert_eq!(
            c.tick(T + 430_000),
            ["SIGNAL compare thread=a event=finished excluded=startup"]
        );
        let mut c = warm();
        steady(&mut c, T + 100_000);
        c.on_change("a", "finished", UPDATED, T + 520_000);
        assert_eq!(
            c.tick(T + 520_000).last().unwrap(),
            "SIGNAL compare thread=a event=finished excluded=resumed"
        );
    }
    #[test]
    fn late_signal_matches_with_negative_lead() {
        let mut c = warm();
        c.on_change("a", "waiting", UPDATED, T + 2_000);
        c.on_request(vec![sig("a", T + 900)], T + 9_000);
        assert_eq!(
            c.tick(T + 50_000),
            ["SIGNAL compare thread=a event=waiting matched=true lead_secs=-7.0 ended_secs=0.0"]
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
