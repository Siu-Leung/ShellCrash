#!/bin/sh
# Regression tests for audited upstream PR adaptations (#1387, #1393, #1398, #1399, #1400, #1402, #1410).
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

# 1. PR #1402: clash_modify.sh merger_yaml allows user.yaml to override ipv6 without prefix false-delete
(
    work="$SANDBOX/pr1402"
    mkdir -p "$work/crash/yamls" "$work/tmp"
    cat >"$work/tmp/set.yaml" <<'EOF'
mode: Rule
allow-lan: false
ipv6: true
unified-delay: true
EOF
    cat >"$work/crash/yamls/user.yaml" <<'EOF'
ipv6: false
mode-custom: keep-mode
EOF
    : >"$work/tmp/geodata_base.yaml"
    : >"$work/tmp/rules.yaml"
    : >"$work/tmp/rule-providers.yaml"
    : >"$work/core.yaml"
    CRASHDIR="$work/crash" TMPDIR="$work/tmp" core_config="$work/core.yaml" yaml_char='' dns_mod='fake-ip' \
        sh -c '. "'"$ROOT"'/scripts/starts/clash_modify.sh"; merger_yaml'
    [ "$(grep -c '^ipv6:' "$work/tmp/config.yaml")" -eq 1 ] || exit 1
    grep -qx 'ipv6: false' "$work/tmp/config.yaml" || exit 1
    grep -qx 'mode: Rule' "$work/tmp/config.yaml" || exit 1
) && pass "PR#1402 clash_modify user.yaml ipv6 override & exact key match" || fail "PR#1402" "clash_modify dedup failed"

# 2. PR #1399: fw_start.sh disables IPv4 rp_filter & src_valid_mark in Tproxy mode, but NOT in firewall_area=4
(
    work="$SANDBOX/pr1399"
    mkdir -p "$work/proc/eth0" "$work/proc/all"
    # Extract the guarded Tproxy sysctl block from fw_start.sh and redirect /proc/sys/net/ipv4/conf to sandbox
    awk '/^#Tproxy模式需要关闭/{p=1} /^#判断代理用途/{p=0} p{print}' "$ROOT/scripts/starts/fw_start.sh" |
        sed "s|/proc/sys/net/ipv4/conf|$work/proc|g" >"$work/tproxy_block.sh"
    [ -s "$work/tproxy_block.sh" ] || exit 1

    # Case A: firewall_area=1 + Tproxy -> writes 0 and logs
    printf '1\n' >"$work/proc/eth0/rp_filter"
    printf '1\n' >"$work/proc/all/src_valid_mark"
    sh -c '
        firewall_area=1; redir_mod=Tproxy
        logger() { printf "%s|%s\n" "$1" "$2" >"'"$work"'/log_a"; }
        . "'"$work"'/tproxy_block.sh"
    '
    [ "$(cat "$work/proc/eth0/rp_filter")" = "0" ] || exit 1
    [ "$(cat "$work/proc/all/src_valid_mark")" = "0" ] || exit 1
    grep -q 'src_valid_mark' "$work/log_a" || exit 1

    # Case B: firewall_area=4 (pure mode) + Tproxy -> MUST NOT alter sysctls
    printf '1\n' >"$work/proc/eth0/rp_filter"
    printf '1\n' >"$work/proc/all/src_valid_mark"
    rm -f "$work/log_b"
    sh -c '
        firewall_area=4; redir_mod=Tproxy
        logger() { printf "%s|%s\n" "$1" "$2" >"'"$work"'/log_b"; }
        . "'"$work"'/tproxy_block.sh"
    '
    [ "$(cat "$work/proc/eth0/rp_filter")" = "1" ] || exit 1
    [ "$(cat "$work/proc/all/src_valid_mark")" = "1" ] || exit 1
    [ ! -e "$work/log_b" ] || exit 1
) && pass "PR#1399 fw_start Tproxy rp_filter/src_valid_mark guarded by firewall_area!=4" || fail "PR#1399" "fw_start Tproxy sysctl guard failed"

# 3. PR #1410: snapshot_init.sh tproxyfix preserves valid shell syntax in qca-nss-ecm and updates sysctl.d conf
(
    work="$SANDBOX/pr1410"
    mkdir -p "$work/init.d" "$work/sysctl.d" "$work/bin"
    cat >"$work/init.d/qca-nss-ecm" <<'EOF'
#!/bin/sh
enable_bridge() {
    if [ "$1" = "1" ]; then
        sysctl -w net.bridge.bridge-nf-call-iptables=1
        #sysctl -w net.bridge.bridge-nf-call-ip6tables=1
    fi
}
EOF
    cat >"$work/sysctl.d/qca-nss-ecm.conf" <<'EOF'
net.bridge.bridge-nf-call-iptables=1
net.bridge.bridge-nf-call-ip6tables=1
EOF
    cat >"$work/bin/sysctl" <<'EOF'
#!/bin/sh
exit 0
EOF
    chmod +x "$work/bin/sysctl"
    awk '/^tproxyfix\(\)/{p=1} p{print} p && /^}/{exit}' "$ROOT/scripts/starts/snapshot_init.sh" |
        sed "s|/etc/init.d/qca-nss-ecm|$work/init.d/qca-nss-ecm|g; s|/etc/sysctl.d/qca-nss-ecm.conf|$work/sysctl.d/qca-nss-ecm.conf|g" >"$work/tproxyfix.sh"
    PATH="$work/bin:$PATH" sh -c '. "'"$work"'/tproxyfix.sh"; tproxyfix'
    sh -n "$work/init.d/qca-nss-ecm" || exit 1
    grep -q 'sysctl -w net.bridge.bridge-nf-call-iptables=0' "$work/init.d/qca-nss-ecm" || exit 1
    grep -q 'sysctl -w net.bridge.bridge-nf-call-ip6tables=0' "$work/init.d/qca-nss-ecm" || exit 1
    ! grep -q '#sysctl' "$work/init.d/qca-nss-ecm" || exit 1
    grep -qx 'net.bridge.bridge-nf-call-iptables=0' "$work/sysctl.d/qca-nss-ecm.conf" || exit 1
    grep -qx 'net.bridge.bridge-nf-call-ip6tables=0' "$work/sysctl.d/qca-nss-ecm.conf" || exit 1
) && pass "PR#1410 snapshot_init tproxyfix preserves shell syntax and sets =0" || fail "PR#1410" "tproxyfix failed"

# 4. PR #1398: bfstart.sh migrates legacy 6-field shellcrash:x:0:7890::: to locked 7-field entry
(
    work="$SANDBOX/pr1398"
    mkdir -p "$work"
    awk '/^#添加shellcrash用户/{p=1} /^#加载系统内核组件/{p=0} p{print}' "$ROOT/scripts/starts/bfstart.sh" |
        sed "s|/etc/passwd|$work/passwd|g; s|/etc/group|$work/group|g" >"$work/user_block.sh"

    # 4a: migrate legacy 6-field entry
    printf 'root:x:0:0:root:/root:/bin/sh\nshellcrash:x:0:7890:::\n' >"$work/passwd"
    : >"$work/group"
    sh -c 'ckcmd() { return 1; }; firewall_area=1; . "'"$work"'/user_block.sh"'
    grep -qx 'shellcrash:!:0:7890::/nonexistent:/bin/sh' "$work/passwd" || exit 1
    grep -qx 'root:x:0:0:root:/root:/bin/sh' "$work/passwd" || exit 1

    # 4b: fresh creation without useradd writes 7-field locked entry
    printf 'root:x:0:0:root:/root:/bin/sh\n' >"$work/passwd"
    sh -c 'ckcmd() { return 1; }; firewall_area=2; . "'"$work"'/user_block.sh"'
    grep -qx 'shellcrash:!:0:7890::/nonexistent:/bin/sh' "$work/passwd" || exit 1

    # 4c: procd, openrc, and start_legacy all match ^shellcrash:[x!]:0:7890:
    for f in scripts/starts/shellcrash.procd scripts/starts/shellcrash.openrc scripts/starts/start_legacy.sh; do
        grep -q '\^shellcrash:\[x!\]:0:7890:' "$ROOT/$f" || exit 1
    done
) && pass "PR#1398 legacy 6-field passwd migration & [x!] service matchers" || fail "PR#1398" "passwd migration failed"

# 5. PR #1393: --no-same-owner detection in set_config.sh / 9_upgrade.sh, check_core.sh fallbacks, strict tar rc
(
    work="$SANDBOX/pr1393"
    mkdir -p "$work/bin" "$work/crash/configs" "$work/crash/libs" "$work/crash/starts" "$work/tmp"
    # 5a: check_core.sh defaults TMPDIR & BINDIR when directories.env is absent
    cat >"$work/crash/libs/check_target.sh" <<'EOF'
:
EOF
    cat >"$work/crash/libs/core_tools.sh" <<'EOF'
:
EOF
    res=$(CRASHDIR="$work/crash" TMPDIR='' BINDIR='' sh -c '. "'"$ROOT"'/scripts/starts/check_core.sh"; printf "%s|%s\n" "$TMPDIR" "$BINDIR"')
    [ "$res" = "/tmp/ShellCrash|$work/crash" ] || exit 1

    # 5b: set_config.sh apply_script_upgrade passes --no-same-owner when supported and fails closed on tar non-zero
    cat >"$work/bin/tar" <<EOF
#!/bin/sh
if [ "\$1" = "--help" ]; then
    printf '  --no-same-owner\n'
    exit 0
fi
printf '%s\n' "\$*" >>"$work/tar.log"
case "\$1" in
    -tzf) printf 'start.sh\nmenu.sh\ninit.sh\nlibs/get_config.sh\n'; exit 0 ;;
    -tvzf) printf -- '-rw-r--r-- root/root 10 2026-01-01 00:00 init.sh\n'; exit 0 ;;
    -zxf)
        # Even if init.sh gets created, non-zero exit from tar MUST abort upgrade (fail closed)!
        dest=
        while [ \$# -gt 0 ]; do
            [ "\$1" = "-C" ] && dest=\$2
            shift
        done
        [ -n "\$dest" ] && printf '#!/bin/sh\n' >"\$dest/init.sh"
        exit 2
        ;;
esac
EOF
    chmod +x "$work/bin/tar"
    printf 'fake-tar\n' >"$work/fake.tar.gz"
    if PATH="$work/bin:$PATH" CRASHDIR="$work/crash" TMPDIR="$work/tmp" \
        sh -c '. "'"$ROOT"'/scripts/libs/set_config.sh"; apply_script_upgrade "'"$work"'/fake.tar.gz"'; then
        exit 1
    fi
    grep -q -- '--no-same-owner' "$work/tar.log" || exit 1

    # 5c: 9_upgrade.sh initializes tar_para='--no-same-owner' when supported
    grep -q "tar --help 2>&1 | grep -q 'no-same-owner' && tar_para='--no-same-owner'" "$ROOT/scripts/menus/9_upgrade.sh" || exit 1

    # 5d: ShellCrash.tar.gz entries use 0:0 (root/root) ownership
    bad_owner=$(tar -tvzf "$ROOT/ShellCrash.tar.gz" | awk '$2 != "root/root" && $2 != "0/0" { print; exit }')
    [ -z "$bad_owner" ] || { echo "non-root owner in ShellCrash.tar.gz: $bad_owner" >&2; exit 1; }
) && pass "PR#1393 --no-same-owner detection, fail-closed tar rc, check_core defaults & 0:0 tarball" || fail "PR#1393" "tar/check_core check failed"

# 6. PR #1387 & #1400 regression lock: stale-var resets in providers & task_cmd && chain
(
    grep -q "providers_tags=''" "$ROOT/scripts/menus/providers_clash.sh" || exit 1
    grep -q "skip_cert_verify=''" "$ROOT/scripts/menus/providers_clash.sh" || exit 1
    grep -q "providers_tags=''" "$ROOT/scripts/menus/providers_singbox.sh" || exit 1
    grep -q "override_tls=''" "$ROOT/scripts/menus/providers_singbox.sh" || exit 1
    grep -q 'get_core_config && "\$CRASHDIR"/start.sh restart' "$ROOT/scripts/menus/task_cmd.sh" || exit 1
) && pass "PR#1387/#1400 regression lock (providers stale vars & task_cmd && chain)" || fail "PR#1387/#1400" "regression lock failed"

# 7. sing-box >= 1.14.9-reF1nd: local_sub_convert passes ephemeral DNS stub during check without polluting final config.json
(
    grep -q '"tag": "dns_proxy"' "$ROOT/scripts/libs/local_sub_convert.sh" || exit 1
    grep -q '"tag": "dns_proxy_server"' "$ROOT/scripts/libs/local_sub_convert.sh" || exit 1
    grep -q 'CrashCore check -D "\$_verify_dir" -c "\$TMPDIR/config.json" -c "\$_verify_dns"' "$ROOT/scripts/libs/local_sub_convert.sh" || exit 1
) && pass "sing-box >= 1.14.9-reF1nd ephemeral DNS stub validation in local_sub_convert.sh" || fail "singbox-1.14.9-check" "missing DNS stub check"

printf 'upstream PR fixes suite: %d passed, %d failed\n' "$pass_count" "$fail_count"
[ "$fail_count" -eq 0 ]
