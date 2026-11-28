# shellcheck shell=sh
# 一键隐藏 Pro v2.1 fix 全量版 — QA 测试公共库（POSIX sh）
#
# 职责：
#   1. 把 SPEC 里的真机绝对路径通过 LX_* 环境变量重定向到 tests/tmp/；
#   2. PATH 前置 tests/fakebin（root 管理器 / pm / settings / am 等桩程序）；
#   3. 提供断言、区块解析、fake 状态构造等工具函数。
#
# 约定：run.sh 先 export TEST_ROOT/LXPRO/LX_SH/ORIG_PATH，再 source 本文件。

: "${TEST_ROOT:?TEST_ROOT 未设置（应由 run.sh 导出）}"
: "${LXPRO:?LXPRO 未设置（应由 run.sh 导出）}"
: "${LX_SH:?LX_SH 未设置（应由 run.sh 导出）}"

FIXTURES="$TEST_ROOT/fixtures"
FAKEBIN="$TEST_ROOT/fakebin"
REAL_TIMEOUT=${REAL_TIMEOUT:-/usr/bin/timeout}
REAL_PATH=${ORIG_PATH:-$PATH}
# ---------------------------------------------------------------------------
# 注册与用例生命周期
# ---------------------------------------------------------------------------

# register_test <用例名> <函数名>
register_test() {
    printf '%s|%s|%s\n' "${CASE_FILE:-unknown}" "$2" "$1" >> "$REGISTRY"
}

# skip <原因>：退出码 77 由 run.sh 记为 SKIP
skip() {
    printf '    SKIP: %s\n' "$*"
    exit 77
}

# require_lx：核心脚本缺失时给出明确提示
require_lx() {
    if [ ! -f "$LX_SH" ]; then
        skip "尚未实现 module/bin/lx.sh（Lead 实现中）"
    fi
}

# ---------------------------------------------------------------------------
# 环境重定向
# ---------------------------------------------------------------------------

_sanitize() {
    printf '%s' "$1" | tr ' /' '__' | tr -cd 'A-Za-z0-9_.-'
}

# setup_base_env <用例名>：为每个用例建独立沙箱目录并导出 LX_* 环境
setup_base_env() {
    _case_name=$1
    WORK="$TEST_ROOT/tmp/cases/$(_sanitize "$_case_name")"
    rm -rf "$WORK"
    mkdir -p "$WORK"
    export WORK

    # 真机路径 -> 测试沙箱（SPEC §4/§5；变量命名以 Lead 2026-11-28 确认为准）
    export LX_ADB="$WORK/data/adb"
    export LX_DATA="$LX_ADB"
    export LX_STATE="$LX_ADB/oneclickhide"
    export LX_MODS="$LX_ADB/modules"
    export LX_MODS_UPDATE="$LX_ADB/modules_update"
    export LX_MISC="$WORK/data/misc"
    export LX_OMK_STATE="$LX_ADB/omk"
    export LX_OMK="$LX_OMK_STATE"
    export LX_OMK_DIR="$LX_MISC/keystore/omk"
    export LX_SDCARD="$WORK/sdcard"
    export LX_DOWNLOAD="$LX_SDCARD/Download"
    export LX_EXPORT_DIR="$LX_DOWNLOAD/一键隐藏"
    export LX_MODDIR="$LXPRO/module"

    # fakebin 数据源
    export FAKE_LOG="$WORK/fake.log"
    export FAKE_PROPS_FILE="$WORK/props.ini"
    export FAKE_SETTINGS_DB="$WORK/settings.ini"
    export FAKE_PM_PACKAGES="$WORK/pm-packages.txt"
    export FAKE_PM_APK_DIR="$WORK/pm-apks"
    export FAKE_PROCESSES="$WORK/processes.txt"
    export FAKE_REBOOT_MARKER="$WORK/reboot.marker"
    export FAKE_AM_MARKER="$WORK/am.marker"
    export FAKE_ROOT_IMPL=kernelsu
    export FAKE_UID=0
    export FAKE_GID=0
    export FAKE_SDK=34
    export FAKE_ANDROID=14
    export FAKE_ABI=arm64-v8a
    export FAKE_EXTRACT_MANAGER=1
    export PATH="$FAKEBIN:$REAL_PATH"

    # 目录骨架
    mkdir -p "$LX_ADB/ksu/bin" "$LX_ADB/magisk" "$LX_MODS" "$LX_MODS_UPDATE" \
        "$LX_MISC" "$LX_OMK_STATE" "$LX_OMK_DIR" "$LX_SDCARD/Download" \
        "$LX_EXPORT_DIR" "$FAKE_PM_APK_DIR"
    # 真机布局：root 检测按 $LX_ADB/{ksu/bin/ksud,magisk/magisk,ap/bin/apd} 找二进制
    ln -sf "$FAKEBIN/ksud" "$LX_ADB/ksu/bin/ksud"
    rm -rf "$LX_ADB/magisk" "$LX_ADB/ap"
    mkdir -p "$LX_ADB/magisk"
    : > "$WORK/processes.txt"
    cp "$FIXTURES/props/default.ini" "$FAKE_PROPS_FILE"
    cp "$FIXTURES/settings/default.ini" "$FAKE_SETTINGS_DB"
    cp "$FIXTURES/pm/packages-installed.txt" "$FAKE_PM_PACKAGES"

    # 子进程清理（fake 守护进程等）
    : > "$WORK/.pids"
    trap 'cleanup_case' EXIT

    # lx.sh init 保证状态目录/默认配置存在（失败留给用例断言）
    if [ -f "$LX_SH" ]; then
        "$REAL_TIMEOUT" 60 sh "$LX_SH" init > "$WORK/.init.out" 2>&1 || true
    fi
    return 0
}

cleanup_case() {
    [ -n "${WORK:-}" ] || return 0
    if [ -f "$WORK/.pids" ]; then
        while IFS= read -r _pid; do
            if [ -n "$_pid" ]; then
                kill "$_pid" 2>/dev/null || true
            fi
        done < "$WORK/.pids"
    fi
    return 0
}

# 模拟不同 root 实现；none=无 root 环境
simulate_root() {
    _impl=$1
    export FAKE_ROOT_IMPL="$_impl"
    rm -rf "$LX_ADB/ksu" "$LX_ADB/magisk" "$LX_ADB/ap"
    case "$_impl" in
        kernelsu)
            mkdir -p "$LX_ADB/ksu/bin"
            ln -sf "$FAKEBIN/ksud" "$LX_ADB/ksu/bin/ksud" ;;
        magisk)
            mkdir -p "$LX_ADB/magisk"
            ln -sf "$FAKEBIN/magisk" "$LX_ADB/magisk/magisk" ;;
        apatch)
            mkdir -p "$LX_ADB/ap/bin"
            ln -sf "$FAKEBIN/apd" "$LX_ADB/ap/bin/apd" ;;
        none)
            export FAKE_UID=2000; export FAKE_GID=2000 ;;
        *) return 1 ;;
    esac
    return 0
}

# ---------------------------------------------------------------------------
# 调用 lx.sh
# ---------------------------------------------------------------------------

# lx_capture [args...]：执行 lx.sh，结果放 LXOUT/LXERR/LXRC（退出码放 LXRC）
lx_capture() {
    LXRC=0
    : > "$WORK/.lx.out"
    : > "$WORK/.lx.err"
    "$REAL_TIMEOUT" 300 sh "$LX_SH" "$@" > "$WORK/.lx.out" 2> "$WORK/.lx.err" || LXRC=$?
    # shellcheck disable=SC2034  # 供用例断言使用
    LXOUT=$(cat "$WORK/.lx.out")
    # shellcheck disable=SC2034  # 供用例断言失败时输出 stderr
    LXERR=$(cat "$WORK/.lx.err")
    printf '%s' "$LXOUT" > "$WORK/.lx.out.saved"
    return 0
}

# lx_ok <说明> [args...]：要求退出码 0
lx_ok() {
    _desc=$1
    shift
    lx_capture "$@"
    [ "$LXRC" -eq 0 ] || tb_fail "$_desc: 退出码 $LXRC（期望 0）；stderr=$(head -c 500 "$WORK/.lx.err")；stdout 末尾=$(printf '%s\n' "$LXOUT" | tail -n 5)"
    return 0
}

# lx_fail <说明> [args...]：要求退出码非 0，且最后一行是 ERR|<code>|<msg>
lx_fail() {
    _desc=$1
    shift
    lx_capture "$@"
    [ "$LXRC" -ne 0 ] || tb_fail "$_desc: 期望失败但退出码为 0；stdout=$(printf '%s' "$LXOUT" | head -c 500)"
    _last=$(printf '%s\n' "$LXOUT" | awk 'NF { line=$0 } END { print line }')
    printf '%s\n' "$_last" | grep -Eq '^ERR\|[0-9]+\|.+$' \
        || tb_fail "$_desc: 失败时最后一行应为 ERR|<code>|<message>，实际 [$_last]；stderr=$(head -c 300 "$WORK/.lx.err")"
    return 0
}

# ---------------------------------------------------------------------------
# 断言
# ---------------------------------------------------------------------------

tb_fail() {
    printf '    FAIL: %s\n' "$*"
    exit 1
}

assert_eq() {
    _desc=$1
    _exp=$2
    _act=$3
    [ "$_exp" = "$_act" ] || tb_fail "$_desc：期望 [$_exp]，实际 [$_act]"
}

assert_ne() {
    _desc=$1
    _exp=$2
    _act=$3
    [ "$_exp" != "$_act" ] || tb_fail "$_desc：不应等于 [$_exp]"
}

assert_contains() {
    _desc=$1
    _needle=$2
    _text=$3
    printf '%s' "$_text" | grep -Fq -- "$_needle" || tb_fail "$_desc：输出不包含 [$_needle]；实际=$(printf '%s' "$_text" | head -c 600)"
}

assert_not_contains() {
    _desc=$1
    _needle=$2
    _text=$3
    if printf '%s' "$_text" | grep -Fq -- "$_needle"; then
        tb_fail "$_desc：输出不应包含 [$_needle]"
    fi
}

assert_match() {
    _desc=$1
    _re=$2
    _text=$3
    printf '%s' "$_text" | grep -Eq -- "$_re" || tb_fail "$_desc：不匹配 /$_re/；实际=$(printf '%s' "$_text" | head -c 600)"
}

assert_no_crlf() {
    _desc=$1
    if printf '%s' "$2" | grep -q "$(printf '\r')"; then
        tb_fail "$_desc：输出含 CR（要求单行无 \\r）"
    fi
}

assert_file() {
    [ -f "$2" ] || tb_fail "$1：文件不存在 $2"
}

assert_no_file() {
    [ ! -e "$2" ] || tb_fail "$1：文件不应存在 $2"
}

assert_dir() {
    [ -d "$2" ] || tb_fail "$1：目录不存在 $2"
}

assert_mode() {
    _desc=$1
    _exp=$2
    _path=$3
    _act=$(stat -c '%a' "$_path" 2>/dev/null) || tb_fail "$_desc：stat 失败 $_path"
    [ "$_act" = "$_exp" ] || tb_fail "$_desc：权限期望 $_exp 实际 $_act（$_path）"
}

assert_owner() {
    _desc=$1
    _exp_uid=$2
    _exp_gid=$3
    _path=$4
    _uid=$(stat -c '%u' "$_path" 2>/dev/null) || tb_fail "$_desc：stat 失败 $_path"
    _gid=$(stat -c '%g' "$_path" 2>/dev/null) || tb_fail "$_desc：stat 失败 $_path"
    assert_eq "$_desc uid" "$_exp_uid" "$_uid"
    assert_eq "$_desc gid" "$_exp_gid" "$_gid"
}

assert_sha() {
    _desc=$1
    _exp=$2
    _path=$3
    _act=$(sha256sum "$_path" | awk '{print $1}')
    assert_eq "$_desc" "$_exp" "$_act"
}

assert_size() {
    _desc=$1
    _exp=$2
    _path=$3
    _act=$(stat -c '%s' "$_path" 2>/dev/null) || tb_fail "$_desc：文件不存在 $_path"
    assert_eq "$_desc" "$_exp" "$_act"
}

assert_b64_matches_file() {
    _desc=$1
    _path=$2
    _b64=$3
    _exp=$(base64 < "$_path" | tr -d '\n')
    [ "$_exp" = "$_b64" ] || tb_fail "$_desc：base64 内容与 $_path 不一致（b64 长度 ${#_b64}，期望长度 ${#_exp}）"
}

# ---------------------------------------------------------------------------
# 输出格式解析（SPEC §5：section + key=value / - item / pkg|label|cat）
# ---------------------------------------------------------------------------

assert_section() {
    _desc=$1
    _sec=$2
    _text=$3
    printf '%s\n' "$_text" | grep -qx "\[$_sec\]" || tb_fail "$_desc：缺少 [$_sec] 段；实际=$(printf '%s' "$_text" | head -c 800)"
}

count_section() {
    printf '%s\n' "$2" | awk -v s="[$1]" '$0==s{n++} END{print n+0}'
}

# section_body <段名> <文本>：返回该段内的 key=value 行（重复段合并）
section_body() {
    printf '%s\n' "$2" | awk -v s="[$1]" '
        $0==s { f=1; next }
        /^\[[A-Za-z0-9_.-]+\]$/ { f=0 }
        f { print }
    '
}

# kv <段名> <键> <文本>：取第一个匹配值
kv() {
    section_body "$1" "$3" | awk -F= -v k="$2" '$1==k { sub(/^[^=]*=/,""); print; exit }'
}

assert_kv() {
    _desc=$1
    _sec=$2
    _key=$3
    _want=$4
    _text=$5
    _act=$(kv "$_sec" "$_key" "$_text")
    assert_eq "$_desc ($_sec.$_key)" "$_want" "$_act"
}

assert_has_key() {
    _desc=$1
    _sec=$2
    _key=$3
    _text=$4
    section_body "$_sec" "$_text" | grep -q "^$_key=" \
        || tb_fail "$_desc：[$_sec] 段缺少键 $_key；实际=$(section_body "$_sec" "$_text" | head -c 800)"
}

assert_kv_ok() {
    # 断言键存在且值属于给定枚举：assert_kv_enum <desc> <sec> <key> <text> <v1|v2|...>
    _desc=$1
    _sec=$2
    _key=$3
    _text=$4
    _enums=$5
    _act=$(kv "$_sec" "$_key" "$_text")
    case "|$_enums|" in
        *"|$_act|"*) ;;
        *) tb_fail "$_desc：[$_sec] $_key=$_act 不在允许值 ($_enums) 内" ;;
    esac
}

# out_lines <文本>：去掉空行
out_lines() {
    printf '%s\n' "$1" | awk 'NF'
}

# last_line <文本>：最后一行非空行
last_line() {
    printf '%s\n' "$1" | awk 'NF { line=$0 } END { print line }'
}

# 断言最后一行是 ERR|<code>|<msg>
assert_last_err() {
    _desc=$1
    _text=$2
    _last=$(last_line "$_text")
    printf '%s\n' "$_last" | grep -Eq '^ERR\|[0-9]+\|.+$' \
        || tb_fail "$_desc：最后一行应为 ERR|<code>|<message>，实际 [$_last]"
}

# 字段级：取 pkg|label|cat 的第 n 段
field() {
    printf '%s' "$1" | cut -d'|' -f"$2"
}

# ---------------------------------------------------------------------------
# fake 状态构造
# ---------------------------------------------------------------------------

install_module_fixture() {
    _id=$1
    _src="$FIXTURES/modules/$_id/module.prop"
    [ -f "$_src" ] || tb_fail "fixtures 缺少模块 $_id 的 module.prop"
    mkdir -p "$LX_MODS/$_id"
    cp "$_src" "$LX_MODS/$_id/module.prop"
}

install_all_module_fixtures() {
    for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
        install_module_fixture "$_id"
    done
}

install_older_module_fixture() {
    # 模拟旧版本已装（用于 updateAvailable 用例）
    _id=$1
    install_module_fixture "$_id"
    sed -i 's/^versionCode=.*/versionCode=1/' "$LX_MODS/$_id/module.prop"
    sed -i 's/^version=.*/version=old-version/' "$LX_MODS/$_id/module.prop"
}

fake_hma_manager_installed() {
    : > "$FAKE_PM_APK_DIR/org.frknkrc44.hma_oss.apk"
}

fake_hma_manager_missing() {
    rm -f "$FAKE_PM_APK_DIR/org.frknkrc44.hma_oss.apk"
}

# fake_hma_runtime [status fixture]：构造 HMA 运行目录（config.json + status.json）
fake_hma_runtime() {
    _status=${1:-status-workmode1.json}
    _random=$(tr -dc 'a-z0-9' < /dev/urandom 2>/dev/null | dd bs=1 count=16 2>/dev/null)
    [ -n "$_random" ] || _random=abcdefghijklmnop
    _dir="$LX_MISC/hide_my_applist_$_random"
    mkdir -p "$_dir"
    cp "$FIXTURES/hma/config-complex.json" "$_dir/config.json"
    cp "$FIXTURES/hma/$_status" "$_dir/status.json"
    chmod 700 "$_dir"
    chmod 600 "$_dir/config.json" "$_dir/status.json"
    chown 1000:1000 "$_dir" 2>/dev/null || true
    chown 1000:1000 "$_dir/config.json" "$_dir/status.json" 2>/dev/null || true
    HMA_RUNTIME_DIR="$_dir"
    export HMA_RUNTIME_DIR
}

# fake_keybox_installed [fixture 名]：把 keybox 放到 OMK 目标路径
fake_keybox_installed() {
    _kb=${1:-good.xml}
    mkdir -p "$LX_OMK_DIR"
    cp "$FIXTURES/keybox/$_kb" "$LX_OMK_DIR/keybox.xml"
    chmod 600 "$LX_OMK_DIR/keybox.xml"
    chown 1017:1017 "$LX_OMK_DIR/keybox.xml" 2>/dev/null || true
}

# 启动一个假守护进程：cmdline 含 <匹配串>，pid 写 $1；并追加到待清理列表
fake_daemon_start() {
    _match=$1
    _pidfile=$2
    sh -c 'sleep 300; :' "$_match" &
    _pid=$!
    printf '%s\n' "$_pid" >> "$WORK/.pids"
    printf '%s\n' "$_pid" > "$_pidfile"
    printf '%s\n' "$_match" >> "$FAKE_PROCESSES"
    printf '%s\n' "$_pid"
}

# fake_omk_installed：OMK 模块 + 两个守护进程都在跑
fake_omk_installed() {
    install_module_fixture oh_my_keymint
    mkdir -p "$LX_OMK_STATE"
    fake_daemon_start "$LX_MODS/oh_my_keymint/daemon" "$LX_OMK_STATE/keymint-daemon.pid" >/dev/null
    fake_daemon_start "$LX_MODS/oh_my_keymint/daemon-injector" "$LX_OMK_STATE/injector-daemon.pid" >/dev/null
}

# fake_all_view_installed：ZN + HMA + LSPosed + OMK 都"已装"（不含 OMK 守护进程）
fake_cores_installed() {
    install_all_module_fixtures
}

# fake_job_dir <jobid> <state> [log 内容]：手工构造 job 状态目录
fake_job_dir() {
    _jid=$1
    _state=$2
    _log=${3:-}
    _dir="$LX_STATE/jobs/$_jid"
    mkdir -p "$_dir"
    printf '%s\n' "$_state" > "$_dir/state"
    printf '0\n' > "$_dir/code"
    printf 'install all\n' > "$_dir/cmd"
    printf '1\n' > "$_dir/pid"
    if [ -n "$_log" ]; then
        printf '%s\n' "$_log" > "$_dir/log"
    else
        : > "$_dir/log"
    fi
    printf '%s' "$_dir"
}

# 把 run.log 撑到指定大小（用于滚动测试）
inflate_log() {
    _size=$1
    mkdir -p "$LX_STATE/log"
    if [ -f "$LX_STATE/log/run.log" ]; then
        _cur=$(stat -c '%s' "$LX_STATE/log/run.log")
    else
        : > "$LX_STATE/log/run.log"
        _cur=0
    fi
    _need=$((_size - _cur))
    if [ "$_need" -gt 0 ]; then
        dd if=/dev/zero bs=1024 count=$((_need / 1024 + 1)) 2>/dev/null | tr '\0' 'x' | head -c "$_need" >> "$LX_STATE/log/run.log"
    fi
}

# 替换 props 文件并把 lx init 之后的状态重置（boot 未完成场景）
set_props_fixture() {
    cp "$FIXTURES/props/$1" "$FAKE_PROPS_FILE"
}

# ---------------------------------------------------------------------------
# fakebin 调用记录查询
# ---------------------------------------------------------------------------

# fake_calls <命令名>：打印该桩程序的调用参数（每次一行）
fake_calls() {
    [ -f "$FAKE_LOG" ] || return 0
    awk -F'\t' -v c="$1" '$1==c { sub(/^[^\t]*\t/, ""); print }' "$FAKE_LOG"
}

fake_call_count() {
    fake_calls "$1" | wc -l | tr -d ' '
}

fake_clear() {
    : > "$FAKE_LOG"
}

# 记录中出现某子串的次数
fake_contains_count() {
    fake_calls "$1" | grep -Fc -- "$2" || true
}

# ---------------------------------------------------------------------------
# JSON 断言（用 python3 做语义比较，忽略字段顺序）
# ---------------------------------------------------------------------------

assert_json_eq_file() {
    _desc=$1
    _file=$2
    _json=$3
    printf '%s' "$_json" | python3 -c '
import json, sys
expected = json.load(open(sys.argv[1], encoding="utf-8"))
actual = json.loads(sys.stdin.read() or "{}")
if expected != actual:
    print("JSON 不一致: expected=%r actual=%r" % (expected, actual))
    sys.exit(1)
' "$_file" || tb_fail "$_desc：JSON 内容与 $_file 不一致"
}

# 断言单行 base64 解码后与 JSON 文件语义一致
assert_b64_json_eq_file() {
    _desc=$1
    _b64=$2
    _file=$3
    printf '%s' "$_b64" | base64 -d > "$WORK/.b64decoded.json" 2>/dev/null         || tb_fail "$_desc：base64 解码失败（长度 ${#_b64}）"
    assert_json_eq_file "$_desc" "$_file" "$(cat "$WORK/.b64decoded.json")"
}

# 断言文本是合法单行 base64（允许末尾 =）
assert_is_b64() {
    _desc=$1
    _b64=$2
    [ -n "$_b64" ] || tb_fail "$_desc：base64 为空"
    printf '%s' "$_b64" | grep -Eq '^[A-Za-z0-9+/]+=*$' \
        || tb_fail "$_desc：不是合法 base64（长度 ${#_b64}）"
    if printf '%s' "$_b64" | grep -q "$(printf '\r')"; then
        tb_fail "$_desc：base64 含 CR"
    fi
}

# ---------------------------------------------------------------------------
# 组件运行态模拟
# ---------------------------------------------------------------------------

# fake_zygiskd：让 cores/hide/zn 命令能读到 Zygisk Next 的 zygiskd
fake_zygiskd() {
    mkdir -p "$LX_MODS/zygisksu/bin"
    cat > "$LX_MODS/zygisksu/bin/zygiskd" <<'ZYGISKD'
#!/bin/sh
printf 'zygiskd\t%s\n' "$*" >> "${FAKE_LOG:-/dev/null}" 2>/dev/null || true
case "$1" in
  status)
    printf 'Zygisk Next %s\n' "${FAKE_ZYGISK_VER:-1.5.3}"
    printf 'memory-type: %s\n' "$(cat "${LX_ADB:-/data/adb}/zygisksu/memory_type" 2>/dev/null || echo default)"
    printf 'denylist-policy: enforced\n'
    printf 'enforce-denylist: enabled\n'
    ;;
  memory-type|linker|denylist-policy|enforce-denylist|klog)
    case "$1" in
      memory-type) printf '%s' "$2" > "${LX_ADB:-/data/adb}/zygisksu/memory_type" ;;
      linker) printf '%s' "$2" > "${LX_ADB:-/data/adb}/zygisksu/linker" ;;
      denylist-policy) printf '%s' "$2" > "${LX_ADB:-/data/adb}/zygisksu/denylist_policy" ;;
      enforce-denylist) printf '%s' "$2" > "${LX_ADB:-/data/adb}/zygisksu/enforce" ;;
      klog) printf '%s' "$2" > "${LX_ADB:-/data/adb}/zygisksu/klog" ;;
    esac
    ;;
  *) exit 0 ;;
esac
ZYGISKD
    chmod 755 "$LX_MODS/zygisksu/bin/zygiskd"
}

# fake_lspd_running：让 pidof lspd 返回结果（cores.active 用）
fake_lspd_running() {
    printf '%s\n' "/data/adb/modules/zygisk_lsposed/lspd" >> "$FAKE_PROCESSES"
}

# 从 b64-read / hma dump 输出中取 base64：
#   新契约：stdout 为纯单行 base64；旧格式兼容 data= 行。
b64_data() {
    _d=$(printf '%s\n' "$1" | sed -n 's/^data=//p' | tail -n 1)
    if [ -n "$_d" ]; then printf '%s' "$_d"; return 0; fi
    printf '%s\n' "$1" | grep -E '^[A-Za-z0-9+/]+=*$' | tail -n 1
}

# proot 里 chown 可能被禁止：先探测，不可用则跳过 owner 断言（真机 root 可用）
chown_works() {
    if [ -n "${_CHOWN_WORKS:-}" ]; then [ "$_CHOWN_WORKS" = 1 ]; return $?; fi
    _probe="$WORK/.chown.probe"
    : > "$_probe"
    if chown 1000:1000 "$_probe" 2>/dev/null && [ "$(stat -c '%u' "$_probe")" = "1000" ]; then
        _CHOWN_WORKS=1
    else
        _CHOWN_WORKS=0
    fi
    rm -f "$_probe"
    [ "$_CHOWN_WORKS" = 1 ]
}

assert_owner_if_possible() {
    _desc=$1; _uid=$2; _gid=$3; _path=$4
    if chown_works; then
        assert_owner "$_desc" "$_uid" "$_gid" "$_path"
    else
        printf '    SKIP owner 断言（本机 chown 不可用）：%s\n' "$_desc"
    fi
}

# ---------------------------------------------------------------------------
# 可选资源守卫（开源仓库不含第三方组件/私钥；缺资源时跳过相关用例）
# ---------------------------------------------------------------------------
require_bundle() {
    [ -f "$LXPRO/module/zips/zygisk_next.zip" ] && \
    [ -f "$LXPRO/module/zips/hma_oss.zip" ] && \
    [ -f "$LXPRO/module/zips/lsposed.zip" ] && \
    [ -f "$LXPRO/module/zips/ohmykeymint.zip" ] || \
        skip "module/zips/ 缺少第三方组件包（先运行 scripts/prepare-components.sh）"
}

require_builtin_keybox() {
    [ -f "$LXPRO/module/data/keybox-default.xml" ] || \
        skip "缺少 module/data/keybox-default.xml（仓库不含 keybox；构建时可选）"
    return 0
}

