//! LLM の提供元とのやり取りを伏字の JSONL に記録し、再生して `pelway-llm` を確かめる（#792）。
//!
//! 記録（[`record`]）も再生（[`replay`]）も、ゲートウェイの接続先をループバックの
//! サーバーに向け、同じ台本（[`Scenario`]）を流す。記録ではサーバーが要求を提供元へ渡し、
//! 再生では記録と比べて、記録した応答を返す。形式と手順は `docs/testing/llm-transcripts.md`。

pub mod redact;

use std::collections::VecDeque;
use std::fs::File;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, Weak};
use std::time::Duration;

use axum::body::Bytes;
use axum::extract::State;
use axum::http::header::AUTHORIZATION;
use axum::http::{HeaderMap, Method, StatusCode, Uri};
use pelway_llm::config::custom_base_url_allowed;
use pelway_llm::{
    ChatMessage, ChatReply, ChatRequest, EmbedReply, GatewayOptions, LlmError, LlmGateway,
    OpenAiGateway, ProviderConfig, ResponseFormatCapability, SecretToken,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::redact::{redact_request, redact_response};

/// 提供元との 1 回の記録。JSONL の 1 行目が [`Header`]、2 行目からが [`Exchange`]。
#[derive(Clone, Debug, PartialEq)]
pub struct Transcript {
    pub header: Header,
    pub exchanges: Vec<Exchange>,
}

/// 記録した相手と、再生に要るゲートウェイの設定。
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Header {
    pub provider: String,
    pub version: String,
    /// 提供元の `response_format` が `json_schema` に対応するか。
    pub json_schema: bool,
    pub chat_model: String,
    pub embed_model: String,
}

impl Header {
    fn models(&self) -> [&str; 2] {
        [&self.chat_model, &self.embed_model]
    }
}

/// 要求 1 件と応答 1 件。ヘッダーは記録しない。
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Exchange {
    pub scenario: Scenario,
    pub method: String,
    /// 接続先の URL より後ろのパス。
    pub path: String,
    pub request: Value,
    pub status: u16,
    pub response: Value,
}

/// 流す台本。入力は架空の固定の文だけで、1 つにつき要求を 1 回送る。
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Scenario {
    Chat,
    ChatSchema,
    Embed,
}

const SYSTEM_TEXT: &str = "架空の会社の議事録を扱う。短く答える。";
const USER_TEXT: &str = "架空の定例会議: 倉庫の棚卸しを金曜に行い、担当は総務とする。要約して。";
const EMBED_TEXTS: [&str; 2] = ["架空の倉庫の棚卸し", "架空の避難訓練の案内"];
const INPUTS: [&str; 4] = [SYSTEM_TEXT, USER_TEXT, EMBED_TEXTS[0], EMBED_TEXTS[1]];

enum Reply {
    Chat(ChatReply),
    Embed(EmbedReply),
}

impl Scenario {
    pub const ALL: [Scenario; 3] = [Scenario::Chat, Scenario::ChatSchema, Scenario::Embed];

    async fn call(self, gateway: &OpenAiGateway) -> Result<Reply, LlmError> {
        let mut chat = ChatRequest::from_messages(vec![
            ChatMessage::system(SYSTEM_TEXT),
            ChatMessage::user(USER_TEXT),
        ]);
        match self {
            Scenario::Chat => gateway.chat(chat).await.map(Reply::Chat),
            Scenario::ChatSchema => {
                // 項目を変えるときは redact.rs の表 も合わせる。
                chat.schema = Some(json!({
                    "type": "object",
                    "properties": {"count": {"type": "integer"}, "summary": {"type": "string"}},
                    "required": ["count", "summary"],
                    "additionalProperties": false
                }));
                gateway.chat(chat).await.map(Reply::Chat)
            }
            Scenario::Embed => {
                let texts = EMBED_TEXTS.map(str::to_owned).to_vec();
                gateway.embed(texts).await.map(Reply::Embed)
            }
        }
    }
}

/// 記録を置くディレクトリ。`<提供元>/<版>.jsonl` に置く。
pub fn transcripts_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("transcripts")
}

impl Transcript {
    /// JSONL を読む。形が違うもの、伏せ忘れのあるものは `Err`。
    pub fn parse(text: &str) -> Result<Self, String> {
        let mut lines = text.lines();
        let header = serde_json::from_str(lines.next().unwrap_or_default())
            .map_err(|e| format!("1 行目を読めません: {e}"))?;
        let exchanges = lines
            .enumerate()
            .map(|(i, line)| {
                serde_json::from_str(line).map_err(|e| format!("{} 行目を読めません: {e}", i + 2))
            })
            .collect::<Result<_, _>>()?;
        let transcript = Self { header, exchanges };
        transcript.check(&INPUTS)?;
        Ok(transcript)
    }

    pub fn to_jsonl(&self) -> String {
        let mut out = format!("{}\n", json!(self.header));
        for exchange in &self.exchanges {
            out += &format!("{}\n", json!(exchange));
        }
        out
    }

    /// 1 行目から決まる置き場所。
    pub fn path(&self) -> PathBuf {
        self.path_in(&transcripts_dir(), "jsonl")
    }

    fn path_in(&self, dir: &Path, extension: &str) -> PathBuf {
        dir.join(&self.header.provider)
            .join(format!("{}.{extension}", self.header.version))
    }

    /// 往復のまだ無い記録。1 行目に残せない名前は `Err`。
    fn empty(config: &ProviderConfig, version: &str, known: &[&str]) -> Result<Self, String> {
        let transcript = Self {
            header: Header {
                provider: config.name.clone(),
                version: version.to_owned(),
                json_schema: config.response_format == ResponseFormatCapability::JsonSchema,
                chat_model: config.chat_model.clone(),
                embed_model: config.embed_model.clone(),
            },
            exchanges: Vec::new(),
        };
        transcript.check(known)?;
        Ok(transcript)
    }

    /// 伏せ忘れが無いことを確かめる。`known` は、どこにも残してはならない文字列。
    fn check(&self, known: &[&str]) -> Result<(), String> {
        let h = &self.header;
        for name in [&h.provider, &h.version] {
            // ファイルの名前になるので、区切りと隠しファイルも断る。
            if !is_code(name) || name.contains('/') || name.starts_with('.') {
                return Err("提供元と版は、/ を含まない 64 文字までの英数字と _-. で書く".into());
            }
        }
        for model in [&h.chat_model, &h.embed_model] {
            if !is_code(model) {
                return Err(
                    "モデル名は 64 文字までの英数字と _-./ に限る（組織名の入る名前を残さない）"
                        .into(),
                );
            }
        }
        for (i, e) in self.exchanges.iter().enumerate() {
            let clean = redact_request(&e.request, &h.models()) == e.request
                && redact_response(&e.response, &h.models()) == e.response
                && is_code(&e.path)
                && is_code(&e.method);
            if !clean {
                return Err(format!("{} 行目に伏せていない値があります", i + 2));
            }
        }
        let text = self.to_jsonl();
        if known.iter().any(|k| !k.is_empty() && text.contains(k)) {
            return Err("鍵か入力の文が残っています".into());
        }
        Ok(())
    }
}

/// モデル名やパスのような、短い ASCII の符号か。
fn is_code(s: &str) -> bool {
    (1..=64).contains(&s.len())
        && s.chars()
            .all(|c| c.is_ascii_alphanumeric() || "_-./".contains(c))
}

/// ループバックのサーバーが、受けた要求をどう扱うか。
enum Upstream {
    /// 提供元へ渡す。
    Provider {
        http: reqwest::Client,
        base_url: String,
        key: SecretToken,
    },
    /// 記録と比べ、記録した応答を返す。
    Recorded(Mutex<VecDeque<Exchange>>, Header),
}

struct Wire {
    upstream: Upstream,
    /// ゲートウェイだけが知る、実行ごとの認証ヘッダー。同じホストの別のプロセスの要求に、
    /// 本物の鍵を付けて送らないために確かめる。
    authorization: String,
    /// 受けた順の往復。伏せる前の値を持つので、外へ出さない。
    seen: Mutex<Vec<Result<Exchange, String>>>,
}

impl Wire {
    fn seen(&self) -> std::sync::MutexGuard<'_, Vec<Result<Exchange, String>>> {
        self.seen.lock().expect("wire poisoned")
    }

    async fn answer(&self, method: Method, uri: Uri, body: Bytes) -> Result<Exchange, String> {
        let request: Value =
            serde_json::from_slice(&body).map_err(|_| "要求が JSON ではありません")?;
        let path = uri.path_and_query().map_or("/", |p| p.as_str()).to_owned();
        let method = method.to_string();
        match &self.upstream {
            Upstream::Provider {
                http,
                base_url,
                key,
            } => {
                // 転送は POST だけなので、違うメソッドの記録を作らない。
                if method != "POST" {
                    return Err(format!("{method} の要求は記録できません"));
                }
                let reply = http
                    .post(format!("{base_url}{path}"))
                    .bearer_auth(key.expose())
                    .json(&request)
                    .send()
                    .await
                    .map_err(|e| format!("提供元に届きません: {}", e.without_url()))?;
                let status = reply.status();
                if !status.is_success() {
                    // 本文には鍵の一部が入りうるので、出さない。
                    return Err(format!("提供元が {} で拒否しました", status.as_u16()));
                }
                let response = reply
                    .json()
                    .await
                    .map_err(|_| "提供元の応答を JSON として読めません")?;
                Ok(Exchange {
                    // 台本の名前は、流した側が入れる。
                    scenario: Scenario::Chat,
                    method,
                    path,
                    request,
                    status: status.as_u16(),
                    response,
                })
            }
            Upstream::Recorded(exchanges, header) => {
                let recorded = exchanges
                    .lock()
                    .expect("recorded poisoned")
                    .pop_front()
                    .ok_or("記録より多くの要求を送りました")?;
                let request = redact_request(&request, &header.models());
                if (&method, &path, &request)
                    != (&recorded.method, &recorded.path, &recorded.request)
                {
                    return Err(format!(
                        "要求が記録と違います\n  今: {method} {path} {request}\n  記録: {} {} {}",
                        recorded.method, recorded.path, recorded.request
                    ));
                }
                Ok(recorded)
            }
        }
    }
}

/// 接続は、待ち受けを止めた後も残りうる。鍵を持つ `Wire` を接続に持たせず、弱い参照だけを渡す。
fn router(wire: &Arc<Wire>) -> axum::Router {
    axum::Router::new()
        .fallback(handle)
        .with_state(Arc::downgrade(wire))
}

async fn handle(
    State(wire): State<Weak<Wire>>,
    method: Method,
    uri: Uri,
    headers: HeaderMap,
    body: Bytes,
) -> (StatusCode, String) {
    let Some(wire) = wire.upgrade() else {
        return (StatusCode::SERVICE_UNAVAILABLE, "{}".to_owned());
    };
    if headers.get(AUTHORIZATION).map(|v| v.as_bytes()) != Some(wire.authorization.as_bytes()) {
        return (StatusCode::UNAUTHORIZED, "{}".to_owned());
    }
    let answer = wire.answer(method, uri, body).await;
    let reply = match &answer {
        Ok(e) => (
            StatusCode::from_u16(e.status).unwrap_or(StatusCode::BAD_GATEWAY),
            e.response.to_string(),
        ),
        Err(_) => (StatusCode::BAD_GATEWAY, "{}".to_owned()),
    };
    wire.seen().push(answer);
    reply
}

/// 台本を順に流し、受けた往復とゲートウェイの結果を返す。
/// 1 つの台本が要求をちょうど 1 回送らないとき、往復を受けられなかったときは `Err`。
async fn play(
    config: &ProviderConfig,
    upstream: Upstream,
) -> Result<Vec<(Exchange, Result<Reply, LlmError>)>, String> {
    let mut nonce = [0u8; 16];
    getrandom::fill(&mut nonce).map_err(|e| format!("乱数を取れません: {e}"))?;
    let token = format!("{:032x}", u128::from_ne_bytes(nonce));
    let wire = Arc::new(Wire {
        upstream,
        authorization: format!("Bearer {token}"),
        seen: Mutex::new(Vec::new()),
    });
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
        .await
        .map_err(|e| format!("ループバックで待ち受けられません: {e}"))?;
    let address = listener
        .local_addr()
        .map_err(|e| format!("待ち受けの番地を取れません: {e}"))?;
    let app = router(&wire);
    // 途中で抜けても待ち受けを止める（JoinSet は drop で止める）。
    let mut server = tokio::task::JoinSet::new();
    server.spawn(async move { axum::serve(listener, app).await });

    let config = ProviderConfig {
        base_url: format!("http://{address}"),
        ..config.clone()
    };
    let options = GatewayOptions {
        https_only: false,
        // 環境のプロキシ設定を使わせず、ループバックへ直接つなぐ。
        proxy: Some(reqwest::Proxy::custom(|_| None::<reqwest::Url>)),
        ..GatewayOptions::default()
    };
    // 本物の鍵は提供元へ渡す所だけで付け、ゲートウェイには渡さない。
    let gateway =
        OpenAiGateway::new(&config, Arc::new(token), &options).map_err(|e| e.to_string())?;

    let mut played = Vec::new();
    for scenario in Scenario::ALL {
        let result = scenario.call(&gateway).await;
        let mut seen = std::mem::take(&mut *wire.seen());
        let (Some(exchange), true) = (seen.pop(), seen.is_empty()) else {
            return Err(format!("{scenario:?}: 要求をちょうど 1 回送りませんでした"));
        };
        let exchange = exchange.map_err(|e| format!("{scenario:?}: {e}"))?;
        played.push((
            Exchange {
                scenario,
                ..exchange
            },
            result,
        ));
    }
    Ok(played)
}

/// 提供元へ送る HTTP クライアント。
///
/// 平文でつなぐのはループバックだけなので、鍵を環境のプロキシへ送らないように直接つなぐ。
fn provider_client(base_url: &str) -> Result<reqwest::Client, String> {
    #[expect(
        clippy::disallowed_methods,
        reason = "再送・リダイレクト・タイムアウトをここで決めるため"
    )]
    let mut builder = reqwest::Client::builder()
        .retry(reqwest::retry::never())
        .redirect(reqwest::redirect::Policy::none())
        // ゲートウェイの全体のタイムアウト（既定）より先に切る。
        .timeout(Duration::from_secs(110));
    if !base_url.starts_with("https:") {
        builder = builder.no_proxy();
    }
    builder
        .build()
        .map_err(|e| format!("HTTP クライアントを作れません: {e}"))
}

/// 提供元へ台本を流し、伏せた記録と、ゲートウェイが応答を扱えなかった台本を返す。
/// ファイルには書かない。
/// 提供元が拒否したとき、応答が JSON でないとき、伏せ忘れがあるときは `Err`。
///
/// 扱えなかったことは、伏せた後の値では分からないことがある（整数の項目に小数が来たとき
/// など）ので、[`replay`] とは別に、元の応答で見た結果を返す。
pub async fn record(
    config: &ProviderConfig,
    version: &str,
    key: &SecretToken,
) -> Result<(Transcript, Vec<Scenario>), String> {
    if !custom_base_url_allowed(&config.base_url) {
        return Err("ループバック以外の接続先は https に限る".into());
    }
    let mut known = vec![key.expose()];
    known.extend(INPUTS);
    let mut transcript = Transcript::empty(config, version, &known)?;

    let upstream = Upstream::Provider {
        http: provider_client(&config.base_url)?,
        base_url: config.base_url.trim_end_matches('/').to_owned(),
        key: key.clone(),
    };
    let mut unhandled = Vec::new();
    for (exchange, result) in play(config, upstream).await? {
        if result.is_err() {
            unhandled.push(exchange.scenario);
        }
        transcript.exchanges.push(Exchange {
            request: redact_request(&exchange.request, &transcript.header.models()),
            response: redact_response(&exchange.response, &transcript.header.models()),
            ..exchange
        });
    }
    transcript.check(&known)?;
    Ok((transcript, unhandled))
}

/// 書きかけの記録。どう抜けても drop で消す。
struct Partial(PathBuf);

impl Drop for Partial {
    fn drop(&mut self) {
        if let Err(e) = std::fs::remove_file(&self.0) {
            eprintln!("{} を消せません: {e}", self.0.display());
        }
    }
}

/// [`record`] の結果を `<dir>/<提供元>/<版>.jsonl` に残す。上書きはしない。
///
/// 要求には料金がかかるので、送る前に `<版>.partial` を作って押さえる。`.jsonl` は、
/// 書き終えてから一度に現れる。
pub async fn record_to(
    dir: &Path,
    config: &ProviderConfig,
    version: &str,
    key: &SecretToken,
) -> Result<(Transcript, Vec<Scenario>), String> {
    let names = Transcript::empty(config, version, &[key.expose()])?;
    let path = names.path_in(dir, "jsonl");
    let partial = names.path_in(dir, "partial");
    let mut file = File::create_new(&partial)
        .map_err(|e| format!("{} を作れません: {e}", partial.display()))?;
    let partial = Partial(partial);
    if path.exists() {
        return Err(format!("{} は既にあります", path.display()));
    }
    let (transcript, unhandled) = record(config, version, key).await?;
    file.write_all(transcript.to_jsonl().as_bytes())
        // rename と違い、書き先があれば失敗する。
        .and_then(|()| std::fs::hard_link(&partial.0, &path))
        .map_err(|e| format!("{} に書けません: {e}", path.display()))?;
    Ok((transcript, unhandled))
}

/// 記録を再生する。今のゲートウェイが同じ要求を送り、記録した応答を扱えれば `Ok`。
/// 外部のネットワークには出ない。
pub async fn replay(transcript: &Transcript) -> Result<(), String> {
    let recorded: Vec<Scenario> = transcript.exchanges.iter().map(|e| e.scenario).collect();
    if recorded != Scenario::ALL {
        return Err(format!("台本の往復がそろっていません: {recorded:?}"));
    }
    let h = &transcript.header;
    let format = if h.json_schema {
        ResponseFormatCapability::JsonSchema
    } else {
        ResponseFormatCapability::JsonObject
    };
    let config = ProviderConfig::new(&h.provider, "", &h.chat_model, &h.embed_model, format);
    let upstream = Upstream::Recorded(Mutex::new(transcript.exchanges.clone().into()), h.clone());
    for (exchange, result) in play(&config, upstream).await? {
        let scenario = exchange.scenario;
        let reply = result.map_err(|e| format!("{scenario:?}: 記録した応答を扱えません: {e}"))?;
        compare(&reply, &exchange.response)
            .map_err(|what| format!("{scenario:?}: {what}が記録と違います"))?;
    }
    Ok(())
}

/// ゲートウェイの返り値が、記録した応答の値と同じか。違えば、違うものの名前を返す。
fn compare(reply: &Reply, response: &Value) -> Result<(), &'static str> {
    let usage = match reply {
        Reply::Chat(chat) => {
            let content = &response["choices"][0]["message"]["content"];
            if content.as_str() != Some(chat.text.as_str()) {
                return Err("本文");
            }
            // 項目が無いと利用量は 0 になり、上限の判断が狂う。無いことも食い違いとする。
            if response["usage"]["completion_tokens"].as_u64() != Some(chat.usage.output_tokens) {
                return Err("出力のトークン数");
            }
            chat.usage
        }
        Reply::Embed(embed) => {
            let sizes: Vec<_> = response["data"]
                .as_array()
                .into_iter()
                .flatten()
                .map(|d| d["embedding"].as_array().map_or(0, Vec::len))
                .collect();
            if sizes.len() != EMBED_TEXTS.len()
                || !sizes.iter().eq(embed
                    .vectors
                    .iter()
                    .map(Vec::len)
                    .collect::<Vec<_>>()
                    .iter())
            {
                return Err("ベクトルの数か次元");
            }
            embed.usage
        }
    };
    if response["usage"]["prompt_tokens"].as_u64() != Some(usage.input_tokens) {
        return Err("入力のトークン数");
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    use super::*;

    fn wire() -> Arc<Wire> {
        Arc::new(Wire {
            upstream: Upstream::Provider {
                http: provider_client("not-a-url").unwrap(),
                // 送ろうとすると、通信の前に失敗する接続先。
                base_url: "not-a-url".to_owned(),
                key: SecretToken::new("local-test-token"),
            },
            authorization: "Bearer run".to_owned(),
            seen: Mutex::new(Vec::new()),
        })
    }

    /// 本文を送りきらない接続は、待ち受けを止めても残る。鍵は一緒に残らない。
    #[tokio::test]
    async fn an_unfinished_connection_does_not_keep_the_key() {
        let wire = wire();
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let mut client = tokio::net::TcpStream::connect(listener.local_addr().unwrap())
            .await
            .unwrap();
        let mut server = tokio::task::JoinSet::new();
        let app = router(&wire);
        server.spawn(async move { axum::serve(listener, app).await });
        let head =
            "POST / HTTP/1.1\r\nhost: x\r\ncontent-length: 2\r\nexpect: 100-continue\r\n\r\n";
        client.write_all(head.as_bytes()).await.unwrap();
        // 100 が返れば、サーバーは本文を待っている。
        let mut reply = [0; 12];
        client.read_exact(&mut reply).await.unwrap();
        assert_eq!(&reply, b"HTTP/1.1 100");

        server.shutdown().await;
        let key = Arc::downgrade(&wire);
        drop(wire);
        assert!(key.upgrade().is_none());
        // 接続はまだ生きていて、本文が届くと断られる。
        client.write_all(b"{}").await.unwrap();
        let mut rest = String::new();
        client.read_to_string(&mut rest).await.unwrap();
        assert!(rest.contains("HTTP/1.1 503"), "{rest}");
    }

    #[tokio::test]
    async fn a_request_without_the_run_token_never_reaches_the_upstream() {
        let wire = wire();
        let send = |method, token: &'static str| {
            let headers = HeaderMap::from_iter([(AUTHORIZATION, token.parse().unwrap())]);
            let uri = Uri::from_static("/embeddings");
            handle(
                State(Arc::downgrade(&wire)),
                method,
                uri,
                headers,
                "{}".into(),
            )
        };
        assert_eq!(
            send(Method::POST, "Bearer guess").await.0,
            StatusCode::UNAUTHORIZED
        );
        assert!(wire.seen().is_empty());
        // 正しいトークンなら転送を試み、届かなかったことが残る。
        assert_eq!(
            send(Method::POST, "Bearer run").await.0,
            StatusCode::BAD_GATEWAY
        );
        assert_eq!(wire.seen().len(), 1);
        // POST 以外は転送せずに断る。
        send(Method::PUT, "Bearer run").await;
        let refused = wire.seen().pop().unwrap().unwrap_err();
        assert!(refused.contains("PUT"), "{refused}");
    }
}
