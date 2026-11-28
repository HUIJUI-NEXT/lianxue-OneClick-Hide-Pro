#!/bin/sh
# 03 — HMA 运行配置（SPEC §5.2 hma dump/apply/targets-refresh、§6.3）
#      重点：热重载（in-place 写保持 inode）、备份、权限 owner、无 dataDir 创建、
#      写失败不破坏旧配置、targets 输出。
# 说明：hma apply 要求 HMA-OSS 已安装（实现约定 ERR|30）。

_hma_installed() { install_module_fixture hma_oss_zygisk; }

_apply_last_json() {
    cp "$FIXTURES/hma/hma-last.json" "$LX_STATE/hma_last.json"
}

# ---------------------------------------------------------------------------
# hma dump
# ---------------------------------------------------------------------------
register_test "03/hma-dump-现有配置" tc_hma_dump_exists
tc_hma_dump_exists() {
    require_lx
    simulate_root kernelsu
    fake_hma_runtime status-workmode1.json
    lx_ok "hma dump" hma dump
    _b64=$(b64_data "$LXOUT")
    assert_is_b64 "hma dump data" "$_b64"
    assert_b64_json_eq_file "hma dump 内容" "$_b64" "$HMA_RUNTIME_DIR/config.json"
}

register_test "03/hma-dump-无运行目录输出空" tc_hma_dump_missing
tc_hma_dump_missing() {
    require_lx
    simulate_root kernelsu
    lx_ok "hma dump(无配置)" hma dump
    assert_eq "无配置时输出为空" "" "$(b64_data "$LXOUT")"
}

# ---------------------------------------------------------------------------
# hma apply — 正常路径（备份 + in-place + 权限 + 回报）
# ---------------------------------------------------------------------------
register_test "03/hma-apply-热重载与备份" tc_hma_apply_ok
tc_hma_apply_ok() {
    require_lx
    simulate_root kernelsu
    _hma_installed
    fake_hma_runtime status-workmode1.json
    _apply_last_json
    _old_sha=$(sha256sum "$HMA_RUNTIME_DIR/config.json" | awk '{print $1}')
    _inode_before=$(stat -c '%i' "$HMA_RUNTIME_DIR/config.json")

    lx_ok "hma apply" hma apply
    assert_section "hmaApply" hmaApply "$LXOUT"
    for _k in mode reloaded dataDir targets; do
        assert_has_key "hmaApply" hmaApply "$_k" "$LXOUT"
    done
    assert_kv "hmaApply.mode 应等于 status.workMode" hmaApply mode 1 "$LXOUT"
    assert_kv_ok "hmaApply.reloaded 0/1" hmaApply reloaded "$LXOUT" "0|1"

    # in-place 写入：inode 必须保持不变，否则 HMA FileObserver 不会热重载
    _inode_after=$(stat -c '%i' "$HMA_RUNTIME_DIR/config.json")
    assert_eq "config.json 必须原地写入（inode 不变）" "$_inode_before" "$_inode_after"
    assert_json_eq_file "config.json 应等于 hma_last.json" \
        "$FIXTURES/hma/hma-last.json" "$(cat "$HMA_RUNTIME_DIR/config.json")"
    assert_mode "config.json 权限" 600 "$HMA_RUNTIME_DIR/config.json"
    assert_owner_if_possible "config.json owner" 1000 1000 "$HMA_RUNTIME_DIR/config.json"
    # 备份了旧配置（backups/<ts>_hma/config.json.bak）
    _bak=$(find "$LX_STATE/backups" -path '*_hma*' -name 'config.json.bak' -type f 2>/dev/null | head -n 1)
    [ -n "$_bak" ] || tb_fail "hma apply 未在 backups/<ts>_hma/ 下备份旧 config.json"
    assert_sha "备份内容应为旧配置" "$_old_sha" "$_bak"
    assert_contains "state.ini 记录 lastApplyHma" "lastApplyHma=" "$(cat "$LX_STATE/state.ini")"
}

# ---------------------------------------------------------------------------
# hma apply — 无 dataDir：创建随机目录（16 位小写）+ 权限
# ---------------------------------------------------------------------------
register_test "03/hma-apply-无dataDir自动创建" tc_hma_apply_create_datadir
tc_hma_apply_create_datadir() {
    require_lx
    simulate_root kernelsu
    _hma_installed
    _apply_last_json
    lx_ok "hma apply(无 dataDir)" hma apply
    _dirs=$(find "$LX_MISC" -maxdepth 1 -type d -name 'hide_my_applist_*' 2>/dev/null)
    _count=$(printf '%s\n' "$_dirs" | awk 'NF' | wc -l)
    assert_eq "应且仅应创建一个 HMA 运行目录" 1 "$_count"
    _name=${_dirs##*/}
    printf '%s' "$_name" | grep -Eq '^hide_my_applist_[a-z0-9]{16}$' \
        || tb_fail "HMA 目录名应为 hide_my_applist_<16位小写>，实际 $_name"
    assert_mode "HMA 目录权限" 700 "$_dirs"
    assert_owner_if_possible "HMA 目录 owner" 1000 1000 "$_dirs"
    assert_file "应写入 config.json" "$_dirs/config.json"
    assert_mode "config.json 权限" 600 "$_dirs/config.json"
    assert_owner_if_possible "config.json owner" 1000 1000 "$_dirs/config.json"
    assert_json_eq_file "新建 config.json 应等于 hma_last.json" \
        "$FIXTURES/hma/hma-last.json" "$(cat "$_dirs/config.json")"
}

# ---------------------------------------------------------------------------
# hma apply — 写失败：不得破坏旧配置（用 config.json 为目录模拟 I/O 失败）
# ---------------------------------------------------------------------------
register_test "03/hma-apply-写失败回滚不破坏旧配置" tc_hma_apply_write_fail
tc_hma_apply_write_fail() {
    require_lx
    simulate_root kernelsu
    _hma_installed
    fake_hma_runtime status-workmode1.json
    _apply_last_json
    mv "$HMA_RUNTIME_DIR/config.json" "$HMA_RUNTIME_DIR/config.json.real"
    mkdir -p "$HMA_RUNTIME_DIR/config.json"
    printf 'sentinel\n' > "$HMA_RUNTIME_DIR/config.json/sentinel"

    lx_fail "hma apply(写失败)" hma apply
    assert_last_err "写失败应有 ERR 行" "$LXOUT"
    assert_dir "config.json 仍应是目录（不被 rm -rf）" "$HMA_RUNTIME_DIR/config.json"
    assert_file "旧配置 sentinel 未被删除" "$HMA_RUNTIME_DIR/config.json/sentinel"
}

# ---------------------------------------------------------------------------
# hma apply — 缺少 hma_last.json / HMA 未安装
# ---------------------------------------------------------------------------
register_test "03/hma-apply-缺hma_last报错" tc_hma_apply_missing_last
tc_hma_apply_missing_last() {
    require_lx
    simulate_root kernelsu
    _hma_installed
    rm -f "$LX_STATE/hma_last.json"
    lx_fail "hma apply(无 hma_last)" hma apply
    assert_match "缺少 hma_last 应为 ERR|41" '^ERR\|41\|' "$(last_line "$LXOUT")"
}

register_test "03/hma-apply-HMA未装报错" tc_hma_apply_not_installed
tc_hma_apply_not_installed() {
    require_lx
    simulate_root kernelsu
    _apply_last_json
    lx_fail "hma apply(HMA 未装)" hma apply
    assert_match "HMA 未装应为 ERR|30" '^ERR\|30\|' "$(last_line "$LXOUT")"
}

# ---------------------------------------------------------------------------
# hma apply — 两次应用幂等
# ---------------------------------------------------------------------------
register_test "03/hma-apply-幂等" tc_hma_apply_twice
tc_hma_apply_twice() {
    require_lx
    simulate_root kernelsu
    _hma_installed
    fake_hma_runtime status-workmode1.json
    _apply_last_json
    lx_ok "hma apply 第一次" hma apply
    _sha1=$(sha256sum "$HMA_RUNTIME_DIR/config.json" | awk '{print $1}')
    sleep 1
    lx_ok "hma apply 第二次" hma apply
    _sha2=$(sha256sum "$HMA_RUNTIME_DIR/config.json" | awk '{print $1}')
    assert_eq "两次 apply 结果一致" "$_sha1" "$_sha2"
    _nbak=$(find "$LX_STATE/backups" -name 'config.json.bak' -type f 2>/dev/null | wc -l)
    [ "$_nbak" -ge 2 ] || tb_fail "每次 apply 都应备份旧配置，实际备份数 $_nbak"
}

# ---------------------------------------------------------------------------
# targets / targets-refresh
# ---------------------------------------------------------------------------
register_test "03/targets-当前目标" tc_targets
tc_targets() {
    require_lx
    simulate_root kernelsu
    lx_ok "targets-set" targets-set "com.tencent.mm,org.telegram.messenger"
    lx_ok "targets" targets
    assert_section "hmaTargets" hmaTargets "$LXOUT"
    assert_contains "targets 应包含已设置的包" "com.tencent.mm" "$(section_body hmaTargets "$LXOUT")"
    assert_contains "targets 应包含已设置的包" "org.telegram.messenger" "$(section_body hmaTargets "$LXOUT")"
}

register_test "03/targets-refresh-建议列表格式" tc_targets_refresh
tc_targets_refresh() {
    require_lx
    simulate_root kernelsu
    lx_ok "hma targets-refresh" hma targets-refresh
    assert_section "targets" targets "$LXOUT"
    _lines=$(section_body targets "$LXOUT" | sed 's/^- //' | awk 'NF')
    [ -n "$_lines" ] || tb_fail "targets-refresh 应至少给出一个建议目标"
    printf '%s\n' "$_lines" | grep -Eq '^[A-Za-z0-9_.]+\|(detector|rootmanager|bank|game|手动)$' \
        || tb_fail "targets-refresh 行格式应为 pkg|reason，实际：$_lines"
    assert_contains "应识别出已装检测软件" "icu.nullptr.applistdetector" "$_lines"
}
