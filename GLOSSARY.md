# Pelway

Pelway は、人と AI Bot が同じチャット空間で一緒に働くための製品。正本と UI で
ドメインの語彙をこのファイルに揃える。

## Language

**AI Bot**:
人の依頼を受けてチャンネルで動く、名前・役割・使えるツール・月の利用上限を
持った AI の参加者。旧称は「AI社員」（2026-11-15 に改名。Issue #323）。
表記は「AI Bot」（半角スペース、Bot の B は大文字）に統一する。
_Avoid_: AI社員、AI 社員、AIボット、AI ボット、AIbot、AI bot

**検査ゲート**:
ツール中継・gateway が操作を通す前に行う検査と、型一致判定の番人による審査の関門。
_Avoid_: 審査ゲート、検査フィルタ

**taint**:
実行（run）が外部の内容を文脈へ取り込んだことを示す印。
_Avoid_: 汚染フラグ、汚染度

**新規の宛先**:
その実行で、人の発言・人が確認して保存した taint の無い指示・有効な連携・型に明示された宛先のどれにも無い送信先。
_Avoid_: 未知のドメイン、未承認サイト

**テナント**:
会社。データと権限を分ける単位で、識別子は `workspace_id`。OIDC の設定や経路に出る `tenant` は、会社の中に登録した IdP 接続を指し、テナントとは別のもの。
_Avoid_: IdP テナント（IdP 接続の意味で）

**AI Bot を外す**:
AI Bot の所属を終わらせ、新しい操作を止めること。決められた期間内なら、オーナーが所属・設定・記憶だけを「戻す」ことができる。
_Avoid_: AI Bot の削除、AI Bot の停止（この意味で）

**sandbox controller**:
コンテナ基盤の操作権を持つ唯一の部品。task sandbox の起動と管理だけを受け持つ。Rakazo の supervisor に当たる。
_Avoid_: supervisor（Pelway の部品の名前として）

**実行環境の提供元**:
task sandbox を実際に動かす基盤。rootless Podman や外部のサービスなど。LLM の提供元とは別のもの。
_Avoid_: sandbox プロバイダ、provider（単独で）
