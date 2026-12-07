//! デモ用サーバーの実行バイナリ（Issue #590）。
//!
//! - 既定の待ち受けは loopback の固定ポート
//!   [`DEMO_SERVER_DEFAULT_BIND_ADDR`]（クライアント側の接続先と揃える）。
//! - `PELWAY_DEMO_BIND_ADDR` で待ち受けアドレスを差し替えられるが、`127.0.0.1` 以外は
//!   `pelway-http` のサーバー入口が拒否する。
//! - 保存部は起動ごとに [`DataStore::new_demo_seeded_with_basis`] を作るメモリだけの
//!   状態で、プロセスを止めると初期状態へ戻る。
//! - LLM 接続設定は [`DemoLlmConfig::from_env`]。キーが無い、または使えない形のときは
//!   台本モード（[`ScriptGateway`]）で起動し、実提供元には接続しない。
//! - 待ち受けを始めたら標準出力に 1 行だけ出す:
//!   `pelway-demo-server ready addr=127.0.0.1:<port> pid=<pid> llm=<script|live>`
//! - 標準入力が閉じたら（EOF）終わる。手で動かすときは端末で Ctrl-D、または Ctrl-C。

use std::io::{Read, Write};
use std::net::SocketAddr;
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use pelway_contract::ids::MemberId;
use pelway_contract::ledger::ApprovalLedger;
use pelway_contract::store::{DEMO_HAL_MEMBER_ID, DataStore};
use pelway_http::{
    DEMO_SERVER_DEFAULT_BIND_ADDR, SharedDataStore, SharedLedger, serve_with_store_and_runner,
};
use pelway_runner::demo::{DemoLlmConfig, ScriptGateway};
use pelway_runner::{Runner, RunnerConfig};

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
    eprintln!("pelway-demo-server: error: {message}");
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

fn main() {
    let addr = match bind_addr_from_env() {
        Ok(addr) => addr,
        Err(message) => fail(&message),
    };
    let config = match DemoLlmConfig::from_env() {
        Ok(config) => config,
        Err(message) => fail(&message),
    };
    let gateway = config.build_gateway();
    let llm_mode = if gateway.as_any().is::<ScriptGateway>() {
        "script"
    } else {
        "live"
    };
    let store: SharedDataStore = Arc::new(Mutex::new(DataStore::new_demo_seeded_with_basis(
        now_ms(),
        config.llm_basis,
    )));
    let ledger: SharedLedger = Arc::new(Mutex::new(ApprovalLedger::new()));
    let runner = Arc::new(Runner::new(
        RunnerConfig {
            bot_member_id: MemberId::from(DEMO_HAL_MEMBER_ID),
            decider: MemberId::from(DECIDER),
            llm_basis: config.llm_basis,
            llm_timeout: config.timeout,
        },
        Arc::clone(&store),
        Arc::clone(&ledger),
        gateway,
    ));
    let server = match serve_with_store_and_runner(addr, ledger, store, runner) {
        Ok(server) => server,
        Err(err) => fail(&format!("{addr} で待ち受けを始められませんでした: {err}")),
    };
    let mut out = std::io::stdout().lock();
    writeln!(
        out,
        "pelway-demo-server ready addr={} pid={} llm={llm_mode}",
        server.local_addr(),
        std::process::id()
    )
    .expect("write ready line");
    out.flush().expect("flush ready line");
    drop(out);
    // 標準入力の EOF で終わる（読んだ中身は使わない）。
    let mut stdin = std::io::stdin().lock();
    let mut buf = [0_u8; 256];
    while matches!(stdin.read(&mut buf), Ok(n) if n > 0) {}
    std::process::exit(0);
}
