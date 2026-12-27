"""Cargo だけでは守れない 3 つの境界と、crate ごとの所有の宣言。

変えるときの承認の手順は docs/dev-environment.md の「境界の検査（AEL）」にある。
"""
import ael
import ael.impl
import ael.ref

ael.Component("outside_demo") {
    title = "デモの入口ではない crate"
    statement = "デモの入口と pelway-runner を除くすべての crate をまとめ、デモ実装への依存を禁じる。"
    forbids = [
        ael.Forbid(ref.component("runner_demo")) {
            reason = "デモ実装を使ってよいのは pelway-demo-server と tests/ と examples/ だけ。製品の経路へ漏らさない。"
        }
    ]
}

ael.Component("runner") {
    title = "pelway-runner"
    statement = "メンションから仕事を起こし、LLM への到達を受け持つ。"
    forbids = [
        ael.Forbid(ref.component("runner_demo")) {
            reason = "依存は runner_demo から本体への一方向にする。本体はデモ実装を知らずに動く。"
        }
    ]
}

ael.Component("runner_demo") {
    title = "pelway_runner::demo"
    statement = "デモの台本と LLM の設定を持つ。"
}

ael.Component("demo_server") {
    title = "pelway-demo-server"
    statement = "pelway-http に置いたデモ用サーバーのバイナリで、デモ実装を組み立てる。"
    forbids = [
        ael.Forbid(ref.component("llm")) {
            reason = "pelway-http の src/ から LLM へは pelway-runner を通す（#1158。ゲートウェイ越しに使う前提は ADR 0008）。"
        }
    ]
}

ael.Component("http") {
    title = "pelway-http"
    statement = "HTTP の経路を持ち、LLM へは pelway-runner を通して届く。"
    parent = ref.component("outside_demo")
    forbids = [
        ael.Forbid(ref.component("llm")) {
            reason = "pelway-http の src/ から LLM へは pelway-runner を通す（#1158。ゲートウェイ越しに使う前提は ADR 0008）。"
        }
    ]
}

ael.Component("client_ui") {
    title = "pelway-client-ui"
    statement = "画面を持ち、サーバーとはワイヤ契約の pelway-contract 越しにだけ話す。"
    parent = ref.component("outside_demo")
    forbids = [
        ael.Forbid(ref.component("http")) {
            reason = "クライアントは pelway-contract 越しにだけサーバーと話す。pelway-http は tests/ の実サーバー試験だけが使う。"
        }
        ael.Forbid(ref.component("demo_server")) {
            reason = "pelway-demo-server も pelway-http の src/ に含まれる。"
        }
    ]
}

ael.Component("dev_llm_eval") {
    title = "dev-llm-eval"
    statement = "LLM ゲートウェイを合成データで測る開発用の道具。"
    parent = ref.component("outside_demo")
}

ael.Component("dev_llm_transcript") {
    title = "dev-llm-transcript"
    statement = "LLM の提供元とのやり取りを記録し、再生する開発用の道具。"
    parent = ref.component("outside_demo")
}

ael.Component("dev_queue_compare") {
    title = "dev-queue-compare"
    statement = "DB のキューの方式を比べる開発用の道具。"
    parent = ref.component("outside_demo")
}

ael.Component("dev_smoke") {
    title = "dev-smoke"
    statement = "開発環境の動作を確かめる最小の crate。"
    parent = ref.component("outside_demo")
}

ael.Component("agent_watch") {
    title = "pelway-agent-watch"
    statement = "エージェントのスレッドを見張り、状態の変化を通知する。"
    parent = ref.component("outside_demo")
}

ael.Component("at_rest") {
    title = "pelway-at-rest"
    statement = "保存するデータの暗号化の形式を持つ。"
    parent = ref.component("outside_demo")
}

ael.Component("audit_checkpoint") {
    title = "pelway-audit-checkpoint"
    statement = "監査ログのハッシュ連鎖に署名付きの検査点を作る。"
    parent = ref.component("outside_demo")
}

ael.Component("auth") {
    title = "pelway-auth"
    statement = "パスキーと OIDC の認証を試作する。"
    parent = ref.component("outside_demo")
}

ael.Component("client_core") {
    title = "pelway-client-core"
    statement = "画面に依存しないクライアントの処理を持つ。"
    parent = ref.component("outside_demo")
}

ael.Component("contract") {
    title = "pelway-contract"
    statement = "サーバーとクライアントが共有するワイヤ契約の型を持つ。"
    parent = ref.component("outside_demo")
}

ael.Component("db") {
    title = "pelway-db"
    statement = "テナントの行単位の分離を伴う PostgreSQL の層を持つ。"
    parent = ref.component("outside_demo")
}

ael.Component("gateway") {
    title = "pelway-gateway"
    statement = "外部サービスとの連携の入口を試作する。"
    parent = ref.component("outside_demo")
}

ael.Component("llm") {
    title = "pelway-llm"
    statement = "LLM の提供元の違いを隠す窓口を持つ。"
    parent = ref.component("outside_demo")
}

ael.Component("mail") {
    title = "pelway-mail"
    statement = "承認されたメールを外部へ送る。"
    parent = ref.component("outside_demo")
}

ael.Component("schedule") {
    title = "pelway-schedule"
    statement = "定期実行の cron 式を解釈する。"
    parent = ref.component("outside_demo")
}

# 複数の glob が当たるファイルは、当たった全部の component の禁止を受ける。pelway-http と
# pelway-runner は 1 つの crate を 2 つに分けて持つので、重ならないように書く。
# どの glob にも当たらない新しいファイルは bind/unowned-file で落ちるので、どちらに置くかをそこで決める。
impl.Bind(ref.component("runner")) { owns = [impl.glob("crates/pelway-runner/src/lib.rs")] }
impl.Bind(ref.component("runner_demo")) { owns = [impl.glob("crates/pelway-runner/src/demo.rs")] }
impl.Bind(ref.component("http")) { owns = [impl.glob("crates/pelway-http/src/*.rs")] }
impl.Bind(ref.component("demo_server")) { owns = [impl.glob("crates/pelway-http/src/bin/pelway-demo-server.rs")] }
impl.Bind(ref.component("client_ui")) { owns = [impl.glob("crates/pelway-client-ui/**")] }
impl.Bind(ref.component("dev_llm_eval")) { owns = [impl.glob("crates/dev-llm-eval/**")] }
impl.Bind(ref.component("dev_llm_transcript")) { owns = [impl.glob("crates/dev-llm-transcript/**")] }
impl.Bind(ref.component("dev_queue_compare")) { owns = [impl.glob("crates/dev-queue-compare/**")] }
impl.Bind(ref.component("dev_smoke")) { owns = [impl.glob("crates/dev-smoke/**")] }
impl.Bind(ref.component("agent_watch")) { owns = [impl.glob("crates/pelway-agent-watch/**")] }
impl.Bind(ref.component("at_rest")) { owns = [impl.glob("crates/pelway-at-rest/**")] }
impl.Bind(ref.component("audit_checkpoint")) { owns = [impl.glob("crates/pelway-audit-checkpoint/**")] }
impl.Bind(ref.component("auth")) { owns = [impl.glob("crates/pelway-auth/**")] }
impl.Bind(ref.component("client_core")) { owns = [impl.glob("crates/pelway-client-core/**")] }
impl.Bind(ref.component("contract")) { owns = [impl.glob("crates/pelway-contract/**")] }
impl.Bind(ref.component("db")) { owns = [impl.glob("crates/pelway-db/**")] }
impl.Bind(ref.component("gateway")) { owns = [impl.glob("crates/pelway-gateway/**")] }
impl.Bind(ref.component("llm")) { owns = [impl.glob("crates/pelway-llm/**")] }
impl.Bind(ref.component("mail")) { owns = [impl.glob("crates/pelway-mail/**")] }
impl.Bind(ref.component("schedule")) { owns = [impl.glob("crates/pelway-schedule/**")] }
