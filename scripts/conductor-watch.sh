#!/usr/bin/env bash
# 指揮役の見張り: T3 スレッドの状態の変化と、agent/ ブランチの PR の変化を 1 行ずつ標準出力に出す。
# 巡回のたびに、巡回状態の補助記録（対象ごとの誰待ちか・待ち始めた時刻・次の担当・次回確認時刻・最終更新時刻）を
# 共有 git dir（--git-common-dir）内の pelway/patrol-state.json に更新する。正本は GitHub Issues／Projects で、
# 記録と GitHub の実状態が食い違うときは GitHub を正として記録を直す（runbook の「巡回状態の補助記録」）。
# 見張り自身の状態は $XDG_STATE_HOME/pelway/conductor-watch/ に置く（セッションの一時フォルダに置かない）。
# 巡回のたびに、ボード Status 更新の書き込みキュー（$PELWAY_BOARD_QUEUE_DIR、既定
# /tmp/pelway-board-queue）の *.json を処理する。キューの形式と結果の見方は
# runbook の「ボード Status 更新キュー」。実行するのは gh project の読み取り
# （view・field-list・item-list）と item-edit だけで、人間名義の gh が使われる
# （エージェント環境から人間名義 gh は使えないため、ホスト側のこの常駐で処理する）。
# 巡回のたびに（間隔の制御あり）、人間名義の gh でボードを読み、Todo の並び順と
# 各カードの Status などをスナップショット JSON（$PELWAY_BOARD_SNAPSHOT、既定
# $XDG_STATE_HOME/pelway/conductor-watch/board-snapshot.json）に書き出す（runbook の「ボード読み取り
# スナップショット」。指揮役はそれを scripts/board-snapshot-read で読む）。
# 取得に失敗した巡回は前の書き出しを残す（消さない・空にしない）。
# GitHub への書き込みはほかに 1 つだけ: needs-decision が 15 分決まらず指揮役が動いていない Issue に、scripts/agent-gh dev で
# コメントを書き、needs-decision を needs-human に替える（Issue #602。runbook の「指揮役の定期巡回（スケジュール起床）」）。
# 使い方: scripts/conductor-watch-ensure.sh で起動する（冪等の起動入口。止めるまで 30 秒ごとに見る）
D="${XDG_STATE_HOME:-$HOME/.local/state}/pelway/conductor-watch"; mkdir -p "$D"
Q="${PELWAY_BOARD_QUEUE_DIR:-/tmp/pelway-board-queue}"; mkdir -p "$Q"
# ボード読み取りスナップショットの書き出し先（runbook の「ボード読み取りスナップショット」）。
# 既定は見張りの状態ディレクトリ。共有の /tmp とは違い、sandbox からは読み取り専用で
# 見えるため、エージェントは書き出しを偽装できない（slots.json と同じ経路）。
# PELWAY_BOARD_SNAPSHOT を空にすると書き出し自体を止める（テスト用。
# 人間名義の gh を呼ばせない）。
SNAP="${PELWAY_BOARD_SNAPSHOT-${XDG_STATE_HOME:-$HOME/.local/state}/pelway/conductor-watch/board-snapshot.json}"
# 一覧の 1 回の取得上限。件数が上限に達した巡回は打ち切りの可能性があるため、
# python 側で巡回状態を更新しない（窓外の対象を消したり誤判定したりしない）。
IL=1000; PL=1000
cd "$(dirname "$0")/.." || exit 1
# 巡回状態の補助記録（patrol-state.json）の置き場は、リポジトリの共有 git dir
# （git rev-parse --git-common-dir）内の pelway/。worktree の sandbox 内の指揮役は
# 共有 git dir には書き込めるが ~/.local/state には書けないため（Issue #477）、
# git の管理対象外のこの場所を主 checkout・worktree・指揮役で共有する。
# PELWAY_PATROL_STATE で差し替えられる（テスト用）。
P="${PELWAY_PATROL_STATE:-}"
if [[ -z "$P" ]]; then
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
    || { echo "conductor-watch.sh: git common dir を解決できません" >&2; exit 1; }
  P="$common/pelway/patrol-state.json"
fi
# 旧置き場（$XDG_STATE_HOME/pelway/patrol-state.json）が残っていて新置き場に何も無い（symlink・FIFO も無い）
# ときは、中身をそのまま引き継ぐ（旧ファイルは残るので、新置き場に何も無い起動のたびに写し直す。sandbox 内の指揮役は旧置き場に書けない）。新置き場は sandbox の
# 中から置き換えられるため、親ディレクトリ（既定は共有 git dir の pelway/）は巡回の open_ps_dir と同じく作って、
# 信頼できる基点（その 1 つ上。既定は git が解決した共有 git dir）から symlink をたどらずに開いて確かめ、
# 移行先はそのファイル記述子を基準に O_EXCL|O_NOFOLLOW・0600 で作る。旧置き場は種類を確かめ、通常ファイルだけを
# 巡回の read_ps と同じ検査（symlink をたどらず・FIFO で待たず・4 MiB 以下）で読む（ソケットなど開くと失敗する
# 種類で見張りを止めない）。親ディレクトリを確かめられないときは移行しない（巡回がその回ごとに確かめ直す。Issue #699）。
# 親ディレクトリは巡回の open_ps_dir が作るため、置き場が旧置き場と同じときはここでは何もしない。
P_OLD="${XDG_STATE_HOME:-$HOME/.local/state}/pelway/patrol-state.json"
if [[ "$P" != "$P_OLD" ]]; then
  python3 -I - "$P_OLD" "$P" <<'PY' || { echo "conductor-watch.sh: patrol-state の移行に失敗しました" >&2; exit 1; }
import errno, os, stat, sys
old, new = sys.argv[1], sys.argv[2]
PS_MAX = 4194304  # 巡回の read_ps と同じ読み取り上限（4 MiB）
def open_ps_dir(path):  # 巡回の open_ps_dir と同じ（変えるときは両方を直す）
    base, name = os.path.split(os.path.dirname(os.path.abspath(path)))
    os.makedirs(base, exist_ok=True)
    bfd = os.open(base, os.O_RDONLY | os.O_DIRECTORY)
    try:
        try: os.mkdir(name, dir_fd=bfd)
        except FileExistsError: pass
        dfd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=bfd)
    finally:
        os.close(bfd)
    st = os.fstat(dfd)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.geteuid():
        os.close(dfd); raise OSError("patrol-state dir not usable")
    return dfd
def skip(reason):
    print(f"PATROL-STATE not-migrated {old} reason={reason}", file=sys.stderr); sys.exit(0)
try: dfd = open_ps_dir(new)
except OSError:
    print(f"PATROL-STATE dir-invalid {os.path.dirname(new)}", file=sys.stderr); sys.exit(0)
name = os.path.basename(new)
try:
    os.lstat(name, dir_fd=dfd); sys.exit(0)  # 新置き場に何かある（symlink・FIFO を含む）: 引き継がない
except FileNotFoundError: pass
try: st = os.lstat(old)
except FileNotFoundError: sys.exit(0)
if stat.S_ISLNK(st.st_mode): skip("symlink")
if not stat.S_ISREG(st.st_mode): skip("not-regular")  # ソケット・FIFO・デバイスなど
try:
    fd = os.open(old, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
except OSError as e:
    if e.errno in (errno.ELOOP, errno.ENXIO): skip("not-regular")  # 確かめた後に差し替えられた
    if e.errno == errno.ENOENT: sys.exit(0)
    raise
with os.fdopen(fd, "rb") as f:
    if not stat.S_ISREG(os.fstat(f.fileno()).st_mode): skip("not-regular")
    data = f.read(PS_MAX + 1)
if len(data) > PS_MAX: skip("too-large")
try:
    out = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=dfd)
except FileExistsError:
    sys.exit(0)  # 確かめた後に何かが置かれた: 引き継がない
with os.fdopen(out, "wb") as f: f.write(data)
print(f"PATROL-STATE migrated {old} -> {new}", file=sys.stderr)
PY
fi
# 指揮役スレッドの登録ファイル（pelway-agent-watch --register が書く。docs/dev-environment.md の「pitchfork について」）。
# needs-decision の格上げで指揮役が動いているかの判定に使う。PELWAY_CONDUCTOR_FILE で差し替えられる（テスト用）。
C="${PELWAY_CONDUCTOR_FILE:-$HOME/.config/pelway-agent-notify/conductor-thread-id}"
# t3 CLI の解決: 実行中の T3 サーバー（~/.t3/wsl-runtime 配下のバイナリ）と同じ実行ファイルを
# 優先する。PATH の t3（~/.local/bin/t3 など）は版番号が同じでも、サーバーが所有する
# ~/.t3/userdata へのアクセスが ServerOwnsDatabaseError で拒否されることがある（ビルド差）。
# T3_BIN 環境変数で明示指定したときは解決しない（テストのモック差し替えに使う）。
# サーバーが見つからないときは PATH の t3 を使う。
T3_BIN="${T3_BIN:-}"
if [[ -z "$T3_BIN" ]]; then
  T3_BIN="$(command -v t3 || true)"
  for exe in /proc/[0-9]*/exe; do
    link="$(readlink "$exe" 2>/dev/null || true)"
    case "$link" in
      */.t3/wsl-runtime/*/t3) T3_BIN="$link"; break ;;
    esac
  done
fi
# スナップショットの取得間隔はプロセスの中の記憶だけで管理する。
# 前の書き出しの内容は鮮度の判定に使わない（置き場の取り違えへの多層防御。
# 使うと、偽の fetched_at で取り直しが止まりうる）。
snap_last_fetch=0
while true; do
  # threads.json は python 側で取得の成功を確かめてから差し替える（失敗で前回の一覧を消さない）。
  # T3 の失敗はスレッドに基づく判定をせず（格上げは判定しない）、Issue・PR の失敗は patrol-state.json を書き換えない（Issue なら DECISION の検知もしない）
  # T3 一覧の取得開始時刻も記録する（SLOTS の記録の時刻は、使用数の根拠のうち最も古い
  # 取得開始時刻にする）。記録に失敗した回は、前回の値が読めるまま残っていても渡さない。
  tat="$(if [[ -n "${PELWAY_WATCH_NOW:-}" && -r "$PELWAY_WATCH_NOW" ]]; then cat "$PELWAY_WATCH_NOW"; else date +%s; fi)"
  if printf '%s' "$tat" > "$D/threads-at"; then PELWAY_WATCH_THREADS_AT="$tat"; else PELWAY_WATCH_THREADS_AT=""; fi
  "$T3_BIN" thread list --json > "$D/threads.json.new" 2> "$D/threads.err"; trc=$?
  # GitHub からの取得に失敗したらファイルを消す（空の実状態と区別する。python 側で取得失敗と扱い、
  # 巡回状態の記録を書き換えさせない）。
  # SLOTS の記録の時刻の一部に使う Issue 一覧の取得開始時刻（同上）。
  iat="$(if [[ -n "${PELWAY_WATCH_NOW:-}" && -r "$PELWAY_WATCH_NOW" ]]; then cat "$PELWAY_WATCH_NOW"; else date +%s; fi)"
  if printf '%s' "$iat" > "$D/issues-at"; then PELWAY_WATCH_ISSUES_AT="$iat"; else PELWAY_WATCH_ISSUES_AT=""; fi
  export PELWAY_WATCH_THREADS_AT PELWAY_WATCH_ISSUES_AT
  scripts/agent-gh dev issue list --state all --limit "$IL" --json number,state,labels > "$D/issues.json" 2>/dev/null || rm -f "$D/issues.json"
  scripts/agent-gh dev pr list --state all --limit "$PL" --json number,state,isDraft,headRefName,headRefOid,reviewDecision,statusCheckRollup,author,isCrossRepository,closingIssuesReferences > "$D/prs.json" 2>/dev/null || rm -f "$D/prs.json"
  # ラベルイベント（issues/events は PR のラベルイベントも含む）。付け外しの裏付け検査
  # （runbook の「1. 役割と触ってよい範囲」）に使う。取得に失敗したらファイルを消す
  # （python 側で取得失敗と扱い、前回の処理済み ID を保つ）。
  scripts/agent-gh dev api "/repos/hatai/Pelway/issues/events?per_page=100" > "$D/label-events.json" 2>/dev/null || rm -f "$D/label-events.json"
  python3 -I - "$D" "$P" "$IL" "$PL" "$C" "$trc" "$T3_BIN" <<'PY'
import json, sys, time, os, re, secrets, stat, subprocess, tomllib
from datetime import datetime, timedelta
from fnmatch import fnmatchcase
d = sys.argv[1]; sp = os.path.join(d, "state.json")
# スレッド名の形式（skill command-team の「スレッド名」）。指揮役が作ったスレッドだけを見る。
TITLE = [re.compile(r"^\[実装\] #\d+ \S"), re.compile(r"^\[レビュー\] PR #\d+ \S"), re.compile(r"^\[(?!実装\]|レビュー\])[^\]\s]+\] \S")]
def title_ok(t): return any(r.search(t) for r in TITLE)
try: prev = json.load(open(sp))
except Exception: prev = None
cur = {"threads": {}, "prs": {}, "since": {} if prev is None else prev.get("since", {}),
       "badtitle": [] if prev is None else prev.get("badtitle", []),
       "label_seen": [] if prev is None else prev.get("label_seen", []),
       "due_warned": {} if prev is None else prev.get("due_warned", {}),
       "stall_notified": {} if prev is None else prev.get("stall_notified", {}),
       "decision_warned": {} if prev is None else prev.get("decision_warned", {}),
       "shared_notified": {} if prev is None else prev.get("shared_notified", {}),
       "heartbeat_at": 0 if prev is None else prev.get("heartbeat_at", 0),
       "thread_list": None if prev is None else prev.get("thread_list"),
       "pending_sends": None if prev is None else prev.get("pending_sends"),
       "ps_write_skipped": None if prev is None else prev.get("ps_write_skipped"),
       "slots": None if prev is None else prev.get("slots")}
# ラベル操作の裏付け検査（Issue #405、2026-11-17 の要件変更）。actor だけでは判定しない
# （エージェントが hatai のトークンで gh を動かすと、タイムラインの actor が hatai に
# なることがあるため）。needs-human の解除を、イベント時刻の前
# LABEL_BACKUP_HOURS 時間以内の同じ Issue・PR への hatai 本人のコメント（指示の記録）と
# 突き合わせ、裏付けが無ければ「出どころ不明」として LABEL unbacked 行を出す。
# 指揮役と T3 スレッドの操作記録との突き合わせは巡回が行う
# （runbook の「指揮役の定期巡回（スケジュール起床）」）。
LABEL_BACKUP_HOURS = 24
LABEL_BACKING_AUTHOR = "hatai"
# Grok Bot も hatai の名義で書くので、needs-human の解除では Grok Bot 自身の決定のコメントを裏付けに数えない（Issue #602）
GROKBOT_DECISION_MARK = "<!-- grokbot-decision -->"
HUMAN_WAIT_MARK = "<!-- human-wait"
# t3 thread list の取得の判定（Issue #651）。終了コードが 0 で、標準出力が JSON の配列で、
# 各要素がスレッドの形（後の処理が読むフィールドの型を持つ dict）のときだけ成功とし、
# threads.json を差し替える。失敗した巡回は空の一覧として扱い、スレッドに基づく判定
# （THREAD 行・停滞・止まり）をしない。失敗の理由は stderr の空白だけの行を除いた最初の行、無ければ失敗の種類。
def fetch_threads(rc):
    try: out = open(os.path.join(d, "threads.json.new"), "rb").read()
    except Exception: out = b""
    try: err = next((l.strip() for l in open(os.path.join(d, "threads.err"), errors="replace") if l.strip()), "")
    except Exception: err = ""
    if rc != 0: kind = f"exit={rc}"
    elif not out.strip(): kind = "empty"
    else:
        # Python の json は JSON 外のリテラル NaN・Infinity・-Infinity も読む。保存する
        # 一覧の形式としては受け付けないため、読み取りで例外にして失敗側に回す。
        def reject_const(s): raise ValueError(s)
        try: v = json.loads(out, parse_constant=reject_const)
        except Exception: v = None
        # 一覧でも要素がスレッドの形でないものは失敗と同じ扱い。後の処理は "threadId" への
        # 直接アクセス・"title" のスライスと正規表現・"updatedAt" の比較をするため、型が
        # 壊れた一覧を成功として保存すると、スナップショットを差し替えたあと python が
        # 落ちて WATCHER 行も出ずに巡回が止まる。欠落や null のフィールドは後の処理が
        # 空文字・None として扱うので許容する（表示側は "title" を or "" で正規化する）。
        def ok_thread(t):
            return isinstance(t, dict) and isinstance(t.get("threadId"), str) \
                and all(t.get(k) is None or isinstance(t.get(k), str) for k in ("title", "updatedAt", "status"))
        if isinstance(v, list) and all(ok_thread(t) for t in v): return v, None
        kind = "invalid-json"
    return [], err[:120] or kind
threads, thread_err = fetch_threads(int(sys.argv[6]))
if thread_err is None: os.replace(os.path.join(d, "threads.json.new"), os.path.join(d, "threads.json"))
try: issues = json.load(open(os.path.join(d, "issues.json")))
except Exception: issues = None
try: prs = json.load(open(os.path.join(d, "prs.json"))); prs_ok = True
except Exception: prs = []; prs_ok = False
# 巡回の時刻。PELWAY_WATCH_NOW が指すファイルに epoch 秒が書かれていればそれを使う（テスト用）。
try: now = float(open(os.environ["PELWAY_WATCH_NOW"]).read().strip())
except Exception: now = time.time()
# Issue 一覧の取得開始時刻（巡回ループが、今巡回の記録に書けたときだけ環境変数で渡す。
# SLOTS の updated_at に使う）。渡らない回は補わない: 残った古いファイルの値を拾って
# 遅れた取得に新しい時刻を付けないため、status: ok を公開しない。
try: issues_at = float(os.environ["PELWAY_WATCH_ISSUES_AT"])
except Exception: issues_at = None
# T3 のスレッド一覧の取得開始時刻（同じく記録できた回だけ渡る。updated_at は両者の古い方）。
try: threads_at = float(os.environ["PELWAY_WATCH_THREADS_AT"])
except Exception: threads_at = None
# 巡回の印。state.json と slots.json の両方に書き、一致すれば記録が最新の巡回のものと
# 読み手が分かる（公開に失敗した回は state.json の印だけが進む）。
cur["patrol_at"] = now
def stamp(ts): return datetime.fromtimestamp(ts).isoformat(timespec="seconds")
def stampable(ts):  # 地方時の年の範囲を外れる時刻は、読めない since と同じく数に入れないための確かめ
    try:
        stamp(ts); return True
    except Exception:
        return False
def deadline_ts(s):  # ISO 8601 を epoch に読む。読めない値（無い・壊れている）は None
    try:
        return datetime.fromisoformat(str(s).replace("Z", "+00:00")).timestamp()
    except Exception:
        return None
def env_secs(name, default):  # 間隔の環境変数。数値でなければ設定名を警告して既定値に倒す（見張りを止めない）
    v = os.environ.get(name)
    if not v:
        return float(default)
    try:
        return float(v)
    except ValueError:
        print(f"WATCHER bad-config {name}={v} default={int(default)}s", flush=True)
        return float(default)
def safe_to(v):  # watch.log の 1 行に収めるため、宛先はスレッド ID の形に限る（conductor-rebuild の valid_id が受け付ける文字種と長さと同じ。先頭ハイフンの拒否は対象外）
    s = str(v or "")
    return s if re.fullmatch(r"[A-Za-z0-9:_.%-]{1,256}", s) else "invalid"
PS_MAX = 4194304  # patrol-state.json の読み取りの上限（4 MiB）。書き込みの上限は共通の書き込み手順が同じ値で持つ
# 補助記録は sandbox の中からも書ける共有 git dir の中にある。末尾の名前だけを O_NOFOLLOW で開いても、
# 親ディレクトリ（pelway/）が symlink に差し替えられると保存先の外を読み書きするため、ボード Status 更新キューと
# 同じく、親ディレクトリを信頼できる基点（その 1 つ上。既定は git が解決した共有 git dir）から symlink を
# たどらずに開いて、自分の所有のディレクトリであることを確かめ、記録の読み取りはそのファイル記述子を基準に行う。
# 書き戻しは共通の書き込み手順 scripts/patrol-state-update が行い、手順も同じ検査で親を開き直してその記述子を
# 基準に書く（巡回が確かめた時点と手順が使う時点は別のため、パスの受け渡しだけでは足りない）。
# 確かめられない回は記録を読まず（無いものとして扱い）、書き戻さない（Issue #699）。
def open_ps_dir(path):  # 移行の open_ps_dir と同じ（変えるときは両方を直す）
    base, name = os.path.split(os.path.dirname(os.path.abspath(path)))
    os.makedirs(base, exist_ok=True)
    bfd = os.open(base, os.O_RDONLY | os.O_DIRECTORY)
    try:
        try: os.mkdir(name, dir_fd=bfd)
        except FileExistsError: pass
        dfd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=bfd)
    finally:
        os.close(bfd)
    st = os.fstat(dfd)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.geteuid():
        os.close(dfd); raise OSError("patrol-state dir not usable")
    return dfd
ps_name = os.path.basename(sys.argv[2])
try: ps_dfd = open_ps_dir(sys.argv[2])
except OSError: ps_dfd = None
def read_ps():  # read_request と同じく通常ファイル・待ち・量に限る
    return read_named(ps_name)
def read_named(name):  # 同じディレクトリにあるほかの記録（patrol-items.json）も同じ形で読む
    if ps_dfd is None: raise OSError("patrol-state dir not usable")
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=ps_dfd)
    with os.fdopen(fd, "rb") as f:
        st = os.fstat(f.fileno())
        if not stat.S_ISREG(st.st_mode) or st.st_size > PS_MAX:
            raise ValueError("not a regular patrol-state file")
        data = f.read(PS_MAX + 1)  # 確かめの後にファイルが増えても、読み取りは上限で切る
        if len(data) > PS_MAX:
            raise ValueError("not a regular patrol-state file")
        return data
def iso(s):
    try: return datetime.fromisoformat(str(s).replace("Z", "+00:00"))
    except Exception: return None
def agent_gh(*args, stdin=None):  # scripts/agent-gh dev の標準出力。失敗（終了コード・例外）は None
    io = {"input": stdin} if stdin is not None else {"stdin": subprocess.DEVNULL}
    try:
        r = subprocess.run(["scripts/agent-gh", "dev", *args], stdout=subprocess.PIPE,
                           stderr=subprocess.DEVNULL, text=True, timeout=60, **io)
    except Exception: return None
    return r.stdout if r.returncode == 0 else None
def gh_json(*args):
    try: return json.loads(agent_gh(*args))
    except Exception: return None
# 見張りが動いていることを示す行（Issue #504）。HEARTBEAT_SECS ごとに 1 行。
# PELWAY_WATCH_HEARTBEAT_SECS で差し替えられる（テスト用）。
HEARTBEAT_SECS = env_secs("PELWAY_WATCH_HEARTBEAT_SECS", 600)
hb = now - (cur["heartbeat_at"] or 0) >= HEARTBEAT_SECS
if hb:
    print(f"HEARTBEAT at={stamp(now)}", flush=True)
    cur["heartbeat_at"] = now
# 未配送のスレッド指示（patrol-state.json の pending_thread_sends）の滞留（Issue #669）。
# MCP の send 系障害などで配信されないままの指示を、最古の since からの経過が
# PENDING_SENDS_SECS（既定 30 分。PELWAY_WATCH_PENDING_SENDS_SECS で上書きできる）を
# 超えたら知らせる。配列が空・キーが無い・patrol-state.json が読めないときは滞留なしとして
# 扱う（since を読めない要素は数に入れず、誤検知で止まらない）。滞留の間は HEARTBEAT_SECS
# ごとに知らせ直し、解消（配列が空になるか最古の since が新しい値に変わる）で回復の行を
# 1 つ出す。巡回状態（GitHub の一覧）の成否にかかわらず毎巡回動かす。
PENDING_SENDS_SECS = env_secs("PELWAY_WATCH_PENDING_SENDS_SECS", 1800)
try:  # 検知の失敗で巡回の後段を止めない（誤検知で止まらない方針と同じ）
    oldest, pend_cnt, pend_to = None, 0, ""
    try:
        psw = json.loads(read_ps())
        pend_arr = psw.get("pending_thread_sends")
    except Exception:
        pend_arr = None
    if isinstance(pend_arr, list):
        for e in pend_arr:
            if not isinstance(e, dict): continue
            ts = deadline_ts(e.get("since"))
            if ts is None or not stampable(ts): continue
            pend_cnt += 1
            if oldest is None or ts < oldest:
                oldest, pend_to = ts, safe_to(e.get("to"))
    pend = cur["pending_sends"] if isinstance(cur["pending_sends"], dict) else None
    if oldest is not None and now - oldest > PENDING_SENDS_SECS:
        if pend is None or pend.get("since") != oldest:
            if pend is not None:
                print(f"WATCHER pending-sends-recovered since={stamp(pend['since'])} after={int(now - pend['since'])}s", flush=True)
            pend = {"since": oldest, "notified_at": now}
            print(f"WATCHER pending-sends-stalled since={stamp(oldest)} for={int(now - oldest)}s count={pend_cnt} oldest_to={pend_to}", flush=True)
        elif now - pend["notified_at"] >= HEARTBEAT_SECS:
            pend["notified_at"] = now
            print(f"WATCHER pending-sends-still-stalled since={stamp(oldest)} for={int(now - oldest)}s count={pend_cnt} oldest_to={pend_to}", flush=True)
    elif pend is not None:
        print(f"WATCHER pending-sends-recovered since={stamp(pend['since'])} after={int(now - pend['since'])}s", flush=True)
        pend = None
    cur["pending_sends"] = pend
except Exception as ex:
    print(f"WATCHER pending-sends-error {type(ex).__name__}", flush=True)
# スレッド一覧の取得の状態は ok（thread_list が None）か failing の 2 つ。failing の間は
# 失敗の始まりから HEARTBEAT_SECS ごとに知らせ直す（HEARTBEAT の行とは別に数える）。
tl = cur["thread_list"]
if thread_err is None:
    if tl: print(f"WATCHER thread-list-recovered since={stamp(tl['fail_since'])} after={int(now - tl['fail_since'])}s", flush=True)
    tl = None
elif tl is None:
    tl = {"fail_since": now, "notified_at": now, "reason": thread_err}
    print(f"WATCHER thread-list-failed since={stamp(now)} reason={thread_err}", flush=True)
else:
    tl["reason"] = thread_err
    if now - tl["notified_at"] >= HEARTBEAT_SECS:
        tl["notified_at"] = now
        print(f"WATCHER thread-list-still-failing since={stamp(tl['fail_since'])} for={int(now - tl['fail_since'])}s reason={thread_err}", flush=True)
cur["thread_list"] = tl
for t in threads:
    tid, s = t["threadId"], t.get("status")
    cur["threads"][tid] = s
    if prev is not None and prev["threads"].get(tid) != s:
        print(f"THREAD {s} {tid} prev={prev['threads'].get(tid)} {(t.get('title') or '')[:40]}", flush=True)
    title = t.get("title") or ""
    # 古い終わったスレッドは数えない（次に操作するときに直す）。動いているものと新しく現れたものだけを見る。
    active = s in ("running", "starting", "preparing") or (prev is not None and tid not in prev["threads"])
    if t.get("createdBy") == "agent" and not t.get("archived") and active and not title_ok(title):
        if tid not in cur["badtitle"]:
            cur["badtitle"].append(tid)
            print(f"THREAD bad-title {tid} {title[:40]}", flush=True)
    elif tid in cur["badtitle"]:
        cur["badtitle"].remove(tid)
    # 停滞: 実行中のまま、スレッドの手順の数（itemCount）が 45 分変わらない。
    ic = t.get("itemCount")
    last = cur["since"].get(tid)
    if not isinstance(last, dict): last = None
    if s == "running":
        if not last or last.get("items") != ic:
            cur["since"][tid] = {"items": ic, "at": now, "warned": False}
        elif now - last["at"] > 2700 and not last.get("warned"):
            last["warned"] = True
            print(f"THREAD stalled-45m {tid} {(t.get('title') or '')[:40]}", flush=True)
    else:
        cur["since"].pop(tid, None)
DEPENDENCY_BOT_LOGINS = {"dependabot[bot]", "app/dependabot", "renovate[bot]", "app/renovate"}

def fleet_external_candidate(pr):
    login = (pr.get("author") or {}).get("login")
    if login == "app/pelway-dev" or login in DEPENDENCY_BOT_LOGINS: return False
    if pr.get("isCrossRepository") is not False: return False
    refs = pr.get("closingIssuesReferences") or []
    ours = [r for r in refs if isinstance(r, dict)
            and ((r.get("repository") or {}).get("owner") or {}).get("login") == "hatai"
            and (r.get("repository") or {}).get("name") == "Pelway"]
    return len(ours) == 1

for pr in prs:
    external = fleet_external_candidate(pr)
    if not (pr.get("headRefName") or "").startswith("agent/") and not external: continue
    ch = {(c.get("name") or c.get("context")): (c.get("conclusion") or c.get("state") or c.get("status") or "") for c in (pr.get("statusCheckRollup") or [])}
    v = ",".join(f"{k}={ch[k]}" for k in sorted(ch) if k and ("verify" in k or "pr-size" in k))
    key = f"{pr['state']}|draft={pr['isDraft']}|review={pr.get('reviewDecision')}|{v}"
    if external:
        sep = "" if key.endswith("|") else ","
        key = f"{key}{sep}sha={(pr.get('headRefOid') or '')[:7]}"
    n = str(pr["number"]); cur["prs"][n] = key
    if prev is not None and prev["prs"].get(n) != key and (n in prev["prs"] or pr["state"] == "OPEN"):
        print(f"PR #{n} {pr['headRefName']} {key}", flush=True)
# ラベルイベントの裏付け検査。初回観測と label_seen を持たない旧状態からの更新は
# 基準化だけ（過去のイベントを遡って報告しない）。events・comments の取得に失敗した
# イベントは処理済みにせず、次の巡回で再試行する（誤報しない）。
try: levs = json.load(open(os.path.join(d, "label-events.json")))
except Exception: levs = None
if not isinstance(levs, list): levs = None
if levs is not None:
    comments_cache = {}
    def human_backed(num, t, skip_mark=None):
        # num の Issue・PR のコメントから t の前 LABEL_BACKUP_HOURS 時間〜t の hatai のコメント（指示の記録。判断待ち記録と skip_mark を除く）を探す。取得失敗は None（判定の延期）
        if num not in comments_cache:
            cs = gh_json("api", f"/repos/hatai/Pelway/issues/{num}/comments?per_page=100&sort=created&direction=desc")
            comments_cache[num] = cs if isinstance(cs, list) else None
        cs = comments_cache[num]
        if cs is None: return None
        for c in cs:
            if (c.get("user") or {}).get("login") != LABEL_BACKING_AUTHOR: continue
            body = c.get("body") or ""
            if (body.splitlines() or [""])[0].startswith(HUMAN_WAIT_MARK): continue
            if skip_mark and skip_mark in body: continue
            ct = iso(c.get("created_at"))
            if ct is not None and t - timedelta(hours=LABEL_BACKUP_HOURS) <= ct <= t:
                return True
        return False
    done = set(cur["label_seen"])
    if prev is not None and "label_seen" in prev:
        for e in levs:
            if not isinstance(e, dict): continue
            evid = e.get("id")
            if evid is None or evid in done: continue
            kind, lab = e.get("event"), ((e.get("label") or {}).get("name") or "")
            # 検査対象: needs-human の解除だけ（付与はエスカレーションで日常的）
            if not (kind == "unlabeled" and lab == "needs-human"):
                done.add(evid); continue
            iss = e.get("issue") if isinstance(e.get("issue"), dict) else {}
            num, t = iss.get("number"), iso(e.get("created_at"))
            if num is None or t is None:
                done.add(evid); continue
            backed = human_backed(num, t, GROKBOT_DECISION_MARK)
            if backed is None: continue  # comments 取得失敗: 次の巡回で再試行
            if not backed:
                actor = ((e.get("actor") or {}).get("login") or "")
                what = f"PR #{num}" if iss.get("pull_request") else f"issue #{num}"
                print(f"LABEL unbacked {kind} {lab} {what} at={e.get('created_at')} by={actor}", flush=True)
            done.add(evid)
    else:
        done.update(e.get("id") for e in levs if isinstance(e, dict))
    cur["label_seen"] = [e.get("id") for e in levs if isinstance(e, dict) and e.get("id") in done]
# needs-decision（指揮役への routing を伴う決定待ちの印）が最新の labeled から DECISION_SECS たっても外れない Issue を DECISION overdue で知らせ（同じ labeled_at に 1 回）、指揮役が動いていなければ needs-human に格上げする（#602）
DECISION_SECS = 15 * 60
ESCALATION_MARK = "<!-- conductor-watch-escalation -->"
ESCALATION_AUTHOR = "pelway-dev[bot]"
# 格上げの段の記録（Issue 番号 → labeled_at・stage・seen・reason）。どこで止まっても次の周が照合できるよう、段が変わるたびにその場で置き換える
EP = os.path.join(d, "escalation.json")
try: esc = {k: v for k, v in json.load(open(EP)).items() if isinstance(v, dict)}
except Exception: esc = {}
def store():
    with open(EP + ".tmp", "w") as f: json.dump(esc, f)
    os.replace(EP + ".tmp", EP)
def remember(n, lt, stage, **more): esc[n] = {"labeled_at": lt, "stage": stage, **more}; store()
def all_pages(path):  # --paginate --slurp の応答（ページの配列）を 1 つの一覧にする。取得失敗は None
    data = gh_json("api", path, "--paginate", "--slurp")
    if not isinstance(data, list) or not all(isinstance(p, list) for p in data): return None
    return [x for p in data for x in p if isinstance(x, dict)]
def registered_thread():
    # 登録ファイルの 1 行目（スレッド ID）。無い・空・通常のファイルでない（symlink・FIFO）ときは ""、ほかの理由で読めないときは None（判定の保留）。
    # O_NOFOLLOW|O_NONBLOCK と fd での種類・所有者の確認は pelway-agent-watch の read_conductor_file、1 行目の trim は parse_conductor_file と同じ（通常でないファイルを不在・UTF-8 を置き換えて読む点だけ違う）
    p = sys.argv[5]
    try:
        fd = os.open(p, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError: return ""
    except OSError:
        try: return None if stat.S_ISREG(os.lstat(p).st_mode) else ""
        except OSError: return None
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode): return ""
        if st.st_uid != os.geteuid(): return None
        return os.read(fd, 4096).decode("utf-8", "replace").split("\n", 1)[0].strip()
    except OSError: return None
    finally: os.close(fd)
def conductor_absence():  # 指揮役が T3 のスレッドとして動いていないと確かめられたときだけ理由の語（ほかは None）
    tid = registered_thread()
    if tid is None: return None
    if not tid: return "no-registration"
    th = next((t for t in threads if isinstance(t, dict) and t.get("threadId") == tid), None)
    if th is None: return "thread-missing"
    return "thread-archived" if th.get("archived") else None
def events(n): return all_pages(f"/repos/hatai/Pelway/issues/{n}/events?per_page=100")  # 全ページ。取得失敗は None
def label_events(evs, label):  # evs のうち label の付け外しのイベント（GitHub が返す古い順のまま）
    return [e for e in evs or [] if e.get("event") in ("labeled", "unlabeled") and (e.get("label") or {}).get("name") == label]
def last_event(es): return (es or [{}])[-1].get("event")
def open_labeling(evs):  # needs-decision の今の付与の時刻。最後の付け外しが外したもの・見つからない・時刻が読めないときは None
    last = (label_events(evs, "needs-decision") or [{}])[-1]
    return last.get("created_at") if last.get("event") == "labeled" and iso(last.get("created_at")) else None
def escalate(n, lt, reason):
    # 3 段（通知 → needs-human の付与 → needs-decision の解除）は runbook の格上げの項どおり。各段は記録と書く直前の読み直し（events・Issue・events）だけで決め、読み取りに失敗した周は書かない
    body = (f"{ESCALATION_MARK}\n@hatai `needs-decision` が付いた時刻 {lt} から 15 分決まらず、"
            "指揮役が動いていないため `needs-human` に替えました。")
    steps = {None: ("comment", ["issue", "comment", n, "--body-file", "-"], None, "commented"),
             "commented": ("label", ["issue", "edit", n, "--add-label", "needs-human"], "adding", "added"),
             "added": ("label", ["issue", "edit", n, "--remove-label", "needs-decision"], None, "removed")}
    add_tried = False
    while True:
        rec = esc.get(n) if (esc.get(n) or {}).get("labeled_at") == lt else {}
        recorded = rec.get("stage")
        stage = recorded
        if stage not in (None, "commented", "adding", "added"): return  # held・removed: この labeled_at にはもう書かない
        if stage is None:
            cs = all_pages(f"/repos/hatai/Pelway/issues/{n}/comments?per_page=100")
            if cs is None: return
            # 通知の重複を防ぐだけの確かめ（実装担当も同じ名義で書くので、ラベルの操作や保留の判定の根拠にはしない）
            if any((c.get("user") or {}).get("login") == ESCALATION_AUTHOR and c.get("body") == body for c in cs): stage = "commented"
        evs = events(n)
        iss = gh_json("api", f"/repos/hatai/Pelway/issues/{n}") if evs is not None else None
        if not isinstance(iss, dict): return
        evs = events(n)  # Issue の読み直しの間に外して付け直された付与を、古い付与のまま扱わない
        if evs is None: return
        labs = {l.get("name") for l in (iss.get("labels") or []) if isinstance(l, dict)}
        # Issue の読み取りとの間の付け外し・開閉は最後の events の方が新しい: events の最後のイベントで確かめ直す
        open_ = iss.get("state") == "open" and last_event([e for e in evs if e.get("event") in ("closed", "reopened")]) in (None, "reopened")
        if not open_ or "needs-decision" not in labs or open_labeling(evs) != lt: return
        nh = label_events(evs, "needs-human")
        human = "needs-human" in labs or bool(nh and nh[-1]["event"] == "labeled")
        if stage == "adding":
            new = [e for e in label_events(evs, "needs-human") if isinstance(e.get("id"), int) and e["id"] > rec.get("seen", 0)]
            if any(e["event"] == "labeled" and (e.get("actor") or {}).get("login") == ESCALATION_AUTHOR for e in new):
                remember(n, lt, "added", reason=reason)
                stage = "added"  # 自分の名義で付いた。その後に人間が外していても付け直さず、needs-decision を外す
            elif new: stage = "held"  # 試行の後にほかの誰かが付け外しした: 出どころを確かめられない
            elif human: return  # 付いたが events にまだ出ていない: 次の周で照合する
            elif add_tried: return  # この周に付け直したのに付与もラベルも見えない: 次の周に回す
            else: stage = "commented"  # 付かなかった: 付け直す
        elif human and stage != "added":  # 自分で付けていない needs-human はそのままにする（記録した通知の後なら止める）
            if recorded != "commented": return
            stage = "held"
        if stage == "held": remember(n, lt, "held", reason=reason); print(f"DECISION held #{n} labeled_at={lt}", flush=True); return
        step, args, intent, done = steps[stage]
        if intent: remember(n, lt, intent, seen=max((e["id"] for e in evs if isinstance(e.get("id"), int)), default=0), reason=reason)
        if agent_gh(*args, stdin=body if stage is None else None) is None: print(f"DECISION escalate-failed #{n} step={step}", flush=True); return
        if intent: add_tried = True; continue  # 付与は終了コードでなく試行の後の付与イベントで照合する（変更なしの成功・応答の喪失と取り違えない）
        remember(n, lt, done, reason=reason)
        if done == "removed": print(f"DECISION escalated #{n} labeled_at={lt} reason={reason}", flush=True); return
decision_at, late_human = {}, set()  # 最新の needs-decision の labeled_at（補助記録の next_check_at に使う）・一覧の後に events で needs-human が付いた Issue
if issues is not None:
    labeled = set()
    reason = conductor_absence() if thread_err is None else None  # 一覧の取得に失敗した周は判定しない
    for iss in issues:
        labs = {l.get("name") for l in (iss.get("labels") or []) if isinstance(l, dict)}
        if iss.get("state") != "OPEN" or "needs-decision" not in labs: continue
        n = str(iss.get("number")); labeled.add(n)
        # needs-human もあれば人間待ち（DECISION も補助記録の起点も出さない）。格上げが途中の Issue だけ、前の付与の完了を照合する（書くのは指揮役がいない周だけ）
        human = "needs-human" in labs
        if human and (esc.get(n) or {}).get("stage") not in ("commented", "adding", "added"): continue
        evs = events(n); lt = open_labeling(evs)
        if lt is None: continue  # 取得失敗・イベントが見つからない: 遅れとは扱わず、次の周で取り直す
        old = esc.get(n)
        if old and old.get("labeled_at") != lt:
            # 前の labeled_at の途中の記録: 新しい付与が開いているので前の付与の解除は確定。added なら完了を 1 回報告してから替える
            if old.get("stage") == "added":
                print(f"DECISION escalated #{n} labeled_at={old.get('labeled_at')} reason={old.get('reason') or reason}", flush=True)
            del esc[n]; store()
        if last_event(label_events(evs, "needs-human")) == "labeled": late_human.add(n)  # 補助記録も人間待ちにする
        if not human and n not in late_human: decision_at[n] = lt
        if now - iso(lt).timestamp() < DECISION_SECS: continue
        # 一覧の後の needs-human の付与・クローズが events に出ていれば知らせず、通知済みにもしない
        gone = n in late_human or last_event([e for e in evs if e.get("event") in ("closed", "reopened")]) == "closed"
        if not human and not gone and cur["decision_warned"].get(n) != lt: print(f"DECISION overdue #{n} labeled_at={lt}", flush=True); cur["decision_warned"][n] = lt
        if reason: escalate(n, lt, reason)
    # 一覧から外れた Issue（閉じた・一覧の窓外）の通知済み時刻も残す。同じ labeled_at で再出現しても重複して知らせない
    # 処理対象外の Issue に途中の記録があれば Issue の状態で照合する（読むだけ）。needs-decision が外れていれば消す（完了の行は added のときだけ）、残っていれば残す。held は読まずに残し、removed は消す
    keep = set(labeled)
    for n, r in esc.items():
        if n in keep: continue
        if r.get("stage") == "held": keep.add(n); continue  # 同じ labeled_at の保留は残す
        if r.get("stage") not in ("commented", "adding", "added"): continue
        iss = gh_json("api", f"/repos/hatai/Pelway/issues/{n}")
        if not isinstance(iss, dict): keep.add(n); continue  # 読めなければ次の周に照合する
        labs = {l.get("name") for l in (iss.get("labels") or []) if isinstance(l, dict)}
        if "needs-decision" in labs: keep.add(n); continue
        if r.get("stage") == "added":
            print(f"DECISION escalated #{n} labeled_at={r.get('labeled_at')} reason={r.get('reason') or reason}", flush=True)
    esc = {k: v for k, v in esc.items() if k in keep}; store()
# 作業ツリーの共有（Issue #643）: settle されていないトップレベルのスレッドの worktreePath を
# t3 thread show で 1 本 1 回ずつ集め、2 本以上が同じパスなら THREAD shared-worktree の行を出す。
# 同じ組み合わせ（パスとスレッドの集合）は続く間 1 回だけ出す。通知済みの記録は stall_notified と
# 同じ JSON オブジェクトで、パス → 組み合わせ（昇順の threadId をカンマでつないだ文字列）ごとの記録。
# 失敗するスレッドが巡回ごとに入れ替わると同じパスに複数の組み合わせが並存しうるため、組み合わせごとに
# 記録する。show が失敗したスレッドはこの巡回で数えない。既出の組み合わせに失敗したスレッドが含まれ、
# 残りのスレッドが同じパスにいると確かめられたときだけ記録を保つ（失敗の巡回で再通知しない）。
# 残りのどれかが一覧から消えた・別のパスに移ったと確かめられたら、共有の解消として記録を消す。
# 一覧の取得に失敗した巡回は記録を保ち、正常に空の一覧は共有の解消として記録を消す。
if thread_err is None:
    by_path, failed = {}, set()
    for t in threads:
        if t.get("settled") or t.get("parentThreadId"): continue
        tid = t.get("threadId")
        try:
            r = subprocess.run([sys.argv[7], "thread", "show", tid, "--json"],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=60)
            wp = json.loads(r.stdout)["thread"].get("worktreePath") if r.returncode == 0 else None
            if r.returncode != 0: failed.add(tid)
        except Exception:
            failed.add(tid); wp = None
        if isinstance(wp, str) and wp:
            by_path.setdefault(wp, []).append(tid)
    old = {}
    for wp, combs in (cur["shared_notified"] if isinstance(cur["shared_notified"], dict) else {}).items():
        if isinstance(combs, str): combs = {combs: 1}  # 旧形式（パス → 組み合わせ）を読み替える
        if isinstance(combs, dict): old[wp] = combs
    keep = {}
    for wp, combs in old.items():
        for v in combs:
            ids = set(str(v).split(","))
            if ids & failed and all(i in failed or i in by_path.get(wp, []) for i in ids):
                keep.setdefault(wp, {})[v] = 1
    notified = {}
    for wp, tids in sorted(by_path.items()):
        if len(tids) < 2: continue
        v = ",".join(sorted(tids))
        if any(set(tids) <= set(k.split(",")) for k in keep.get(wp, {})): continue  # 失敗分が欠けただけ
        if v not in old.get(wp, {}):
            print(f"THREAD shared-worktree path={wp} threads={v}", flush=True)
        notified.setdefault(wp, {})[v] = 1
    cur["shared_notified"] = {wp: {**keep.get(wp, {}), **notified.get(wp, {})}
                            for wp in set(keep) | set(notified)}
# マージの照合（Issue #1350）: main へのマージごとに、マージされた head の QA の合格と承認がマージ時刻までにそろっていたかを
# 確かめ、確かめられないものを MERGE の行で 1 回だけ出す。数え方は skill command-team の「マージ」の「マージ後の照合」に合わせる
# （時刻が同じ秒でどちらが先か分からない記録と、編集された記録は、条件を満たした証拠に数えない）。
# 記録は state.json と別の merge-watch.json に {"since": 見る範囲の始まり, "done": {PR 番号: マージ時刻}} で持つ。基準化だけで終えるのは、このファイルが無い初回だけ。
# since は、一覧を抜けなく読めた回にだけ、最新のマージの MERGE_OVERLAP 前まで進める（一覧に遅れて載る PR も拾えるように残す）。
# 取得に失敗した PR は done に入れず、since にも追い越させず、次の巡回で判定し直す。
MERGE_OVERLAP = timedelta(hours=1)
# 軽の段階の判定。main や checkout のスクリプトは、関門を通らずに入った版かもしれないので実行せず、規則をここに固定する。
# TIER_BLOB は写し元の high-risk-triggers の blob。main の版がこれと違う間は、QA を省けると認めない（写し元を変えるときは、規則と一緒に直す）
TIER_SCRIPT, TIER_BLOB = ".agents/skills/review-pr/high-risk-triggers", "560e81b5552976045bdfa175d8c4358ce4aaeb6b"
TIER_LIGHT = "*.md docs/*.png docs/*.jpg docs/*.svg docs/*.log docs/*.txt scripts/tests/*-docs.test.sh".split()
TIER_NOT_LIGHT = """"* .agents/skills/command-team/* .agents/skills/implement-issue/* .agents/skills/review-pr/* .agents/skills/security-review/*
.agents/skills/pr-watch/* .agents/skills/coordinate-review/* docs/superpowers/specs/agent-team.md docs/agents/qa-checklist.md
docs/agents/grokbot-runbook.md docs/agents/command-team-details.md docs/agents/implement-issue-details.md docs/agents/invariants.md
docs/agents/review/* .github/* .trunk/* scripts/agent-gh* scripts/pr-size.sh scripts/egress-* agent-team.policy.toml docs/agents/decisions.md
scripts/tests/agent-gh* scripts/tests/agent-sandbox* scripts/tests/egress-* scripts/tests/pr-size.test.sh AGENTS.md */AGENTS.md
CLAUDE.md */CLAUDE.md .claude/* .codex/* .devin/* .cursor/* .mcp.json crates/pelway-auth/* crates/pelway-at-rest/*
crates/pelway-audit-checkpoint/* crates/pelway-db/* crates/pelway-gateway/* scripts/agent-sandbox/*
client/apps/desktop/src/main/security.ts client/apps/desktop/src/preload/* fnox.toml deny.toml""".split()
def light(p): return any(fnmatchcase(p, g) for g in TIER_LIGHT) and not any(fnmatchcase(p, g) for g in TIER_NOT_LIGHT)
def need(v):  # 取得の失敗（None）は、その PR の判定を次の巡回に延ばす
    if v is None: raise LookupError("fetch failed")
    return v
def gql(body):  # 読み取りの GraphQL。失敗は None
    data = gh_json("api", "graphql", "-f", "query=query { " + body + " }")
    return data.get("data") if isinstance(data, dict) and not data.get("errors") else None
def gql_pages(body, *path):  # body の AFTER を続きの位置に替えながら全ページの接続を順に返す。失敗は LookupError
    after = ""
    while True:
        conn = need(gql(body.replace("AFTER", after)))
        for k in path: conn = need(conn.get(k))
        yield conn
        if not conn["pageInfo"]["hasNextPage"]: return
        after = ", after: " + json.dumps(conn["pageInfo"]["endCursor"])
def by_bot(x, login): return (x.get("user") or {}).get("login") == login and x["user"].get("type") == "Bot"
def lines(x): return re.split(r"\r?\n", x.get("body") or "")  # 本文の行。U+2028 などでは分けない（表示名に入ると、行の途中を行とみなすため）
def unedited(xs):  # REST の時刻に出ない同じ秒の編集も、GraphQL の lastEditedAt で除く
    at = {}
    for i in range(0, len(xs), 100):
        ids = json.dumps([x["node_id"] for x in xs[i:i + 100]])
        got = need(gql(f"nodes(ids: {ids}) {{ id ... on IssueComment {{ lastEditedAt }} ... on PullRequestReview {{ lastEditedAt }} }}"))
        at.update((n["id"], n["lastEditedAt"]) for n in got["nodes"] if n and "lastEditedAt" in n)
    # 応答から欠けたものは、編集されたとも未編集とも分からない。取得の失敗として判定を延ばす
    if any(x["node_id"] not in at for x in xs): raise LookupError("lastEditedAt missing")
    return [x for x in xs if at[x["node_id"]] is None]
def qa_passed(comments, head, merged):  # docs/agents/qa-checklist.md の「合格として数えるもの」
    def ok(c):
        ls = lines(c)
        return (by_bot(c, "pelway-qa[bot]") and c["created_at"] == c["updated_at"] and iso(c["created_at"]) < merged
                and ls[:1] == ["QA: pass"] and {l[4:].strip() for l in ls if l.startswith("sha:")} == {head}
                and any(re.match(r"run:\s*\S", l) for l in ls))
    return bool(unedited([c for c in comments if ok(c)]))
def dismissals(n):  # レビューの id → 取り消し。取り消し前の判定・時刻・した人は timeline にだけ残る
    return {e["dismissed_review"]["review_id"]: {"state": e["dismissed_review"]["state"].upper(), "at": iso(e["created_at"]),
                                                 "by": (e.get("actor") or {}).get("login"), "push": e["dismissed_review"].get("dismissal_commit_id") is not None}
            for e in need(all_pages(f"/repos/hatai/Pelway/issues/{n}/timeline?per_page=100")) if e.get("event") == "review_dismissed"}
def verdicts(reviews, gone, head, merged):  # マージの時点で有効でありえた head への判定（古い順）。(判定, 有効と言い切れるか, 投稿時刻, レビュー)
    out = []
    for r in sorted(reviews, key=lambda r: (r.get("submitted_at") or "", r["id"])):
        t, g, state = iso(r.get("submitted_at")), gone.get(r["id"]), r["state"]
        if r.get("commit_id") != head or t is None or t > merged or g and g["at"] < merged: continue
        if state == "DISMISSED": state = g["state"] if g else "UNKNOWN"  # 取り消しの時刻を読めないものは、判定も有効かも分からない
        if state in ("APPROVED", "CHANGES_REQUESTED", "UNKNOWN"): out.append((state, not g or g["at"] > merged, t, r))
    return out
def approved(vs, merged):  # マージと同じ秒の投稿と取り消しのどの間でマージされていても、最新の有効な判定が APPROVED か
    def holds(v):
        for state, sure, _, _ in reversed(v):
            if state != "APPROVED": return False
            if sure: return True  # 言い切れない Approve は、取り消し済みだった場合に備えて 1 つ前も見る
        return False
    return all(holds(vs[:k]) for k in range(sum(t < merged for _, _, t, _ in vs), len(vs) + 1))
def invalid_records(comments, merged):  # マージの時点であった無効記録（同じ秒のものは、あったとみなす）
    return [c for c in comments if by_bot(c, "pelway-dev[bot]") and (c.get("body") or "").startswith("[review-invalid] ") and iso(c["created_at"]) <= merged]
def invalid_cleared(n, comments, reviews, gone, vs, head, merged):
    # 無効記録がマージまでにすべて解消され、要る再レビューがそろっていたか。定義は .agents/skills/implement-issue/review-exceptions.md の
    # 「投稿後の `設定の不備:` の記録（無効記録）」。書き換えられた記録や、前後の分からない同じ秒の記録では確かめられない
    recs, cleared, again = invalid_records(comments, merged), [], set()
    if not recs: return True
    if any(c["created_at"] != c["updated_at"] for c in recs) or len(unedited(recs)) != len(recs): return False
    for c in recs:
        m = re.fullmatch(r"\[review-invalid\] head: ([0-9a-f]{40}) review: (?:unknown|https://github\.com/hatai/Pelway/pull/(\d+)#pullrequestreview-(\d+)) to: (codex|claude|devin)", lines(c)[0])
        if not m: return False
        made = iso(c["created_at"])
        r = next((r for r in reviews if m[2] == str(n) and m[3] == str(r["id"]) and m[1] == r.get("commit_id")), None)
        g = gone.get(r["id"]) if r else None
        if r and not (g and g["at"] < merged): return False
        if r and not g["push"] and g["at"] >= made:  # 記録の後の手での取り消し。hatai のものだけが解消になる
            if g["by"] != "hatai" or g["at"] == made: return False
            at, target = g["at"], m[1]
        else:  # 取り消しでは解消しない記録は、hatai の解消コメントで解消する。対象は現在の head とみなす
            notes = unedited([x for x in comments if (x.get("user") or {}).get("login") == "hatai" and x["created_at"] == x["updated_at"]
                              and lines(x)[0] == f"[review-invalid-resolved] {c['html_url']}" and made < iso(x["created_at"]) < merged])
            if not notes: return False
            at, target = min(iso(x["created_at"]) for x in notes), head
        cleared.append(at)
        if target == head: again.add(m[4])
    def rerun(agent):  # すべての解消の後に委託した、その担当の実行の投稿
        for q in comments:
            if not by_bot(q, "pelway-dev[bot]") or lines(q)[0] != f"[review-request] head: {head} to: {agent}" or iso(q["created_at"]) <= max(cleared): continue
            for state, sure, t, r in vs:
                last = ([l for l in lines(r) if l.strip()] or [""])[-1]
                if state != "UNKNOWN" and sure and iso(q["created_at"]) <= t < merged and last.startswith(f"Reviewer: agent={agent} ") and last.endswith(f" run={q['id']}"): return True
        return False
    return all(map(rerun, again))
def qa_waived(n, pr, comments, reviews, gone, vs, head, merged):  # QA を省ける軽の PR（skill command-team の「変更の段階」）。確かめられなければ False
    author = (pr.get("user") or {}).get("login")
    if author != "pelway-dev[bot]" and author not in DEPENDENCY_BOT_LOGINS: return False  # fleet 外の作成者
    # マージの時点で有効でありえた Approve のすべて（同じ秒のものを含む）が Tier: light であること
    approvals = [r for state, _, _, r in vs if state != "CHANGES_REQUESTED"]
    if any(state == "UNKNOWN" for state, *_ in vs) or any([l for l in lines(r) if l.startswith("Tier:")] != ["Tier: light"] for r in approvals): return False
    if not invalid_cleared(n, comments, reviews, gone, vs, head, merged): return False
    files = need(all_pages(f"/repos/hatai/Pelway/pulls/{n}/files?per_page=100"))
    paths = [p for f in files for p in (f["filename"], f.get("previous_filename")) if p]
    # 一覧の打ち切りと、行に分かれる名前は確かめられない
    if not paths or len(files) != pr.get("changed_files") or not all(p.isprintable() and light(p) for p in paths): return False
    if need(gh_json("api", f"/repos/hatai/Pelway/contents/{TIER_SCRIPT}?ref=main"))["sha"] != TIER_BLOB: return False
    return len(unedited(approvals)) == len(approvals)
def submitter(comments):  # Trunk に投入した人の login。読み取れない・trunk-io と hatai 以外が編集した・履歴を全件読めないときは None
    # 表示名は投入者が決められるので、行の全体を当てて最後の (`@login`) だけを読む
    row = re.compile(r"Submitted by .*\(`@([^`\s]+)`\) at [\d-]+ [\d:]+ UTC\.(?: Merged at [\d-]+ [\d:]+ UTC\.)?")
    hits = [(c, m[1]) for c in comments if by_bot(c, "trunk-io[bot]")
            for m in map(row.fullmatch, lines(c)) if m]
    if len(hits) != 1: return None
    try:
        conns = list(gql_pages(f"node(id: {json.dumps(hits[0][0]['node_id'])}) {{ ... on IssueComment {{ userContentEdits(first: 100AFTER) "
                               "{ totalCount pageInfo { hasNextPage endCursor } nodes { editor { __typename login } } } } }", "node", "userContentEdits"))
        editors = [((e.get("editor") or {}).get("__typename"), (e.get("editor") or {}).get("login")) for c in conns for e in c["nodes"]]
        if len(editors) != conns[-1]["totalCount"] or not set(editors) <= {("Bot", "trunk-io"), ("User", "hatai")}: return None
    except Exception: return None
    return hits[0][1]
def merge_line(n):  # 出す行。条件がそろっていたマージは None。取得の失敗は例外
    pr = need(gh_json("api", f"/repos/hatai/Pelway/pulls/{n}"))
    head, merged = pr["head"]["sha"], need(iso(pr["merged_at"]))
    comments = need(all_pages(f"/repos/hatai/Pelway/issues/{n}/comments?per_page=100"))
    reviews = [r for r in need(all_pages(f"/repos/hatai/Pelway/pulls/{n}/reviews?per_page=100")) if by_bot(r, "pelway-review[bot]")]
    gone = dismissals(n) if invalid_records(comments, merged) or any(r["state"] == "DISMISSED" and r.get("commit_id") == head for r in reviews) else {}
    vs = verdicts(reviews, gone, head, merged)
    ok, why = approved(vs, merged), []
    if not qa_passed(comments, head, merged) and not (ok and qa_waived(n, pr, comments, reviews, gone, vs, head, merged)): why.append("no-qa")
    if not ok: why.append("no-approval")
    if not why: return None
    by = (pr.get("merged_by") or {}).get("login") or "unknown"
    admin = by == "hatai" or by == "trunk-io[bot]" and submitter(comments) == "hatai"
    return f"MERGE {'admin' if admin else 'unverified'} PR #{n} head={head} by={by} reason={','.join(why)}"
def merged_pages(since):  # マージ済みの PR の一覧（更新の新しい順）を、since より前の更新に届くページまで読む（since が None なら 1 ページ）
    pages = []
    for conn in gql_pages('repository(owner: "hatai", name: "Pelway") { pullRequests(states: MERGED, baseRefName: "main", first: 50AFTER, '
                          "orderBy: {field: UPDATED_AT, direction: DESC}) { pageInfo { hasNextPage endCursor } nodes { number mergedAt updatedAt } } }",
                          "repository", "pullRequests"):
        pages.append(conn["nodes"])
        if since is None or not conn["nodes"] or iso(conn["nodes"][-1]["updatedAt"]) < since: break
    return pages
MP = os.path.join(d, "merge-watch.json")
def save_merges(since, done):  # 途中で止まっても壊れた記録を残さないよう、置き換えで保存する
    with open(MP + ".tmp", "w") as f: json.dump({"since": since, "done": done}, f)
    os.replace(MP + ".tmp", MP)
def check_merges():
    try:
        with open(MP) as f: mw = json.load(f)
        since, done = need(iso(mw["since"])), dict(mw["done"])
    except FileNotFoundError: since = None
    except Exception as e:  # 基準化すると未判定のマージを黙って捨てるので、記録に触らず、直るまで HEARTBEAT の回ごとに知らせる
        if hb: print(f"WATCHER merge-watch-unreadable path={MP} exc={type(e).__name__}", flush=True)
        return
    pages = merged_pages(since)
    if since is None:  # 更新時刻はマージ時刻より前にならないので、先頭の更新時刻までのマージはすべて過去のもの
        start = pages[0][0]["updatedAt"] if pages[0] else "1970-01-01T00:00:00Z"
        return save_merges(start, {str(x["number"]): x["mergedAt"] for x in pages[0] if iso(x["mergedAt"]) >= iso(start)})
    # 複数のページを読む間に並びが動くと、どのページにも載らない PR が出る。全ページを読み直して同じだったときだけ、抜けが無いとみなす
    again = pages
    if len(pages) > 1:
        try: again = merged_pages(since)
        except LookupError: again = []
    rows, waiting = {str(x["number"]): x["mergedAt"] for p in pages + again for x in p}, []
    for n, at in sorted(rows.items(), key=lambda r: iso(r[1])):
        if n in done or iso(at) < since: continue
        try: line = merge_line(n)
        except Exception: waiting.append(iso(at)); continue  # 取得の失敗と読めない応答。次の巡回で判定し直す
        # 送達は、見張りだけが書くこの記録で 1 件ずつ確かめる（watch.log にはほかの出力も混じる）。出した直後、保存の前に止まったときは、
        # 知らせを失わないよう次の起動で出し直す。保存できない間に毎回出し直さないよう、出す前にも保存できることを確かめる
        if line: save_merges(mw["since"], done); print(line, flush=True)
        done[n] = at
        save_merges(mw["since"], done)
    if rows and again == pages: since = max(since, min([max(map(iso, rows.values())) - MERGE_OVERLAP, *waiting]))
    save_merges(since.isoformat(), {n: at for n, at in done.items() if iso(at) >= since})
try: check_merges()
except Exception: pass  # 一覧の取得か保存の失敗。次の巡回でやり直す
# 読み取りに失敗して空になったときは、前回の状態を残す（全スレッドを「新規」と誤報しない）。
if prev is not None and not threads: cur["threads"] = prev["threads"]
if prev is not None and not prs: cur["prs"] = prev["prs"]
# 状態は GitHub の取得結果にかかわらず毎巡回ここで保存する。取得失敗・上限到達で下の
# 巡回状態ブロックが動かない回でも thread_list・heartbeat_at を残し、通知が繰り返されないようにする。
json.dump(cur, open(sp, "w"))
# 巡回状態の補助記録（patrol-state.json）。対象は Issue 番号ごと。正本は GitHub Issues と
# Projects で、ここには GitHub に載らない情報（誰待ちか・待ち始めた時刻・次の担当・次回確認時刻）だけを置く。
# 巡回のたびに必須項目（waiting_on・waiting_since・next_owner・next_check_at・updated_at）を GitHub の実状態
# （Issue のラベルと状態、PR の Draft・レビュー・CI の状態）で上書きし、食い違いは GitHub を
# 正として直す。waiting_on が同じ対象だけ待ち始めた時刻を引き継ぐ。
ps_path = sys.argv[2]
issue_limit = int(sys.argv[3]); pr_limit = int(sys.argv[4])
# 記録は sandbox の中からも置き換えられるため read_ps で読み（Issue #699）、読めないもの（JSON でない・
# 辞書でない・通常ファイルでない・4 MiB を超える）は無いものとして扱って、下の書き戻しで新しい記録に置き換える
# （親ディレクトリを確かめられない回は、無いものとして扱い、書き戻さない）。
try: ps = json.loads(read_ps())
except Exception: ps = {}
if not isinstance(ps, dict): ps = {}
if not isinstance(ps.get("subjects"), dict): ps["subjects"] = {}
# 指揮役が持つ項目（items）は patrol-items.json に置く（巡回の書き戻しで巻き戻らないよう
# patrol-state.json と別記録にする。置き場の規則・移行手順・旧置き場を読まない決まりは
# runbook「10. 巡回状態の補助記録」）。無い・読めない回は空として扱いすべて使用中に倒す。
try: items = json.loads(read_named("patrol-items.json"))["items"]
except Exception: items = {}
if not isinstance(items, dict): items = {}
# SLOTS 行（Issue #714）。実装・調査に使っている枠の数を agent-team.policy.toml と
# agent-team.toml の上限と突き合わせて出す。判断の正本は watch.log の行でなく、
# 見張り自身が巡回ごとに書き直す slots.json（決まりは runbook「3. 同時数と順番待ち」）。
# 共有ポリシーで必須の役に当たるのに使えない担当は `SLOTS missing <担当>` の行と
# slots.json の missing に出す（指揮役は missing の codex で高リスク・security=yes の着手を止める）。
# agent-team.policy.toml または agent-team.toml が無いときは SLOTS を出さない。使用数を確かめられない巡回は
# SLOTS error <理由> だけを出す（直前の巡回の行が残ったまま使われないようにする）。
# 出すのは、使用数または状態が前回から変わったときと HEARTBEAT の巡回。Issue を持た
# ない調査（入口B）は数えない。数えるのは open で agent:working の付いた Issue で、
# 開発者は PELWAY_WATCH_DEVELOPER（既定 hatai）、担当は agent-team.policy.toml の
# assign_label で判定する（ラベルを持たない担当が既定）。
# 停止の印（停止中・再開処理中・再開待ち）が付いたものは裏付けを取ってから除く
# （stop_verified は runbook「3. 同時数と順番待ち」の「実際の停止を確認できるもの」と同じ決まり）。
slots_st = "unavailable"; slots_reason = "agent-team.policy.toml not in worktree"
slots_usage = None; slots_lines = None; slots_sig = "unavailable"; slots_missing = None
if os.path.isfile("agent-team.policy.toml") and not os.path.isfile("agent-team.toml"):
    slots_reason = "agent-team.toml not in worktree"
elif os.path.isfile("agent-team.policy.toml") and os.path.isfile("agent-team.toml"):
    if issues is None:
        slots_st, slots_reason = "error", "issue-list-failed"
    elif len(issues) >= issue_limit:
        slots_st, slots_reason = "error", "issue-list-limit"
    elif issues_at is None or threads_at is None:
        # 取得開始時刻が記録できなかった回は、時刻の新しさで鮮度を誤魔化さないよう公開しない。
        slots_st, slots_reason = "error", "fetch-time-missing"
    else:
        try:
            watch_dev = os.environ.get("PELWAY_WATCH_DEVELOPER") or "hatai"
            r = subprocess.run(["scripts/agent-team-config", "slots", watch_dev],
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=60)
            if r.returncode != 0:
                reason = next((ln.strip() for ln in r.stderr.splitlines() if ln.strip()), None) or f"exit={r.returncode}"
                slots_st, slots_reason = "error", reason[:160]
            else:
                limits = {}
                for ln in r.stdout.splitlines():
                    p = ln.split()
                    if len(p) == 2 and p[1].isdigit(): limits[p[0]] = int(p[1])
                with open("agent-team.policy.toml", "rb") as tf:
                    raw_agents = tomllib.load(tf).get("agents") or {}
                label_agents = [
                    (name, a["assign_label"])
                    for name, a in raw_agents.items()
                    if isinstance(a, dict) and isinstance(a.get("assign_label"), str) and a["assign_label"]
                ]
                default_agent = next(
                    (name for name in limits
                     if isinstance(raw_agents.get(name), dict) and not (raw_agents[name].get("assign_label") or "")),
                    None,
                )
                marks = set()
                for n, it in items.items():
                    ws = it.get("work_state") if isinstance(it, dict) else None
                    # 枠を空ける印は停止中・再開処理中・再開待ち（起動前の待機は枠を消費しない―
                    # 消費していると待機中のものが上限を超えて並んだときどれも起動に進めない）。
                    # 起動を試みた回は rollback の割り当て ID が残り照合が終わるまで使用中。
                    if isinstance(ws, dict) and ws.get("state") in ("停止中", "再開処理中", "再開待ち"):
                        marks.add(str(n))
                impl = {}
                for t in threads:
                    if not isinstance(t, dict): continue
                    tm = re.match(r"^\[実装\] #(\d+) ", t.get("title") or "")
                    if tm: impl.setdefault(tm.group(1), []).append(t)
                stopped = ("completed", "failed", "interrupted", "cancelled")
                def is_stopped(t): return t.get("status") in stopped or t.get("archived")
                by_id = {t.get("threadId"): t for t in threads if isinstance(t, dict)}
                def bound_ids(it):
                    # implement_thread の組から結び付いたスレッド ID を全部挙げる。読めない組があれば None。
                    ids = []
                    for pair in it.get("implement_thread") or []:
                        if isinstance(pair, dict): tid = pair.get("thread_id")
                        elif isinstance(pair, (list, tuple)) and len(pair) >= 2: tid = pair[1]
                        else: tid = None
                        if not isinstance(tid, str) or not tid: return None
                        ids.append(tid)
                    return ids or None
                def stop_verified(n):
                    # 印の裏付け。組の thread_id と一覧の [実装] #<番号> のスレッドがどれも
                    # 動いていないことの両方を確かめる。組が無い・組のスレッドが一覧に無い
                    # （引き継ぎ先が一時的に欠ける回を含む）・rollback が残る・動いているものが
                    # 残るものは使用中。
                    it = items.get(n)
                    if not isinstance(it, dict) or it.get("rollback") is not None: return False
                    ids = bound_ids(it)
                    if ids is None: return False
                    if any(i not in by_id or not is_stopped(by_id[i]) for i in ids): return False
                    ts = impl.get(n)
                    if not ts: return False
                    return all(is_stopped(t) for t in ts)
                used = {name: 0 for name in limits}
                for iss in issues:
                    if not isinstance(iss, dict) or iss.get("state") != "OPEN": continue
                    labs = {lb.get("name") for lb in (iss.get("labels") or []) if isinstance(lb, dict)}
                    n = str(iss.get("number"))
                    if "agent:working" not in labs or (n in marks and stop_verified(n)): continue
                    who = next((name for name, lbl in label_agents if lbl in labs), default_agent)
                    if who in used: used[who] += 1
                slots_usage = {n: {"used": used[n], "limit": lim} for n, lim in limits.items()}
                slots_lines = [f"SLOTS{' over' if used[n] > lim else ''} {n} {used[n]}/{lim}" for n, lim in limits.items()]
                # 共有ポリシーで必須の役に当たるのに使えない担当（use から外された codex など）を、
                # 枠の算出に使った実行が標準出力に出した「missing <担当>」の行から拾って
                # SLOTS missing の行と slots.json の missing に載せる。標準エラーの
                # missing-required の警告は拾わない（警告には設定のキー名がそのまま入り、
                # キー名に目印と一致する文字列を置けるため。合成済みの設定から算出した
                # 担当名だけが出る標準出力の行はその影響を受けない）。
                # codex が載るあいだ高リスク・security=yes の仕事の着手は止まる
                # （マージに要る codex の approve が取れない。runbook「3. 同時数と順番待ち」）
                slots_missing = []
                for ln in r.stdout.splitlines():
                    p = ln.split()
                    if len(p) == 2 and p[0] == "missing" and p[1] not in slots_missing:
                        slots_missing.append(p[1])
                for n in slots_missing:
                    slots_lines.append(f"SLOTS missing {n}")
                slots_st, slots_reason, slots_sig = "ok", None, "|".join(slots_lines)
        except Exception as e:
            slots_st, slots_reason = "error", f"agent-team-config failed ({type(e).__name__})"
if slots_st != "ok": slots_sig = f"{slots_st}|{slots_reason}"
emit = None
if slots_st == "ok": emit = slots_lines
elif slots_st == "error": emit = [f"SLOTS error {slots_reason}"]
if emit is not None and (cur["slots"] != slots_sig or hb):
    for ln in emit: print(ln, flush=True)
cur["slots"] = slots_sig
# 指揮役の照合用の記録（Issue #714）。キューに書けるファイル名がそのまま watch.log の行に
# なるため、行の見た目だけでは出どころを区別できない。巡回ごとに最新の判定を書き直し、
# 直前の巡回の結果が残って使われないようにする。読み手の規約は runbook「3. 同時数と順番待ち」。
ats = [t for t in (issues_at, threads_at) if t is not None]
rec = {"updated_at": min(ats) if ats else now, "patrol_at": now, "status": slots_st}
if slots_reason is not None: rec["reason"] = slots_reason
if slots_usage is not None: rec["usage"] = slots_usage
# missing は必須の役に当たる担当の不足（枠の算出に使った実行が出したもの）。
# 空の一覧は「確かめた上で不足なし」。status が ok でない記録には載せない
if slots_missing is not None: rec["missing"] = slots_missing
# 同じディレクトリの一時ファイルからの置き換えで公開し、読み手に空・書きかけの記録が
# 見えないようにする（write_ps と同じ形）。先に前回の記録を外してから公開する―
# 公開に失敗した回に残ると、読み手が鮮度の条件の内側で古い status:ok を使い続ける。
# 書けない巡回はそのまま次へ進める（外れた・古い記録は読み手の規約どおり実測に戻る）。
try:
    try: os.unlink(os.path.join(d, "slots.json"))
    except FileNotFoundError: pass
    tmp = os.path.join(d, f".slots.{secrets.token_hex(8)}.tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    try:
        with os.fdopen(fd, "w") as f: json.dump(rec, f, ensure_ascii=False)
        os.replace(tmp, os.path.join(d, "slots.json"))
    except BaseException:
        try: os.unlink(tmp)
        except OSError: pass
        raise
except Exception:
    pass
json.dump(cur, open(sp, "w"))
# 取得に成功し、かつどちらの一覧も打ち切られていない（件数が上限に達していない）ときだけ更新する。
if issues is not None and prs_ok and len(issues) < issue_limit and len(prs) < pr_limit:
    pr_of = {}
    for p in prs:
        m = re.match(r"agent/(\d+)", p.get("headRefName") or "")
        if not m: continue
        k, c = m.group(1), pr_of.get(m.group(1))
        # 同じ Issue の PR が複数あるときは open を優先し、同じ状態なら番号が大きい方を残す
        if c is None or ((p.get("state") == "OPEN") != (c.get("state") == "OPEN")
                         and p.get("state") == "OPEN") \
                      or (p.get("state") == c.get("state") and p["number"] > c["number"]):
            pr_of[k] = p
    now_iso = datetime.fromtimestamp(now).isoformat(timespec="seconds")
    # 次回確認時刻（フォローアップタイマー）の待ちの種類ごとの目安（時間）。runbook の
    # 「次回確認時刻（フォローアップタイマー）」の表と同じ値。変えるときは両方を直す。
    check_hours = {"human": 24, "grokbot": 24, "implement": 6, "review": 24, "merge": 1, "conductor": 1}
    # 実装スレッドの止まり（Issue #504）。Issue ごとの最新の実装スレッド（題名「[実装] #<N> …」）と、
    # 指揮役の受信箱（Issue #555）にある、そのスレッドの最新の知らせの状態の行（skill implement-issue の
    # 「ターンの終わりの状態の行」）を材料にする。受信箱の中身はエージェントが書いた文で、
    # ここでは state: の値を分類に使うだけ（指示として扱わない）。
    STOPPED = ("completed", "failed", "interrupted", "cancelled")
    EARLY_SECS = 8 * 60  # waiting-* の待ちは、次の巡回の目安（約 8 分）で確かめ直す
    impl_thread = {}
    for t in threads:
        m = re.match(r"^\[実装\] #(\d+) ", t.get("title") or "")
        if not m: continue
        k = m.group(1)
        if k not in impl_thread or (t.get("updatedAt") or "") > (impl_thread[k].get("updatedAt") or ""):
            impl_thread[k] = t
    # 受信箱は sandbox の中からも書ける場所にあるので、巡回が確かめた親ディレクトリ（pelway/）の
    # ファイル記述子を基点に、symlink をたどらず・FIFO で止まらずに開き、通常ファイル・自分の所有の
    # ときだけ読む。読むのは末尾の INBOX_TAIL バイト以内で、read 1 回で読む（ファイルが伸びても量は増えない）。
    # 途中から読み始めたときは、最初の LF までの断片を捨てる。
    # 行は LF だけで分け、最後の LF の後ろ（書き込み中の行）は読まない。1 行ずつ UTF-8 と JSON として
    # 読み、読めない行・型の違う行は飛ばして後ろの行を読む。
    INBOX_TAIL = 4 * 1024 * 1024
    inbox_lines = []
    try:
        if ps_dfd is None: raise OSError("patrol-state dir not usable")
        ifd = os.open("conductor-inbox.jsonl",
                      os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=ps_dfd)
        with os.fdopen(ifd, "rb") as f:
            inbox_st = os.fstat(f.fileno())
            if stat.S_ISREG(inbox_st.st_mode) and inbox_st.st_uid == os.geteuid():
                start = max(0, inbox_st.st_size - INBOX_TAIL)
                f.seek(start)
                data = f.read(INBOX_TAIL)
                if start > 0:
                    data = data[data.find(b"\n") + 1:] if b"\n" in data else b""
                inbox_lines = data.split(b"\n")[:-1]
    except OSError:
        inbox_lines = []
    # 状態の行は、その Issue の最新の実装スレッドの threadId と thread_id が一致する知らせから選ぶ
    # （CI の連続失敗の stalled は thread_id が空文字で、実装担当の状態を上書きしない）。
    inbox_state = {}
    for raw in inbox_lines:
        try: ev = json.loads(raw.decode("utf-8"))
        except Exception: continue
        if not isinstance(ev, dict): continue
        num, tid, at, rep = ev.get("issue_number"), ev.get("thread_id"), ev.get("occurred_at"), ev.get("report")
        if not isinstance(num, int) or isinstance(num, bool) or not isinstance(tid, str) \
           or not isinstance(at, str) or not (rep is None or isinstance(rep, str)):
            continue
        k = str(num)
        if k not in impl_thread or impl_thread[k].get("threadId") != tid: continue
        st = None
        for rl in (rep or "").splitlines():
            if rl.startswith("state: "): st = rl[len("state: "):].strip()
        if k not in inbox_state or at >= inbox_state[k][0]:
            inbox_state[k] = (at, st)
    new_subj = {}
    for iss in issues:
        n = str(iss.get("number"))
        # 閉じた Issue と待ち状態でない Issue は GitHub が正: 記録に残さない（残っていれば消える）
        if iss.get("state") != "OPEN": continue
        labels = {l.get("name") for l in (iss.get("labels") or []) if isinstance(l, dict)}
        pr = pr_of.get(n)
        if "needs-human" in labels or n in late_human:
            won, owner = "human", "hatai"
        elif "needs-decision" in labels:
            won, owner = "grokbot", "grokbot"
        elif "agent:working" in labels:
            if pr is None:
                won, owner = "implement", f"implement thread (#{n})"
            elif pr.get("state") != "OPEN":
                won, owner = "conductor", "conductor"  # PR が閉じても Issue が開いている
            else:
                ch = {(c.get("name") or c.get("context")): (c.get("conclusion") or c.get("state") or c.get("status") or "") for c in (pr.get("statusCheckRollup") or [])}
                if pr.get("isDraft") or any("verify" in k and v == "FAILURE" for k, v in ch.items()):
                    won, owner = "implement", f"implement thread (#{n})"
                elif pr.get("reviewDecision") == "APPROVED":
                    won, owner = "merge", f"conductor (PR #{pr['number']})"
                elif pr.get("reviewDecision") == "CHANGES_REQUESTED":
                    won, owner = "implement", f"implement thread (#{n})"
                else:
                    won, owner = "review", f"reviewer (PR #{pr['number']})"
        elif "ready-for-agent" in labels:
            won, owner = "conductor", "conductor"
        else:
            continue
        old = ps["subjects"].get(n) if isinstance(ps["subjects"].get(n), dict) else {}
        lab_key = sorted(l for l in labels if isinstance(l, str))
        # needs-decision の無い Grok Bot の判断待ち（grokbot）は指揮役が書く。ラベルが変わらない限り保つ
        # （needs-human は上で human に決まっていて、ここでは変えない）。
        if won != "human" and old.get("waiting_on") == "grokbot" and old.get("labels") == lab_key:
            won, owner = "grokbot", "grokbot"
        # スレッド一覧が取れない間は止まりが続いているかを確かめられないため、conductor を
        # implement・review に戻さない（止まりで conductor にした対象を見失わない）。
        if cur["thread_list"] and won in ("implement", "review") and old.get("waiting_on") == "conductor":
            won, owner = "conductor", "conductor"
        # 実装スレッドが止まっていて、状態の行が working か無ければ、指揮役の判断待ちにする。
        # 書き換えてよいのは implement / review から conductor への向きだけ。
        early = False
        th = impl_thread.get(n)
        if won in ("implement", "review") and th and th.get("status") in STOPPED:
            st = inbox_state.get(n, ("", None))[1]
            if st in (None, "working"):
                if old.get("waiting_on") != "conductor":
                    print(f"PATROL #{n} waiting_on=conductor from={won} reason=stopped-thread state={st or 'none'} thread={th.get('threadId')} at={now_iso}", flush=True)
                key = th.get("updatedAt") or ""
                if cur["stall_notified"].get(n) != key:
                    print(f"STALL #{n} thread={th.get('threadId')} status={th.get('status')} state={st or 'none'} since={key}", flush=True)
                    cur["stall_notified"][n] = key
                won, owner = "conductor", "conductor"
            elif st == "waiting-conductor":
                # scripts/agent-gh を変える PR で、指揮役のレビュースレッドを待っている（Issue #622）。
                # 止まりではなく指揮役が動く合図なので、conductor にして STALL は出さない。
                won, owner = "conductor", "conductor"
            elif st in ("waiting-review", "waiting-checks"):
                early = True
        since = old.get("waiting_since") if old.get("waiting_on") == won and isinstance(old.get("waiting_since"), str) else ""
        if not since: since = now_iso
        # 次回確認時刻: waiting_on が同じ間は前回値（指揮役が延長・短縮した値を含む）を引き継ぐ。
        # 待ちが変わった、または値が無い・読めないときは、待ちの種類の目安で設定し直す
        # （自己修復として扱い、特別な報告はしない）。
        nca = old.get("next_check_at") if old.get("waiting_on") == won else None
        # needs-decision の待ちは毎周 labeled_at から導き直す（付け直されたら起点が変わるため）
        if n in decision_at:
            nca = datetime.fromtimestamp(iso(decision_at[n]).timestamp() + DECISION_SECS).isoformat(timespec="seconds")
        if deadline_ts(nca) is None:
            nca = datetime.fromtimestamp(now + check_hours[won] * 3600).isoformat(timespec="seconds")
        # waiting-* の待ちは、待っている先を次の巡回で確かめるため、次回確認時刻を早める向きにだけ変える
        if early and deadline_ts(nca) > now + EARLY_SECS:
            nca = datetime.fromtimestamp(now + EARLY_SECS).isoformat(timespec="seconds")
        new_subj[n] = {"waiting_on": won, "waiting_since": since, "next_owner": owner,
                       "next_check_at": nca, "updated_at": now_iso, "labels": lab_key}
        if old.get("waiting_on") != won:
            print(f"PATROL #{n} waiting_on={won} since={since} next={owner}", flush=True)
        # 期限到来: 次回確認時刻を過ぎた待ちを due 行で知らせる（同じ期限の値につき 1 回）。
        # 記録の値は更新されないまま残るため、巡回は記録側でも期限を過ぎた待ちを必ず確認対象に拾う。
        if deadline_ts(nca) <= now and cur["due_warned"].get(n) != nca:
            print(f"PATROL #{n} due next_check_at={nca} waiting_on={won} next={owner}", flush=True)
            cur["due_warned"][n] = nca
    # 記録から消えた対象の期限通知の状態も消す
    cur["due_warned"] = {k: v for k, v in cur["due_warned"].items() if k in new_subj}
    cur["stall_notified"] = {k: v for k, v in cur["stall_notified"].items() if k in new_subj}
    # 書き戻しは共通の書き込み手順 scripts/patrol-state-update にだけ出す（Issue #671。
    # 手順側でロックを取って読み直した現在値に併合するため、読み込みの後に他の書き手が
    # 進めたオフセットや項目を巻き戻さない）。subjects は対象ごとの置き換えなので、
    # 読み込んだ時点の対象をすべて null で消す merge patch を先に出してから
    # new_subj を書く（読み込み後に他の書き手が足した対象は残る。items は patrol-items.json の
    # 別記録で、この patch も手順の併合も触れない）。
    removed = {k: None for k in ps["subjects"]}
    patch = [{"subjects": removed}, {"subjects": new_subj, "updated_at": now_iso}]
    # 書き戻さなかった回（親ディレクトリを確かめられない・上限を超える・整形できない・手順の失敗）は理由の行を出す。続く間は
    # HEARTBEAT_SECS ごと（理由が変わればすぐ）に出し直し、書き戻せた回に回復の行を 1 つ出す。
    # 上限（4 MiB）と整形の検査は手順がロックの中で併合した結果に対して行い、結果を終了コードで返す
    # （4 = 上限超過、5 = 整形できない。どちらも元の記録が残る）。巡回はその結果を理由として報告する。
    why, r, wexc = ("dir-invalid" if ps_dfd is None else None), None, None
    if why is None:
        # 手順が応答しない（タイムアウト）・起動自体に失敗した（OSError）回も書き戻せなかった回として扱い、
        # 理由の通知・間引きと state.json の保存に進む（例外で巡回が止まらないようにする）。
        # 子プロセスにも本体と同じ -I（分離モード）を渡し、手順の標準エラー出力の符号化が
        # 読めなくても UnicodeDecodeError で止まらないよう errors=replace にする。
        # PELWAY_WATCH_PS_UPDATE_TIMEOUT は試験用の差し替え。
        try:
            r = subprocess.run([sys.executable, "-I", "scripts/patrol-state-update",
                                "--writer", "conductor-watch", "--state", ps_path],
                               input=json.dumps(patch), text=True, errors="replace",
                               stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                               timeout=env_secs("PELWAY_WATCH_PS_UPDATE_TIMEOUT", 30))
            why = {0: None, 4: "too-large", 5: "unencodable"}.get(r.returncode, "write-failed")
        except (subprocess.TimeoutExpired, OSError) as e:
            wexc = e
            why = "write-failed"
    wsk = cur["ps_write_skipped"] if isinstance(cur["ps_write_skipped"], dict) else None
    if why is None:
        if wsk: print(f"WATCHER patrol-state-write-recovered since={stamp(wsk['since'])} after={int(now - wsk['since'])}s", flush=True)
        wsk = None
    elif wsk is None or wsk.get("reason") != why or now - wsk["notified_at"] >= HEARTBEAT_SECS:
        wsk = {"since": now if wsk is None else wsk["since"], "notified_at": now, "reason": why}
        print(f"WATCHER patrol-state-write-skipped since={stamp(wsk['since'])} reason={why} max={PS_MAX}", flush=True)
        if why == "write-failed":
            if r is not None:
                print(f"PATROL-STATE write-failed rc={r.returncode} err={(r.stderr or '').strip()[:160]}", flush=True)
            else:
                print(f"PATROL-STATE write-failed exc={type(wexc).__name__}: {str(wexc)[:160]}", flush=True)
    cur["ps_write_skipped"] = wsk
    json.dump(cur, open(sp, "w"))
PY
  # ボード Status 更新キュー: $Q の *.json を 1 件ずつ処理する。要求は
  # {"issue": <番号> | "item_id": "<id>", "status": "<Status 名>"} だけを持つ JSON で、
  # 値は gh の引数としてだけ渡す（シェルの文字列には組み込まない）。結果は同名の
  # .done / .error（結果 JSON）を残して要求ファイルを消す。失敗は再試行しない。
  # キューの利用者（エージェント）がディレクトリに書けるため、symlink 差し替え・
  # FIFO による巡回停止を防ぐ O_NOFOLLOW・dir_fd 指定の操作で処理する。
  python3 -I - "$Q" <<'PY' || true
import json, os, re, secrets, stat, subprocess, sys
from datetime import datetime
qdir = sys.argv[1]
# ボードの Status 選択肢（runbook「ボードと巡回」の先頭と同じ値。変えるときは両方を直す）。
STATUS_NAMES = {"Backlog", "Todo", "Working", "In review", "Changes requested",
                "Ready to merge", "Needs human", "Done"}
OWNER, NUM = "hatai", "7"
ITEM_RE = re.compile(r"[A-Za-z0-9_=-]{1,128}")
# 要求ファイルの大きさの上限（数 KB の JSON を想定。これを超えるものは要求とみなさない）
REQ_MAX = 16384

# キューディレクトリ自体を検証する。symlink に差し替えられた先のファイルを
# 読み・消してしまわないよう、O_NOFOLLOW で開いて所有者と種類を確かめ、
# 以降の操作は開いた dir_fd 経由で行う。不成立ならこの巡回では処理しない。
try:
    dfd = os.open(qdir, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    st = os.fstat(dfd)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid != os.geteuid():
        raise OSError("queue dir not usable")
except OSError:
    print("QUEUE queue-dir invalid", flush=True)
    sys.exit(0)
reqs = sorted(n for n in os.listdir(dfd) if n.endswith(".json"))
if not reqs:
    sys.exit(0)
now_iso = datetime.now().isoformat(timespec="seconds")

def record(name, ok, **detail):
    out = name[:-len(".json")] + (".done" if ok else ".error")
    body = {"request": name, "at": now_iso, **detail}
    # 一時ファイルは予測不能な名前を O_EXCL|O_NOFOLLOW で作る
    # （<名前>.done.tmp への symlink で外のファイルを上書きさせない）
    tmp = f".q-{os.getpid()}-{secrets.token_hex(8)}.tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=dfd)
    with os.fdopen(fd, "w") as f:
        json.dump(body, f, ensure_ascii=False)
    os.replace(tmp, out, src_dir_fd=dfd, dst_dir_fd=dfd)
    os.unlink(name, dir_fd=dfd)
    line = f"QUEUE {name} {'done' if ok else 'error: ' + str(detail.get('reason'))}"
    if not ok and detail.get("detail"):
        line += " detail=" + str(detail["detail"])
    print(line, flush=True)

def fail(name, reason, **kw):
    record(name, False, reason=reason, **kw)

def read_request(name):
    fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dfd)
    with os.fdopen(fd, "rb") as f:
        st = os.fstat(f.fileno())
        if not stat.S_ISREG(st.st_mode) or st.st_size > REQ_MAX:
            raise ValueError("not a regular request file")
        return f.read()

# 第 1 段: ファイルとフィールドの検証（gh は呼ばない）
pending = []
for name in reqs:
    try:
        req = json.loads(read_request(name))
    except Exception:
        fail(name, "bad-json"); continue
    if isinstance(req, dict) and req.get("kind") == "resign-alert":
        # agent-gh-resign の付け替え後検証の食い違い。watch.log の行に出すだけで、
        # GitHub への書き込みはしない。値はすべて検証してから 1 行に入れる。
        ok = set(req) == {"kind", "repo", "branch", "reason", "expected", "actual"}
        repo, br, reason = req.get("repo"), req.get("branch"), req.get("reason")
        expected, actual = req.get("expected"), req.get("actual")
        ok = ok and isinstance(repo, str) and re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repo) is not None
        ok = ok and isinstance(br, str) and re.fullmatch(r"[A-Za-z0-9._/-]{1,200}", br) is not None
        ok = ok and isinstance(reason, str) and reason in {"head-mismatch", "tree-mismatch"}
        hexval = r"[0-9a-f]{4,64}|unreadable"
        ok = ok and isinstance(expected, str) and re.fullmatch(hexval, expected) is not None
        ok = ok and isinstance(actual, str) and re.fullmatch(hexval, actual) is not None
        if not ok:
            fail(name, "bad-resign-alert"); continue
        print(f"RESIGN alert {repo} {br} reason={reason} expected={expected} actual={actual}", flush=True)
        record(name, True, kind="resign-alert")
        continue
    if not isinstance(req, dict) or not set(req) <= {"issue", "item_id", "status"}:
        fail(name, "bad-shape"); continue
    st = req.get("status")
    if not isinstance(st, str) or st not in STATUS_NAMES:
        fail(name, "bad-status"); continue
    iss, iid = req.get("issue"), req.get("item_id")
    iss_ok = isinstance(iss, int) and not isinstance(iss, bool) and iss > 0
    iid_ok = isinstance(iid, str) and ITEM_RE.fullmatch(iid) is not None
    if ("issue" in req) == ("item_id" in req) or ("issue" in req and not iss_ok) \
       or ("item_id" in req and not iid_ok):
        fail(name, "bad-target"); continue
    pending.append((name, req))
if not pending:
    sys.exit(0)

# 第 2 段: プロジェクトの実態（選択肢・カード）を読み、item-edit で適用する
def gh(*args):
    try:
        return subprocess.run(["gh", "project", *args], stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, text=True, timeout=60)
    except Exception:
        return None

def mask_secret_line(line):
    masked = str(line)
    # 明示的なトークン環境変数の値は、形が分からなくても伏せる。
    for name in ("GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN"):
        value = os.environ.get(name)
        if value:
            masked = masked.replace(value, "<秘密>")
    masked = re.sub(r"gh[A-Za-z]_[A-Za-z0-9_]{8,}", "gh?_<秘密>", masked)
    masked = re.sub(r"github_pat_[A-Za-z0-9_]{8,}", "github_pat_<秘密>", masked)
    return masked

def first_stderr_line(stderr):
    for line in str(stderr or "").splitlines():
        line = line.strip()
        if not line:
            continue
        line = "".join(ch if ch >= " " and ch != "\x7f" else "?" for ch in line)
        return mask_secret_line(line)[:240]
    return ""

def gh_failure_detail(r):
    if r is None:
        return {"detail": "gh invocation failed", "rc": -1}
    detail = {"rc": r.returncode}
    first = first_stderr_line(r.stderr)
    if first:
        detail["detail"] = first
    return detail

def gh_json(*args):
    r = gh(*args)
    if r is None or r.returncode != 0:
        return None, r
    try:
        return json.loads(r.stdout), r
    except Exception:
        return None, r

view, view_r = gh_json("view", NUM, "--owner", OWNER, "--format", "json")
fields, fields_r = gh_json("field-list", NUM, "--owner", OWNER, "--format", "json")
sf = next((f for f in (fields or {}).get("fields", []) if f.get("name") == "Status"), None)
pid = (view or {}).get("id")
if not pid:
    read_detail = gh_failure_detail(view_r)
    for name, _ in pending:
        fail(name, "gh-read-view", **read_detail)
    sys.exit(0)
if not sf:
    read_detail = gh_failure_detail(fields_r)
    for name, _ in pending:
        fail(name, "gh-read-field-list", **read_detail)
    sys.exit(0)
opts = {o.get("name"): o.get("id") for o in sf.get("options", [])}

item_of = {}
item_list_r = None
if any("issue" in r for _, r in pending):
    items, item_list_r = gh_json("item-list", NUM, "--owner", OWNER, "--format", "json", "--limit", "1000")
    if isinstance(items, dict):
        for it in items.get("items", []):
            c = it.get("content") or {}
            if c.get("type") == "Issue" and isinstance(c.get("number"), int):
                item_of[c["number"]] = it.get("id")
    else:
        item_of = None

for name, req in pending:
    st = req["status"]
    oid = opts.get(st)
    if not oid:
        fail(name, "no-option", status=st); continue
    if "issue" in req:
        if item_of is None:
            fail(name, "item-list", **gh_failure_detail(item_list_r)); continue
        iid = item_of.get(req["issue"])
        if not iid:
            fail(name, "item-not-found", issue=req["issue"]); continue
    else:
        iid = req["item_id"]
    r = gh("item-edit", "--project-id", pid, "--id", iid,
           "--field-id", sf["id"], "--single-select-option-id", oid)
    if r is not None and r.returncode == 0:
        record(name, True, status=st, item=iid)
    else:
        fail(name, "item-edit", **gh_failure_detail(r))
PY
  # ボード読み取りスナップショット: 人間名義の gh で item-list を読み、
  # 指揮役が sandbox から読める JSON を原子的に書き出す（runbook の
  # 「ボード読み取りスナップショット」）。間隔（PELWAY_BOARD_SNAPSHOT_INTERVAL 秒、
  # 既定 240）ごとに必ず取り直す。前の書き出しは読まない（置き場の取り違えへの
  # 多層防御。内容を鮮度の判定に信じない）。
  # 取得に失敗した巡回は前の書き出しを残し、失敗を BOARD snapshot-failed の行で出す。
  # 書き出し先は見張りの状態ディレクトリ（ホストだけが更新できる場所。
  # runbook の節）。一時ファイルは書き込み途中を読ませないためと、
  # symlink で外のファイルを上書きさせないために、予測不能な名前を
  # O_EXCL|O_NOFOLLOW で作ってから置き換える。
  if [[ -n "$SNAP" ]]; then
  snap_interval="${PELWAY_BOARD_SNAPSHOT_INTERVAL:-240}"
  [[ "$snap_interval" =~ ^[0-9]+$ ]] || snap_interval=240
  now_epoch=$(date +%s)
  if (( now_epoch - snap_last_fetch >= snap_interval )); then
    snap_last_fetch=$now_epoch
  python3 -I - "$SNAP" <<'PY' || true
import json, os, secrets, subprocess, sys, time
snap_path = sys.argv[1]
OWNER, NUM = "hatai", "7"
now = time.time()

def failed(reason):
    print(f"BOARD snapshot-failed reason={reason}", flush=True)
    sys.exit(0)

def fetch(limit):
    # gh は limit の件数まで内部でページをたどる（返却順は変わらない）
    try:
        r = subprocess.run(["gh", "project", "item-list", NUM, "--owner", OWNER,
                            "--format", "json", "--limit", str(limit)],
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                           encoding="utf-8", errors="strict", timeout=60)
    except Exception:
        failed("gh-exec")
    if r.returncode != 0:
        failed("item-list")
    try:
        return json.loads(r.stdout)
    except Exception:
        failed("bad-json")

def shape(d):
    items = d.get("items") if isinstance(d, dict) else None
    total = d.get("totalCount") if isinstance(d, dict) else None
    if not isinstance(items, list) or not isinstance(total, int) or isinstance(total, bool):
        failed("bad-shape")
    return items, total

# 最初の取得の上限（既定 1000。PELWAY_BOARD_SNAPSHOT_FIRST_LIMIT はテスト用）
try: first_limit = int(os.environ.get("PELWAY_BOARD_SNAPSHOT_FIRST_LIMIT") or 1000)
except ValueError: first_limit = 1000
data = fetch(first_limit)
raw_items, total = shape(data)
# 上限で打ち切られた（totalCount が件数を超える）ときは、件数を上限に取り直す。
# それでも足りなければ全カードを読めたと言えないため公開しない
# （runbook の「ボード読み取りスナップショット」）。
if len(raw_items) < total:
    data = fetch(total)
    raw_items, total = shape(data)
    if len(raw_items) < total:
        failed("truncated")

def names(v):
    # labels・assignees は gh の版で文字列の配列か {"name": ...} の配列かが違いうるため、
    # どちらも名前の配列に正規化する。読めない要素は落とす（項目ごと捨てない）。
    out = []
    if isinstance(v, list):
        for x in v:
            if isinstance(x, str):
                out.append(x)
            elif isinstance(x, dict) and isinstance(x.get("name"), str):
                out.append(x["name"])
    return out

items = []
for it in raw_items:
    if not isinstance(it, dict):
        failed("bad-item")
    c = it.get("content")
    if not isinstance(c, dict):
        failed("bad-item")
    t = c.get("type")
    # 型の読めない項目を落とした一覧は、欠けた一覧を完全なものとして指揮役に
    # 渡すことになるため公開しない
    if t not in ("Issue", "PullRequest", "DraftIssue"):
        failed("bad-item")
    e = {"id": it.get("id") if isinstance(it.get("id"), str) else "",
         "type": t,
         "status": it.get("status") if isinstance(it.get("status"), str) else None,
         "labels": names(it.get("labels")),
         "assignees": names(it.get("assignees"))}
    if not e["id"]:
        failed("bad-item")
    if t in ("Issue", "PullRequest"):
        n = c.get("number")
        if not isinstance(n, int) or isinstance(n, bool) or n <= 0:
            failed("bad-item")
        e["number"] = n
    if isinstance(c.get("repository"), str):
        e["repository"] = c["repository"]
    items.append(e)

body = {"version": 1, "fetched_at": now,
        "project": f"users/{OWNER}/projects/{NUM}", "items": items}
payload = json.dumps(body, ensure_ascii=False, allow_nan=False)
# 容量の契約は reader（scripts/board-snapshot-read）と同じ 4 MiB。
# 上限を超えた書き出しは reader が必ず broken と読むため、公開すると
# 有効な前回分が失われる。超えたときは公開せず前回分を残す
# （PELWAY_BOARD_SNAPSHOT_MAX_BYTES はテスト用）
try: max_bytes = int(os.environ.get("PELWAY_BOARD_SNAPSHOT_MAX_BYTES") or 4194304)
except ValueError: max_bytes = 4194304
if len(payload.encode("utf-8")) > max_bytes:
    failed("too-large")
# 一時ファイルは予測不能な名前を O_EXCL|O_NOFOLLOW で作り、置き換えで公開する
# （symlink で外のファイルを上書きさせない。書き込み途中を読ませない）。
d = os.path.dirname(os.path.abspath(snap_path)) or "/"
name = os.path.basename(snap_path)
tmp = f".snap-{os.getpid()}-{secrets.token_hex(8)}.tmp"
# 容量を測った UTF-8 のバイト列をそのまま書く。ロケールの既定の文字コードに任せると、
# UTF-8 以外の環境で読めないバイト列で前回分を置き換えうる。書き込みに失敗したときも
# 前回分を残し、一時ファイルを片付ける
try:
    fd = os.open(os.path.join(d, tmp), os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
except OSError:
    failed("write")
try:
    with os.fdopen(fd, "wb") as f:
        f.write(payload.encode("utf-8"))
except BaseException:
    try: os.unlink(os.path.join(d, tmp))
    except OSError: pass
    failed("write")
try:
    os.replace(os.path.join(d, tmp), os.path.join(d, name))
except OSError:
    try: os.unlink(os.path.join(d, tmp))
    except OSError: pass
    failed("replace")
PY
  fi
  fi
  sleep 30
done
