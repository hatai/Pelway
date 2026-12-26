# BYOK の提供元の規約上のリスク

確認日：2026-12-26（JST）。この文書は法務助言ではなく、BYOK を有効にする画面の説明を作るための、提供元が公開する規約・公式文書の読み取りである。規約の解釈と採用可否の最終判断は契約者が行う。

## 範囲と読み方

- 対象は ADR 0008 が MVP の測定対象に置く Z.ai・OpenAI と、一般提供の既定の例に挙げる Vertex AI である。Vertex AI は MVP の測定対象ではないが、ADR 0008 が名前を挙げる提供元なので同じ表に入れる。Google Cloud のサービス一覧は確認日時点で Gemini platform と Generative AI in Gemini platform の名称を使うが、本書では ADR 0008 に合わせて Vertex AI と書く。[Google services list (2026/12)](https://cloud.google.com/terms/services)
- 「可」は、確認した公開文書の範囲でその使い方が明示的に禁じられていない、または公式に用意されているという意味である。契約者個別の契約、料金、法令上の適合性まで保証しない。
- 「条件付き」は、公式の仕組みがあるが、プラン・配布形態・利用目的・実装制約が Pelway の BYOK に合うかを個別に確かめる必要がある使い方である。
- 「不可/不明」は、公開文書が禁止しているか、公開文書からは根拠を確認できなかった使い方である。Pelway の BYOK の説明では、利用者に勧めない扱いにする。
- 「テナント自身が運用する」は、API key を読める Pelway の実行環境とその保存先が契約者であるテナントの管理下にある形を指す。運用委託先やホスト型サービスの運用者が鍵を読める形は「テナント以外が運用する」として扱う。
- 出典は各行に付ける。取得日はすべて 2026-12-26 で、規約は変更されうるため、画面の文言を更新するときに再確認する。

## 提供元 × 使い方の表

| 提供元 | 使い方・資格情報 | 規約上の可否（公開文書の読み取り） | 主なリスクと条件 | 出典 |
|---|---|---|---|---|
| Z.ai | Standard API Key（従量課金または usage bundle）を、テナント自身が運用する Pelway から呼ぶ | **条件付き**。Z.ai の Additional Terms for API Services は API を applications や downstream systems に組み込む権利を認める一方、資格を要するサービスや decision-making activities への利用を禁じる。API key の種類を選ぶ公式案内では Standard API Key が従量課金・usage bundle 用とされる | 鍵を他人と共有・公開せず、個人アカウントの鍵ではなく組織が管理する Standard API Key を登録する。医療・法律・金融・人事などの判断や専門サービスに使う構成には使わず、用途条件を画面に示す。鍵の漏えい・共有による料金と停止の責任は契約者にある | [Z.ai Terms (2026/12), 冒頭・II・Additional Terms 1(a)(f)](https://docs.z.ai/legal-agreement/terms-of-use)、[Z.ai API Key Management (2026/12), Which API key](https://docs.z.ai/devpack/notice/api-key-management)（取得 2026-12-26） |
| Z.ai | Standard API Key を、テナント以外が運用する Pelway に登録して呼ぶ | **不明**。Terms of Use は key を他人と共有・公開しないよう求める。運用事業者が鍵を読める環境への登録が共有に当たるかは、公開文書だけでは決められない | 採用する場合は契約者が運用主体と Z.ai との契約で確認する。公開文書だけでは案内できる既定形にしない | [Z.ai Terms (2026/12), II](https://docs.z.ai/legal-agreement/terms-of-use)（取得 2026-12-26） |
| Z.ai | 個人の GLM Coding Plan の quota/key を Pelway から直接呼ぶ | **不可**。GLM Coding Plan は公式に supported tools 内だけに制限され、自前のアプリ・bot・SaaS から model API を直接呼ぶ用途は別途書面契約がない限り禁止される。個人プランは単一の自然人にだけ許可される | アカウント停止・quota 剥奪のリスクが高い。ADR 0008 の例と同じく、BYOK では使わない | [Z.ai Subscription Terms (2026/12), Usage Rules](https://docs.z.ai/legal-agreement/subscription-terms)、[Z.ai Usage Policy (2026/12), Account Usage Policy](https://docs.z.ai/devpack/usage-policy)（取得 2026-12-26） |
| Z.ai | Team Plan の key を組織で使い、Pelway から呼ぶ | **不可/条件付き**。Team Plan は組織・seat 管理を持ち、メンバーごとに key を取れるが、seat は 1:1 で共有できず、利用は officially supported tools に限られる。確認日時点の一覧に Pelway は無い | 組織利用そのものは Team Plan の対象だが、Pelway が supported tool にならない限り BYOK には使えない。Z.ai との個別書面契約があれば再評価する | [Z.ai Team Plan (2026/12), Team Plan Key・Seat Rules](https://docs.z.ai/devpack/teamplan)、[Z.ai Supported Tools (2026/12)](https://docs.z.ai/devpack/tool/others)（取得 2026-12-26） |
| Z.ai | 個人名義の key を同僚や組織で共用する | **不可/不明**。Terms of Use は key を安全に保ち、共有・公開しないよう求める。組織利用は Business Services の対象だが、個人 key の共用を認める文面は確認できなかった | 漏えい時の料金責任、アカウント停止、利用者の監査追跡の困難。Pelway の説明では「個人 key を使い回さない」と書く根拠にする | [Z.ai Terms (2026/12), Registration and Security](https://docs.z.ai/legal-agreement/terms-of-use)（取得 2026-12-26） |
| OpenAI | project の service account とその API key を、テナント自身が運用する Pelway から呼ぶ | **可**。OpenAI Services Agreement は API を Customer Applications に組み込み End Users に提供する権利を明示し、公式 key 案内は deployed application には project service account とその API key を使うと説明する | API key の保管、scope、expiration、プロジェクト分離は契約者が管理する。テナント自身が運用する構成では鍵を契約者の管理下に置き、運用を第三者に委ねる構成は次行で扱う。サービスアカウントでも OpenAI Policies と利用制限は適用される | [OpenAI Services Agreement (2026/12), 2.2・3.3(g)](https://openai.com/policies/services-agreement/)、[OpenAI API keys (2026/12), Choose the right identity](https://developers.openai.com/api/docs/guides/api-keys)（取得 2026-12-26） |
| OpenAI | project の service account の API key を、テナント以外が運用する Pelway に登録して呼ぶ | **不明/条件付き**。OpenAI Services Agreement 3.3(g) は API keys を第三者と buy, sell, or transfer することを禁じる。ホスト型サービスへの登録が transfer に当たるかは、公開文書だけでは決まらない | 採用する場合は、運用主体との契約、OpenAI との個別契約、または法務確認で判断する。公開文書だけでは案内できる既定形にしない | [OpenAI Services Agreement (2026/12), 3.3(g)](https://openai.com/policies/services-agreement/)（取得 2026-12-26） |
| OpenAI | 個人の user-owned project key をチームで共用し、Pelway の本番資格情報にする | **不可/高リスク**。公式 key 案内は、開発者個人の key をチームで共有したり production application の永続 identity にしたりしないよう明示する。Services Agreement も account access credentials・individual login credentials の複数人共有を禁じる | 個人の離脱・権限変更で停止し、誰の利用か追えない。Pelway には user-owned key ではなく service account の key を登録する | [OpenAI API keys (2026/12), Choose the right identity](https://developers.openai.com/api/docs/guides/api-keys)、[OpenAI Services Agreement (2026/12), 3.1](https://openai.com/policies/services-agreement/)（取得 2026-12-26） |
| OpenAI | Codex CLI / ChatGPT サブスクリプションの既存ログインや token を取り出し、Pelway から API を呼ぶ | **不明/高リスク**。個人向け Terms of Use は account credentials を共有したり account を他人が使えるようにしたりすることを禁じる。OpenAI が公式に説明する第三者アプリ向けの経路は Sign in with ChatGPT の OAuth flow であり、Codex CLI の保存資格情報を取り出す経路は確認できなかった | 規約違反・アカウント停止の判断材料が公開文書だけでは確定しないため、Pelway の BYOK では採用しない。公式 OAuth flow を実装する場合は別途設計する | [OpenAI Terms of Use (2026/12), Registration](https://openai.com/policies/row-terms-of-use/)、[OpenAI Sign in with ChatGPT (2026/12), Quickstart](https://developers.openai.com/siwc/quickstart)（取得 2026-12-26） |
| OpenAI | Sign in with ChatGPT の公式 OAuth flow で、利用者の ChatGPT plan を使う | **条件付き**。OpenAI は open-source app・locally hosted app 向けに ChatGPT plan usage を説明し、paid or remotely hosted app では interest form を案内する。ChatGPT plan の利用には、利用者が Responses API 用の scope を認可する必要があり、preview 制限がある | Pelway が open-source/local の条件に入るか、paid/remotely hosted では OpenAI の受け入れがあるかを確認する必要がある。この経路は Responses API 前提で、ADR 0008 が要求する embeddings を満たすかは確認できなかった | [OpenAI SIWC open-source (2026/12), 冒頭](https://developers.openai.com/siwc/token-sharing-open-source)、[OpenAI SIWC Quickstart (2026/12), Understand scopes](https://developers.openai.com/siwc/quickstart)、[OpenAI SIWC limitations (2026/12)](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)（取得 2026-12-26） |
| OpenAI | ChatGPT Pro/Business に付く API credits を API organization にリンクし、API key で使う | **可/条件付き**。公式案内は、対象となる ChatGPT Pro/Business subscription が API credits を claim し、OpenAI API で apps and agents に使えると説明する | subscription owner と API organization owner の同一性、付与期限、rate limit、API terms が条件。通常の API key 経路なので Codex ログイン流用とは分けて説明できる | [OpenAI API credits (2026/12)](https://developers.openai.com/api/docs/guides/chatgpt-api-credits)、[OpenAI Service Terms (2026/12), API](https://openai.com/policies/service-terms/)（取得 2026-12-26） |
| Vertex AI | テナントの Google Cloud project の service account を使い、Workload Identity Federation・impersonation・または service account key から OAuth access token を得て呼ぶ | **条件付き**。Google Cloud Terms は GCP Services を独立した価値を持つ Customer Application に組み込むことを認め、IAM 文書は application/compute workload が service account で authorized API calls を行うと説明する。一方、Generative AI Services は 18 歳未満を対象とするか、18 歳未満にアクセスされる可能性が高い online service での利用と、clinical purposes・professional medical advice の代替・規制当局の承認を要する利用を禁じる | 長期 key を避け、Workload Identity Federation・attached service account・impersonation を優先する。医療・臨床・未成年向けの用途は画面の条件から外し、AI/ML 制限（競合モデル開発・逆方向工学など）とデータ所在の条件は別途確認する | [Google Cloud Terms (2026/12), 1.1](https://cloud.google.com/terms)、[Google service accounts (2026/12), Overview](https://docs.cloud.google.com/iam/docs/service-account-overview)、[Google Service Specific Terms (2026/12), AI/ML・Generative AI Services 20(d)(e)](https://cloud.google.com/terms/service-terms)（取得 2026-12-26） |
| Vertex AI | service account key file を人から人へ渡し、複数アプリで共用する | **高リスク（ベストプラクティス違反）**。Google は service account key をより安全な方法の例外とし、ユーザー間で受け渡さないこと、単一用途の service account にすることを案内する | 規約違反の断定ではないが、漏えい・監査不能・権限過大の運用リスクが高い。Pelway の説明では key file の共用ではなく、workload ごとの service account と短期 credential を勧める | [Google service account key best practices (2026/12)](https://docs.cloud.google.com/iam/docs/best-practices-for-managing-service-account-keys)、[Google service account best practices (2026/12), single-purpose](https://docs.cloud.google.com/iam/docs/best-practices-service-accounts)（取得 2026-12-26） |
| Vertex AI | 消費者向け Gemini アプリや個人 Google アカウントのログインを流用する | **対象外/不明**。ADR 0008 の対象は Google Cloud の Vertex AI であり、今回確認した Vertex/IAM/Cloud Terms は消費者向け Gemini アプリのログイン流用を認める文書ではない | Pelway の BYOK では消費者向けログイン流用を案内しない。Google Cloud の organization/project/service account を使う形に限定する | [Google Cloud Terms (2026/12), 1.1](https://cloud.google.com/terms)、[Google service accounts (2026/12), Overview](https://docs.cloud.google.com/iam/docs/service-account-overview)（取得 2026-12-26） |

## BYOK 画面の説明に使う要点

この節は表の行を圧縮した整理で、個々の根拠は対応する表の出典にある。

1. 案内できる既定形は、テナント自身が運用する Pelway に登録する Z.ai Standard API Key、OpenAI project service account の API key、Google Cloud service account である。いずれも「個人のサブスクリプションや CLI ログインの使い回し」ではなく、アプリケーション用の資格情報である。Z.ai と Vertex AI は用途の制限があり、Z.ai では医療・法律・金融・人事などの判断や decision-making activities、Vertex AI では未成年向けサービスと臨床利用を画面の条件から外す。
2. Z.ai GLM Coding Plan は、個人プラン・Team Plan のどちらも supported tools への利用に限られるため、Pelway からの直接呼び出しには使わない。Z.ai と個別契約を結ぶか、Pelway が公式の supported tool に入ったときだけ再評価する。
3. OpenAI の ChatGPT plan は、OpenAI が用意する Sign in with ChatGPT の flow で条件付きに第三者アプリへ使える。ただし Pelway の配布形態と embeddings の要件に合うかは未確認で、Codex CLI の既存ログインを取り出す方式は案内しない。
4. 組織での共有は、人の credential を共用するのではなく、提供元の組織・project・service account の仕組みで行う。OpenAI では user-owned key をチームで共用せず service account を使い、Google では単一用途の service account を使う。Z.ai と OpenAI の key をテナント以外が運用する Pelway に登録する形は、鍵の共有または移転に当たるかが公開文書だけでは決まらないので、個別確認が済むまで既定形にしない。
5. データ保存・学習利用・国内処理は、この表の可否とは別の条件である。Z.ai は Business Users の API Services の End User Content をモデル訓練に使わないとする一方、abuse prevention、Services の safety/security の維持、safety mechanisms の改善、利用者からの feedback/troubleshooting への対応に必要な範囲を例外とする。OpenAI は Customer Content をサービス提供・法令対応・policy enforcement・abuse prevention に必要な範囲に限り、明示同意なく開発改善に使わないとする。Google Cloud は AI/ML Services の Customer Data を許可なく訓練に使わないとするが、データ所在はサービスと設定ごとの条件がある。これらは画面の保存・学習の説明を書くときに、提供元ごとの最新文書で再確認する。[Z.ai Terms (2026/12), User Content・Additional Terms 3(b)](https://docs.z.ai/legal-agreement/terms-of-use)、[OpenAI Services Agreement (2026/12), 4.2](https://openai.com/policies/services-agreement/)、[Google Service Specific Terms (2026/12), Training Restriction・AI/ML Data Location](https://cloud.google.com/terms/service-terms)

## 未確認・別の判断に残すこと

- 各社の個別契約（Enterprise agreement、書面の例外許可、リセラー契約）。公開文書だけでは契約者ごとの例外を判断できない。
- Z.ai・OpenAI の API key を、テナント以外が運用する Pelway に登録する形。Z.ai の key 共有禁止と OpenAI Services Agreement 3.3(g) の transfer 禁止への当てはまりは、公開文書だけでは決まらない。
- OpenAI Sign in with ChatGPT が Pelway の配布形態に使えるか、Responses API 経路で embeddings をどう扱うか。
- Vertex AI（Gemini platform）で asia-northeast1 を選んだときのデータ保存・ML processing の範囲。Google の Service Specific Terms は data residency の service ごとの条件を参照し、AI/ML Data Location では特定の Multi-Region に設定できるとするため、東京リージョンで国内完結と言えるかは別途確認する。[Google Service Specific Terms (2026/12), 16](https://cloud.google.com/terms/service-terms)、[Google data residency (2026/12)](https://cloud.google.com/terms/data-residency)
- Z.ai の Standard API Key を組織アカウントで発行・管理する具体的な console 手順。公開文書は key type と課金の分類を示すが、組織運用の詳細は別途確認する。[Z.ai API Key Management (2026/12)](https://docs.z.ai/devpack/notice/api-key-management)

## 参考にした先行文書

openbot-hub/openbot（旧 nightly-labs/openbot）の `docs/provider-terms.md` は、提供元 CLI を利用者自身のアカウントで実行し、提供元の規約でリスクを使い方ごとに表にする構成だった。本書はその「提供元 × 使い方 × リスク」の構成だけを借り、対象を Pelway の ADR 0008 の提供元に絞って公式文書から書き起こした。openbot の文章や判断は複写していない。[openbot provider-terms (2026/12)](https://github.com/openbot-hub/openbot/blob/main/docs/provider-terms.md)

## 出典

[Z.ai Terms, 2026/12] Z.ai. “Terms of Use.” Z.AI Developer Document. https://docs.z.ai/legal-agreement/terms-of-use
[Z.ai Subscription Terms, 2026/12] Z.ai. “Subscriptions, Fees, and Payment.” Z.AI Developer Document. https://docs.z.ai/legal-agreement/subscription-terms
[Z.ai Usage Policy, 2026/12] Z.ai. “Usage Policy.” Z.AI Developer Document. https://docs.z.ai/devpack/usage-policy
[Z.ai API Key Management, 2026/12] Z.ai. “API Key Management Guide.” Z.AI Developer Document. https://docs.z.ai/devpack/notice/api-key-management
[Z.ai Team Plan, 2026/12] Z.ai. “Team Plan Benefits.” Z.AI Developer Document. https://docs.z.ai/devpack/teamplan
[Z.ai Supported Tools, 2026/12] Z.ai. “Tool Integration.” Z.AI Developer Document. https://docs.z.ai/devpack/tool/others
[OpenAI Services Agreement, 2026/12] OpenAI. “OpenAI Services Agreement.” https://openai.com/policies/services-agreement/
[OpenAI Service Terms, 2026/12] OpenAI. “Service terms.” https://openai.com/policies/service-terms/
[OpenAI Terms of Use, 2026/12] OpenAI. “Terms of Use.” https://openai.com/policies/row-terms-of-use/
[OpenAI API keys, 2026/12] OpenAI. “API keys and service accounts.” https://developers.openai.com/api/docs/guides/api-keys
[OpenAI SIWC Quickstart, 2026/12] OpenAI. “Quickstart — Sign in with ChatGPT.” https://developers.openai.com/siwc/quickstart
[OpenAI SIWC open-source, 2026/12] OpenAI. “ChatGPT plan usage in your open-source app.” https://developers.openai.com/siwc/token-sharing-open-source
[OpenAI SIWC limitations, 2026/12] OpenAI. “Preview behavior and limitations.” https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations
[OpenAI API credits, 2026/12] OpenAI. “API credits for ChatGPT subscribers.” https://developers.openai.com/api/docs/guides/chatgpt-api-credits
[Google Cloud Terms, 2026/12] Google Cloud. “Google Cloud Platform Terms of Service.” https://cloud.google.com/terms
[Google Service Specific Terms, 2026/12] Google Cloud. “Service Specific Terms.” https://cloud.google.com/terms/service-terms
[Google services list, 2026/12] Google Cloud. “Services.” https://cloud.google.com/terms/services
[Google data residency, 2026/12] Google Cloud. “Data residency.” https://cloud.google.com/terms/data-residency
[Google service accounts, 2026/12] Google Cloud. “Service accounts overview.” https://docs.cloud.google.com/iam/docs/service-account-overview
[Google service account best practices, 2026/12] Google Cloud. “Best practices for using service accounts securely.” https://docs.cloud.google.com/iam/docs/best-practices-service-accounts
[Google key best practices, 2026/12] Google Cloud. “Best practices for managing service account keys.” https://docs.cloud.google.com/iam/docs/best-practices-for-managing-service-account-keys
[openbot provider-terms, 2026/12] openbot-hub. “Provider terms.” https://github.com/openbot-hub/openbot/blob/main/docs/provider-terms.md
