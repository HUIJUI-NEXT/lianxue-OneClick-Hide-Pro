#!/bin/sh
# 08 — 自检（SPEC §5.1 selfcheck）
#      12 个稳定 item；status(pass/warn/fail)；summary 的 pass/warn/fail/score；
#      score = round(100*(pass+0.5*warn)/total)（Lead 2026-11-28 确认）。

EXPECTED_IDS="env.root files.bundle cores.installed cores.active hma.service hma.config hma.targets keybox zn.hardening omk.service detect.coverage state.pending"

_selfcheck_count_status() {
    printf '%s\n' "$LXOUT" | grep -c "^status=$1$" | tr -d ' '
}
_selfcheck_expected_score() {
    awk -v p="$1" -v w="$2" -v f="$3" 'BEGIN {
        t = p + w + f
        if (t <= 0) { print 0; exit }
        printf "%d", (100 * (p + 0.5 * w) / t) + 0.5
    }'
}

_check_selfcheck_shape() {
    assert_section "summary" summary "$LXOUT"
    for _k in pass warn fail score; do
        assert_has_key "summary" summary "$_k" "$LXOUT"
    done
    _items=$(count_section item "$LXOUT")
    [ "$_items" -gt 0 ] || tb_fail "selfcheck 没有 [item] 段"
    _status_lines=$(printf '%s\n' "$LXOUT" | grep -c '^status=')
    assert_eq "[item] 数与 status 行数一致" "$_items" "$_status_lines"
    _bad_status=$(printf '%s\n' "$LXOUT" | grep '^status=' | grep -Ev '^status=(pass|warn|fail)$')
    [ -z "$_bad_status" ] || tb_fail "非法 status 值：$_bad_status"
    _id_lines=$(printf '%s\n' "$LXOUT" | grep '^id=')
    assert_eq "每个 item 应有 id" "$_items" "$(printf '%s\n' "$_id_lines" | wc -l | tr -d ' ')"
    _uniq=$(printf '%s\n' "$_id_lines" | sort -u | wc -l | tr -d ' ')
    assert_eq "item id 应唯一" "$_items" "$_uniq"
    for _k in id name status; do
        _n=$(printf '%s\n' "$LXOUT" | grep -c "^$_k=")
        assert_eq "每个 item 应有 $_k" "$_items" "$_n"
    done
    _pass=$(kv summary pass "$LXOUT")
    _warn=$(kv summary warn "$LXOUT")
    _fail=$(kv summary fail "$LXOUT")
    _score=$(kv summary score "$LXOUT")
    assert_match "summary.pass 应为数字" '^[0-9]+$' "$_pass"
    assert_match "summary.score 应为 0-100 整数" '^[0-9]+$' "$_score"
    if [ "$_score" -lt 0 ] || [ "$_score" -gt 100 ]; then
        tb_fail "score 越界：$_score"
    fi
    assert_eq "summary 计数应与 item 状态数一致（pass）" "$_pass" "$(_selfcheck_count_status pass)"
    assert_eq "summary 计数应与 item 状态数一致（warn）" "$_warn" "$(_selfcheck_count_status warn)"
    assert_eq "summary 计数应与 item 状态数一致（fail）" "$_fail" "$(_selfcheck_count_status fail)"
    _expect=$(_selfcheck_expected_score "$_pass" "$_warn" "$_fail")
    assert_eq "score 公式 round(100*(pass+0.5*warn)/total)" "$_expect" "$_score"
}

# ---------------------------------------------------------------------------
# 健康环境：12 项、评分计算、尽量全 pass
# ---------------------------------------------------------------------------
register_test "08/selfcheck-健康环境12项" tc_selfcheck_healthy
tc_selfcheck_healthy() {
    require_lx
    simulate_root kernelsu
    fake_cores_installed
    fake_zygiskd
    printf 'anonymous' > "$LX_ADB/zygisksu/memory_type"
    fake_hma_runtime status-workmode1.json
    fake_omk_installed
    fake_keybox_installed good.xml
    fake_hma_manager_installed
    lx_ok "targets-set" targets-set \
        "icu.nullptr.applistdetector,com.zhenxi.hunter,luna.safe.luna"
    lx_ok "selfcheck(健康环境)" selfcheck
    _check_selfcheck_shape
    assert_eq "稳定 12 项" 12 "$(count_section item "$LXOUT")"
    for _id in $EXPECTED_IDS; do
        printf '%s\n' "$LXOUT" | grep -qx "id=$_id" || tb_fail "缺少稳定自检项 id=$_id"
    done
    _fail=$(kv summary fail "$LXOUT")
    _pass=$(kv summary pass "$LXOUT")
    _warn=$(kv summary warn "$LXOUT")
    [ "$_fail" -eq 0 ] || tb_fail "健康环境不应有 fail 项：fail=$_fail warn=$_warn pass=$_pass；输出=$(printf '%s' "$LXOUT" | head -c 2000)"
    [ "$_pass" -ge 6 ] || tb_fail "健康环境 pass 数偏少：pass=$_pass 输出=$(printf '%s' "$LXOUT" | head -c 2000)"
}

# ---------------------------------------------------------------------------
# 坏环境：无 root / 无组件 -> fail>0、score 低、但仍 exit 0
# ---------------------------------------------------------------------------
register_test "08/selfcheck-坏环境评分下降" tc_selfcheck_broken
tc_selfcheck_broken() {
    require_lx
    simulate_root none
    lx_ok "selfcheck(无 root)" selfcheck
    _check_selfcheck_shape
    _fail=$(kv summary fail "$LXOUT")
    _score=$(kv summary score "$LXOUT")
    [ "$_fail" -gt 0 ] || tb_fail "无 root 环境应有 fail 项，实际 fail=0；输出=$(printf '%s' "$LXOUT" | head -c 2000)"
    [ "$_score" -lt 100 ] || tb_fail "存在 fail 项时 score 应 <100，实际 $_score"
    assert_contains "env.root 应判 fail" "id=env.root" "$LXOUT"
}

# ---------------------------------------------------------------------------
# selfcheck 不应改动用户数据区（state 目录自身记录 lastSelfcheck 允许）
# ---------------------------------------------------------------------------
register_test "08/selfcheck-只读不写" tc_selfcheck_readonly
tc_selfcheck_readonly() {
    require_lx
    simulate_root kernelsu
    fake_cores_installed
    fake_hma_runtime
    mkdir -p "$LX_SDCARD"
    printf 'user\n' > "$LX_SDCARD/user.txt"
    _before=$(find "$LX_MISC" "$LX_OMK_STATE" "$LX_OMK_DIR" "$LX_MODS" "$LX_SDCARD" 2>/dev/null | sort)
    lx_ok "selfcheck" selfcheck
    _after=$(find "$LX_MISC" "$LX_OMK_STATE" "$LX_OMK_DIR" "$LX_MODS" "$LX_SDCARD" 2>/dev/null | sort)
    assert_eq "selfcheck 不应改动用户数据/组件目录" "$_before" "$_after"
    assert_file "用户文件保留" "$LX_SDCARD/user.txt"
    assert_no_file "selfcheck 不应触发重启" "$FAKE_REBOOT_MARKER"
}
