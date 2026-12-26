//! LLM の提供元とのやり取りの、伏字の記録を再生して `pelway-llm` を確かめる（#792）。
//!
//! 再生（[`replay`]）は、ゲートウェイの接続先をループバックのサーバーに向けて台本
//! （[`Scenario`]）を流す。サーバーは要求を記録と比べ、記録した応答を返す。
//! 形式は `docs/testing/llm-transcripts.md`。

pub mod redact;

use std::collections::VecDeque;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use axum::body::Bytes;
use axum::extract::State;
use axum::http::{Method, StatusCode, Uri};
use pelway_llm::{
    ChatMessage, ChatReply, ChatRequest, EmbedReply, GatewayOptions, LlmError, LlmGateway,
    OpenAiGateway, ProviderConfig, ResponseFormatCapability,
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
        transcripts_dir()
            .join(&self.header.provider)
            .join(format!("{}.jsonl", self.header.version))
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

struct Wire {
    /// まだ使っていない記録と、その 1 行目。
    recorded: Mutex<VecDeque<Exchange>>,
    header: Header,
    /// 受けた順の往復。記録と違う要求は `Err`。
    seen: Mutex<Vec<Result<Exchange, String>>>,
}

impl Wire {
    fn seen(&self) -> std::sync::MutexGuard<'_, Vec<Result<Exchange, String>>> {
        self.seen.lock().expect("wire poisoned")
    }

    fn answer(&self, method: Method, uri: Uri, body: Bytes) -> Result<Exchange, String> {
        let request: Value =
            serde_json::from_slice(&body).map_err(|_| "要求が JSON ではありません")?;
        let request = redact_request(&request, &self.header.models());
        let path = uri.path_and_query().map_or("/", |p| p.as_str());
        let recorded = self
            .recorded
            .lock()
            .expect("recorded poisoned")
            .pop_front()
            .ok_or("記録より多くの要求を送りました")?;
        if (method.as_str(), path, &request)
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

async fn handle(
    State(wire): State<Arc<Wire>>,
    method: Method,
    uri: Uri,
    body: Bytes,
) -> (StatusCode, String) {
    let answer = wire.answer(method, uri, body);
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
    transcript: &Transcript,
) -> Result<Vec<(Exchange, Result<Reply, LlmError>)>, String> {
    let wire = Arc::new(Wire {
        recorded: Mutex::new(transcript.exchanges.clone().into()),
        header: transcript.header.clone(),
        seen: Mutex::new(Vec::new()),
    });
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
        .await
        .map_err(|e| format!("ループバックで待ち受けられません: {e}"))?;
    let address = listener
        .local_addr()
        .map_err(|e| format!("待ち受けの番地を取れません: {e}"))?;
    let app = axum::Router::new()
        .fallback(handle)
        .with_state(wire.clone());
    let server = tokio::spawn(async move { axum::serve(listener, app).await });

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
    let token = Arc::new("loopback".to_owned());
    let gateway = OpenAiGateway::new(&config, token, &options).map_err(|e| e.to_string())?;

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
    server.abort();
    Ok(played)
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
    for (exchange, result) in play(&config, transcript).await? {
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
