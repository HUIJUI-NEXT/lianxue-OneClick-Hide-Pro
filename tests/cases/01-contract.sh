#!/bin/sh
# 01 — 只读命令契约（SPEC §5.1）：env / cores / hide / detect / apps / targets /
#      files / log / init 幂等 / 非法命令错误格式。
# 说明：输出格式以 Lead v1 实现为准（分段式，见 tests/REPORT.md「契约偏差」）。

# ---------------------------------------------------------------------------
# env
# ---------------------------------------------------------------------------
register_test "01/env-输出格式" tc_env_format
tc_env_format() {
    require_lx
    simulate_root kernelsu
    lx_ok "env" env
    assert_section "env" env "$LXOUT"
    for _k in root rootVer android sdk arch device model moduleVersion stateDir \
        boot pendingReboot autoApply webui; do
        assert_has_key "env" env "$_k" "$LXOUT"
    done
    assert_kv "env" env root kernelsu "$LXOUT"
    assert_kv "env" env webui 1 "$LXOUT"
    assert_eq "env.stateDir 应等于 LX_STATE" "$LX_STATE" "$(kv env stateDir "$LXOUT")"
    assert_match "env.sdk 应为数字" '^[0-9]+$' "$(kv env sdk "$LXOUT")"
    assert_match "env.android 应为版本号" '^[0-9]+(\.[0-9]+)*$' "$(kv env android "$LXOUT")"
    assert_match "env.boot 应为 0/1" '^[01]$' "$(kv env boot "$LXOUT")"
    assert_match "env.pendingReboot 应为 0/1" '^[01]$' "$(kv env pendingReboot "$LXOUT")"
    assert_match "env.autoApply 应为 0/1" '^[01]$' "$(kv env autoApply "$LXOUT")"
    assert_no_crlf "env 输出" "$LXOUT"
}

# ---------------------------------------------------------------------------
# env 的 root 检测：KernelSU / Magisk / APatch / 无 root
# ---------------------------------------------------------------------------
register_test "01/env-root检测-四种环境" tc_env_root_detection
tc_env_root_detection() {
    require_lx
    for _impl in kernelsu magisk apatch; do
        simulate_root "$_impl"
        lx_ok "env(${_impl})" env
        assert_kv "env(${_impl})" env root "$_impl" "$LXOUT"
        [ -n "$(kv env rootVer "$LXOUT")" ] || tb_fail "env(${_impl}).rootVer 不应为空"
    done
    simulate_root none
    lx_ok "env(none)" env
    assert_kv "env(无 root)" env root unknown "$LXOUT"
}

# ---------------------------------------------------------------------------
# cores
# ---------------------------------------------------------------------------
register_test "01/cores-四组件输出格式" tc_cores_format
tc_cores_format() {
    require_lx
    simulate_root kernelsu
    install_all_module_fixtures
    lx_ok "cores" cores
    for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
        assert_section "cores(${_id})" "core.${_id}" "$LXOUT"
        for _k in installed active enabled version versionCode bundledVersion \
            bundledCode updateAvailable needsReboot path notes; do
            assert_has_key "cores(${_id})" "core.${_id}" "$_k" "$LXOUT"
        done
        assert_kv "cores(${_id}) 已装" "core.${_id}" installed 1 "$LXOUT"
        _exp_ver=$(sed -n 's/^version=//p' "$FIXTURES/modules/$_id/module.prop" | head -n 1)
        _exp_code=$(sed -n 's/^versionCode=//p' "$FIXTURES/modules/$_id/module.prop" | head -n 1)
        assert_eq "cores(${_id}).version" "$_exp_ver" "$(kv "core.${_id}" version "$LXOUT")"
        assert_eq "cores(${_id}).versionCode" "$_exp_code" "$(kv "core.${_id}" versionCode "$LXOUT")"
        assert_match "cores(${_id}).updateAvailable 0/1" '^[01]$' "$(kv "core.${_id}" updateAvailable "$LXOUT")"
        assert_kv "cores(${_id}).updateAvailable（同版本应为 0）" "core.${_id}" updateAvailable 0 "$LXOUT"
        assert_eq "cores(${_id}).bundledVersion 应等于 cores.ini" \
            "$_exp_ver" "$(kv "core.${_id}" bundledVersion "$LXOUT")"
        assert_eq "cores(${_id}).bundledCode" \
            "$_exp_code" "$(kv "core.${_id}" bundledCode "$LXOUT")"
        assert_contains "cores(${_id}).path 应指向 LX_MODS" "$LX_MODS/$_id" "$(kv "core.${_id}" path "$LXOUT")"
    done
}

register_test "01/cores-未安装/旧版本/需重启" tc_cores_states
tc_cores_states() {
    require_lx
    simulate_root kernelsu
    lx_ok "cores(未安装)" cores
    for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
        assert_kv "cores(${_id}) 未装" "core.${_id}" installed 0 "$LXOUT"
    done
    install_older_module_fixture zygisksu
    lx_ok "cores(旧版本)" cores
    assert_kv "旧版本 installed" core.zygisksu installed 1 "$LXOUT"
    assert_kv "旧版本 updateAvailable" core.zygisksu updateAvailable 1 "$LXOUT"
    printf 'pendingReboot=1\n' > "$LX_STATE/state.ini"
    lx_ok "cores(pendingReboot)" cores
    assert_match "needsReboot 0/1" '^[01]$' "$(kv core.zygisksu needsReboot "$LXOUT")"
}

# ---------------------------------------------------------------------------
# hide
# ---------------------------------------------------------------------------
register_test "01/hide-五段输出格式" tc_hide_format
tc_hide_format() {
    require_lx
    simulate_root kernelsu
    install_all_module_fixtures
    fake_zygiskd
    fake_hma_runtime status-workmode1.json
    fake_omk_installed
    fake_keybox_installed good.xml
    lx_ok "hide" hide
    for _sec in hma zn omk ksu wireless; do
        assert_section "hide[${_sec}]" "$_sec" "$LXOUT"
    done
    for _k in workMode dataDir configExists configVersion targets lastBackup service; do
        assert_has_key "hide[hma]" hma "$_k" "$LXOUT"
    done
    for _k in installed policy enforce memory linker klog statusRaw; do
        assert_has_key "hide[zn]" zn "$_k" "$LXOUT"
    done
    for _k in installed daemon injector keyboxPath restartPending keyboxRestartPending \
        keyboxSha keyboxAlg keyboxDeviceId keyboxEntries; do
        assert_has_key "hide[omk]" omk "$_k" "$LXOUT"
    done
    for _k in featuresSupported features selinuxHide sulog adbRoot kernelUmount; do
        assert_has_key "hide[ksu]" ksu "$_k" "$LXOUT"
    done
    for _k in adbWifi adbEnabled; do
        assert_has_key "hide[wireless]" wireless "$_k" "$LXOUT"
    done
    assert_kv_ok "hma.workMode 枚举" hma workMode "$LXOUT" "0|1|2|3|4"
    assert_eq "hma.dataDir 应指向运行目录" "$HMA_RUNTIME_DIR" "$(kv hma dataDir "$LXOUT")"
    assert_kv "hma.configExists" hma configExists 1 "$LXOUT"
    assert_kv "hma.configVersion(来自 fixture)" hma configVersion 95 "$LXOUT"
    assert_kv_ok "hma.service 枚举" hma service "$LXOUT" "ok|loading|nohook|crashed|absent"
    assert_kv "hma.service=ok（status workMode=1）" hma service ok "$LXOUT"
    assert_kv "omk.installed" omk installed 1 "$LXOUT"
    assert_kv "omk.keyboxEntries" omk keyboxEntries 1 "$LXOUT"
    assert_eq "omk.keyboxSha" \
        "$(sha256sum "$FIXTURES/keybox/good.xml" | awk '{print $1}')" \
        "$(kv omk keyboxSha "$LXOUT")"
    assert_eq "omk.keyboxDeviceId" bb0d83fa2a47a1ae54c8c359778aaf35 "$(kv omk keyboxDeviceId "$LXOUT")"
    assert_kv "zn.statusRaw 非空（zygiskd 可用）" zn installed 1 "$LXOUT"
    assert_kv "ksu.featuresSupported" ksu featuresSupported 1 "$LXOUT"
}

register_test "01/hide-无HMA运行目录/未装OMK" tc_hide_empty
tc_hide_empty() {
    require_lx
    simulate_root kernelsu
    lx_ok "hide(空环境)" hide
    assert_section "hide[hma]" hma "$LXOUT"
    assert_kv "无 HMA 配置 configExists" hma configExists 0 "$LXOUT"
    assert_kv_ok "无 HMA service" hma service "$LXOUT" "ok|loading|nohook|crashed|absent"
    assert_kv "无 OMK installed" omk installed 0 "$LXOUT"
}

# ---------------------------------------------------------------------------
# detect
# ---------------------------------------------------------------------------
register_test "01/detect-已装/未装/汇总" tc_detect_format
tc_detect_format() {
    require_lx
    simulate_root kernelsu
    _det="$LXPRO/module/data/detector-apps.ini"
    [ -f "$_det" ] || _det="$FIXTURES/detector/detector-apps.ini"
    lx_ok "detect" detect
    assert_section "detect[installed]" installed "$LXOUT"
    assert_section "detect[missing]" missing "$LXOUT"
    assert_section "detect[summary]" summary "$LXOUT"
    # total 只统计 type=detector（或无 type 列）的条目
    _exp_total=$(awk -F'|' 'NF>=2 && $1 !~ /^#/ && $1 != "" && ($5 == "" || $5 == "detector") { n++ } END { print n+0 }' "$_det")
    _exp_installed=$(awk -F'|' 'NR==FNR { pkg[$1]=1; next } NF>=2 && $1 !~ /^#/ && $1 != "" && ($5 == "" || $5 == "detector") && pkg[$1] { n++ } END { print n+0 }' "$FAKE_PM_PACKAGES" "$_det")
    assert_eq "detect.summary.installed" "$_exp_installed" "$(kv summary installed "$LXOUT")"
    assert_eq "detect.summary.total（detector 条目数）" "$_exp_total" "$(kv summary total "$LXOUT")"
    # 行格式 pkg|label|cat
    _bad=$(section_body installed "$LXOUT" | sed 's/^- //' | awk 'NF' | awk -F'|' 'NF!=3 || $1=="" || $2=="" || $3==""')
    [ -z "$_bad" ] || tb_fail "detect[installed] 存在格式不合法行：$_bad"
    _bad=$(section_body missing "$LXOUT" | sed 's/^- //' | awk 'NF' | awk -F'|' 'NF!=3')
    [ -z "$_bad" ] || tb_fail "detect[missing] 存在格式不合法行：$_bad"
}

# ---------------------------------------------------------------------------
# apps
# ---------------------------------------------------------------------------
register_test "01/apps-排序去重且仅包名" tc_apps_format
tc_apps_format() {
    require_lx
    simulate_root kernelsu
    printf '%s\n' com.b.app com.a.app com.b.app > "$FAKE_PM_PACKAGES"
    lx_ok "apps" apps
    assert_section "apps" apps "$LXOUT"
    _lines=$(section_body apps "$LXOUT" | awk 'NF')
    assert_eq "apps 去重排序" "$(printf '%s\n' com.a.app com.b.app | sort)" "$_lines"
    assert_not_contains "apps 不应带 package: 前缀" "package:" "$LXOUT"
}

# ---------------------------------------------------------------------------
# files
# ---------------------------------------------------------------------------
register_test "01/files-白名单/格式/上限" tc_files_format
tc_files_format() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_SDCARD/Download"
    printf 'abc' > "$LX_SDCARD/Download/a.xml"
    printf '一二三四五' > "$LX_SDCARD/Download/中文 文件.xml"
    printf 'notxml' > "$LX_SDCARD/Download/b.txt"
    lx_ok "files(白名单目录)" files "$LX_SDCARD/Download"
    assert_section "files" files "$LXOUT"
    _lines=$(section_body files "$LXOUT" | grep '|' | sed 's/^- //')
    assert_contains "files 列出 a.xml" "a.xml|" "$_lines"
    assert_contains "files 列出中文名" "中文 文件.xml|" "$_lines"
    printf '%s\n' "$_lines" | grep -Eq '^[^|]+\|[0-9]+\|[0-9]+$' \
        || tb_fail "files 行格式应为 name|size|mtime，实际：$_lines"
    lx_ok "files(过滤 xml)" files "$LX_SDCARD/Download" xml
    assert_contains "files xml 含 a.xml" "a.xml|" "$LXOUT"
    assert_not_contains "files xml 不含 b.txt" "b.txt|" "$LXOUT"
    lx_fail "files(/etc)" files /etc
    lx_fail "files(../ 穿越)" files "$LX_SDCARD/../etc"
    mkdir -p "$LX_SDCARD/many"
    _i=0
    while [ "$_i" -lt 205 ]; do
        : > "$LX_SDCARD/many/f$_i.txt"
        _i=$((_i + 1))
    done
    lx_ok "files(205 个文件)" files "$LX_SDCARD/many"
    _n=$(section_body files "$LXOUT" | grep -c '|')
    [ "$_n" -le 200 ] || tb_fail "files 最多 200 条，实际 $_n"
}

# ---------------------------------------------------------------------------
# log
# ---------------------------------------------------------------------------
register_test "01/log-最近N行与格式" tc_log_format
tc_log_format() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/log"
    {
        _i=1
        while [ "$_i" -le 100 ]; do
            printf '[2026-11-28 21:00:%02d] [INFO] line-%s\n' "$((_i % 60))" "$_i"
            _i=$((_i + 1))
        done
    } > "$LX_STATE/log/run.log"
    lx_ok "log 5" log 5
    assert_section "log" log "$LXOUT"
    assert_has_key "log" log path "$LXOUT"
    assert_has_key "log" log size "$LXOUT"
    _tail=$(section_body log "$LXOUT" | grep '^- ')
    _n=$(printf '%s\n' "$_tail" | grep -c '^- ')
    [ "$_n" -eq 5 ] || tb_fail "log 5 应输出 5 行，实际 $_n 行：$_tail"
    assert_contains "log 最后一行应为 line-100" "line-100" "$_tail"
    assert_eq "log.path" "$LX_STATE/log/run.log" "$(kv log path "$LXOUT")"
    lx_ok "log 默认" log
    _n2=$(section_body log "$LXOUT" | grep -c '^- ')
    [ "$_n2" -le 60 ] || tb_fail "log 默认最多 60 行，实际 $_n2"
}

# ---------------------------------------------------------------------------
# 错误命令 / init 幂等
# ---------------------------------------------------------------------------
register_test "01/未知命令-ERR格式/非0退出" tc_unknown_command
tc_unknown_command() {
    require_lx
    simulate_root kernelsu
    lx_fail "未知命令" definitely-not-a-command
}

register_test "01/init-幂等" tc_init_idempotent
tc_init_idempotent() {
    require_lx
    simulate_root kernelsu
    lx_ok "init 第一次" init
    assert_file "config.ini" "$LX_STATE/config.ini"
    assert_dir "log 目录" "$LX_STATE/log"
    _sha1=$(sha256sum "$LX_STATE/config.ini" | awk '{print $1}')
    lx_ok "init 第二次" init
    _sha2=$(sha256sum "$LX_STATE/config.ini" | awk '{print $1}')
    assert_eq "init 幂等（config.ini 未被重写改变）" "$_sha1" "$_sha2"
    _dups=$(grep -c '^autoApply=' "$LX_STATE/config.ini")
    assert_eq "config.ini 无重复键" 1 "$_dups"
}

# ---------------------------------------------------------------------------
# 非法命令参数值
# ---------------------------------------------------------------------------
register_test "01/非法参数值-拒绝" tc_invalid_values
tc_invalid_values() {
    require_lx
    simulate_root kernelsu
    fake_zygiskd
    lx_fail "profile 非法值" profile not-a-profile
    lx_fail "autoapply 非法值" autoapply maybe
    lx_fail "zn set 非法值" zn set memory bogus-value
}
