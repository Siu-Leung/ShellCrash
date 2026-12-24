#!/bin/sh
# Regression tests for streaming web_save.sh & web_restore.sh (adapted PR #1406 + v11 security).
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
SANDBOX=$(mktemp -d)
trap 'rm -rf "$SANDBOX"' EXIT INT TERM

pass_count=0
fail_count=0

pass() {
    pass_count=$((pass_count + 1))
    printf 'PASS %s\n' "$1"
}

fail() {
    fail_count=$((fail_count + 1))
    printf 'FAIL %s: %s\n' "$1" "$2" >&2
}

setup_fixture() {
    work=$1
    mkdir -p "$work/crash/libs" "$work/crash/configs" "$work/tmp" "$work/bin"
    cp "$ROOT/scripts/libs/panel_http.sh" "$work/crash/libs/"
    cp "$ROOT/scripts/libs/panel_response.uc" "$work/crash/libs/"
    cp "$ROOT/scripts/libs/web_save.sh" "$work/crash/libs/"
    cp "$ROOT/scripts/libs/web_restore.sh" "$work/crash/libs/"
}

install_mock_curl() {
    bin_dir=$1
    body_file=$2
    http_code=$3
    exit_code=$4
    cat >"$bin_dir/curl" <<EOF
#!/bin/sh
if [ "\$1" = "--version" ]; then
    printf 'curl 8.0.0\n'
    exit 0
fi
out=
saw_q=0
if [ "\$1" = "-q" ]; then
    saw_q=1
fi
while [ \$# -gt 0 ]; do
    case "\$1" in
        -o) out=\$2; shift 2 ;;
        *) shift ;;
    esac
done
[ "\$saw_q" = 1 ] || { echo "missing -q first arg" >&2; exit 99; }
[ -n "\$out" ] && cp "$body_file" "\$out"
printf '%s' "$http_code"
exit $exit_code
EOF
    chmod +x "$bin_dir/curl"
}

# 1. Large >250KB /proxies JSON (~1500 nodes) streams without hitting ARG_MAX
(
    work="$SANDBOX/large_payload"
    setup_fixture "$work"
    python3 - "$work/large.json" <<'PY'
import json, sys
proxies = {}
all_nodes = [f"Node-{i:04d}-香港-IPLC-专线-{i}" for i in range(1500)]
for i, n in enumerate(all_nodes):
    proxies[n] = {"type": "Shadowsocks", "name": n, "udp": True, "history": [{"time": "2026-01-01T00:00:00Z", "delay": i % 300}]}
proxies["Proxy"] = {"type": "Selector", "name": "Proxy", "all": all_nodes, "now": all_nodes[999]}
proxies["DefaultGroup"] = {"type": "Selector", "name": "DefaultGroup", "all": ["DIRECT", "Proxy"], "now": "DIRECT"}
proxies["Stream"] = {"type": "Selector", "name": "Stream", "all": ["Proxy", "DIRECT"], "now": "DIRECT"}
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump({"proxies": proxies}, f, ensure_ascii=False, separators=(",", ":"))
PY
    bytes=$(wc -c <"$work/large.json")
    [ "$bytes" -gt 250000 ] || exit 1
    install_mock_curl "$work/bin" "$work/large.json" 200 0
    CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 secret=mysec \
        PATH="$work/bin:$PATH" sh -c '. "$CRASHDIR/libs/web_save.sh"; web_save'
    expected=$(printf 'Proxy,Node-0999-香港-IPLC-专线-999\nStream,DIRECT\n')
    actual=$(cat "$work/crash/configs/web_save")
    [ "$actual" = "$expected" ]
) && pass "large_payload_streaming (>250KB, 1500 nodes)" || fail "large_payload_streaming" "mismatch or failure"

# 2. Escaped quotes/backslashes/Unicode/tabs round-trip cleanly through web_save -> web_restore (no double-escaping)
(
    work="$SANDBOX/escaped_roundtrip"
    setup_fixture "$work"
    cat >"$work/escaped.json" <<'EOF'
{"proxies":{
  "g1":{"type":"Selector","name":"group\\custom","all":["DIRECT","node\\custom"],"now":"node\\custom"},
  "g2":{"type":"Selector","name":"Netflix \u0026 HBO","all":["DIRECT","node \u0026 2"],"now":"node \u0026 2"},
  "g3":{"type":"Selector","name":"A-\u003eB","all":["DIRECT","node\"A\\B"],"now":"node\"A\\B"},
  "g4":{"type":"Selector","name":"\u4e2d\u6587 \uD83D\uDE80","all":["DIRECT","REJECT"],"now":"REJECT"},
  "g5":{"type":"Selector","name":"Tab Group","all":["DIRECT","node\t1"],"now":"node\t1"}
}}
EOF
    install_mock_curl "$work/bin" "$work/escaped.json" 200 0
    CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 secret='' \
        PATH="$work/bin:$PATH" sh -c '
        . "$CRASHDIR/libs/web_save.sh"
        . "$CRASHDIR/libs/web_restore.sh"
        web_save
        put_save() { printf "%s|%s\n" "$1" "$2" >>"'"$work"'/put.log"; }
        web_restore
    '
    python3 - "$work/put.log" <<'PY'
import json, sys
expected = [
    ("http://127.0.0.1:9999/proxies/group\\custom", "node\\custom"),
    ("http://127.0.0.1:9999/proxies/Netflix%20&%20HBO", "node & 2"),
    ("http://127.0.0.1:9999/proxies/A->B", 'node"A\\B'),
    ("http://127.0.0.1:9999/proxies/中文%20🚀", "REJECT"),
    ("http://127.0.0.1:9999/proxies/Tab%20Group", "node\t1"),
]
lines = open(sys.argv[1], "r", encoding="utf-8").read().splitlines()
assert len(lines) == len(expected), f"count {len(lines)} != {len(expected)}: {lines}"
for line, (exp_url, exp_name) in zip(lines, expected):
    url, body = line.split("|", 1)
    assert url == exp_url, f"url {url!r} != {exp_url!r}"
    parsed = json.loads(body)
    assert parsed == {"name": exp_name}, f"decoded {parsed!r} != {exp_name!r} (raw: {body!r})"
PY
) && pass "escaped_roundtrip (no double-escaping)" || fail "escaped_roundtrip" "JSON decode mismatch"

# 3. Unchanged content does not rewrite file (inode preserved) and existing file mode (0600) is preserved on update
(
    work="$SANDBOX/inode_and_mode"
    setup_fixture "$work"
    printf '{"proxies":{"G":{"type":"Selector","name":"G","all":["A","B"],"now":"B"}}}\n' >"$work/p1.json"
    printf '{"proxies":{"G":{"type":"Selector","name":"G","all":["A","B"],"now":"C"}}}\n' >"$work/p2.json"
    printf 'G,B\n' >"$work/crash/configs/web_save"
    chmod 600 "$work/crash/configs/web_save"
    ino_before=$(ls -i "$work/crash/configs/web_save" | awk '{print $1}')

    install_mock_curl "$work/bin" "$work/p1.json" 200 0
    CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 \
        PATH="$work/bin:$PATH" sh -c 'set -e; . "$CRASHDIR/libs/web_save.sh"; web_save'
    ino_same=$(ls -i "$work/crash/configs/web_save" | awk '{print $1}')
    [ "$ino_before" = "$ino_same" ] || exit 1

    install_mock_curl "$work/bin" "$work/p2.json" 200 0
    CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 \
        PATH="$work/bin:$PATH" sh -c 'set -e; . "$CRASHDIR/libs/web_save.sh"; web_save'
    [ "$(cat "$work/crash/configs/web_save")" = "G,C" ] || exit 1
    mode_after=$(ls -ld "$work/crash/configs/web_save" | awk '{print substr($1, 2, 9)}')
    [ "$mode_after" = "rw-------" ] || exit 1
) && pass "unchanged_no_rewrite_and_mode_preserved (set -e safe)" || fail "inode_and_mode" "inode or mode mismatch"

# 4. Fail-closed cases preserve existing configs/web_save
(
    work="$SANDBOX/fail_closed"
    setup_fixture "$work"
    printf 'Keep,Me\n' >"$work/crash/configs/web_save"

    # 4a: truncated JSON
    printf '{"proxies":{"G":{"type":"Selector","name":"G","all":["A","B"],"now":"B"' >"$work/trunc.json"
    install_mock_curl "$work/bin" "$work/trunc.json" 200 0
    if CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 PATH="$work/bin:$PATH" \
        sh -c '. "$CRASHDIR/libs/web_save.sh"; web_save'; then
        exit 1
    fi
    [ "$(cat "$work/crash/configs/web_save")" = "Keep,Me" ] || exit 1

    # 4b: empty JSON object {}
    printf '{}\n' >"$work/empty.json"
    install_mock_curl "$work/bin" "$work/empty.json" 200 0
    if CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 PATH="$work/bin:$PATH" \
        sh -c '. "$CRASHDIR/libs/web_save.sh"; web_save'; then
        exit 1
    fi
    [ "$(cat "$work/crash/configs/web_save")" = "Keep,Me" ] || exit 1

    # 4c: HTTP 302 redirect rejected
    printf '{"proxies":{"G":{"type":"Selector","name":"G","all":["A","B"],"now":"B"}}}\n' >"$work/ok.json"
    install_mock_curl "$work/bin" "$work/ok.json" 302 0
    if CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 PATH="$work/bin:$PATH" \
        sh -c '. "$CRASHDIR/libs/web_save.sh"; web_save'; then
        exit 1
    fi
    [ "$(cat "$work/crash/configs/web_save")" = "Keep,Me" ] || exit 1

    # 4d: non-127.0.0.1 URL rejected before invoking curl
    install_mock_curl "$work/bin" "$work/ok.json" 200 0
    if CRASHDIR="$work/crash" TMPDIR="$work/tmp" PATH="$work/bin:$PATH" \
        sh -c '. "$CRASHDIR/libs/web_save.sh"; get_save "http://localhost:9999/proxies"'; then
        exit 1
    fi

    # 4e: CR/LF in secret rejected before invoking curl
    if CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 PATH="$work/bin:$PATH" \
        sh -c '. "$CRASHDIR/libs/web_save.sh"; secret=$(printf "abc\r\nX-Evil: 1"); web_save'; then
        exit 1
    fi

    # 4f: control newline inside node name rejected by strict_line=1
    printf '{"proxies":{"G":{"type":"Selector","name":"G","all":["A","B\\nC"],"now":"B\\nC"}}}\n' >"$work/nl.json"
    install_mock_curl "$work/bin" "$work/nl.json" 200 0
    if CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 PATH="$work/bin:$PATH" \
        sh -c '. "$CRASHDIR/libs/web_save.sh"; web_save'; then
        exit 1
    fi
    [ "$(cat "$work/crash/configs/web_save")" = "Keep,Me" ] || exit 1
) && pass "fail_closed_preserves_existing_web_save" || fail "fail_closed" "failed closed check violated"

# 5. Works without mktemp binary (fallback atomic creation path)
(
    work="$SANDBOX/no_mktemp"
    setup_fixture "$work"
    printf '{"proxies":{"G":{"type":"Selector","name":"G","all":["A","B"],"now":"B"}}}\n' >"$work/ok.json"
    for cmd in awk cat chmod cmp cp grep ls mkdir mv rm sed wc; do
        p=$(command -v "$cmd" 2>/dev/null) && ln -sf "$p" "$work/bin/$cmd"
    done
    install_mock_curl "$work/bin" "$work/ok.json" 200 0
    CRASHDIR="$work/crash" TMPDIR="$work/tmp" db_port=9999 PATH="$work/bin" \
        /bin/sh -c '. "$CRASHDIR/libs/web_save.sh"; web_save'
    [ "$(cat "$work/crash/configs/web_save")" = "G,B" ] || exit 1
) && pass "no_mktemp_fallback" || fail "no_mktemp_fallback" "failed without mktemp"

printf 'web_save suite: %d passed, %d failed\n' "$pass_count" "$fail_count"
[ "$fail_count" -eq 0 ]
