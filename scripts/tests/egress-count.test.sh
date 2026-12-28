#!/usr/bin/env bash
# scripts/egress-count のテスト。宛先ごとの数え方と終了コードを確かめる。外へはパケットを送らない。
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/egress-count"
failures=()
ROOT="$(mktemp -d)"
trap 'rm -rf "$ROOT"' EXIT

expect() {
  local name="$1" want_rc="$2" want="$3" out rc
  shift 3
  out="$("$@" 2>&1)"; rc=$?
  [[ "$rc" == "$want_rc" ]] || failures+=("$name: exit $rc, want $want_rc [$out]")
  [[ "$out" == *"$want"* ]] || failures+=("$name: got [$out], want [$want]")
}

# strace の代わりに、決まった記録を書くだけのもの。最初の呼び出しは、測れるかを確かめる分。
mkdir "$ROOT/bin"
cat >"$ROOT/bin/strace" <<'EOF'
#!/usr/bin/env bash
while [[ "$1" != -o ]]; do shift; done
out="$2"
shift 3
if [[ "$*" == *192.0.2.1* ]]; then cat "$FAKE_PROBE" >"$out"; exit 0; fi
cat "$FAKE_TRACE" >"$out"
"$@"
EOF
chmod +x "$ROOT/bin/strace"
probe='7 connect(3, {sa_family=AF_INET, sin_port=htons(9), sin_addr=inet_addr("192.0.2.1")}, 16) = 0'
echo "$probe" >"$ROOT/probe"
fake() { env PATH="$ROOT/bin:$PATH" FAKE_PROBE="$ROOT/probe" FAKE_TRACE="$ROOT/trace" "$SCRIPT" -- "$@"; }

cat >"$ROOT/trace" <<'EOF'
1 connect(3, {sa_family=AF_INET, sin_port=htons(8787), sin_addr=inet_addr("127.0.0.1")}, 16) = 0
1 connect(3, {sa_family=AF_INET6, sin6_port=htons(5173), sin6_flowinfo=htonl(0), inet_pton(AF_INET6, "::1", &sin6_addr), sin6_scope_id=0}, 28) = 0
2 connect(4, {sa_family=AF_INET6, sin6_port=htons(80), sin6_flowinfo=htonl(0), inet_pton(AF_INET6, "::ffff:127.0.0.1", &sin6_addr), sin6_scope_id=0}, 28 <unfinished ...>
2 connect(4, {sa_family=AF_UNIX, sun_path="/var/run/nscd/socket"}, 110) = -1 ENOENT (No such file or directory)
2 sendto(5, ""..., 12, MSG_NOSIGNAL, NULL, 0) = 12
EOF
expect local_only 0 "外向き 0 件、loopback 3 件" fake true
expect command_failure_is_not_a_pass 2 "コマンドの終了コード 3" fake sh -c 'exit 3'

cat >>"$ROOT/trace" <<'EOF'
3 connect(3, {sa_family=AF_INET, sin_port=htons(443), sin_addr=inet_addr("203.0.113.7")}, 16) = -1 EINPROGRESS (Operation now in progress)
3 connect(3, {sa_family=AF_INET6, sin6_port=htons(443), sin6_flowinfo=htonl(0), inet_pton(AF_INET6, "2001:db8::1", &sin6_addr), sin6_scope_id=0}, 28) = -1 ENETUNREACH (Network is unreachable)
3 sendto(6, ""..., 40, 0, {sa_family=AF_INET, sin_port=htons(53), sin_addr=inet_addr("127.0.0.53")}, 16) = 40
3 connect(7, {sa_family=AF_UNIX, sun_path="/run/systemd/resolve/io.systemd.Resolve"}, 42) = 0
3 sendmmsg(8, [{msg_hdr={msg_name={sa_family=AF_INET, sin_port=htons(5353), sin_addr=inet_addr("224.0.0.251")}, msg_namelen=16}}], 1, 0) = 1
EOF
expect external 1 "外向き 5 件、loopback 3 件" fake true
for destination in "203.0.113.7:443" "[2001:db8::1]:443" "127.0.0.53:53" "systemd-resolved" "224.0.0.251:5353"; do
  expect "external_lists_$destination" 1 "$destination" fake true
done

: >"$ROOT/probe"
expect unusable_strace 2 "数えられない環境" fake true
expect usage 2 "使い方" "$SCRIPT" true

# 本物の strace がある環境では、子プロセスの接続を数え、プロキシの変数を外すことも確かめる。
if command -v strace >/dev/null; then
  udp='import socket,sys; socket.socket(socket.AF_INET, socket.SOCK_DGRAM).connect((sys.argv[1], 9))'
  expect real_child 1 "1 件 198.51.100.1:9" "$SCRIPT" -- sh -c 'python3 -c "$1" 198.51.100.1; true' sh "$udp"
  expect real_local 0 "外向き 0 件、loopback 1 件" "$SCRIPT" -- python3 -c "$udp" 127.0.0.1
  # 接続していないソケットから、宛先付きで 2 通を 1 回の呼び出しで送る。
  cat >"$ROOT/sendmmsg.py" <<'EOF'
import ctypes, socket, struct
P = ctypes.c_void_p
class Header(ctypes.Structure):
    _fields_ = [("name", P), ("name_size", ctypes.c_uint), ("iov", P), ("iov_count", ctypes.c_size_t),
                ("control", P), ("control_size", ctypes.c_size_t), ("flags", ctypes.c_int)]
class Msg(ctypes.Structure):
    _fields_ = [("header", Header), ("sent", ctypes.c_uint)]
receiver = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
receiver.bind(("127.0.0.1", 0))
port = receiver.getsockname()[1]
address = ctypes.create_string_buffer(struct.pack("=H", socket.AF_INET) + struct.pack("!H4s8x", port, socket.inet_aton("127.0.0.1")), 16)
body = ctypes.create_string_buffer(b"secret-body")
iov = (ctypes.c_size_t * 2)(ctypes.addressof(body), 11)
one = lambda: Msg(Header(ctypes.addressof(address), 16, ctypes.addressof(iov), 1, None, 0, 0))
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
assert ctypes.CDLL(None).sendmmsg(s.fileno(), (Msg * 2)(one(), one()), 2, 0) == 2
EOF
  expect real_sendmmsg 0 "loopback 2 件" "$SCRIPT" --trace-out "$ROOT/kept" -- python3 "$ROOT/sendmmsg.py"
  grep -q sendmmsg "$ROOT/kept" || failures+=("trace_out: 記録が残っていない")
  ! grep -q secret-body "$ROOT/kept" || failures+=("trace_out: 送る中身が記録に残った")
  expect real_proxy_removed 0 "外向き 0 件" env HTTPS_PROXY=http://127.0.0.1:1 https_proxy=http://127.0.0.1:1 "$SCRIPT" -- sh -c '[ -z "${HTTPS_PROXY-}${https_proxy-}" ]'
else
  echo "egress-count: strace が無いので、本物の strace での確認を飛ばす"
fi

if ((${#failures[@]})); then
  printf 'FAIL %s\n' "${failures[@]}"
  exit 1
fi
echo "egress-count: PASS"
