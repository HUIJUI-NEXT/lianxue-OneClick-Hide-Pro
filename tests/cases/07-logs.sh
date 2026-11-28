#!/bin/sh
# 07 — 日志（SPEC §5.6 / §5.1 log/logclear/logexport）
#      覆盖：格式、LOG| 镜像写日志、>512KB 滚动（LX_LOG_MAX 可调）、清空先备份、导出路径。

_run_log() { printf '%s/log/run.log' "$LX_STATE"; }

# ---------------------------------------------------------------------------
# 日志格式与 LOG| 镜像
# ---------------------------------------------------------------------------
register_test "07/log-格式与LOG镜像" tc_log_format_write
tc_log_format_write() {
    require_lx
    simulate_root kernelsu
    lx_ok "autoapply on（产生日志）" autoapply on
    assert_file "run.log 应存在" "$(_run_log)"
    _last=$(tail -n 1 "$(_run_log)" 2>/dev/null)
    assert_match "日志行格式 [时间] [级别] 内容" \
        '^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] \[(INFO|WARN|ERROR)\] .+' \
        "$_last"
    _log_line=$(printf '%s\n' "$LXOUT" | grep '^LOG|' | head -n 1)
    [ -n "$_log_line" ] || tb_fail "写操作应输出 LOG| 过程行"
    _msg=${_log_line#LOG|}
    assert_contains "LOG| 内容应同时写入 run.log" "$_msg" "$(cat "$(_run_log)")"
}

# ---------------------------------------------------------------------------
# 日志滚动：>512KB -> run.old.log
# ---------------------------------------------------------------------------
register_test "07/log-512KB滚动" tc_log_rolling
tc_log_rolling() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/log"
    inflate_log 620000
    assert_size "滚动前 run.log >512KB" 620000 "$(_run_log)"
    lx_ok "autoapply off（触发写日志/滚动）" autoapply off
    assert_file "应产生 run.old.log" "$LX_STATE/log/run.old.log"
    _old_size=$(stat -c '%s' "$LX_STATE/log/run.old.log")
    [ "$_old_size" -ge 512000 ] || tb_fail "run.old.log 应 >=512KB，实际 $_old_size"
    _new_size=$(stat -c '%s' "$(_run_log)" 2>/dev/null || echo 0)
    [ "$_new_size" -lt 512000 ] || tb_fail "滚动后新 run.log 应 <512KB，实际 $_new_size"
}

# ---------------------------------------------------------------------------
# LX_LOG_MAX 调小后滚动（快速验证边界，不必写 512KB）
# ---------------------------------------------------------------------------
register_test "07/log-LX_LOG_MAX可调" tc_log_max_env
tc_log_max_env() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/log"
    printf 'x\n' > "$(_run_log)"
    # 让阈值小于 1KB
    LX_LOG_MAX=100 sh "$LX_SH" autoapply off > /dev/null 2>&1 || true
    if [ -f "$LX_STATE/log/run.old.log" ]; then
        printf '    LX_LOG_MAX 已生效，滚动到 run.old.log\n'
    else
        skip "LX_LOG_MAX 未生效（实现用固定 524288 也可接受，SPEC 未强制可配）"
    fi
}

# ---------------------------------------------------------------------------
# 清空日志：先备份再清空
# ---------------------------------------------------------------------------
register_test "07/logclear-备份后清空" tc_logclear
tc_logclear() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/log"
    printf '[2026-01-01 00:00:00] [INFO] before-clear\n' > "$(_run_log)"
    lx_ok "logclear" logclear
    _size=$(stat -c '%s' "$(_run_log)" 2>/dev/null || echo notfound)
    [ "$_size" = "0" ] || [ "$_size" = "notfound" ] || tb_fail "logclear 后 run.log 应为空，实际 size=$_size"
    _bak=$(find "$LX_STATE/backups" -name 'run.log.bak' -type f 2>/dev/null | head -n 1)
    [ -n "$_bak" ] || tb_fail "logclear 前应备份日志到 backups/"
    assert_contains "备份内应含旧日志" "before-clear" "$(cat "$_bak")"
}

# ---------------------------------------------------------------------------
# 导出日志：$LX_EXPORT_DIR/log-<ts>.txt
# ---------------------------------------------------------------------------
register_test "07/logexport-路径与内容" tc_logexport
tc_logexport() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/log"
    printf '[2026-01-01 00:00:00] [INFO] export-me\n' > "$(_run_log)"
    lx_ok "logexport" logexport
    assert_section "export" export "$LXOUT"
    _path=$(kv export path "$LXOUT")
    [ -n "$_path" ] || tb_fail "logexport 未输出 [export] path="
    assert_file "导出文件应存在" "$_path"
    assert_contains "导出内容应含日志" "export-me" "$(cat "$_path")"
    case "$_path" in
        "$LX_EXPORT_DIR"/log-*.txt) ;;
        *) tb_fail "导出路径应在 $LX_EXPORT_DIR/log-<ts>.txt，实际 $_path" ;;
    esac
}

# ---------------------------------------------------------------------------
# log 命令 path 字段
# ---------------------------------------------------------------------------
register_test "07/log-path指向状态目录" tc_log_path
tc_log_path() {
    require_lx
    simulate_root kernelsu
    lx_ok "log" log 10
    assert_eq "log.path" "$(_run_log)" "$(kv log path "$LXOUT")"
}
