#!/bin/sh
# 10 — 边界与配置命令（SPEC §5.3 / §6.1）
#      路径含空格/中文、config-get、各 set 命令、幂等、未知键保留、无 CRLF。

# config-get 原样输出 config.ini 全文
_config_data() { printf '%s' "$1"; }

# ---------------------------------------------------------------------------
# LX_STATE 含空格和中文
# ---------------------------------------------------------------------------
register_test "10/状态目录含空格中文" tc_state_dir_unicode
tc_state_dir_unicode() {
    require_lx
    simulate_root kernelsu
    export LX_STATE="$WORK/状态 目录/oneclickhide"
    export LX_RUNLOG="$LX_STATE/log/run.log"
    lx_ok "init(空格路径)" init
    assert_dir "空格路径状态目录" "$LX_STATE"
    assert_file "空格路径 config.ini" "$LX_STATE/config.ini"
    assert_dir "空格路径 log 目录" "$LX_STATE/log"
    lx_ok "env(空格路径)" env
    assert_eq "env.stateDir 应精确匹配含空格路径" "$LX_STATE" "$(kv env stateDir "$LXOUT")"
    mkdir -p "$LX_STATE/tmp"
    _b64=$(printf '数据 data\n' | base64 | tr -d '\n')
    lx_ok "b64-write(空格路径)" b64-write "$LX_STATE/tmp/文件 一.txt" "$_b64"
    lx_ok "b64-read(空格路径)" b64-read "$LX_STATE/tmp/文件 一.txt"
    assert_eq "含空格路径写入/读出" "$_b64" "$(b64_data "$LXOUT")"
    lx_ok "autoapply on(空格路径)" autoapply on
    lx_ok "log(空格路径)" log 5
    assert_eq "log.path 含空格" "$LX_RUNLOG" "$(kv log path "$LXOUT")"
}

# ---------------------------------------------------------------------------
# config-get：输出状态目录配置（当前实现 [config] file= + [data] 全文）
# ---------------------------------------------------------------------------
register_test "10/config-get-内容一致" tc_config_get
tc_config_get() {
    require_lx
    simulate_root kernelsu
    lx_ok "init" init
    lx_ok "config-get" config-get
    assert_eq "config-get 应原样输出 config.ini" \
        "$(cat "$LX_STATE/config.ini")" "$(_config_data "$LXOUT")"
    assert_no_crlf "config-get 输出" "$LXOUT"
}

# ---------------------------------------------------------------------------
# 配置 set 命令
# ---------------------------------------------------------------------------
register_test "10/config-开关命令" tc_config_setters
tc_config_setters() {
    require_lx
    simulate_root kernelsu
    lx_ok "autoapply on" autoapply on
    lx_ok "profile aggressive" profile aggressive
    lx_ok "targets-set" targets-set "com.a.app,com.b.app"
    lx_ok "presets-set" presets-set "root_apps,detector_apps"
    lx_ok "extras-set" extras-set "com.extra.app"
    lx_ok "config-get" config-get
    _conf=$(_config_data "$LXOUT")
    assert_contains "autoApply=1" "autoApply=1" "$_conf"
    assert_contains "profile=aggressive" "profile=aggressive" "$_conf"
    assert_contains "targets=com.a.app,com.b.app" "targets=com.a.app,com.b.app" "$_conf"
    assert_contains "presets=root_apps,detector_apps" "presets=root_apps,detector_apps" "$_conf"
    assert_contains "extras=com.extra.app" "extras=com.extra.app" "$_conf"
    # targets.txt 只保留合法包名
    _targets=$(cat "$LX_STATE/targets.txt")
    assert_contains "targets.txt 写入 com.a.app" "com.a.app" "$_targets"
    assert_contains "targets.txt 写入 com.b.app" "com.b.app" "$_targets"
}

# ---------------------------------------------------------------------------
# set 命令幂等：重复执行不产生重复行
# ---------------------------------------------------------------------------
register_test "10/config-set幂等" tc_config_setters_idempotent
tc_config_setters_idempotent() {
    require_lx
    simulate_root kernelsu
    lx_ok "autoapply on 1" autoapply on
    lx_ok "autoapply on 2" autoapply on
    lx_ok "profile recommended 1" profile recommended
    lx_ok "profile recommended 2" profile recommended
    assert_eq "autoApply 不应重复" 1 "$(grep -c '^autoApply=' "$LX_STATE/config.ini")"
    assert_eq "profile 不应重复" 1 "$(grep -c '^profile=' "$LX_STATE/config.ini")"
}

# ---------------------------------------------------------------------------
# 未知配置键保留（兼容旧/新版本 config.ini）
# ---------------------------------------------------------------------------
register_test "10/config-未知键保留" tc_config_unknown_key
tc_config_unknown_key() {
    require_lx
    simulate_root kernelsu
    printf 'futureKey=keep-me\n' >> "$LX_STATE/config.ini"
    lx_ok "autoapply on" autoapply on
    lx_ok "config-get" config-get
    _conf=$(_config_data "$LXOUT")
    assert_contains "未知键应保留" "futureKey=keep-me" "$_conf"
    assert_contains "autoApply 应更新" "autoApply=1" "$_conf"
}

# ---------------------------------------------------------------------------
# 各命令输出不得含 CR（WebView 解析）
# ---------------------------------------------------------------------------
register_test "10/输出无CRLF" tc_no_crlf
tc_no_crlf() {
    require_lx
    simulate_root kernelsu
    fake_cores_installed
    for _cmd in env cores hide detect selfcheck config-get; do
        lx_ok "$_cmd" "$_cmd"
        assert_no_crlf "$_cmd 输出" "$LXOUT"
    done
}
