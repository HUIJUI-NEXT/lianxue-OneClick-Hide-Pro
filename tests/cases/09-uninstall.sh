#!/bin/sh
# 09 — 卸载安全（SPEC §7：绝不删除用户数据、绝不自动重启）
#      静态扫描 + 在沙箱副本里真实执行 uninstall.sh，验证用户数据完好。

# 在副本里执行，绝不在源码树上跑（防止实现里的 rm -rf "$MODDIR" 误删工程）
_make_module_copy() {
    _dst="$WORK/module_copy"
    mkdir -p "$_dst"
    tar -C "$LXPRO/module" --exclude='zips' --exclude='webroot' -cf - . 2>/dev/null \
        | tar -C "$_dst" -xf - 2>/dev/null
    printf '%s' "$_dst"
}

# ---------------------------------------------------------------------------
# 静态扫描：卸载/开机脚本不得出现删用户数据或自动重启的危险模式
# ---------------------------------------------------------------------------
register_test "09/uninstall-静态危险模式扫描" tc_uninstall_static_scan
tc_uninstall_static_scan() {
    _danger=0
    for _f in "$LXPRO/module/uninstall.sh" "$LXPRO/module/customize.sh" \
        "$LXPRO/module/service.sh" "$LXPRO/module/action.sh" "$LXPRO/module/bin/lib.sh"; do
        [ -f "$_f" ] || continue
        _hits=$(grep -nE 'rm[[:space:]]+-[a-zA-Z]*r[a-zA-Z]*[[:space:]]+(/data/misc|/sdcard|/storage|/data/data/)' "$_f" 2>/dev/null)
        if [ -n "$_hits" ]; then
            printf '    危险删除模式 %s:\n%s\n' "$_f" "$_hits"
            _danger=1
        fi
        _hits=$(grep -nE '(^|[^-])\breboot\b|svc[[:space:]]+power[[:space:]]+reboot' "$_f" 2>/dev/null | grep -v '^[0-9]*:[[:space:]]*#')
        if [ -n "$_hits" ]; then
            printf '    脚本内出现 reboot：%s\n%s\n' "$_f" "$_hits"
            _danger=1
        fi
        _hits=$(grep -nE 'pm[[:space:]]+clear|rm[[:space:]]+-rf?[[:space:]]+/data/adb/modules/?$' "$_f" 2>/dev/null)
        if [ -n "$_hits" ]; then
            printf '    pm clear / 删除整个 modules 目录：%s\n%s\n' "$_f" "$_hits"
            _danger=1
        fi
    done
    [ "$_danger" -eq 0 ] || tb_fail "模块脚本包含危险模式（见上），必须交给 Lead 修"
}

# ---------------------------------------------------------------------------
# 运行时：卸载不删用户数据/其他模块/HMA 配置/OMK keybox，不重启
# ---------------------------------------------------------------------------
register_test "09/uninstall-不删用户数据" tc_uninstall_runtime
tc_uninstall_runtime() {
    require_lx
    [ -f "$LXPRO/module/uninstall.sh" ] || skip "module/uninstall.sh 尚未实现"

    # 用户数据
    printf 'user-photo\n' > "$LX_SDCARD/user-data.txt"
    fake_hma_runtime status-workmode1.json
    _hma_config_sha=$(sha256sum "$HMA_RUNTIME_DIR/config.json" | awk '{print $1}')
    fake_omk_installed
    fake_keybox_installed good.xml
    _keybox_sha=$(sha256sum "$LX_OMK_DIR/keybox.xml" | awk '{print $1}')
    # 其他模块
    mkdir -p "$LX_MODS/com.other.module"
    printf 'id=com.other.module\n' > "$LX_MODS/com.other.module/module.prop"
    # 本模块状态
    mkdir -p "$LX_STATE/log"
    printf 'state\n' > "$LX_STATE/config.ini"

    _copy=$(_make_module_copy)
    [ -f "$_copy/uninstall.sh" ] || tb_fail "复制模块目录失败"

    _rc=0
    "$REAL_TIMEOUT" 60 sh "$_copy/uninstall.sh" > "$WORK/uninstall.out" 2>&1 || _rc=$?
    assert_eq "uninstall.sh 退出码" 0 "$_rc"

    assert_file "用户 sdcard 文件必须保留" "$LX_SDCARD/user-data.txt"
    assert_eq "HMA 配置必须保留" "$_hma_config_sha" \
        "$(sha256sum "$HMA_RUNTIME_DIR/config.json" | awk '{print $1}')"
    assert_eq "OMK keybox 必须保留" "$_keybox_sha" \
        "$(sha256sum "$LX_OMK_DIR/keybox.xml" | awk '{print $1}')"
    assert_file "其他模块必须保留" "$LX_MODS/com.other.module/module.prop"
    assert_no_file "卸载不得自动重启" "$FAKE_REBOOT_MARKER"
    # 源码树必须完好（防 rm -rf MODDIR）
    [ -d "$LXPRO/module" ] || tb_fail "源码树 module/ 不应被删除"
}

# ---------------------------------------------------------------------------
# 卸载脚本应提示用户数据保留策略（文档性检查，软性）
# ---------------------------------------------------------------------------
register_test "09/uninstall-包含提示信息" tc_uninstall_message
tc_uninstall_message() {
    [ -f "$LXPRO/module/uninstall.sh" ] || skip "module/uninstall.sh 尚未实现"
    _out=$(cat "$LXPRO/module/uninstall.sh")
    assert_match "uninstall.sh 应有用户可见提示（ui_print/echo）" 'ui_print|echo' "$_out"
}
