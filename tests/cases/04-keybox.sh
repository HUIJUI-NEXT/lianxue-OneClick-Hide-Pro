#!/bin/sh
# 04 — keybox（SPEC §5.2 keybox / omk keybox、§6.5）
#      校验：合法/非法（缺标签）/超大（>64KB）/边界 64KB、备份、权限、重启标记、
#      私钥不回显（§7.9）、OMK 未安装报错。
# 说明：实现中 keybox 只读摘要的键带 keybox. 前缀（与 SPEC 字段名不一致，见 REPORT）。

_tgt_keybox() { printf '%s/keybox.xml' "$LX_OMK_DIR"; }

# keybox 源文件放 $LX_STATE/tmp（实现白名单只认 LX_STATE，不认重定向后的 LX_SDCARD）
_kb_src() { mkdir -p "$LX_STATE/tmp"; printf '%s/tmp/%s' "$LX_STATE" "$1"; }

# ---------------------------------------------------------------------------
# 只读 keybox 摘要
# ---------------------------------------------------------------------------
register_test "04/keybox-已装与内置摘要" tc_keybox_summary
tc_keybox_summary() {
    require_lx
    require_builtin_keybox
    simulate_root kernelsu
    fake_omk_installed
    fake_keybox_installed good.xml
    lx_ok "keybox" keybox
    assert_section "keybox" keybox "$LXOUT"
    assert_section "builtin" builtin "$LXOUT"
    for _k in exists size sha256 deviceId algos entries certs mtime; do
        assert_has_key "keybox" keybox "$_k" "$LXOUT"
    done
    for _k in keybox.exists keybox.size keybox.sha256 keybox.deviceId keybox.algos \
        keybox.entries keybox.certs keybox.mtime; do
        assert_has_key "keybox" keybox "$_k" "$LXOUT"
    done
    for _k in exists size sha256 deviceId algos entries certs mtime; do
        assert_has_key "builtin" builtin "$_k" "$LXOUT"
    done
    _good_sha=$(sha256sum "$FIXTURES/keybox/good.xml" | awk '{print $1}')
    assert_kv "keybox.exists" keybox exists 1 "$LXOUT"
    assert_eq "keybox.size" 5744 "$(kv keybox size "$LXOUT")"
    assert_eq "keybox.sha256" "$_good_sha" "$(kv keybox sha256 "$LXOUT")"
    assert_eq "keybox.deviceId" bb0d83fa2a47a1ae54c8c359778aaf35 "$(kv keybox deviceId "$LXOUT")"
    assert_contains "keybox.algos 应含 ecdsa" "ecdsa" "$(kv keybox algos "$LXOUT")"
    assert_eq "keybox.entries" 1 "$(kv keybox entries "$LXOUT")"
    assert_eq "keybox.certs" 4 "$(kv keybox certs "$LXOUT")"
    assert_eq "builtin.sha256 应等于模块内置 keybox" \
        "$(sha256sum "$LXPRO/module/data/keybox-default.xml" | awk '{print $1}')" \
        "$(kv builtin sha256 "$LXOUT")"
    assert_not_contains "输出不得包含私钥 PEM 内容" "PRIVATE KEY" "$LXOUT"
}

register_test "04/keybox-未安装时只读仍成功" tc_keybox_missing
tc_keybox_missing() {
    require_lx
    require_builtin_keybox
    simulate_root kernelsu
    lx_ok "keybox(未安装)" keybox
    assert_section "keybox" keybox "$LXOUT"
    assert_kv "keybox.exists" keybox exists 0 "$LXOUT"
    assert_section "builtin" builtin "$LXOUT"
    assert_eq "内置 keybox 应存在" 1 "$(kv builtin exists "$LXOUT")"
}

# ---------------------------------------------------------------------------
# omk keybox builtin：校验 -> 备份 -> 写目标 -> 权限 -> 重启标记
# ---------------------------------------------------------------------------
register_test "04/omk-keybox-builtin-安装成功" tc_omk_keybox_builtin
tc_omk_keybox_builtin() {
    require_lx
    require_builtin_keybox
    simulate_root kernelsu
    fake_omk_installed
    fake_keybox_installed good-alt.xml
    _old_sha=$(sha256sum "$FIXTURES/keybox/good-alt.xml" | awk '{print $1}')
    lx_ok "omk keybox builtin" omk keybox builtin
    assert_contains "输出应有 LOG| 过程" "LOG|" "$LXOUT"
    assert_file "目标 keybox 应存在" "$(_tgt_keybox)"
    assert_sha "目标应写成内置 keybox" \
        "$(sha256sum "$LXPRO/module/data/keybox-default.xml" | awk '{print $1}')" \
        "$(_tgt_keybox)"
    assert_mode "keybox 权限" 600 "$(_tgt_keybox)"
    assert_owner_if_possible "keybox owner" 1017 1017 "$(_tgt_keybox)"
    assert_file "应 touch OMK 重启标记 restart.all" "$LX_OMK_STATE/restart.all"
    _bak=$(find "$LX_STATE/backups" -path '*_keybox*' -name 'keybox.xml.bak' -type f 2>/dev/null | head -n 1)
    [ -n "$_bak" ] || tb_fail "替换 keybox 前应备份旧文件到 backups/<ts>_keybox/keybox.xml.bak"
    assert_sha "备份内容应为旧 keybox" "$_old_sha" "$_bak"
    assert_not_contains "输出不得包含私钥 PEM" "PRIVATE KEY" "$LXOUT"
}

# ---------------------------------------------------------------------------
# omk keybox <路径>：支持含中文/空格的路径
# ---------------------------------------------------------------------------
register_test "04/omk-keybox-路径含中文空格" tc_omk_keybox_path
tc_omk_keybox_path() {
    require_lx
    simulate_root kernelsu
    fake_omk_installed
    _src=$(_kb_src "我的 keybox 文件.xml")
    cp "$FIXTURES/keybox/good.xml" "$_src"
    lx_ok "omk keybox <中文路径>" omk keybox "$_src"
    assert_sha "目标 keybox 内容" \
        "$(sha256sum "$FIXTURES/keybox/good.xml" | awk '{print $1}')" \
        "$(_tgt_keybox)"
    assert_file "应 touch 重启标记" "$LX_OMK_STATE/restart.all"
}

# ---------------------------------------------------------------------------
# 非法 keybox：缺标签/空文件/截断 -> 拒绝且不破坏旧 keybox
# ---------------------------------------------------------------------------
register_test "04/omk-keybox-非法XML拒绝" tc_omk_keybox_invalid
tc_omk_keybox_invalid() {
    require_lx
    simulate_root kernelsu
    fake_omk_installed
    fake_keybox_installed good.xml
    _old_sha=$(sha256sum "$(_tgt_keybox)" | awk '{print $1}')
    for _f in no-attestation.xml no-private.xml no-cert.xml no-keybox.xml empty.xml truncated.xml; do
        _src=$(_kb_src "bad-$_f")
        cp "$FIXTURES/keybox/$_f" "$_src"
        lx_fail "omk keybox 非法(${_f})" omk keybox "$_src"
        _now=$(sha256sum "$(_tgt_keybox)" | awk '{print $1}')
        assert_eq "非法(${_f}) 不应覆盖旧 keybox" "$_old_sha" "$_now"
    done
}

# ---------------------------------------------------------------------------
# 超大 keybox：>64KB 拒绝，恰好 64KB 接受
# ---------------------------------------------------------------------------
register_test "04/omk-keybox-大小边界" tc_omk_keybox_size
tc_omk_keybox_size() {
    require_lx
    simulate_root kernelsu
    fake_omk_installed
    _src=$(_kb_src big64k1.xml)
    cp "$FIXTURES/keybox/oversized-64k1.xml" "$_src"
    lx_fail "omk keybox 64KB+1" omk keybox "$_src"
    _src=$(_kb_src big70k.xml)
    cp "$FIXTURES/keybox/oversized-70k.xml" "$_src"
    lx_fail "omk keybox 70KB" omk keybox "$_src"
    _src=$(_kb_src edge64k.xml)
    cp "$FIXTURES/keybox/boundary-64k.xml" "$_src"
    lx_ok "omk keybox 恰好 64KB" omk keybox "$_src"
    assert_size "64KB 边界文件已写入" 65536 "$(_tgt_keybox)"
}

# ---------------------------------------------------------------------------
# OMK 未安装 -> 写操作报错（ERR|30 约定）
# ---------------------------------------------------------------------------
register_test "04/omk-keybox-未装OMK报错" tc_omk_keybox_not_installed
tc_omk_keybox_not_installed() {
    require_lx
    simulate_root kernelsu
    _src=$(_kb_src good.xml)
    cp "$FIXTURES/keybox/good.xml" "$_src"
    lx_fail "omk keybox(OMK 未装)" omk keybox "$_src"
    assert_match "ERR 码应为 30" '^ERR\|30\|' "$(last_line "$LXOUT")"
    assert_no_file "不应写入 keybox" "$(_tgt_keybox)"
}

# ---------------------------------------------------------------------------
# keybox-builtin 别名（SPEC §5.3；实现缺失，用例作为待补命令检查）
# ---------------------------------------------------------------------------
register_test "04/keybox-builtin-别名" tc_keybox_builtin_alias
tc_keybox_builtin_alias() {
    require_lx
    require_builtin_keybox
    simulate_root kernelsu
    fake_omk_installed
    lx_ok "keybox-builtin" keybox-builtin
    assert_sha "别名应安装内置 keybox" \
        "$(sha256sum "$LXPRO/module/data/keybox-default.xml" | awk '{print $1}')" \
        "$(_tgt_keybox)"
}

# ---------------------------------------------------------------------------
# 白名单外的 keybox 路径拒绝
# ---------------------------------------------------------------------------
register_test "04/omk-keybox-白名单外路径拒绝" tc_omk_keybox_outside
tc_omk_keybox_outside() {
    require_lx
    simulate_root kernelsu
    fake_omk_installed
    lx_fail "omk keybox /etc/passwd" omk keybox /etc/passwd
    assert_no_file "不应写入 keybox" "$(_tgt_keybox)"
}
