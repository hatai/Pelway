//! T3 の OTel の記録を受け取る HTTP の受信口（OTLP/HTTP の JSON、traces だけ）。
//! 自分の PC の中からの要求だけを受ける。本文と属性には作業場所などが含まれるので、
//! 合図のほかは保存せず、ログにも出さない。

use std::net::{Ipv4Addr, SocketAddr, TcpListener};
use std::sync::{Arc, Mutex, PoisonError};

use axum::Router;
use axum::body::Bytes;
use axum::extract::{DefaultBodyLimit, Request, State};
use axum::http::{HeaderMap, StatusCode, header::CONTENT_TYPE};
use axum::middleware::{Next, from_fn_with_state};
use axum::response::Response;
use axum::routing::post;
use pelway_agent_watch::compare::Comparator;
use pelway_agent_watch::signal::extract_signals;

use crate::io::now_ms;

const MAX_BODY_BYTES: usize = 16 * 1024 * 1024;

type Shared = Arc<Mutex<Comparator>>;

/// 受信口を開き、専用のスレッドで受け始める。`port` が 0 なら空いているポートを使う。
pub fn start(port: u16, comparator: Shared) -> Result<SocketAddr, String> {
    let listener =
        TcpListener::bind((Ipv4Addr::LOCALHOST, port)).map_err(|e| e.kind().to_string())?;
    listener.set_nonblocking(true).map_err(|e| e.to_string())?;
    let addr = listener.local_addr().map_err(|e| e.to_string())?;
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|e| e.to_string())?;
    let app = Router::new()
        .route("/v1/traces", post(receive))
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES))
        .layer(from_fn_with_state(comparator.clone(), count_rejected))
        .with_state(comparator);
    std::thread::Builder::new()
        .name("otlp".to_string())
        .spawn(move || {
            let served = runtime.block_on(async {
                axum::serve(tokio::net::TcpListener::from_std(listener)?, app).await
            });
            if let Err(e) = served {
                eprintln!("agent-watch: SIGNAL receiver stopped: {}", e.kind());
            }
        })
        .map_err(|e| e.to_string())?;
    Ok(addr)
}

/// 拒否した要求を数える。本文の大きさや宛先の誤りは `receive` に届かないので、外側で見る。
async fn count_rejected(
    State(comparator): State<Shared>,
    request: Request,
    next: Next,
) -> Response {
    let response = next.run(request).await;
    if !response.status().is_success() {
        comparator
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .on_rejected(response.status().as_u16());
    }
    response
}

async fn receive(State(comparator): State<Shared>, headers: HeaderMap, body: Bytes) -> StatusCode {
    if !is_json(&headers) {
        return StatusCode::UNSUPPORTED_MEDIA_TYPE;
    }
    let Ok(signals) = extract_signals(&body) else {
        return StatusCode::BAD_REQUEST;
    };
    comparator
        .lock()
        .unwrap_or_else(PoisonError::into_inner)
        .on_request(signals, now_ms());
    StatusCode::OK
}

fn is_json(headers: &HeaderMap) -> bool {
    headers
        .get(CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.split(';').next())
        .is_some_and(|v| v.trim().eq_ignore_ascii_case("application/json"))
}

#[cfg(test)]
mod tests {
    use std::io::{Read, Write};

    use super::*;

    fn post(addr: SocketAddr, body: &str) -> String {
        post_as(addr, "/v1/traces", "application/json", body)
    }

    fn post_as(addr: SocketAddr, path: &str, content_type: &str, body: &str) -> String {
        let mut s = std::net::TcpStream::connect(addr).unwrap();
        write!(
            s,
            "POST {path} HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\nContent-Type: {content_type}\r\nContent-Length: {}\r\n\r\n{body}",
            body.len()
        )
        .unwrap();
        let mut text = String::new();
        s.read_to_string(&mut text).unwrap();
        text.lines().next().unwrap_or_default().to_string()
    }

    #[test]
    fn rejected_requests_do_not_count_as_received() {
        // 60 秒前に起動して、まだ正しい要求が届いていない見張り
        let before = now_ms();
        let start_with = |body: &str, status: &str| {
            let comparator = Arc::new(Mutex::new(Comparator::new(before - 60_000)));
            let addr = start(0, comparator.clone()).unwrap();
            assert!(post(addr, body).contains(status));
            comparator.lock().unwrap().tick(before + 80_000)
        };
        assert_eq!(
            start_with("not json", "400"),
            ["SIGNAL silent", "SIGNAL rejected status=400 count=1"]
        );
        assert!(start_with("{}", "200").is_empty());
    }

    #[test]
    fn every_rejection_is_counted_by_status() {
        let now = now_ms();
        let comparator = Arc::new(Mutex::new(Comparator::new(now)));
        let addr = start(0, comparator.clone()).unwrap();
        for (path, content_type, status) in [
            ("/v1/traces", "application/x-protobuf", "415"),
            ("/v1/logs", "application/json", "404"),
            ("/v1/traces", "application/json", "200"),
        ] {
            assert!(post_as(addr, path, content_type, "{}").contains(status));
        }
        assert_eq!(
            comparator.lock().unwrap().tick(now),
            [
                "SIGNAL rejected status=404 count=1",
                "SIGNAL rejected status=415 count=1"
            ]
        );
    }

    #[test]
    fn received_signal_reaches_the_comparison() {
        let now = now_ms();
        let mut comparator = Comparator::new(now - 400_000);
        for ago in (0..=400).rev().step_by(50) {
            comparator.on_request(Vec::new(), now - ago * 1000);
        }
        let comparator = Arc::new(Mutex::new(comparator));
        let addr = start(0, comparator.clone()).unwrap();
        let body = format!(
            r#"{{"resourceSpans":[{{"scopeSpans":[{{"spans":[{{"name":"orchestrationV2.EventSink.write",
            "endTimeUnixNano":"{}000000","attributes":[{{"key":"orchestration_v2.thread_id",
            "value":{{"stringValue":"a"}}}}]}}]}}]}}]}}"#,
            now
        );
        assert!(post(addr, &body).contains("200"));
        let mut comparator = comparator.lock().unwrap();
        let updated_at = pelway_agent_watch::format_utc(now / 1000);
        comparator.on_change("a", "finished", &updated_at, now + 1_000);
        let lines = comparator.tick(now + 1_000);
        assert_eq!(lines.len(), 1, "{lines:?}");
        assert!(
            lines[0].contains("thread=a event=finished matched=true"),
            "{lines:?}"
        );
    }
}
