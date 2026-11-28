#!/bin/sh
# 06 — 后台任务（SPEC §5.4）：id 格式、状态文件、轮询 done/failed、增量日志、
#      未知 job、超时判定（15 分钟无输出视为 failed）、失败码传递。
# 说明：实现命令为 `job status` / `job log`（SPEC 写的是 job-status/job-log，见 REPORT）。

JOB_STATE=
JOB_CODE=

_job_start_get_id() {
    lx_ok "job start $*" job start "$@"
    _jid=$(kv job id "$LXOUT")
    [ -n "$_jid" ] || tb_fail "job start 未输出 [job] id=；实际=$LXOUT"
    printf '%s' "$_jid"
}

_job_poll() {
    _jid=$1
    _i=0
    JOB_STATE=running
    JOB_CODE=
    while [ "$_i" -lt 400 ]; do
        lx_capture job status "$_jid"
        JOB_STATE=$(kv jobStatus state "$LXOUT")
        JOB_CODE=$(kv jobStatus code "$LXOUT")
        [ "$JOB_STATE" != "running" ] && break
        sleep 0.25
        _i=$((_i + 1))
    done
    [ "$JOB_STATE" != "running" ] || tb_fail "job $_jid 超过 100s 仍未结束"
}

# ---------------------------------------------------------------------------
# 正常 job：install all
# ---------------------------------------------------------------------------
register_test "06/job-install-正常完成" tc_job_install_ok
tc_job_install_ok() {
    require_lx
    simulate_root kernelsu
    fake_hma_manager_missing
    _jid=$(_job_start_get_id install all)
    assert_match "job id 格式 <ts>-<pid>" '^[0-9]+-[0-9A-Za-z]+$' "$_jid"
    assert_dir "job 目录" "$LX_STATE/jobs/$_jid"
    assert_file "job 状态文件 state" "$LX_STATE/jobs/$_jid/state"
    assert_file "job 日志 log" "$LX_STATE/jobs/$_jid/log"
    assert_file "job 命令 cmd" "$LX_STATE/jobs/$_jid/cmd"

    _job_poll "$_jid"
    assert_eq "job 状态" "done" "$JOB_STATE"
    assert_eq "job 退出码" 0 "$JOB_CODE"
    [ -d "$LX_MODS/zygisksu" ] || tb_fail "job 完成后应安装组件"
    assert_eq "pendingReboot" 1 "$(awk -F= '$1=="pendingReboot"{print $2}' "$LX_STATE/state.ini" 2>/dev/null)"

    lx_ok "job status 已结束" job status "$_jid"
    assert_section "jobStatus" jobStatus "$LXOUT"
    for _k in id state code lines cmd; do
        assert_has_key "jobStatus" jobStatus "$_k" "$LXOUT"
    done
    assert_kv "jobStatus.state" jobStatus state "done" "$LXOUT"

    # 增量日志：offset 是行号，第二次不重复
    lx_ok "job log offset=0" job log "$_jid" 0
    assert_section "jobLog" jobLog "$LXOUT"
    assert_has_key "jobLog" jobLog next "$LXOUT"
    _next1=$(kv jobLog next "$LXOUT")
    if [ -z "$_next1" ] || [ "$_next1" -le 0 ]; then
        tb_fail "jobLog.next 应大于 0，实际 [$_next1]"
    fi
    _lines1=$(section_body jobLog "$LXOUT" | sed 's/^- //' | awk 'NF')
    [ -n "$_lines1" ] || tb_fail "job 日志不应为空"
    lx_ok "job log offset=$_next1" job log "$_jid" "$_next1"
    _next2=$(kv jobLog next "$LXOUT")
    [ "$_next2" -ge "$_next1" ] || tb_fail "jobLog.next 应单调递增：$_next1 -> $_next2"
    _lines2=$(section_body jobLog "$LXOUT" | sed 's/^- //' | awk 'NF')
    _first1=$(printf '%s\n' "$_lines1" | head -n 1)
    if printf '%s\n' "$_lines2" | grep -qxF -- "$_first1"; then
        tb_fail "增量日志重复返回了旧行：$_first1"
    fi
}

# ---------------------------------------------------------------------------
# 失败 job：单组件失败 -> job failed + 退出码非 0
# ---------------------------------------------------------------------------
register_test "06/job-失败状态与退出码" tc_job_failed
tc_job_failed() {
    require_lx
    simulate_root kernelsu
    export FAKE_KSUD_FAIL_MATCH=hma_oss
    _jid=$(_job_start_get_id install all)
    _job_poll "$_jid"
    assert_eq "失败 job 状态" "failed" "$JOB_STATE"
    [ -n "$JOB_CODE" ] || tb_fail "失败 job 应有 code 字段"
    [ "$JOB_CODE" -ne 0 ] || tb_fail "失败 job 的 code 应非 0，实际 $JOB_CODE"
    lx_ok "job status 失败" job status "$_jid"
    assert_kv "jobStatus.state=failed" jobStatus state "failed" "$LXOUT"
    assert_eq "jobStatus.code 与 code 文件一致" "$JOB_CODE" \
        "$(tr -d '[:space:]' < "$LX_STATE/jobs/$_jid/code" 2>/dev/null)"
}

# ---------------------------------------------------------------------------
# 未知 job / 未知 action
# ---------------------------------------------------------------------------
register_test "06/job-未知id与非法action" tc_job_unknown
tc_job_unknown() {
    require_lx
    simulate_root kernelsu
    # 未知 id：允许 ERR，或返回 state=failed（实现当前返回 failed 且 exit 0）
    lx_capture job status "9999999999-zzzz"
    if [ "$LXRC" -eq 0 ]; then
        assert_kv "未知 job 应报告 failed" jobStatus state failed "$LXOUT"
    else
        assert_last_err "未知 job 的 ERR 行" "$LXOUT"
    fi
    # 未知 id 的 job log：必须失败
    lx_capture job log "9999999999-zzzz" 0
    [ "$LXRC" -ne 0 ] || tb_fail "job log 未知 id 应失败"
    lx_capture job start definitely-bogus-action
    if [ "$LXRC" -eq 0 ]; then
        _jid=$(kv job id "$LXOUT")
        [ -n "$_jid" ] || tb_fail "非法 action 启动应有 [job] id="
        _job_poll "$_jid"
        assert_eq "非法 action 的 job 应失败" "failed" "$JOB_STATE"
    else
        assert_last_err "非法 action 直接拒绝时应给 ERR" "$LXOUT"
    fi
}

# ---------------------------------------------------------------------------
# 超时判定：running 但 15 分钟无输出 -> failed
# ---------------------------------------------------------------------------
register_test "06/job-15分钟无输出判失败" tc_job_stale_timeout
tc_job_stale_timeout() {
    require_lx
    simulate_root kernelsu
    _jid="1700000000-stale001"
    _dir="$LX_STATE/jobs/$_jid"
    mkdir -p "$_dir"
    printf 'running\n' > "$_dir/state"
    : > "$_dir/log"
    printf 'install all\n' > "$_dir/cmd"
    printf '0' > "$_dir/code"
    printf '1\n' > "$_dir/pid"
    touch -d '20 minutes ago' "$_dir/log"
    touch -d '20 minutes ago' "$_dir/state"
    lx_ok "job status 超时任务" job status "$_jid"
    _state=$(kv jobStatus state "$LXOUT")
    assert_ne "超过 15 分钟无输出的 job 不应仍为 running" running "$_state"
    assert_eq "应判定为 failed" "failed" "$_state"
}

# ---------------------------------------------------------------------------
# job 目录/命令记录正确性
# ---------------------------------------------------------------------------
register_test "06/job-cmd记录与实际命令一致" tc_job_cmd_record
tc_job_cmd_record() {
    require_lx
    simulate_root kernelsu
    _jid=$(_job_start_get_id install zygisksu)
    _job_poll "$_jid"
    _cmd=$(cat "$LX_STATE/jobs/$_jid/cmd" 2>/dev/null)
    assert_contains "cmd 应记录 action" "install" "$_cmd"
    assert_contains "cmd 应记录参数" "zygisksu" "$_cmd"
}
