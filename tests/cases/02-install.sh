#!/bin/sh
# 02 — 组件安装（SPEC §5.2 install）：顺序、幂等、--force、缺依赖、失败汇总、
#      三种 root 管理器、boot 未完成、无 root、未知组件。

_install_zips() {
    # 输出本次安装调用的 zip basename 序列（空格分隔）
    _cmd=$1
    fake_calls "$_cmd" | awk '{ print $NF }' | sed 's#.*/##' | tr '\n' ' ' | sed 's/ $//'
}

_install_seq_ksud() { _install_zips ksud; }
_install_seq_magisk() { _install_zips magisk; }
_install_seq_apd() { _install_zips apd; }

_state_kv() {
    [ -f "$LX_STATE/state.ini" ] || { echo ""; return 0; }
    awk -F= -v k="$1" '$1==k { sub(/^[^=]*=/, ""); print; exit }' "$LX_STATE/state.ini"
}

# ---------------------------------------------------------------------------
# 正常安装：KS U / 顺序 / pendingReboot / HMA manager
# ---------------------------------------------------------------------------
register_test "02/install-all-KSU顺序与结果" tc_install_all_ksu
tc_install_all_ksu() {
    require_lx
    require_bundle
    simulate_root kernelsu
    fake_hma_manager_missing
    lx_ok "install all" install all
    assert_eq "应安装 4 个组件" "zygisk_next.zip hma_oss.zip lsposed.zip ohmykeymint.zip" \
        "$(_install_seq_ksud)"
    for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
        assert_dir "安装后模块目录(${_id})" "$LX_MODS/$_id"
        assert_file "安装后 module.prop(${_id})" "$LX_MODS/$_id/module.prop"
    done
    assert_eq "pendingReboot 应为 1" 1 "$(_state_kv pendingReboot)"
    assert_contains "输出应含 LOG| 过程行" "LOG|" "$LXOUT"
    # HMA 管理器 APK 未装 -> pm install --user 0 -r <manager.apk>
    assert_contains "应尝试安装 HMA 管理器 APK" "manager.apk" "$(fake_calls pm)"
}

# ---------------------------------------------------------------------------
# 幂等 + --force
# ---------------------------------------------------------------------------
register_test "02/install-已装同版本跳过/--force" tc_install_idempotent
tc_install_idempotent() {
    require_lx
    require_bundle
    simulate_root kernelsu
    fake_hma_manager_installed
    install_all_module_fixtures
    fake_clear
    lx_ok "install all（全已装同版本）" install all
    assert_eq "同版本已装时不应调用安装命令" 0 "$(fake_call_count ksud)"

    fake_clear
    lx_capture install all --force
    if [ "$LXRC" -ne 0 ]; then
        # 契约未明确 --force 位置，兼容另一种写法
        lx_capture install --force all
    fi
    assert_eq "--force 应退出 0" 0 "$LXRC"
    assert_eq "--force 应重装 4 个组件" "zygisk_next.zip hma_oss.zip lsposed.zip ohmykeymint.zip" \
        "$(_install_seq_ksud)"
}

# ---------------------------------------------------------------------------
# 单组件安装 + 未知组件
# ---------------------------------------------------------------------------
register_test "02/install-单组件与未知id" tc_install_single
tc_install_single() {
    require_lx
    require_bundle
    simulate_root kernelsu
    fake_hma_manager_missing
    lx_ok "install zygisksu" install zygisksu
    assert_dir "只装 zygisksu" "$LX_MODS/zygisksu"
    assert_no_file "不应装 hma" "$LX_MODS/hma_oss_zygisk/module.prop"
    assert_eq "只调用一次安装" "zygisk_next.zip" "$(_install_seq_ksud)"
    lx_fail "install 未知组件" install not_a_core
}

# ---------------------------------------------------------------------------
# 缺依赖：中间组件安装失败，不中断后续，最后汇总失败
# ---------------------------------------------------------------------------
register_test "02/install-hma失败不中断并汇总" tc_install_partial_failure
tc_install_partial_failure() {
    require_lx
    require_bundle
    simulate_root kernelsu
    export FAKE_KSUD_FAIL_MATCH=hma_oss
    lx_capture install all
    [ "$LXRC" -ne 0 ] || tb_fail "有组件失败时退出码应非 0，实际 0；输出=$LXOUT"
    assert_last_err "失败汇总" "$LXOUT"
    # Lead 约定安装失败码 22
    assert_match "ERR 码应为 22" '^ERR\|22\|' "$(last_line "$LXOUT")"
    assert_section "installSummary" installSummary "$LXOUT"
    assert_contains "汇总应提到失败组件" "hma_oss_zygisk" "$(section_body installSummary "$LXOUT")"
    assert_contains "失败行应含原因" "LOG|" "$LXOUT"
    # 后续组件仍然安装
    assert_dir "zygisksu 已装" "$LX_MODS/zygisksu"
    assert_dir "lsposed 仍应尝试安装" "$LX_MODS/zygisk_lsposed"
    assert_dir "omk 仍应尝试安装" "$LX_MODS/oh_my_keymint"
    assert_no_file "hma 安装失败" "$LX_MODS/hma_oss_zygisk/module.prop"
}

# ---------------------------------------------------------------------------
# 三个 root 管理器分支
# ---------------------------------------------------------------------------
register_test "02/install-magisk分支" tc_install_magisk
tc_install_magisk() {
    require_lx
    require_bundle
    simulate_root magisk
    fake_hma_manager_installed
    lx_ok "install all(magisk)" install all
    assert_eq "magisk 应调用 4 次 --install-module" "zygisk_next.zip hma_oss.zip lsposed.zip ohmykeymint.zip" \
        "$(_install_seq_magisk)"
    assert_eq "magisk 环境不应调用 ksud" 0 "$(fake_call_count ksud)"
}

register_test "02/install-apatch分支" tc_install_apatch
tc_install_apatch() {
    require_lx
    require_bundle
    simulate_root apatch
    fake_hma_manager_installed
    lx_ok "install all(apatch)" install all
    assert_eq "apd 应调用 4 次 module install" "zygisk_next.zip hma_oss.zip lsposed.zip ohmykeymint.zip" \
        "$(_install_seq_apd)"
    assert_eq "apatch 环境不应调用 ksud" 0 "$(fake_call_count ksud)"
}

# ---------------------------------------------------------------------------
# boot 未完成：安装必须拒绝（避免开机过程中写模块）
# ---------------------------------------------------------------------------
register_test "02/install-boot未完成应拒绝" tc_install_boot_incomplete
tc_install_boot_incomplete() {
    require_lx
    require_bundle
    simulate_root kernelsu
    set_props_fixture boot-incomplete.ini
    lx_fail "boot 未完成时 install" install all
    assert_eq "boot 未完成不应调用安装命令" 0 "$(fake_call_count ksud)"
    assert_no_file "不应安装任何组件" "$LX_MODS/zygisksu/module.prop"
}

# ---------------------------------------------------------------------------
# 无 root：不得破坏/写入
# ---------------------------------------------------------------------------
register_test "02/install-无root应拒绝" tc_install_no_root
tc_install_no_root() {
    require_lx
    require_bundle
    simulate_root none
    lx_fail "无 root 时 install" install all
    assert_eq "无 root 不应调用安装命令" 0 "$(fake_call_count ksud)"
    assert_no_file "无 root 不应安装组件" "$LX_MODS/zygisksu/module.prop"
    assert_no_file "无 root 不应触发重启" "$FAKE_REBOOT_MARKER"
}

# ---------------------------------------------------------------------------
# 已装但版本不同 -> 应升级
# ---------------------------------------------------------------------------
register_test "02/install-旧版本应升级" tc_install_upgrade
tc_install_upgrade() {
    require_lx
    require_bundle
    simulate_root kernelsu
    fake_hma_manager_installed
    install_all_module_fixtures
    install_older_module_fixture zygisksu
    lx_ok "install all(旧版本)" install all
    _installed_code=$(sed -n 's/^versionCode=//p' "$LX_MODS/zygisksu/module.prop" | head -n 1)
    assert_eq "升级后 versionCode 应为内置版本" 880 "$_installed_code"
    assert_eq "幂等升级只安装过期组件" "zygisk_next.zip" "$(_install_seq_ksud)"
}
