//! デモ用サーバーの実行バイナリ（Issue #590）。
//!
//! - 既定の待ち受けは loopback の固定ポート
//!   [`DEMO_SERVER_DEFAULT_BIND_ADDR`]（クライアント側の接続先と揃える）。
//! - `PELWAY_DEMO_BIND_ADDR` で待ち受けアドレスを差し替えられるが、`127.0.0.1` 以外は
//!   `pelway-http` のサーバー入口が拒否する。
//! - 保存部は起動ごとに [`DataStore::new_demo_seeded_with_basis`] から作る。既定では
//!   メモリだけの状態で、プロセスを止めると初期状態へ戻る。
//! - `PELWAY_DEMO_DATABASE_URL` に PostgreSQL の接続先を渡すと、チャンネル・発言・
//!   承認カード（送信の記録を含む）をそこへ保存し、次の起動で読み戻す。接続できなければ、
//!   メモリだけには切り替えず起動に失敗する。判断待ち・runner のタスク・引き継ぎの
//!   記録は保存しない（#542）。同じ接続先を使えるサーバーは 1 つだけで、2 つ目は起動に
//!   失敗する。使っている印の lock（[`ServerLock`]）を失ったサーバーは終了する（#1529）。
//! - 接続はできてもデータベースを安全に使えないときは、データベースを放し、理由の語だけを
//!   返す安全モードで動く（ADR 0024）。詳しい理由は標準エラーに出す。
//! - 承認したメールは疑似送信になる。本物の送信の設定は [`Mailer::from_vars`] で、有効に
//!   したのに足りない設定があれば起動に失敗する（#1438）。AI の下書きの宛先を設定で
//!   決めるときは [`draft_recipient_from_vars`]（#1730）。
//! - LLM 接続設定は [`DemoLlmConfig::from_env`]。キーが無い、または使えない形のときと、
//!   `PELWAY_LLM_MODE=script` のときは、台本モード（`pelway_runner::demo::ScriptGateway`）で
//!   起動し、実提供元には接続しない。どちらで動いているかは `GET /v1/server/status` でも分かる。
//! - 待ち受けを始めたら標準出力に 1 行だけ出す:
//!   `pelway-demo-server ready addr=127.0.0.1:<port> pid=<pid> llm=<script|live> store=<memory|postgres> mail=<simulated|loopback|live>`
//!   安全モードでは `pelway-demo-server safe-mode addr=127.0.0.1:<port> pid=<pid> reason=<理由の語>`
//! - 標準入力が閉じたら（EOF）終わる。手で動かすときは端末で Ctrl-D、または Ctrl-C。

use std::io::{Read, Write};
use std::net::SocketAddr;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use pelway_contract::ids::MemberId;
use pelway_contract::ledger::ApprovalLedger;
use pelway_contract::server_status::SafeModeReason;
use pelway_contract::store::{DEMO_HAL_MEMBER_ID, DataStore};
use pelway_db::chat::{ChatDb, OpenError};
use pelway_db::server_lock::ServerLock;
use pelway_http::mail::{DATABASE_URL_ENV, Mailer, draft_recipient_from_vars};
use pelway_http::trace::init_local_tracing;
use pelway_http::{
    DEMO_SERVER_DEFAULT_BIND_ADDR, SharedDataStore, SharedLedger, serve_safe_mode,
    serve_with_mailer,
};
use pelway_runner::demo::DemoLlmConfig;
use pelway_runner::{Runner, RunnerConfig, SIMULATED_ACCOUNT};

/// デモ seed で判断待ちの決定者になる人（山本）。
const DECIDER: &str = "m-yamamoto";
/// 待ち受けアドレスを差し替える環境変数。
const BIND_ADDR_ENV: &str = "PELWAY_DEMO_BIND_ADDR";

fn now_ms() -> u64 {
    let ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis());
    u64::try_from(ms).unwrap_or(u64::MAX)
}

fn fail(message: &str) -> ! {
    // eprintln! は、標準エラーの読み手がいないと panic し、終了まで進まない。
    let _ = writeln!(std::io::stderr(), "pelway-demo-server: error: {message}");
    std::process::exit(2);
}

/// 待ち受けアドレスを環境変数から読む。未設定なら固定の既定値。
fn bind_addr_from_env() -> Result<SocketAddr, String> {
    let text = match std::env::var(BIND_ADDR_ENV) {
        Ok(value) => value,
        Err(std::env::VarError::NotPresent) => DEMO_SERVER_DEFAULT_BIND_ADDR.to_owned(),
        Err(std::env::VarError::NotUnicode(_)) => {
            return Err(format!("{BIND_ADDR_ENV} は UTF-8 で指定してください"));
        }
    };
    if text.trim().is_empty() {
        return Err(format!("{BIND_ADDR_ENV} が空です"));
    }
    text.parse()
        .map_err(|_| format!("{BIND_ADDR_ENV} は host:port 形式で指定してください: {text}"))
}

/// 保存先を使えないときの振る舞い。
enum StartError {
    /// 理由を出して終わる。
    Exit(String),
    /// 安全モードで動く。2 つ目は標準エラーにだけ出す詳しい理由。
    SafeMode(SafeModeReason, String),
}

/// 環境変数に接続先があれば、保存部と台帳にデータベースを付ける。付けたかどうかを返す。
/// 接続先にはパスワードが入りうるので、エラーに値を出さない。
fn attach_database_from_env(
    store: &mut DataStore,
    ledger: &mut ApprovalLedger,
) -> Result<bool, StartError> {
    let url = match std::env::var(DATABASE_URL_ENV) {
        Ok(value) => value,
        Err(std::env::VarError::NotPresent) => return Ok(false),
        Err(std::env::VarError::NotUnicode(_)) => {
            return Err(StartError::Exit(format!(
                "{DATABASE_URL_ENV} は UTF-8 で指定してください"
            )));
        }
    };
    if url.trim().is_empty() {
        return Err(StartError::Exit(format!("{DATABASE_URL_ENV} が空です")));
    }
    let unusable = |err| format!("{DATABASE_URL_ENV} の接続先を使えません: {err}");
    // マイグレーションと読み込みより先に取る。
    let lock = ServerLock::acquire(&url)
        .map_err(|err| StartError::Exit(unusable(err)))?
        .ok_or_else(|| {
            StartError::Exit(format!(
                "{DATABASE_URL_ENV} の接続先は、別のサーバーが使っています。先に止めてください"
            ))
        })?;
    let release = Arc::new(AtomicBool::new(false));
    let watcher = std::thread::spawn({
        let release = Arc::clone(&release);
        move || {
            if let Some(err) = lock.wait_until_lost(&release) {
                fail(&format!(
                    "データベースとの接続が切れたので終了します。起動し直してください: {err}"
                ));
            }
        }
    });
    let attached = ChatDb::connect(&url)
        .map_err(|err| match err {
            OpenError::Unavailable(err) => StartError::Exit(unusable(err)),
            OpenError::Unsafe(reason, err) => StartError::SafeMode(reason, unusable(err)),
        })
        .and_then(|db| {
            let load_failed = |err| StartError::SafeMode(SafeModeReason::LoadFailed, unusable(err));
            store
                .attach_persistence(Box::new(db.clone()))
                .map_err(load_failed)?;
            let workspaces: Vec<_> = store
                .workspaces()
                .iter()
                .map(|w| w.workspace_id.clone())
                .collect();
            ledger
                .attach_persistence(Box::new(db), &workspaces)
                .map_err(load_failed)
        });
    if matches!(attached, Err(StartError::SafeMode(..))) {
        release.store(true, Ordering::Relaxed);
        let _ = watcher.join();
    }
    attached.map(|()| true)
}

/// 待ち受けを知らせる 1 行を出し、標準入力の EOF で終わる（読んだ中身は使わない）。
fn announce_and_wait(line: &str) -> ! {
    let mut out = std::io::stdout().lock();
    writeln!(out, "{line}").expect("write ready line");
    out.flush().expect("flush ready line");
    drop(out);
    let mut stdin = std::io::stdin().lock();
    let mut buf = [0_u8; 256];
    while matches!(stdin.read(&mut buf), Ok(n) if n > 0) {}
    std::process::exit(0);
}

fn run_safe_mode(addr: SocketAddr, reason: SafeModeReason, detail: &str) -> ! {
    let _ = writeln!(
        std::io::stderr(),
        "pelway-demo-server: 安全モードで動きます。直してから起動し直してください: {detail}"
    );
    match serve_safe_mode(addr, reason) {
        Ok(server) => announce_and_wait(&format!(
            "pelway-demo-server safe-mode addr={} pid={} reason={}",
            server.local_addr(),
            std::process::id(),
            reason.as_str()
        )),
        Err(err) => fail(&format!("{addr} で待ち受けを始められませんでした: {err}")),
    }
}

fn main() {
    let addr = match bind_addr_from_env() {
        Ok(addr) => addr,
        Err(message) => fail(&message),
    };
    let config = match DemoLlmConfig::from_env() {
        Ok(config) => config,
        Err(message) => fail(&message),
    };
    let mailer = match Mailer::from_vars(|name| std::env::var_os(name)) {
        Ok(mailer) => mailer,
        Err(message) => fail(&message),
    };
    let draft_recipient =
        match draft_recipient_from_vars(mailer.as_ref(), |name| std::env::var_os(name)) {
            Ok(to) => to,
            Err(message) => fail(&message),
        };
    let mail_mode = mailer.as_ref().map_or("simulated", Mailer::mode);
    let account = mailer
        .as_ref()
        .map_or(SIMULATED_ACCOUNT, Mailer::from_address)
        .to_owned();
    let gateway = config.build_gateway();
    let mut store = DataStore::new_demo_seeded_with_basis(now_ms(), config.llm_basis);
    let mut ledger = ApprovalLedger::new();
    let store_mode = match attach_database_from_env(&mut store, &mut ledger) {
        Ok(true) => {
            // 保存の失敗は HTTP では 500 としか返らないので、理由を stderr に出す。
            let _ = init_local_tracing();
            "postgres"
        }
        Ok(false) => "memory",
        Err(StartError::Exit(message)) => fail(&message),
        Err(StartError::SafeMode(reason, detail)) => {
            // 読み込みの途中で失敗したときは、保存部がデータベースへの接続を持っている。
            drop((store, ledger));
            run_safe_mode(addr, reason, &detail)
        }
    };
    let store: SharedDataStore = Arc::new(Mutex::new(store));
    let ledger: SharedLedger = Arc::new(Mutex::new(ledger));
    let runner = Arc::new(Runner::new(
        RunnerConfig {
            bot_member_id: MemberId::from(DEMO_HAL_MEMBER_ID),
            decider: MemberId::from(DECIDER),
            llm_basis: config.llm_basis,
            llm_timeout: config.timeout,
            account,
            draft_recipient,
        },
        Arc::clone(&store),
        Arc::clone(&ledger),
        gateway,
    ));
    let llm_mode = runner.llm_mode().as_str();
    let server = match serve_with_mailer(addr, ledger, store, Some(runner), mailer) {
        Ok(server) => server,
        Err(err) => fail(&format!("{addr} で待ち受けを始められませんでした: {err}")),
    };
    announce_and_wait(&format!(
        "pelway-demo-server ready addr={} pid={} llm={llm_mode} store={store_mode} mail={mail_mode}",
        server.local_addr(),
        std::process::id()
    ))
}
