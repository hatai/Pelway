#!/usr/bin/env bash
# 実行環境の egress 制限のホスト側担保（Issue #389）の技術仕様の
# 必須文言を固定するテスト。
# 位置づけ: このスクリプトは「必須文言が技術仕様に存在する」という観測可能な
# 事実だけを確かめる決定的な検査（wording pin）であり、受け入れ条件の意味や仕様の整合性は評価しない
# （AGENTS.md「LLM judges」: 自然言語の意味の評価は rubric 付きの LLM judge が担い、
# 決定的な検査は観測可能な効果に限る。語句が残っていれば矛盾した記述でも通るため、
# 意味の確認は PR 本文での引用と skill review-pr のレビューで行う）。
# 文言を変えるときはこのテストと同じ PR で直す。
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
failures=()

# check <name> <file> <pattern...> — すべての pattern が file にあれば合格。
check() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if ! grep -qF "$p" "$ROOT/$file"; then
      failures+=("$name: $file に無い: $p")
    fi
  done
}

# absent <name> <file> <pattern...> — どの pattern も file に無ければ合格。
absent() {
  local name="$1" file="$2"
  shift 2
  local p
  for p in "$@"; do
    if grep -qF "$p" "$ROOT/$file"; then
      failures+=("$name: $file に残っている: $p")
    fi
  done
}

# 条件1: 技術仕様のホスト側 egress の節が、既定拒否を方式として書いている。
check cond1_default_deny docs/technical.md \
  '方式（内部 network と egress gateway による既定拒否）' \
  '許可した egress gateway 以外は外へ出られない' \
  'task sandbox は `pelway-sandbox-internal` にだけ接続する' \
  'task sandbox には privileged や NET_ADMIN を与えません' \
  'egress gateway だけが `pelway-sandbox-internal` と `pelway-egress-external` の両方だけに接続する'

# 条件2: ブロックリストを「公開インターネットには出られる」不変の性質としては書いていない。
absent cond2_no_public_internet_invariant docs/technical.md \
  '公開インターネットには出られるが' \
  '方式（ブロックリストによるホスト側の担保）'

# 条件3: 許可する出口の管理方法が書かれている。host 側は egress gateway という出口 role
# だけを持ち、最終あて先の許可はアプリ側（#182）が持つ。
check cond3_gateway_management docs/technical.md \
  'host 側が管理する許可は egress gateway という出口 role だけ' \
  '最終あて先の許可は #182'

# 条件4: rootless Podman（pasta / slirp4netns）で効くことと、パケットが規則に届く経路。
check cond4_rootless_path docs/technical.md \
  'rootless Podman（pasta / slirp4netns）でも効く' \
  'パケットは sandbox network の内部 bridge までで、pasta / slirp4netns には届かない' \
  'egress gateway 側の network namespace からだけ pasta / slirp4netns 経由で外へ出る'

# 条件5: Linux Docker Engine だけを前提にした MVP の記述が残っていない。
absent cond5_no_docker_only_mvp docs/technical.md \
  'Linux Docker Engine の構成では MVPでも本節のホスト側担保がそのまま効きます'

# 条件6: smoke の観点が、許可していない公開あて先を含む直接通信の遮断と、
# egress gateway への通信の成立を合格条件にしている。IPv6 の抜け道も見る。
check cond6_smoke docs/technical.md \
  '公開 IPv4 あて先への直接通信が遮断される' \
  '公開 IPv6 あて先への直接通信が遮断される' \
  'egress gateway への通信は通る' \
  'task sandbox から外部名の名前解決が成功しないこと（runtime 内蔵 DNS が上流へ転送しないこと）'

# 条件7: offline / CI の検査として、既定拒否の規則を出力するスクリプトと
# そのテスト名が書かれている。
check cond7_offline_rules docs/technical.md \
  'scripts/egress-host-default-deny print-plan' \
  'scripts/tests/egress-host-default-deny.test.sh'

# §4 の概要も、方式をファイアウォールではなく network 構成と呼ぶ。
check cond8_summary_network_topology docs/technical.md \
  'ホスト側の network 構成でも担保します'
absent cond8_summary_not_firewall docs/technical.md \
  'ホスト側のファイアウォールでも担保します'

# v0.7 本文側も同じ topology と矛盾しない。
check cond9_v07_local_dev docs/technical/v0.7/body/05-local-dev.md \
  'task sandboxはsandbox-internalだけに接続し' \
  'egress gatewayだけがsandbox-internalとegress-externalを結ぶ'
check cond9_v07_domestic docs/technical/v0.7/body/10-domestic-only.md \
  'ホスト・VM・containerのnetwork境界と限定proxyで強制する' \
  'task sandboxは内部networkだけに接続し'

# Docker の internal network は外部 egress を止めても、rootful bridge の host 到達まで無条件に消せない。runtime 差を隠さない。
check cond10_runtime_host_limit docs/technical.md \
  'rootless Podman では、ホストとクラウドメタデータへの直接通信が遮断される' \
  'Docker Engine では、rootful bridge network の host bridge 上のサービスへの直接到達を topology だけでは遮断できません' \
  'host / DB / runtime API への隔離は別の制御が必要'

# 方式変更で残した文脈（出典、#183、多層、外部提供元の未決事項）を pin する。
check cond11_carried_context docs/technical.md \
  'Paddock（vakovalskii/paddock）' \
  'BotBox（reoring/botbox）' \
  '#183 のテスト分類の「ホストの安全装置」枠に接続' \
  'この多層により' \
  '提供元が外部（E2B 等）'

# DNS の非転送は runtime 版に依存する前提であり、実機プローブで確かめる。
check cond12_dns_runtime_version docs/technical.md \
  'この性質は runtime の挙動に依存します' \
  'CVE-2024-29018 の修正版（26.0.0 / 25.0.5 / 23.0.11 以降）を前提とし、実機プローブで確かめます'

if ((${#failures[@]})); then
  printf 'FAIL: %s\n' "${failures[@]}" >&2
  exit 1
fi
echo "egress-host-docs: ok"
