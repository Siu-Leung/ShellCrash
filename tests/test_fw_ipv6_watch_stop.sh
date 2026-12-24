#!/bin/sh
# Regression tests for stopping the IPv6 prefix watcher (PR #1395).
#
# A foreground sleep blocks TERM in BusyBox ash / POSIX sh until sleep exits.
# Backgrounding sleep + waiting keeps the watcher promptly interruptible, and
# stop_ipv6_watch must reap the old watcher before dropping the PID file.
set -eu

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WATCHER="$ROOT/scripts/starts/fw_ipv6_watch.sh"

grep -Fq 'ipv6_watch_stop_wait' "$WATCHER"
grep -Fq 'sleep 30 &' "$WATCHER"
grep -Fq 'wait "$ipv6_watch_sleep_pid"' "$WATCHER"
if grep -Eq '^        sleep 30$' "$WATCHER"; then
    echo 'the poll loop still sleeps in the foreground' >&2
    exit 1
fi

if [ "${1:-}" = check-term ]; then
    state_file=$2
    sleep_pid=
    trap '[ -n "$sleep_pid" ] && kill "$sleep_pid" 2>/dev/null || true; printf "term:%s\n" "$(date +%s)" >"$state_file"; exit 0' TERM
    while :; do
        sleep 30 &
        sleep_pid=$!
        wait "$sleep_pid" || true
        sleep_pid=
    done
fi

check_shell_term() {
    sh_label=$1
    shift
    state_file=$(mktemp)
    trap 'rm -f "$state_file"' EXIT INT TERM
    TEST_SCRIPT="$ROOT/tests/test_fw_ipv6_watch_stop.sh"
    export TEST_SCRIPT
    start=$(date +%s)
    "$@" -c '"$TEST_SCRIPT" check-term "$1" & child=$!; sleep 1; kill -TERM "$child" 2>/dev/null; wait "$child" 2>/dev/null || true' _ "$state_file"
    elapsed=$(($(date +%s) - start))
    if [ "$elapsed" -ge 8 ]; then
        echo "TERM was not handled promptly under $sh_label (${elapsed}s)" >&2
        rm -f "$state_file"
        exit 1
    fi
    if ! grep -q '^term:' "$state_file"; then
        echo "TERM trap did not fire under $sh_label" >&2
        rm -f "$state_file"
        exit 1
    fi
    rm -f "$state_file"
    trap - EXIT INT TERM
}

check_shell_term "sh" sh
if command -v busybox >/dev/null 2>&1 && [ -d /proc/self/fd ]; then
    check_shell_term "busybox ash" busybox ash
fi

# Verify live start/stop of fw_ipv6_watch.sh reaps the watcher and removes PID file promptly.
SANDBOX=$(mktemp -d)
trap 'rm -rf "$SANDBOX"' EXIT INT TERM
MOCK_BIN="$SANDBOX/bin"
MOCK_CRASH="$SANDBOX/crash"
MOCK_TMP="$SANDBOX/tmp"
mkdir -p "$MOCK_BIN" "$MOCK_CRASH/libs" "$MOCK_CRASH/starts" "$MOCK_TMP"
cat >"$MOCK_CRASH/libs/get_config.sh" <<'EOF'
# stub
EOF
cat >"$MOCK_CRASH/starts/fw_getlanip.sh" <<'EOF'
get_lan_ifaces() { printf 'br-lan\n'; }
get_ipv6_prefixes() { printf 'fd00::/64\n'; }
build_host_ipv6() { host_ipv6='fe80::/10 fd00::/64'; }
EOF
cat >"$MOCK_BIN/ip" <<'EOF'
#!/bin/sh
exit 1
EOF
cat >"$MOCK_BIN/nft" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$MOCK_BIN/ip" "$MOCK_BIN/nft"
cp "$WATCHER" "$MOCK_CRASH/starts/fw_ipv6_watch.sh"
chmod +x "$MOCK_CRASH/starts/fw_ipv6_watch.sh"

start=$(date +%s)
PATH="$MOCK_BIN:$PATH" CRASHDIR="$MOCK_CRASH" TMPDIR="$MOCK_TMP" sh "$MOCK_CRASH/starts/fw_ipv6_watch.sh" start
sleep 1
[ -s "$MOCK_TMP/ipv6_watch.pid" ] || { echo 'watcher pid file missing after start' >&2; exit 1; }
old_pid=$(cat "$MOCK_TMP/ipv6_watch.pid")
[ -d "/proc/$old_pid" ] || { echo 'watcher process not running after start' >&2; exit 1; }
PATH="$MOCK_BIN:$PATH" CRASHDIR="$MOCK_CRASH" TMPDIR="$MOCK_TMP" sh "$MOCK_CRASH/starts/fw_ipv6_watch.sh" stop
elapsed=$(($(date +%s) - start))
[ ! -e "$MOCK_TMP/ipv6_watch.pid" ] || { echo 'watcher pid file still present after stop' >&2; exit 1; }
[ ! -d "/proc/$old_pid" ] || { echo "watcher process $old_pid survived stop" >&2; exit 1; }
[ "$elapsed" -lt 8 ] || { echo "live stop took too long (${elapsed}s)" >&2; exit 1; }

echo 'ipv6 watcher stop tests passed'
