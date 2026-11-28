#!/system/bin/sh
# 一键隐藏 Pro v2.1 fix 全量版 - 主命令入口
# 用法：sh bin/lx.sh <command> [args...]
# 详见 docs 或约定文件 SPEC.md 第 5 节。

# shellcheck disable=SC3043,SC2039,SC2034

# ---------- 定位模块目录 ----------
_lx_self=$(readlink -f "$0" 2>/dev/null)
[ -n "$_lx_self" ] || _lx_self=$0
LX_LX=$_lx_self
MODDIR=${LX_MODDIR:-$(cd "$(dirname "$_lx_self")/.." 2>/dev/null && pwd)}
export LX_LX MODDIR

# 常用 Root 环境目录追加到 PATH 末尾（不遮蔽系统已有的同名命令）
PATH="$PATH:/data/adb/ksu/bin:/data/adb/magisk:/system/bin:/system/xbin:/vendor/bin"
export PATH

# ---------- 载入函数库 ----------
if [ -f "$MODDIR/bin/lib.sh" ]; then
  # shellcheck source=lib.sh
  # shellcheck disable=SC1091
  . "$MODDIR/bin/lib.sh"
elif [ -f "$MODDIR/lib.sh" ]; then
  # shellcheck disable=SC1091
  . "$MODDIR/lib.sh"
else
  printf 'ERR|10|找不到 lib.sh（模块目录异常）\n'
  exit 10
fi

lx_ensure_init >/dev/null 2>&1

# ---------- 小工具 ----------
lx_getprop() { getprop "$1" 2>/dev/null; }

lx_rand16() {
  _r=$(tr -dc '[:lower:]' < /dev/urandom 2>/dev/null | dd bs=1 count=16 2>/dev/null)
  [ -n "$_r" ] || _r="lx$(date +%s)$$"
  printf '%s' "$_r" | cut -c1-16
}

# shellcheck disable=SC2329
lx_free_mb() {
  _kb=$(df -k "$LX_STATE" 2>/dev/null | awk 'NR==2 {print $4}')
  [ -n "$_kb" ] || _kb=0
  printf '%s' $((_kb / 1024))
}

lx_targets_file() { printf '%s/targets.txt' "$LX_STATE"; }

lx_current_targets() {
  _f=$(lx_targets_file)
  [ -f "$_f" ] && sed '/^[[:space:]]*$/d' "$_f" 2>/dev/null
}

lx_detector_pkgs() {
  _f="$MODDIR/data/detector-apps.ini"
  [ -f "$_f" ] || return 0
  sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$_f" 2>/dev/null | awk -F'|' 'NF >= 2 && $1 != "" { print $1 }'
}

lx_is_detector() {
  _p=$1
  lx_detector_pkgs | grep -qx "$_p" 2>/dev/null
}

# HMA 数据目录：优先有 status.json 的，多个时取最新
lx_hma_pick() {
  _best=
  _best_m=-1
  for _d in $(lx_hma_dirs); do
    [ -f "$_d/status.json" ] || continue
    _m=$(lx_mtime "$_d/status.json")
    if [ "${_m:-0}" -gt "$_best_m" ] 2>/dev/null; then
      _best_m=$_m
      _best=$_d
    fi
  done
  if [ -n "$_best" ]; then printf '%s' "$_best"; return 0; fi
  for _d in $(lx_hma_dirs); do printf '%s' "$_d"; return 0; done
  return 1
}

lx_hma_prepare_dir() {
  # 已有目录直接用；没有则创建随机目录（绝不使用固定 hide_my_applist 名字）
  _d=$(lx_hma_pick) && { printf '%s' "$_d"; return 0; }
  _d="$LX_MISC/hide_my_applist_$(lx_rand16)"
  mkdir -p "$_d" 2>/dev/null || return 1
  chmod 700 "$_d" 2>/dev/null || true
  if ! chown 1000:1000 "$_d" 2>/dev/null; then chmod 755 "$_d" 2>/dev/null || true; fi
  chcon u:object_r:system_data_file:s0 "$_d" 2>/dev/null || true
  printf '%s' "$_d"
  return 0
}

lx_root_manager_pkg() {
  case "$LX_ROOT" in
    kernelsu)
      lx_installed_any me.weishu.kernelsu com.huijui.su com.huijui.su.ultra \
        com.rifsxd.ksunext com.sukisu.ultra com.sukisu.super
      ;;
    apatch)
      lx_installed_any me.bmax.apatch com.apatch.manager
      ;;
    magisk)
      lx_installed_any com.topjohnwu.magisk io.github.huskydg.magisk \
        com.dergoogler.magisk com.fox2code.mmm
      ;;
    *)
      lx_installed_any me.weishu.kernelsu com.topjohnwu.magisk com.huijui.su
      ;;
  esac
}

# ---------- env ----------
c_env() {
  lx_root_impl
  lx_section env
  lx_kv root "${LX_ROOT:-unknown}"
  lx_kv rootVer "$(lx_root_version)"
  lx_kv android "$(lx_getprop ro.build.version.release)"
  lx_kv sdk "$(lx_getprop ro.build.version.sdk)"
  lx_kv arch "$(lx_getprop ro.product.cpu.abi)"
  lx_kv device "$(lx_getprop ro.product.device)"
  lx_kv model "$(lx_getprop ro.product.model)"
  lx_kv moduleVersion "$(lx_ini_get "$MODDIR/module.prop" version 'v2.1 fix 全量版')"
  lx_kv stateDir "$LX_STATE"
  lx_kv boot "$([ "$(lx_getprop sys.boot_completed)" = "1" ] && echo 1 || echo 0)"
  lx_kv pendingReboot "$(lx_state_get pendingReboot 0)"
  lx_kv autoApply "$(lx_conf_get autoApply 0)"
  lx_kv webui 1
  return 0
}

# ---------- cores ----------
lx_zn_status_text() {
  _zd="$LX_MODS/zygisksu/bin/zygiskd"
  [ -x "$_zd" ] || return 1
  lx_timeout 3 "$_zd" status 2>/dev/null | head -5
}

c_cores() {
  lx_root_impl
  for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
    lx_section "core.$_id"
    _inst=0
    _active=0
    _dir=""
    if [ -d "$LX_MODS/$_id" ]; then _inst=1; _dir="$LX_MODS/$_id"; fi
    if [ -d "$LX_MODS_UPDATE/$_id" ]; then _inst=1; [ -n "$_dir" ] || _dir="$LX_MODS_UPDATE/$_id"; fi
    _staged=0
    [ -d "$LX_MODS_UPDATE/$_id" ] && _staged=1
    _enabled=1
    [ -f "$LX_MODS/$_id/disable" ] && _enabled=0
    lx_kv installed "$_inst"
    lx_kv enabled "$_enabled"
    lx_kv version "$(lx_mod_prop "$_id" version)"
    lx_kv versionCode "$(lx_mod_prop "$_id" versionCode)"
    lx_kv bundledVersion "$(lx_core_meta "$_id" version)"
    lx_kv bundledCode "$(lx_core_meta "$_id" code)"
    _upd=0
    _ic=$(lx_mod_prop "$_id" versionCode)
    _bc=$(lx_core_meta "$_id" code)
    if [ -n "$_ic" ] && [ -n "$_bc" ] && [ "$_ic" -lt "$_bc" ] 2>/dev/null; then _upd=1; fi
    lx_kv updateAvailable "$_upd"
    lx_kv path "${_dir:-}"
    lx_kv staged "$_staged"
    lx_kv needsReboot "$([ "$_staged" = 1 ] && echo 1 || echo 0)"
    _note=""
    case "$_id" in
      zygisksu)
        _txt=$(lx_zn_status_text)
        if [ -n "$_txt" ]; then _active=1; fi
        case "$_txt" in *corrupted*) _active=0; _note="zygiskd 状态异常";; esac
        ;;
      hma_oss_zygisk)
        _hd=$(lx_hma_pick)
        if [ -n "$_hd" ] && [ "$(lx_hma_workmode "$_hd")" = "1" ]; then _active=1; fi
        ;;
      zygisk_lsposed)
        if lx_proc_running lspd; then _active=1; fi
        ;;
      oh_my_keymint)
        if lx_pid_running "$LX_OMK_STATE/keymint-daemon.pid"; then _active=1; fi
        ;;
    esac
    if [ "$_staged" = "1" ] && [ -z "$_note" ]; then _note="已安装，待重启生效"; fi
    [ "$_active" = "1" ] || [ "$_inst" = "0" ] || _note=${_note:-"未运行（可能需重启或查看日志）"}
    lx_kv active "$_active"
    lx_kv notes "$_note"
  done
  return 0
}

lx_ksu_feature_value() {
  # 输出 0/1；失败输出空
  [ -n "$LX_KSUD" ] || { printf ''; return 0; }
  _raw=$(lx_timeout 5 "$LX_KSUD" feature get "$1" 2>/dev/null | tr '\n' ';' | tr -d '\r')
  case "$_raw" in
    *": 1"*|*"= 1"*|*"value 1"*) printf '1' ;;
    *": 0"*|*"= 0"*|*"value 0"*) printf '0' ;;
    *) printf '' ;;
  esac
}

lx_ksu_feature_ok() {
  [ -n "$LX_KSUD" ] || return 1
  lx_timeout 5 "$LX_KSUD" feature check "$1" >/dev/null 2>&1
}

# ---------- hide ----------
c_hide() {
  # [hma]
  lx_section hma
  _hd=$(lx_hma_pick)
  if [ -n "$_hd" ]; then
    lx_kv dataDir "$_hd"
    _wm=$(lx_hma_workmode "$_hd")
    lx_kv workMode "$_wm"
    lx_kv service "$(lx_hma_mode_name "$_wm")"
    lx_kv configExists "$([ -f "$_hd/config.json" ] && echo 1 || echo 0)"
    lx_kv configSize "$(lx_size "$_hd/config.json")"
    lx_kv configVersion "$(sed -n 's/.*"configVersion"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$_hd/config.json" 2>/dev/null | head -1)"
  else
    lx_kv dataDir ""
    lx_kv workMode 0
    lx_kv service absent
    lx_kv configExists 0
    lx_kv configSize 0
    lx_kv configVersion ""
  fi
  lx_kv installed "$(lx_core_installed hma_oss_zygisk && echo 1 || echo 0)"
  lx_kv managerInstalled "$(lx_pkg_installed org.frknkrc44.hma_oss && echo 1 || echo 0)"
  lx_kv dataDirCount "$(lx_hma_dirs | wc -l | tr -d ' ')"
  lx_kv targets "$(lx_current_targets | wc -l | tr -d ' ')"
  lx_kv lastApply "$(lx_state_get lastApplyHma "")"
  lx_kv lastBackup "$(lx_state_get lastBackup "")"

  # [zn]
  lx_section zn
  lx_kv installed "$(lx_core_installed zygisksu && echo 1 || echo 0)"
  lx_kv policy "$(cat "$LX_ADB/zygisksu/denylist_policy" 2>/dev/null | tr -d '\r\n')"
  lx_kv memory "$(cat "$LX_ADB/zygisksu/memory_type" 2>/dev/null | tr -d '\r\n')"
  lx_kv linker "$(cat "$LX_ADB/zygisksu/linker" 2>/dev/null | tr -d '\r\n')"
  lx_kv klog "$(cat "$LX_ADB/zygisksu/klog" 2>/dev/null | tr -d '\r\n')"
  _zt=$(lx_zn_status_text | tr '\n' ';' | tr -d '\r')
  lx_kv statusRaw "$_zt"
  case "$_zt" in
    *denylist*enforced*|*"enforce"*"enabled"*) lx_kv enforce enabled ;;
    *just_umount*) lx_kv enforce just_umount ;;
    *) lx_kv enforce "" ;;
  esac

  # [omk]
  lx_section omk
  lx_kv installed "$(lx_core_installed oh_my_keymint && echo 1 || echo 0)"
  lx_kv daemon "$(lx_pid_running "$LX_OMK_STATE/keymint-daemon.pid" && echo 1 || echo 0)"
  lx_kv injector "$(lx_pid_running "$LX_OMK_STATE/injector-daemon.pid" && echo 1 || echo 0)"
  _kb="$LX_OMK_DIR/keybox.xml"
  lx_kv keyboxPath "$_kb"
  lx_kv keyboxExists "$([ -f "$_kb" ] && echo 1 || echo 0)"
  lx_kv keyboxSize "$(lx_size "$_kb")"
  lx_kv keyboxSha "$(lx_sha256 "$_kb")"
  _kalg=$(sed -n 's/.*algorithm="\([^"]*\)".*/\1/p' "$_kb" 2>/dev/null | sort -u | tr '\n' ',' | sed 's/,$//')
  _kdev=$(sed -n 's/.*DeviceID="\([^"]*\)".*/\1/p' "$_kb" 2>/dev/null | head -1)
  _kent=$(grep -c 'algorithm="' "$_kb" 2>/dev/null)
  _kcert=$(grep -c 'BEGIN CERTIFICATE' "$_kb" 2>/dev/null)
  _kmt=$(lx_mtime "$_kb")
  lx_kv keyboxAlg "$_kalg"
  lx_kv keyboxDeviceId "$_kdev"
  lx_kv keyboxEntries "$_kent"
  lx_kv keyboxCerts "$_kcert"
  lx_kv keyboxMtime "$_kmt"
  if ls "$LX_OMK_STATE"/restart.* >/dev/null 2>&1; then
    _rst=1
  else
    _rst=0
  fi
  lx_kv keyboxRestartPending "$_rst"
  lx_kv restartPending "$_rst"
  # 兼容 SPEC 旧字段名
  lx_kv keybox.exists "$([ -f "$_kb" ] && echo 1 || echo 0)"
  lx_kv keybox.size "$(lx_size "$_kb")"
  lx_kv keybox.sha256 "$(lx_sha256 "$_kb")"
  lx_kv keybox.deviceId "$_kdev"
  lx_kv keybox.algos "$_kalg"
  lx_kv keybox.entries "$_kent"
  lx_kv keybox.certs "$_kcert"
  lx_kv keybox.mtime "$_kmt"

  # [ksu]
  lx_section ksu
  lx_root_impl
  _fsup=0
  if [ "$LX_ROOT" = kernelsu ] && [ -n "$LX_KSUD" ]; then
    if lx_timeout 10 "$LX_KSUD" feature list >/dev/null 2>&1; then _fsup=1; fi
  fi
  lx_kv featuresSupported "$_fsup"
  if [ "$_fsup" = 1 ]; then
    _flist=""
    for _fid in selinux_hide sulog adb_root kernel_umount; do
      if lx_ksu_feature_ok "$_fid"; then _flist="$_flist,$_fid"; fi
    done
    _flist=${_flist#,}
    lx_kv features "$_flist"
    lx_kv selinuxHide "$(lx_ksu_feature_value selinux_hide)"
    lx_kv sulog "$(lx_ksu_feature_value sulog)"
    lx_kv adbRoot "$(lx_ksu_feature_value adb_root)"
    lx_kv kernelUmount "$(lx_ksu_feature_value kernel_umount)"
  else
    lx_kv features ""
    lx_kv selinuxHide 0
    lx_kv sulog 0
    lx_kv adbRoot 0
    lx_kv kernelUmount 0
  fi

  # [wireless]
  lx_section wireless
  lx_kv adbWifi "$(lx_timeout 5 settings get global adb_wifi_enabled 2>/dev/null | tr -d '\r\n')"
  lx_kv adbEnabled "$(lx_timeout 5 settings get global adb_enabled 2>/dev/null | tr -d '\r\n')"
  lx_kv usbDebug "$(lx_timeout 5 settings get global adb_enabled 2>/dev/null | tr -d '\r\n')"
  lx_kv wirelessPort "$(lx_getprop service.adb.tcp.port)"
  return 0
}

# ---------- detect ----------
c_detect() {
  _ini="$MODDIR/data/detector-apps.ini"
  _installed=0
  _total=0
  lx_section installed
  if [ -f "$_ini" ]; then
    while IFS='|' read -r _pkg _label _cat _src _type; do
      case "$_pkg" in ''|'#'*) continue ;; esac
      [ "$_type" = "detector" ] || [ -z "$_type" ] || continue
      [ -n "$_pkg" ] || continue
      _total=$((_total + 1))
      if lx_pkg_installed "$_pkg"; then
        _installed=$((_installed + 1))
        printf '%s|%s|%s\n' "$_pkg" "$_label" "$_cat"
      fi
    done < "$_ini"
  fi
  lx_section missing
  if [ -f "$_ini" ]; then
    while IFS='|' read -r _pkg _label _cat _src _type; do
      case "$_pkg" in ''|'#'*) continue ;; esac
      [ "$_type" = "detector" ] || [ -z "$_type" ] || continue
      [ -n "$_pkg" ] || continue
      if ! lx_pkg_installed "$_pkg"; then
        printf '%s|%s|%s\n' "$_pkg" "$_label" "$_cat"
      fi
    done < "$_ini"
  fi
  lx_section known
  if [ -f "$_ini" ]; then
    while IFS='|' read -r _pkg _label _cat _src _type; do
      case "$_pkg" in ''|'#'*) continue ;; esac
      [ -n "$_type" ] || continue
      [ "$_type" = "detector" ] && continue
      [ -n "$_pkg" ] || continue
      if lx_pkg_installed "$_pkg"; then
        printf '%s|%s|%s\n' "$_pkg" "$_label" "$_cat"
      fi
    done < "$_ini"
  fi
  lx_section summary
  lx_kv installed "$_installed"
  lx_kv total "$_total"
  lx_kv coverage "$([ "$_total" -gt 0 ] && echo $((_installed * 100 / _total)) || echo 0)"
  return 0
}

# ---------- apps ----------
c_apps() {
  lx_section apps
  lx_pkg_list_user 2>/dev/null | head -400
  return 0
}

# ---------- targets（本模块上次应用的目标） ----------
c_targets() {
  lx_section hmaTargets
  lx_current_targets | head -300
  lx_section meta
  lx_kv lastApply "$(lx_state_get lastApplyHma "")"
  lx_kv count "$(lx_current_targets | wc -l | tr -d ' ')"
  return 0
}

# ---------- keybox ----------
c_keybox() {
  lx_section keybox
  lx_keybox_summary "$LX_OMK_DIR/keybox.xml"
  lx_keybox_summary "$LX_OMK_DIR/keybox.xml" | sed 's/^/keybox./'
  lx_section builtin
  lx_keybox_summary "$MODDIR/data/keybox-default.xml"
  lx_keybox_summary "$MODDIR/data/keybox-default.xml" | sed 's/^/builtin./'
  return 0
}

# ---------- files ----------
lx_dir_ok() {
  _p=$1
  case "$_p" in /*) ;; *) return 1 ;; esac
  case "$_p" in *..*) return 1 ;; esac
  _p="${_p%/}"
  [ -n "$_p" ] || return 1
  _ok=0
  for _pre in $(printf '%s' "/sdcard/ /storage/emulated/0/ $LX_SDCARD/ $LX_DOWNLOAD/ $LX_EXPORT_DIR/ $LX_STATE/ $LX_ADB/ /data/local/tmp/" | tr ' ' '\n'); do
    [ -n "$_pre" ] || continue
    case "$_p/" in
      "$_pre"*) _ok=1 ;;
    esac
  done
  [ "$_ok" = 1 ] || return 1
  # 解析软链后重新校验，防止用目录软链逃逸白名单
  _rp=$(readlink -f "$_p" 2>/dev/null) || return 1
  [ -n "$_rp" ] || return 1
  lx_prefix_ok "$_rp" || return 1
  [ -d "$_rp" ] || return 1
  printf '%s' "$_rp"
}

c_files() {
  _dp=${1-}
  _ext=${2-}
  [ -n "$_dp" ] || lx_fail 12 "缺少目录参数"
  _real=$(lx_dir_ok "$_dp") || lx_fail 32 "目录不在允许范围：$_dp"
  lx_section files
  lx_kv dir "$_real"
  _n=0
  for _f in "$_real"/*; do
    [ -f "$_f" ] || continue
    case "$_f" in
      *"$_ext") ;;
      *) [ -z "$_ext" ] || continue ;;
    esac
    _n=$((_n + 1))
    [ "$_n" -le 200 ] || break
    printf '%s|%s|%s\n' "$(basename "$_f")" "$(lx_size "$_f")" "$(lx_mtime "$_f")"
  done
  lx_section meta
  lx_kv count "$_n"
  return 0
}

# ---------- log ----------
c_log() {
  _n=${1:-60}
  lx_section log
  lx_kv path "$LX_RUNLOG"
  lx_kv size "$(lx_size "$LX_RUNLOG")"
  # 行列表直接放在 [log] 段内（WebUI 的 listOf('log') 读取）
  tail -n "$_n" "$LX_RUNLOG" 2>/dev/null | sed 's/^/- /'
  return 0
}

c_logclear() {
  lx_lock logclear || lx_fail 23 "操作太频繁，请稍后再试"
  if [ -f "$LX_RUNLOG" ]; then
    _bk=$(lx_backup_dir log)
    cp -a "$LX_RUNLOG" "$_bk/run.log.bak" 2>/dev/null || true
    : > "$LX_RUNLOG"
  fi
  lx_unlock logclear
  printf 'LOG|日志已清空（旧日志已备份）\n'
  printf 'DONE logclear\n'
}

c_logexport() {
  mkdir -p "$LX_EXPORT_DIR" 2>/dev/null || lx_fail 33 "无法创建导出目录：$LX_EXPORT_DIR"
  _ts=$(date +%Y%m%d-%H%M%S)
  _out="$LX_EXPORT_DIR/log-$_ts.txt"
  {
    printf '=== 一键隐藏 Pro 日志导出 %s ===\n' "$(lx_now)"
    printf 'root=%s\n' "$(lx_root_impl; printf '%s' "${LX_ROOT:-unknown}")"
    printf 'module=%s\n' "$(lx_ini_get "$MODDIR/module.prop" version)"
    printf '\n--- run.log ---\n'
    cat "$LX_RUNLOG" 2>/dev/null
    printf '\n--- boot.log ---\n'
    cat "$LX_BOOTLOG" 2>/dev/null
  } > "$_out" 2>/dev/null
  chmod 644 "$_out" 2>/dev/null || true
  lx_section export
  lx_kv path "$_out"
  lx_kv size "$(lx_size "$_out")"
  printf 'DONE logexport\n'
}

# ---------- config ----------
c_configget() {
  # 契约：原样输出 config.ini（WebUI parseIni 直接解析）
  cat "$LX_CONF" 2>/dev/null
  return 0
}

# ---------- base64 文件读写 ----------
c_b64read() {
  _p=${1-}
  [ -n "$_p" ] || lx_fail 12 "缺少路径参数"
  _real=$(lx_path_check "$_p") || lx_fail 32 "路径不在允许范围：$_p"
  case "$_real" in
    */keystore/omk/keybox.xml|*/keystore/omk/keybox.xml.tmp)
      lx_fail 31 "keybox 只提供摘要信息，不支持直接读取（可用备份功能保存）" ;;
  esac
  # 契约：只输出纯 base64（WebUI b64decode(stdout.trim())），文件不存在输出空
  if [ ! -f "$_real" ]; then
    return 0
  fi
  _sz=$(lx_size "$_real")
  if [ "${_sz:-0}" -gt 1048576 ] 2>/dev/null; then lx_fail 31 "文件超过 1MB，拒绝读取"; fi
  lx_log INFO "b64-read: $_real (${_sz:-0} bytes)"
  lx_b64_enc < "$_real"
  printf '\n'
  return 0
}

c_b64write() {
  _p=${1-}
  _b64=${2-}
  [ -n "$_p" ] || lx_fail 12 "缺少路径参数"
  [ -n "$_b64" ] || lx_fail 12 "缺少数据"
  _real=$(lx_path_check "$_p") || lx_fail 32 "路径不在允许范围：$_p"
  _tmp="$LX_STATE/tmp/write.$$"
  printf '%s' "$_b64" | lx_b64_dec > "$_tmp" 2>/dev/null || lx_fail 31 "base64 解码失败"
  _sz=$(lx_size "$_tmp")
  if [ "${_sz:-0}" -gt 1048576 ] 2>/dev/null; then rm -f "$_tmp"; lx_fail 31 "内容超过 1MB，拒绝写入"; fi
  if [ "${_sz:-0}" -eq 0 ] 2>/dev/null; then rm -f "$_tmp"; lx_fail 31 "内容为空，拒绝写入"; fi
  # 备份旧文件
  if [ -f "$_real" ]; then
    _bk=$(lx_backup_dir write)
    cp -a "$_real" "$_bk/$(basename "$_real").bak" 2>/dev/null || true
  fi
  mkdir -p "${_real%/*}" 2>/dev/null || { rm -f "$_tmp"; lx_fail 33 "目标目录不存在：${_real%/*}"; }
  chmod 600 "$_tmp" 2>/dev/null || true
  if mv -f "$_tmp" "$_real" 2>/dev/null; then :; else
    cp -f "$_tmp" "$_real" 2>/dev/null || { rm -f "$_tmp"; lx_fail 31 "写入失败：$_real"; }
    rm -f "$_tmp"
  fi
  chmod 600 "$_real" 2>/dev/null || true
  lx_state_set lastWrite "$(lx_now)"
  lx_section write
  lx_kv path "$_real"
  lx_kv size "$(lx_size "$_real")"
  lx_kv sha256 "$(lx_sha256 "$_real")"
  printf 'DONE b64write\n'
}

# ---------- selfcheck ----------
_sc_item() {
  # _sc_item <id> <name> <pass|warn|fail> <detail>
  printf '[item]\n'
  lx_kv id "$1"
  lx_kv name "$2"
  lx_kv status "$3"
  lx_kv detail "$4"
}

c_selfcheck() {
  _pass=0
  _warn=0
  _fail=0
  _add() {
    case "$1" in
      pass) _pass=$((_pass + 1)) ;;
      warn) _warn=$((_warn + 1)) ;;
      *) _fail=$((_fail + 1)) ;;
    esac
    _sc_item "$2" "$3" "$1" "$4"
  }

  lx_root_impl

  # 1 root
  if lx_is_root && [ "${LX_ROOT:-unknown}" != "unknown" ]; then
    _add pass env.root "Root 环境" "识别为 $LX_ROOT"
  elif lx_is_root; then
    _add warn env.root "Root 环境" "有 root，但未识别 Root 管理器"
  else
    _add fail env.root "Root 环境" "未获得 root 权限"
  fi

  # 2 内置包完整性
  _bad=0
  for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
    _z="$MODDIR/zips/$(lx_core_meta "$_id" zip)"
    [ -f "$_z" ] || { _bad=$((_bad + 1)); continue; }
    _expect=$(lx_core_meta "$_id" sha)
    _real=$(lx_sha256 "$_z")
    if [ -n "$_expect" ] && [ "$_expect" != "$_real" ]; then _bad=$((_bad + 1)); fi
  done
  if [ "$_bad" = 0 ]; then
    _add pass files.bundle "内置组件包" "4 个组件包校验通过"
  else
    _add fail files.bundle "内置组件包" "$_bad 个组件包缺失或校验失败"
  fi

  # 3 组件安装
  _n=0
  for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
    lx_core_installed "$_id" && _n=$((_n + 1))
  done
  if [ "$_n" = 4 ]; then
    _add pass cores.installed "组件安装" "4/4 已安装"
  elif [ "$_n" -ge 2 ]; then
    _add warn cores.installed "组件安装" "$_n/4 已安装，可在「组件」页补装"
  else
    _add fail cores.installed "组件安装" "仅 $_n/4 已安装，请先补装"
  fi

  # 4 组件运行
  _act=0
  _hd=$(lx_hma_pick)
  [ -n "$_hd" ] && [ "$(lx_hma_workmode "$_hd")" = 1 ] && _act=$((_act + 1))
  [ -n "$(lx_zn_status_text)" ] && _act=$((_act + 1))
  lx_pid_running "$LX_OMK_STATE/keymint-daemon.pid" && _act=$((_act + 1))
  if [ "$_act" -ge 3 ]; then
    _add pass cores.active "组件运行" "$_act/4 个核心服务在线"
  elif [ "$_act" -ge 1 ]; then
    _add warn cores.active "组件运行" "$_act/4 个核心服务在线（重启后通常可恢复）"
  else
    _add fail cores.active "组件运行" "没有检测到核心服务，请重启设备"
  fi

  # 5 HMA 服务
  if ! lx_core_installed hma_oss_zygisk; then
    _add fail hma.service "HMA-OSS" "未安装"
  elif [ "$(lx_hma_workmode "$(lx_hma_pick)")" = 1 ]; then
    _add pass hma.service "HMA-OSS" "工作模式正常（workMode=1）"
  else
    _add warn hma.service "HMA-OSS" "已安装但未就绪，重启后再看"
  fi

  # 6 HMA 配置
  _hcnt=$(lx_hma_dirs | wc -l | tr -d ' ')
  if [ "${_hcnt:-0}" -gt 1 ] 2>/dev/null; then
    _add warn hma.config "HMA 配置" "检测到 $_hcnt 个 HMA 数据目录，建议重启一次让 HMA 自动清理"
  elif [ -n "$_hd" ] && [ -f "$_hd/config.json" ] && [ "$(lx_size "$_hd/config.json")" -gt 10 ] 2>/dev/null; then
    _add pass hma.config "HMA 配置" "运行配置存在（$(lx_size "$_hd/config.json") 字节）"
  else
    _add warn hma.config "HMA 配置" "尚无运行配置，应用一次隐藏配置即可生成"
  fi

  # 7 HMA 目标
  _t=$(lx_current_targets | wc -l | tr -d ' ')
  if [ "$_t" -gt 0 ] 2>/dev/null; then
    _add pass hma.targets "隐藏目标" "已配置 $_t 个目标应用"
  else
    _add warn hma.targets "隐藏目标" "还没有隐藏目标，去「隐藏」页应用配置"
  fi

  # 8 keybox
  _kb="$LX_OMK_DIR/keybox.xml"
  if [ ! -f "$_kb" ]; then
    _add warn keybox "Keybox" "尚无自定义 keybox（使用系统默认 TEE）"
  elif grep -q '<AndroidAttestation' "$_kb" 2>/dev/null && grep -q '<PrivateKey' "$_kb" 2>/dev/null; then
    _add pass keybox "Keybox" "已安装 $(lx_size "$_kb") 字节 keybox"
  else
    _add fail keybox "Keybox" "keybox 格式异常，建议重新导入"
  fi

  # 9 ZN 强化
  _mem=$(cat "$LX_ADB/zygisksu/memory_type" 2>/dev/null | tr -d '\r\n')
  _lnk=$(cat "$LX_ADB/zygisksu/linker" 2>/dev/null | tr -d '\r\n')
  if [ "$_mem" = "anonymous" ] || [ "$_lnk" = "1" ]; then
    _add pass zn.hardening "Zygisk 强化" "匿名内存/内置 linker 已启用"
  else
    _add warn zn.hardening "Zygisk 强化" "建议开启匿名内存或内置 linker"
  fi

  # 10 OMK 服务
  if ! lx_core_installed oh_my_keymint; then
    _add warn omk.service "OhMyKeymint" "未安装（可选组件）"
  elif lx_pid_running "$LX_OMK_STATE/keymint-daemon.pid"; then
    _add pass omk.service "OhMyKeymint" "keymint 守护进程在线"
  else
    _add warn omk.service "OhMyKeymint" "守护进程未运行，重启后通常可恢复"
  fi

  # 11 检测软件覆盖
  _det_total=0
  _det_covered=0
  for _p in $(lx_detector_pkgs); do
    lx_pkg_installed "$_p" || continue
    _det_total=$((_det_total + 1))
    lx_current_targets | grep -qx "$_p" && _det_covered=$((_det_covered + 1))
  done
  if [ "$_det_total" = 0 ]; then
    _add pass detect.coverage "检测软件覆盖" "未安装检测类应用"
  elif [ "$_det_covered" = "$_det_total" ]; then
    _add pass detect.coverage "检测软件覆盖" "已装 $_det_total 个检测软件，全部在隐藏目标中"
  elif [ "$_det_covered" -gt 0 ]; then
    _add warn detect.coverage "检测软件覆盖" "$_det_covered/$_det_total 个检测软件已覆盖"
  else
    _add warn detect.coverage "检测软件覆盖" "检测软件未加入隐藏目标"
  fi

  # 12 待重启
  if [ "$(lx_state_get pendingReboot 0)" = "1" ]; then
    _add warn state.pending "待重启" "有组件安装/配置变更等待重启生效"
  else
    _add pass state.pending "待重启" "没有待重启事项"
  fi

  _total=$((_pass + _warn + _fail))
  _score=0
  [ "$_total" -gt 0 ] 2>/dev/null && _score=$(( (200 * _pass + 100 * _warn + _total) / (_total * 2) ))
  [ "$_score" -gt 100 ] && _score=100
  lx_section summary
  lx_kv pass "$_pass"
  lx_kv warn "$_warn"
  lx_kv fail "$_fail"
  lx_kv total "$_total"
  lx_kv score "$_score"
  lx_state_set lastSelfcheck "$(lx_now)"
  return 0
}

# ---------- install ----------
lx_install_one() {
  # lx_install_one <module_id> [--force]
  _id=$1
  _force=${2:-0}
  _name=$(lx_core_meta "$_id" name)
  _bcode=$(lx_core_meta "$_id" code)
  _zipname=$(lx_core_meta "$_id" zip)
  _zip="$MODDIR/zips/$_zipname"
  _ic=$(lx_mod_prop "$_id" versionCode)
  if [ -n "$_ic" ] && [ -n "$_bcode" ] && [ "$_ic" -ge "$_bcode" ] 2>/dev/null && [ "$_force" != "1" ]; then
    lx_echo INFO "$_name 已是内置版本（v$_ic），跳过"
    lx_kv "$_id" skip
    _LX_LAST_RESULT="skip"
    return 0
  fi
  if [ ! -f "$_zip" ]; then
    lx_echo ERROR "$_name 安装包缺失：$_zipname"
    lx_kv "$_id" missing_zip
    _LX_LAST_RESULT="fail"
    return 1
  fi
  _sha=$(lx_core_meta "$_id" sha)
  if [ -n "$_sha" ] && [ "$(lx_sha256 "$_zip")" != "$_sha" ]; then
    lx_echo ERROR "$_name 安装包校验失败：$_zipname"
    lx_kv "$_id" sha_mismatch
    _LX_LAST_RESULT="fail"
    return 1
  fi
  lx_echo INFO "开始安装 $_name ..."
  _out="$LX_STATE/tmp/install_${_id}.log"
  case "$LX_ROOT" in
    kernelsu)
      lx_timeout 300 "$LX_KSUD" module install "$_zip" > "$_out" 2>&1
      _rc=$?
      ;;
    magisk)
      lx_timeout 300 "$LX_MAGISK" --install-module "$_zip" > "$_out" 2>&1
      _rc=$?
      ;;
    apatch)
      lx_timeout 300 "$LX_APD" module install "$_zip" > "$_out" 2>&1
      _rc=$?
      ;;
    *)
      _rc=1
      printf '未识别的 Root 管理器\n' > "$_out"
      ;;
  esac
  while IFS= read -r _line; do
    [ -n "$_line" ] && lx_echo INFO "  $_line"
  done < "$_out"
  if [ "$_rc" = 0 ] && lx_core_installed "$_id"; then
    lx_echo INFO "$_name 安装完成（重启后生效）"
    lx_kv "$_id" ok
    _LX_LAST_RESULT="done"
    # HMA 需要管理器 App
    if [ "$_id" = "hma_oss_zygisk" ]; then
      if ! lx_pkg_installed org.frknkrc44.hma_oss; then
        _apk=""
        for _cand in "$LX_MODS_UPDATE/hma_oss_zygisk/manager.apk" "$LX_MODS/hma_oss_zygisk/manager.apk"; do
          [ -f "$_cand" ] && { _apk=$_cand; break; }
        done
        if [ -n "$_apk" ]; then
          lx_echo INFO "安装 HMA-OSS 管理器 App ..."
          _pmbin=$(command -v pm 2>/dev/null)
          [ -n "$_pmbin" ] || _pmbin=/system/bin/pm
          lx_timeout 120 "$_pmbin" install -r --user 0 "$_apk" >> "$_out" 2>&1
          lx_echo INFO "管理器 App 安装结束"
        else
          lx_echo WARN "未找到 HMA-OSS 管理器 APK，请在组件页手动处理"
        fi
      fi
    fi
    return 0
  fi
  lx_echo ERROR "$_name 安装失败（exit=$_rc），可重试或查看日志"
  lx_kv "$_id" fail
  _LX_LAST_RESULT="fail"
  return 1
}

c_install() {
  lx_is_root || lx_fail 11 "需要 root 权限"
  lx_root_impl
  if [ "${LX_ROOT:-unknown}" = "unknown" ]; then lx_fail 21 "未识别 Root 管理器，无法安装组件"; fi
  if [ "$(lx_getprop sys.boot_completed)" != "1" ]; then
    lx_echo INFO "系统尚未完成开机，等待启动完成（最多 30 秒）…"
    _wait=0
    while [ "$_wait" -lt 15 ]; do
      sleep 2
      _wait=$((_wait + 1))
      [ "$(lx_getprop sys.boot_completed)" = "1" ] && break
    done
    [ "$(lx_getprop sys.boot_completed)" = "1" ] || lx_fail 20 "系统尚未完成开机，请稍后重试（组件安装需要系统完全启动）"
    lx_echo INFO "系统已启动完成，继续安装"
  fi
  _target=${1:-all}
  case "$_target" in
    all|zygisksu|hma_oss_zygisk|zygisk_lsposed|oh_my_keymint) ;;
    *) lx_fail 12 "未知组件：$_target" ;;
  esac
  _force=0
  shift 2>/dev/null || true
  [ "${1-}" = "--force" ] && _force=1
  lx_lock install || lx_fail 23 "已有安装任务在进行，请稍候"
  _failed=0
  _handled=0
  _step=0
  lx_section installSummary
  for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
    _step=$((_step + 1))
    if [ "$_target" != "all" ] && [ "$_target" != "$_id" ]; then continue; fi
    _handled=$((_handled + 1))
    _label=$(lx_core_meta "$_id" name)
    [ -n "$_label" ] || _label=$_id
    printf 'STEP|%s|running|%s\n' "$_step" "$_label"
    _LX_LAST_RESULT="fail"
    lx_install_one "$_id" "$_force" || _failed=$((_failed + 1))
    case "${_LX_LAST_RESULT:-fail}" in
      done) printf 'STEP|%s|done|%s\n' "$_step" "$_label" ;;
      skip) printf 'STEP|%s|skip|%s\n' "$_step" "$_label" ;;
      *) printf 'STEP|%s|failed|%s\n' "$_step" "$_label" ;;
    esac
  done
  lx_unlock install
  [ "$_handled" -gt 0 ] || { lx_unlock install; lx_fail 12 "没有匹配的组件：$_target"; }
  lx_section installReport
  for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
    if [ "$_target" != "all" ] && [ "$_target" != "$_id" ]; then continue; fi
    if [ -f "$LX_MODS/$_id/module.prop" ]; then _state=active
    elif [ -f "$LX_MODS_UPDATE/$_id/module.prop" ]; then _state=staged
    elif [ -d "$LX_MODS/$_id" ] || [ -d "$LX_MODS_UPDATE/$_id" ]; then _state=broken
    else _state=missing; fi
    lx_kv "$_id" "$_state:$(lx_mod_prop "$_id" version)"
  done
  lx_kv stagedCount "$(for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do [ -f "$LX_MODS_UPDATE/$_id/module.prop" ] && printf '1'; done | wc -c | tr -d ' ')"
  printf 'STEP|0|%s|完成\n' "$([ "$_failed" -gt 0 ] && printf '%s' "failed" || printf '%s' "done")"
  if [ "$_failed" -gt 0 ]; then
    lx_echo ERROR "$_failed 个组件安装失败，请查看上方日志后重试"
    printf 'ERR|22|%s 个组件安装失败\n' "$_failed"
    exit 22
  fi
  lx_state_set pendingReboot 1
  lx_state_set installedCores "$(for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do lx_core_installed "$_id" && printf '%s,' "$_id"; done)"
  lx_echo INFO "全部组件已就绪，请重启设备后生效"
  lx_kv pendingReboot 1
  printf 'DONE install\n'
}

# ---------- HMA ----------
c_hma() {
  _sub=${1:-}
  case "$_sub" in
    dump)
      # 契约：只输出纯 base64（WebUI 直接 b64decode），无配置时输出空
      _d=$(lx_hma_pick)
      if [ -n "$_d" ] && [ -f "$_d/config.json" ] && [ "$(lx_size "$_d/config.json")" -gt 2 ] 2>/dev/null; then
        lx_b64_enc < "$_d/config.json"
        printf '\n'
      fi
      ;;
    template)
      # 内置 HMA 黑白名单模板（纯 base64，供 WebUI 首次生成配置）
      _t="$MODDIR/data/hma/config.json"
      if [ -s "$_t" ]; then
        lx_b64_enc < "$_t"
        printf '\n'
      fi
      ;;
    status)
      _mgr=0
      lx_pkg_installed org.frknkrc44.hma_oss && _mgr=1
      _usage=0
      _u=$(lx_timeout 15 appops get org.frknkrc44.hma_oss GET_USAGE_STATS 2>/dev/null | tr -d '\r' | head -1)
      case "$_u" in *allow*) _usage=1 ;; esac
      lx_section hmaStatus
      lx_kv manager "$_mgr"
      lx_kv usageAccess "$_usage"
      lx_kv module "$(lx_core_installed hma_oss_zygisk && echo 1 || echo 0)"
      lx_kv detail "$_u"
      ;;
    apply)
      lx_is_root || lx_fail 11 "需要 root 权限"
      lx_core_installed hma_oss_zygisk || lx_fail 30 "HMA-OSS 未安装，请先在组件页补装"
      _src="$LX_STATE/hma_last.json"
      [ -s "$_src" ] || lx_fail 41 "还没有可应用的 HMA 配置，请先在 WebUI 生成"
      _first=$(head -c 64 "$_src" 2>/dev/null | tr -d '[:space:]' | head -c 1)
      _last=$(tail -c 64 "$_src" 2>/dev/null | tr -d '[:space:]' | tail -c 1)
      [ "$_first" = "{" ] || lx_fail 41 "HMA 配置格式异常（缺少 {）"
      [ "$_last" = "}" ] || lx_fail 41 "HMA 配置格式异常（缺少 }）"
      lx_lock hma_apply || lx_fail 23 "正在应用配置，请稍候"
      _d=$(lx_hma_prepare_dir) || { lx_unlock hma_apply; lx_fail 42 "无法创建 HMA 数据目录"; }
      _bk=$(lx_backup_dir hma)
      if [ -f "$_d/config.json" ]; then
        cp -a "$_d/config.json" "$_bk/config.json.bak" 2>/dev/null || true
      fi
      _log_before=$(lx_size "$_d/log/runtime.log")
      # 原地写入：触发 HMA 的 FileObserver -> 热重载
      _ok=0
      if cat "$_src" > "$_d/config.json" 2>/dev/null; then _ok=1; fi
      if [ "$_ok" != 1 ]; then
        lx_unlock hma_apply
        lx_fail 42 "写入 HMA 配置失败：$_d/config.json"
      fi
      chmod 600 "$_d/config.json" 2>/dev/null || true
      if ! chown 1000:1000 "$_d/config.json" 2>/dev/null; then
        # chown 失败时退化为可读，否则 system_server 无法加载配置
        chmod 644 "$_d/config.json" 2>/dev/null || true
      fi
      chcon u:object_r:system_data_file:s0 "$_d/config.json" 2>/dev/null || true
      lx_log INFO "hma apply: owner=$(stat -c '%u:%g' "$_d/config.json" 2>/dev/null) mode=$(stat -c '%a' "$_d/config.json" 2>/dev/null)"
      # 等 HMA 热重载
      _i=0
      while [ "$_i" -lt 6 ]; do
        sleep 1
        _i=$((_i + 1))
        [ "$(lx_hma_workmode "$_d")" = "1" ] && break
      done
      _reloaded=0
      _log_after=$(lx_size "$_d/log/runtime.log")
      if [ "${_log_after:-0}" != "${_log_before:-0}" ]; then _reloaded=1; fi
      # 管理器若开着，重启它避免内存里的旧配置回写
      if lx_pkg_installed org.frknkrc44.hma_oss; then
        lx_timeout 10 am force-stop org.frknkrc44.hma_oss >/dev/null 2>&1 || true
      fi
      lx_state_set lastApplyHma "$(lx_now)"
      lx_state_set pendingReboot 0
      lx_unlock hma_apply
      lx_section hmaApply
      lx_kv mode "$(lx_hma_workmode "$_d")"
      lx_kv reloaded "$_reloaded"
      lx_kv dataDir "$_d"
      lx_kv targets "$(lx_current_targets | wc -l | tr -d ' ')"
      lx_log INFO "HMA 配置已应用：mode=$(lx_hma_workmode "$_d") reloaded=$_reloaded"
      printf 'DONE hma apply\n'
      ;;
    install)
      lx_is_root || lx_fail 11 "需要 root 权限"
      _apk="$MODDIR/data/apps/hma-oss.apk"
      [ -f "$_apk" ] || lx_fail 31 "模块内置 HMA-OSS APK 不存在"
      lx_echo INFO "正在安装 HMA-OSS 管理端…"
      _out=$(lx_timeout 180 pm install -r -d -g "$_apk" 2>&1)
      _rc=$?
      _out=$(printf '%s' "$_out" | tr '\n' ' ' | tr -s ' ' | cut -c1-300)
      [ "$_rc" -eq 0 ] || lx_fail 43 "HMA-OSS 安装失败：$_out"
      rm -f "$LX_STATE/tmp/pkglist.cache" "$LX_STATE/tmp/pkglist.stamp" 2>/dev/null || true
      lx_echo INFO "HMA-OSS 安装完成：$_out"
      lx_section hmaInstall
      lx_kv package org.frknkrc44.hma_oss
      lx_kv installed "$(lx_pkg_installed org.frknkrc44.hma_oss && echo 1 || echo 0)"
      printf 'DONE hma install\n'
      ;;
    grant)
      lx_is_root || lx_fail 11 "需要 root 权限"
      rm -f "$LX_STATE/tmp/pkglist.cache" "$LX_STATE/tmp/pkglist.stamp" 2>/dev/null || true
      lx_pkg_installed org.frknkrc44.hma_oss || lx_fail 30 "HMA-OSS 未安装，请先点「安装 HMA-OSS」"
      _ok=0
      _fail=0
      if lx_timeout 20 appops set org.frknkrc44.hma_oss GET_USAGE_STATS allow >/dev/null 2>&1; then
        _ok=$((_ok + 1))
      else
        _fail=$((_fail + 1))
      fi
      lx_timeout 20 appops set org.frknkrc44.hma_oss QUERY_ALL_PACKAGES allow >/dev/null 2>&1 || true
      lx_timeout 20 pm grant org.frknkrc44.hma_oss android.permission.POST_NOTIFICATIONS >/dev/null 2>&1 || true
      _usage=$(lx_timeout 15 appops get org.frknkrc44.hma_oss GET_USAGE_STATS 2>/dev/null | tr -d '\r' | head -1)
      case "$_usage" in *allow*) _granted=1 ;; *) _granted=0 ;; esac
      [ "$_granted" = "1" ] || _fail=$((_fail + 1))
      lx_section hmaGrant
      lx_kv usageAccess "$_granted"
      lx_kv detail "$_usage"
      lx_kv ok "$_ok"
      lx_kv failed "$_fail"
      [ "$_granted" = "1" ] || lx_fail 44 "使用情况访问未授予，请手动在系统设置里给 HMA-OSS 开启"
      lx_echo INFO "HMA-OSS 权限已配置：使用情况访问已允许"
      printf 'DONE hma grant\n'
      ;;
    restore)
      _id=${2:-}
      lx_root_impl
      lx_core_installed hma_oss_zygisk || lx_fail 30 "HMA-OSS 未安装"
      _src="$LX_STATE/backups/$_id/config.json.bak"
      [ -f "$_src" ] || lx_fail 33 "备份不存在：$_id"
      _d=$(lx_hma_pick) || lx_fail 42 "找不到 HMA 数据目录"
      _bk=$(lx_backup_dir hma-restore)
      [ -f "$_d/config.json" ] && cp -a "$_d/config.json" "$_bk/config.json.bak" 2>/dev/null || true
      cat "$_src" > "$_d/config.json" 2>/dev/null || lx_fail 42 "恢复失败"
      chmod 600 "$_d/config.json" 2>/dev/null || true
      chown 1000:1000 "$_d/config.json" 2>/dev/null || true
      lx_echo INFO "已恢复 HMA 配置备份：$_id"
      printf 'DONE hma restore\n'
      ;;
    targets-refresh)
      lx_section targets
      while IFS= read -r _p; do
        [ -n "$_p" ] || continue
        _reason=""
        if lx_is_detector "$_p"; then _reason=detector; fi
        case "$_p" in
          me.weishu.kernelsu*|com.huijui.su*|com.rifsxd.ksunext*|com.sukisu.*|com.topjohnwu.magisk|org.lsposed.*|org.frknkrc44.hma_oss|com.dergoogler.mmrl|com.fox2code.mmm|bin.mt.plus|com.omarea.vtools|com.termux*)
            _reason=${_reason:-rootmanager} ;;
        esac
        [ -n "$_reason" ] && printf '%s|%s\n' "$_p" "$_reason"
      done <<EOF
$(lx_pkg_list_user)
EOF
      return 0
      ;;
    ''|*)
      lx_fail 12 "用法：hma dump|apply|restore <备份ID>|targets-refresh"
      ;;
  esac
}

# ---------- Zygisk Next 设置 ----------
c_zn() {
  _sub=${1:-}
  if [ "$_sub" = "set" ]; then
    shift 2>/dev/null || true
    _sub=${1:-}
    _val=${2:-}
  else
    _val=${2:-}
  fi
  _zd="$LX_MODS/zygisksu/bin/zygiskd"
  [ -x "$_zd" ] || lx_fail 30 "Zygisk Next 未安装或未激活"
  case "$_sub" in
    recommended)
      # 用户指定：仅还原挂载 + 匿名内存 + Zygisk Next 自带链接器
      lx_timeout 15 "$_zd" memory-type anonymous >/dev/null 2>&1 || lx_fail 40 "设置失败：memory-type"
      lx_conf_set znMemory anonymous
      lx_timeout 15 "$_zd" linker 1 >/dev/null 2>&1 || lx_fail 40 "设置失败：linker"
      lx_conf_set znLinker 1
      lx_timeout 15 "$_zd" denylist-policy default >/dev/null 2>&1 || lx_fail 40 "设置失败：denylist-policy"
      lx_conf_set znDenylist default
      lx_timeout 15 "$_zd" enforce-denylist just_umount >/dev/null 2>&1 || lx_fail 40 "设置失败：enforce-denylist"
      lx_conf_set znEnforce just_umount
      lx_echo INFO "Zygisk Next 已应用推荐设置：默认排除策略 + 仅还原挂载 + 匿名内存 + 内置 linker"
      lx_section zn
      lx_kv key recommended
      lx_kv memory anonymous
      lx_kv linker 1
      lx_kv denylist default
      lx_kv enforce just_umount
      printf 'DONE zn\n'
      return 0
      ;;
    memory)
      case "$_val" in anonymous|default) ;; *) lx_fail 12 "memory 只接受 anonymous/default" ;; esac
      lx_timeout 15 "$_zd" memory-type "$_val" >/dev/null 2>&1 || lx_fail 40 "设置失败：memory-type"
      lx_conf_set znMemory "$_val"
      ;;
    linker)
      case "$_val" in 0|1) ;; *) lx_fail 12 "linker 只接受 0/1" ;; esac
      lx_timeout 15 "$_zd" linker "$_val" >/dev/null 2>&1 || lx_fail 40 "设置失败：linker"
      lx_conf_set znLinker "$_val"
      ;;
    denylist)
      case "$_val" in whitelist|default) ;; *) lx_fail 12 "denylist 只接受 whitelist/default" ;; esac
      lx_timeout 15 "$_zd" denylist-policy "$_val" >/dev/null 2>&1 || lx_fail 40 "设置失败：denylist-policy"
      lx_conf_set znDenylist "$_val"
      ;;
    enforce)
      case "$_val" in disabled|enabled|just_umount) ;; *) lx_fail 12 "enforce 只接受 disabled/enabled/just_umount" ;; esac
      lx_timeout 15 "$_zd" enforce-denylist "$_val" >/dev/null 2>&1 || lx_fail 40 "设置失败：enforce-denylist"
      lx_conf_set znEnforce "$_val"
      ;;
    klog)
      case "$_val" in 0|1) ;; *) lx_fail 12 "klog 只接受 0/1" ;; esac
      mkdir -p "$LX_ADB/zygisksu" 2>/dev/null || true
      printf '%s' "$_val" > "$LX_ADB/zygisksu/klog" 2>/dev/null || lx_fail 40 "设置失败：klog"
      ;;
    *)
      lx_fail 12 "用法：zn set memory|linker|denylist|enforce|klog <value>"
      ;;
  esac
  lx_echo INFO "Zygisk Next 设置已更新：$_sub=$_val"
  lx_section zn
  lx_kv key "$_sub"
  lx_kv value "$_val"
  printf 'DONE zn\n'
}

# ---------- 一键下载内置资源 ----------
c_download() {
  _mode=${1:-all}
  _dest="$LX_EXPORT_DIR"
  mkdir -p "$_dest" 2>/dev/null || lx_fail 33 "无法创建下载目录：$_dest"
  _n=0
  _bad=0
  _bytes=0

  _dl_copy() {
    _s="$1"
    _sub="$2"
    if [ ! -f "$_s" ]; then
      lx_log WARN "download: 缺少 $_s"
      _bad=$((_bad + 1))
      return 1
    fi
    if [ -n "$_sub" ]; then
      mkdir -p "$_dest/$_sub" 2>/dev/null || true
      _d="$_dest/$_sub/$(basename "$_s")"
    else
      _d="$_dest/$(basename "$_s")"
    fi
    if cp -f "$_s" "$_d" 2>/dev/null; then
      _n=$((_n + 1))
      _sz=$(lx_size "$_d")
      _bytes=$((_bytes + ${_sz:-0}))
      lx_log INFO "download: $_d (${_sz:-0} B)"
      return 0
    fi
    lx_log WARN "download: 复制失败 $_s -> $_d"
    _bad=$((_bad + 1))
    return 1
  }

  _dl_hma() { _dl_copy "$MODDIR/data/apps/hma-oss.apk" "" || true; }
  _dl_detect() {
    _k=0
    for _f in "$MODDIR"/data/detect/*.apk; do
      [ -f "$_f" ] || continue
      _dl_copy "$_f" "检测软件" || true
      _k=$((_k + 1))
    done
    [ "$_k" -gt 0 ] || { lx_log WARN "download: 没有检测软件"; _bad=$((_bad + 1)); }
  }
  _dl_payload() {
    _k=0
    for _f in "$MODDIR"/zips/*.zip; do
      [ -f "$_f" ] || continue
      _dl_copy "$_f" "模块安装包" || true
      _k=$((_k + 1))
    done
    [ "$_k" -gt 0 ] || { lx_log WARN "download: 没有组件安装包"; _bad=$((_bad + 1)); }
  }
  _dl_config() {
    [ -f "$MODDIR/data/keybox-default.xml" ] && _dl_copy "$MODDIR/data/keybox-default.xml" "配置" || true
    [ -f "$MODDIR/data/hma/config.json" ] && _dl_copy "$MODDIR/data/hma/config.json" "配置" || true
    [ -f "$MODDIR/data/detector-apps.ini" ] && _dl_copy "$MODDIR/data/detector-apps.ini" "配置" || true
  }
  _dl_source() {
    if [ -f "$MODDIR/data/source.zip" ]; then
      _dl_copy "$MODDIR/data/source.zip" "源码" || true
    else
      lx_log WARN "download: 没有 data/source.zip"
      _bad=$((_bad + 1))
    fi
  }
  _dl_readme() {
    _r="$_dest/说明.txt"
    cat > "$_r" 2>/dev/null <<EOF
一键隐藏 Pro v2.1 fix 全量版 资源包
生成时间：$(lx_now)

目录说明：
  hma-oss.apk       HMA-OSS 管理端（UID3.1）
  检测软件/          7 个检测 APK（Luna、Hunter、Native Test、小骨、春秋、Applist、Duck）
  模块安装包/        内置组件 zip（Zygisk Next / HMA-OSS / LSPosed / OhMyKeymint / PIF）
  配置/              keybox.xml、HMA-OSS config.json、detector-apps.ini
  源码/              模块源码 zip

怎么用：
  1. 先刷 一键隐藏Pro-v2.1-fix-全量包.zip，重启
  2. 在 KernelSU / HuijuiSU 模块页打开「一键隐藏 Pro」WebUI
  3. 组件页点「一键补装」，隐藏页应用配置
  4. 需要手动装 APK 时，直接从本目录点开安装

注意：检测软件和 keybox 仅用于自测环境，请遵守当地法律法规。
EOF
    [ -f "$_r" ] && _n=$((_n + 1))
  }

  case "$_mode" in
    all)
      _dl_hma
      _dl_detect
      _dl_payload
      _dl_config
      _dl_source
      _dl_readme
      ;;
    hma) _dl_hma ;;
    detect) _dl_detect ;;
    payload) _dl_payload ;;
    config) _dl_config ;;
    source) _dl_source ;;
    *) lx_fail 12 "用法：download [all|hma|detect|payload|config|source]" ;;
  esac

  lx_section download
  lx_kv path "$_dest"
  lx_kv count "$_n"
  lx_kv failed "$_bad"
  lx_kv bytes "$_bytes"
  lx_echo INFO "下载完成：$_n 个文件，失败 $_bad 个，目录 $_dest"
  printf 'DONE download\n'
}

# ---------- KernelSU feature ----------
lx_ksu_feature_supported() {
  [ -n "$LX_KSUD" ] || return 1
  lx_timeout 10 "$LX_KSUD" feature list >/dev/null 2>&1
}

c_ksufeat() {
  lx_root_impl
  lx_section ksuFeature
  if ! lx_ksu_feature_supported; then
    lx_kv supported 0
    lx_kv note "当前 Root 管理器不支持 ksud feature（KernelSU 3.x+ 才有）"
    return 0
  fi
  lx_kv supported 1
  for _f in selinux_hide sulog adb_root kernel_umount shell_su_adb_only su_compat; do
    _raw=$(lx_timeout 8 "$LX_KSUD" feature get "$_f" 2>/dev/null | tr '\n' ';' | tr -d '\r')
    _chk=$(lx_timeout 8 "$LX_KSUD" feature check "$_f" 2>/dev/null | tr '\n' ';' | tr -d '\r')
    _en=0
    case "$_raw" in
      *": 1"*|*"= 1"*|*"value=1"*) _en=1 ;;
    esac
    printf '[feature.%s]\n' "$_f"
    lx_kv enabled "$_en"
    lx_kv raw "$_raw"
    lx_kv check "$_chk"
  done
  return 0
}

c_ksu() {
  _sub=${1:-}
  case "$_sub" in
    feature)
      _f=${2:-}
      _v=${3:-}
      lx_root_impl
      [ -n "$_f" ] && [ -n "$_v" ] || lx_fail 12 "用法：ksu feature <id> <0|1>"
      lx_ksu_feature_supported || lx_fail 40 "当前 Root 管理器不支持 ksud feature"
      case "$_v" in 0|1) ;; *) lx_fail 12 "value 只接受 0/1" ;; esac
      case "$_f" in
        su_compat|kernel_umount|sulog|adb_root|selinux_hide|shell_su_adb_only) ;;
        *) lx_fail 12 "未知 feature：$_f" ;;
      esac
      lx_timeout 10 "$LX_KSUD" feature set "$_f" "$_v" >/dev/null 2>&1 || lx_fail 40 "feature 设置失败：$_f"
      lx_echo INFO "KernelSU feature 已设置：$_f=$_v"
      printf 'DONE ksu feature\n'
      ;;
    *)
      lx_fail 12 "用法：ksu feature <id> <0|1>"
      ;;
  esac
}

# ---------- 无线调试 ----------
c_wireless() {
  _v=${1:-}
  _all=${2:-}
  case "$_v" in 0|1) ;; *) lx_fail 12 "用法：wireless <0|1> [--all]" ;; esac
  lx_lock wireless || lx_fail 23 "操作进行中"
  lx_timeout 10 settings put global adb_wifi_enabled "$_v" >/dev/null 2>&1 || { lx_unlock wireless; lx_fail 40 "写入 adb_wifi_enabled 失败"; }
  if [ "$_v" = "0" ] && [ "$_all" = "--all" ]; then
    lx_timeout 10 settings put global adb_enabled 0 >/dev/null 2>&1 || true
  fi
  lx_timeout 10 setprop service.adb.tcp.port -1 >/dev/null 2>&1 || true
  _rb=$(lx_timeout 5 settings get global adb_wifi_enabled 2>/dev/null | tr -d '\r\n')
  lx_unlock wireless
  lx_section wireless
  lx_kv adbWifi "$_rb"
  lx_echo INFO "无线调试已设置：adb_wifi_enabled=$_rb"
  printf 'DONE wireless\n'
}

# ---------- 排除列表辅助（denylist） ----------
c_denylist() {
  _sub=${1:-scan}
  _mode=${2:-}
  lx_root_impl
  _installed_pkgs=""
  for _p in $(lx_detector_pkgs); do
    lx_pkg_installed "$_p" && _installed_pkgs="$_installed_pkgs $_p"
  done
  _installed_pkgs=$(printf '%s' "$_installed_pkgs" | sed 's/^ //')
  case "$_sub" in
    scan)
      lx_section denylist
      lx_kv root "$LX_ROOT"
      lx_kv mode "$([ "$LX_ROOT" = magisk ] && echo auto || echo manual)"
      lx_section apps
      for _p in $_installed_pkgs; do
        _inHma=0
        lx_current_targets | grep -qx "$_p" && _inHma=1
        printf '%s|%s\n' "$_p" "$_inHma"
      done
      ;;
    apply)
      lx_is_root || lx_fail 11 "需要 root 权限"
      if [ "$LX_ROOT" = "magisk" ] && [ -n "$LX_MAGISK" ]; then
        lx_echo INFO "正在写入 Magisk 排除列表 ..."
        lx_timeout 15 "$LX_MAGISK" --denylist enable >/dev/null 2>&1 || true
        _n=0
        for _p in $_installed_pkgs; do
          if lx_timeout 15 "$LX_MAGISK" --denylist add "$_p" >/dev/null 2>&1; then _n=$((_n + 1)); fi
        done
        lx_state_set lastDenylist "$(lx_now)"
        lx_section denylist
        lx_kv root magisk
        lx_kv mode auto
        lx_kv added "$_n"
        lx_echo INFO "Magisk 排除列表已写入 $_n 个应用"
        printf 'DONE denylist\n'
      else
        # KernelSU / APatch：无法通过命令行设置按应用卸载模块，输出清单交给管理器操作
        lx_state_set lastDenylist "$(lx_now)"
        lx_section denylist
        lx_kv root "$LX_ROOT"
        lx_kv mode manual
        lx_kv count "$(printf '%s\n' "$_installed_pkgs" | sed '/^$/d' | wc -l | tr -d ' ')"
        lx_section apps
        for _p in $_installed_pkgs; do printf '%s\n' "$_p"; done
        lx_echo WARN "当前 Root 管理器不支持命令行写入排除列表"
        lx_echo INFO "请在管理器里给上面这些应用开启「卸载模块 / Exclude」"
        printf 'DONE denylist\n'
      fi
      ;;
    *)
      lx_fail 12 "用法：denylist scan|apply"
      ;;
  esac
}

# ---------- 备份 / 恢复 / 导出 ----------
c_backup() {
  _d=$(lx_backup_dir manual) || lx_fail 33 "无法创建备份目录"
  cp -a "$LX_CONF" "$_d/config.ini" 2>/dev/null || true
  cp -a "$LX_STATE_INI" "$_d/state.ini" 2>/dev/null || true
  cp -a "$LX_STATE/hma_last.json" "$_d/hma_last.json" 2>/dev/null || true
  cp -a "$(lx_targets_file)" "$_d/targets.txt" 2>/dev/null || true
  _hd=$(lx_hma_pick)
  if [ -n "$_hd" ] && [ -f "$_hd/config.json" ]; then
    cp -a "$_hd/config.json" "$_d/hma-config.json" 2>/dev/null || true
  fi
  [ -f "$LX_OMK_DIR/keybox.xml" ] && cp -a "$LX_OMK_DIR/keybox.xml" "$_d/omk-keybox.xml" 2>/dev/null || true
  [ -f "$LX_OMK_DIR/injector.toml" ] && cp -a "$LX_OMK_DIR/injector.toml" "$_d/omk-injector.toml" 2>/dev/null || true
  [ -f "$LX_OMK_DIR/config.toml" ] && cp -a "$LX_OMK_DIR/config.toml" "$_d/omk-config.toml" 2>/dev/null || true
  cp -a "$MODDIR/module.prop" "$_d/module.prop" 2>/dev/null || true
  tail -n 200 "$LX_RUNLOG" > "$_d/run.tail.log" 2>/dev/null || true
  lx_backup_touch_state
  _id=$(basename "$_d")
  lx_section backup
  lx_kv id "$_id"
  lx_kv path "$_d"
  lx_kv size "$(du -sk "$_d" 2>/dev/null | awk '{print $1}')"
  lx_echo INFO "备份完成：$_id"
  printf 'DONE backup\n'
}

c_restore() {
  _id=${1:-}
  [ -n "$_id" ] || lx_fail 12 "用法：restore <备份ID>"
  case "$_id" in */*|*..*) lx_fail 32 "非法备份 ID" ;; esac
  _src="$LX_STATE/backups/$_id"
  [ -d "$_src" ] || lx_fail 33 "备份不存在：$_id"
  # 先自动备份当前状态
  ( c_backup ) >/dev/null 2>&1 || true
  lx_lock restore || lx_fail 23 "操作进行中"
  if [ -f "$_src/config.ini" ]; then cp -a "$_src/config.ini" "$LX_CONF" 2>/dev/null || true; fi
  if [ -f "$_src/hma_last.json" ]; then cp -a "$_src/hma_last.json" "$LX_STATE/hma_last.json" 2>/dev/null || true; fi
  if [ -f "$_src/targets.txt" ]; then cp -a "$_src/targets.txt" "$(lx_targets_file)" 2>/dev/null || true; fi
  if [ -f "$_src/hma-config.json" ]; then
    cp -f "$_src/hma-config.json" "$LX_STATE/hma_last.json" 2>/dev/null || true
    chmod 600 "$LX_STATE/hma_last.json" 2>/dev/null || true
  fi
  if [ -f "$_src/omk-keybox.xml" ] && lx_core_installed oh_my_keymint; then
    cp -f "$_src/omk-keybox.xml" "$LX_OMK_DIR/keybox.xml.tmp" 2>/dev/null || true
    if [ -s "$LX_OMK_DIR/keybox.xml.tmp" ]; then
      mv -f "$LX_OMK_DIR/keybox.xml.tmp" "$LX_OMK_DIR/keybox.xml" 2>/dev/null || true
      chmod 600 "$LX_OMK_DIR/keybox.xml" 2>/dev/null || true
      chown 1017:1017 "$LX_OMK_DIR/keybox.xml" 2>/dev/null || true
      touch "$LX_OMK_STATE/restart.all" 2>/dev/null || true
    fi
  fi
  lx_unlock restore
  lx_state_set lastRestore "$(lx_now)"
  # 备份里带了 HMA 配置则立即回写（失败不影响恢复结果）
  if [ -f "$LX_STATE/hma_last.json" ] && lx_core_installed hma_oss_zygisk; then
    ( c_hma apply ) >/dev/null 2>&1 || true
  fi
  lx_echo INFO "已从备份恢复：$_id"
  printf 'DONE restore\n'
}

c_import() {
  _p=${1-}
  [ -n "$_p" ] || lx_fail 12 "用法：import <配置包.json 路径>"
  _src=$(lx_path_check "$_p") || lx_fail 32 "路径不在允许范围：$_p"
  [ -f "$_src" ] || lx_fail 33 "配置包不存在：$_p"
  _sz=$(lx_size "$_src")
  [ "${_sz:-0}" -le 1048576 ] 2>/dev/null || lx_fail 31 "配置包超过 1MB"
  # 先备份现有配置
  ( c_backup ) >/dev/null 2>&1 || true
  _tmpd="$LX_STATE/tmp/import.$$"
  mkdir -p "$_tmpd" 2>/dev/null || lx_fail 33 "无法创建临时目录"
  # 提取 config 块 -> ini
  sed -n '/"config"[[:space:]]*:[[:space:]]*{/,/^[[:space:]]*}[[:space:]]*,*[[:space:]]*$/p' "$_src" 2>/dev/null \
    | sed -e 's/^[[:space:]]*"\{0,1\}\([A-Za-z0-9_.-]*\)"\{0,1\}[[:space:]]*:[[:space:]]*"\(.*\)"[,]*[[:space:]]*$/\1=\2/' \
    | grep '^[A-Za-z0-9_.-]*=' > "$_tmpd/config.ini" 2>/dev/null
  # 提取 hma（我们导出的 hma 是最后一个字段）
  awk 'BEGIN{f=0} /"hma"[[:space:]]*:/ { f=1; sub(/^.*"hma"[[:space:]]*:[[:space:]]*/, ""); print; next } f==1 { print }' "$_src" > "$_tmpd/hma.raw" 2>/dev/null
  # hma 为 null / 空时忽略
  if [ -s "$_tmpd/hma.raw" ]; then
    # 去掉尾部的外层大括号行
    sed -i '$d' "$_tmpd/hma.raw" 2>/dev/null || true
    sed -i -e 's/[[:space:]]*$//' -e '/^$/d' "$_tmpd/hma.raw" 2>/dev/null || true
    _hf=$(head -c 1 "$_tmpd/hma.raw" 2>/dev/null)
    _hl=$(tail -c 1 "$_tmpd/hma.raw" 2>/dev/null)
    if [ "$_hf" = "{" ] && [ "$_hl" = "}" ]; then
      cp -f "$_tmpd/hma.raw" "$LX_STATE/hma_last.json" 2>/dev/null || true
      chmod 600 "$LX_STATE/hma_last.json" 2>/dev/null || true
    else
      rm -f "$_tmpd/hma.raw"
    fi
  fi
  [ -s "$_tmpd/config.ini" ] || { rm -rf "$_tmpd"; lx_fail 31 "配置包格式不正确（缺少 config 字段）"; }
  # 应用 config
  cp -f "$_tmpd/config.ini" "$LX_CONF" 2>/dev/null || { rm -rf "$_tmpd"; lx_fail 31 "写入 config.ini 失败"; }
  chmod 600 "$LX_CONF" 2>/dev/null || true
  rm -rf "$_tmpd"
  # 若带 HMA 配置则回写
  if [ -s "$LX_STATE/hma_last.json" ] && lx_core_installed hma_oss_zygisk; then
    ( c_hma apply ) >/dev/null 2>&1 || true
  fi
  lx_state_set lastImport "$(lx_now)"
  lx_echo INFO "配置包已导入：$(basename "$_src")"
  lx_section import
  lx_kv path "$_src"
  lx_kv config "$LX_CONF"
  lx_kv hma "$([ -s "$LX_STATE/hma_last.json" ] && echo 1 || echo 0)"
  printf 'DONE import\n'
}

c_backups() {
  lx_section backups
  _n=0
  for _d in "$LX_STATE"/backups/*; do
    [ -d "$_d" ] || continue
    _n=$((_n + 1))
    printf '%s|%s|%s\n' "$(basename "$_d")" "$(lx_mtime "$_d")" "$(du -sk "$_d" 2>/dev/null | awk '{print $1}')"
  done
  lx_section meta
  lx_kv count "$_n"
  return 0
}

c_jobs_clear() {
  lx_lock jobs_clear || lx_fail 23 "操作进行中"
  rm -rf "$LX_STATE"/jobs/* 2>/dev/null || true
  lx_unlock jobs_clear
  lx_echo INFO "任务记录已清空"
  printf 'DONE jobs-clear\n'
}

c_export() {
  mkdir -p "$LX_EXPORT_DIR" 2>/dev/null || lx_fail 33 "无法创建导出目录：$LX_EXPORT_DIR"
  _ts=$(date +%Y%m%d-%H%M%S)
  _out="$LX_EXPORT_DIR/oneclickhide-pro-$_ts.json"
  _hma="null"
  if [ -s "$LX_STATE/hma_last.json" ]; then
    _hma=$(cat "$LX_STATE/hma_last.json" 2>/dev/null)
  fi
  {
    printf '{\n'
    printf '  "format": "oneclickhide.pro",\n'
    printf '  "version": "%s",\n' "$(lx_ini_get "$MODDIR/module.prop" version 'v2.1 fix 全量版')"
    printf '  "exportedAt": "%s",\n' "$(lx_now)"
    printf '  "config": {\n'
    _first=1
    while IFS='=' read -r _k _v; do
      case "$_k" in ''|'#'*) continue ;; esac
      [ -n "$_k" ] || continue
      [ "$_first" = 1 ] || printf ',\n'
      _first=0
      printf '    "%s": "%s"' "$_k" "$(lx_clean "$_v")"
    done < "$LX_CONF"
    printf '\n  },\n'
    printf '  "hma": %s\n' "$_hma"
    printf '}\n'
  } > "$_out" 2>/dev/null || lx_fail 33 "写入导出文件失败"
  chmod 644 "$_out" 2>/dev/null || true
  lx_section export
  lx_kv path "$_out"
  lx_kv size "$(lx_size "$_out")"
  lx_echo INFO "配置包已导出：$_out"
  printf 'DONE export\n'
}

# ---------- 打开应用 / 重启 ----------
c_open() {
  _t=${1:-}
  [ -n "$_t" ] || lx_fail 12 "用法：open <hma|lsposed|ksu|magisk|包名>"
  lx_root_impl
  case "$_t" in
    hma) _pkg=org.frknkrc44.hma_oss ;;
    lsposed) _pkg=org.lsposed.manager ;;
    ksu) _pkg=$(lx_root_manager_pkg) ;;
    magisk) _pkg=com.topjohnwu.magisk ;;
    *) _pkg=$_t ;;
  esac
  [ -n "$_pkg" ] || lx_fail 30 "没有找到对应的应用"
  case "$_pkg" in
    *[!A-Za-z0-9._]*|'') lx_fail 12 "非法包名" ;;
  esac
  lx_pkg_installed "$_pkg" || lx_fail 30 "应用未安装：$_pkg"
  _cmp=$(lx_resolve_launcher "$_pkg")
  if [ -n "$_cmp" ]; then
    lx_timeout 15 am start -n "$_cmp" >/dev/null 2>&1 || lx_fail 40 "启动失败：$_pkg"
  else
    lx_timeout 15 monkey -p "$_pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || lx_fail 40 "启动失败：$_pkg"
  fi
  lx_section open
  lx_kv pkg "$_pkg"
  printf 'DONE open\n'
}

c_reboot() {
  [ "${1-}" = "--yes" ] || lx_fail 12 "重启需要 --yes 确认"
  lx_echo WARN "设备将在 2 秒后重启"
  printf 'DONE reboot\n'
  ( sleep 2; sync; svc power reboot 2>/dev/null || reboot 2>/dev/null ) >/dev/null 2>&1 &
  return 0
}

# ---------- 后台任务 ----------
c_job() {
  _sub=${1:-}
  case "$_sub" in
    start)
      shift
      [ $# -ge 1 ] || lx_fail 12 "用法：job start <action> [args]"
      lx_job_start "$@"
      ;;
    status)
      _id=${2:-}
      [ -n "$_id" ] || lx_fail 12 "用法：job status <id>"
      _st=$(lx_job_state "$_id")
      _d=$(lx_job_dir "$_id")
      [ "$_st" = "failed" ] && printf 'failed' > "$_d/state" 2>/dev/null || true
      lx_section jobStatus
      lx_kv id "$_id"
      lx_kv state "$_st"
      lx_kv code "$(cat "$_d/code" 2>/dev/null || echo 1)"
      lx_kv lines "$(wc -l < "$_d/log" 2>/dev/null | tr -d ' ')"
      lx_kv cmd "$(cat "$_d/cmd" 2>/dev/null)"
      ;;
    log)
      _id=${2:-}
      _off=${3:-0}
      [ -n "$_id" ] || lx_fail 12 "用法：job log <id> <offset>"
      lx_job_log "$_id" "$_off" 200
      ;;
    list)
      lx_section jobs
      for _d in "$LX_STATE"/jobs/*; do
        [ -d "$_d" ] || continue
        _id=$(basename "$_d")
        lx_kv "$_id" "$(cat "$_d/state" 2>/dev/null):$(cat "$_d/cmd" 2>/dev/null)"
      done
      ;;
    clean)
      lx_job_clean
      lx_echo INFO "已清理过期任务记录"
      printf 'DONE job clean\n'
      ;;
    *)
      lx_fail 12 "用法：job start|status|log|list|clean"
      ;;
  esac
}

c_run() {
  # 内部：后台任务执行体
  _jid=$1
  shift
  [ -n "$_jid" ] || exit 12
  _JOB_D=$(lx_job_dir "$_jid")
  mkdir -p "$_JOB_D" 2>/dev/null || exit 12
  printf 'running' > "$_JOB_D/state"
  trap '_rc=$?; printf "%s" "$_rc" > "$_JOB_D/code" 2>/dev/null; if [ "$_rc" = 0 ]; then printf "done" > "$_JOB_D/state"; else printf "failed" > "$_JOB_D/state"; fi' EXIT
  dispatch "$@"
}

# ---------- 开机自动应用 ----------
c_boot() {
  lx_ensure_init >/dev/null 2>&1
  lx_log INFO "boot hook 开始"
  _auto=$(lx_conf_get autoApply 0)
  if [ "$_auto" != "1" ]; then
    lx_log INFO "autoApply=0，跳过开机自动应用"
    lx_state_set lastBoot "$(lx_now)"
    return 0
  fi
  _i=0
  while [ "$_i" -lt 120 ]; do
    [ "$(lx_getprop sys.boot_completed)" = "1" ] && break
    sleep 1
    _i=$((_i + 1))
  done
  _i=0
  while [ "$_i" -lt 90 ]; do
    _hd=$(lx_hma_pick)
    [ -n "$_hd" ] && [ "$(lx_hma_workmode "$_hd")" = "1" ] && break
    sleep 2
    _i=$((_i + 1))
  done
  lx_log INFO "开始执行开机自动应用"
  if [ -s "$LX_STATE/hma_last.json" ] && lx_core_installed hma_oss_zygisk; then
    ( c_hma apply ) >> "$LX_BOOTLOG" 2>&1 || lx_log WARN "开机应用 HMA 配置失败"
  fi
  # 开机重新应用 ZN 推荐值（仅还原挂载 / 匿名内存 / 内置 linker）
  if [ -x "$LX_MODS/zygisksu/bin/zygiskd" ]; then
    _mem=$(lx_conf_get znMemory anonymous)
    _lnk=$(lx_conf_get znLinker 1)
    _dny=$(lx_conf_get znDenylist default)
    _enf=$(lx_conf_get znEnforce just_umount)
    [ -n "$_mem" ] && ( c_zn memory "$_mem" >> "$LX_BOOTLOG" 2>&1 ) || true
    [ -n "$_lnk" ] && ( c_zn linker "$_lnk" >> "$LX_BOOTLOG" 2>&1 ) || true
    [ -n "$_dny" ] && ( c_zn denylist "$_dny" >> "$LX_BOOTLOG" 2>&1 ) || true
    [ -n "$_enf" ] && ( c_zn enforce "$_enf" >> "$LX_BOOTLOG" 2>&1 ) || true
  fi
  lx_state_set lastBootApply "$(lx_now)"
  _staged=0
  for _id in zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint; do
    [ -d "$LX_MODS_UPDATE/$_id" ] && _staged=$((_staged + 1))
  done
  [ "$_staged" = 0 ] && lx_state_set pendingReboot 0
  lx_log INFO "开机自动应用完成"
  return 0
}

# ---------- init / help ----------
c_init() {
  lx_ensure_init || lx_fail 33 "无法初始化状态目录：$LX_STATE"
  lx_section init
  lx_kv stateDir "$LX_STATE"
  lx_kv config "$LX_CONF"
  lx_kv log "$LX_RUNLOG"
  lx_echo INFO "状态目录已就绪"
  printf 'DONE init\n'
}

c_help() {
  cat <<'EOF'
一键隐藏 Pro v2.1 fix 全量版 - lx.sh 命令
  只读：
    env / cores / hide / detect / apps / targets / keybox / files <dir> [ext]
    log [n] / config-get / b64-read <path> / selfcheck / ksufeat / job list
  写操作：
    install <id|all> [--force]     安装/升级内置组件
    download [all|hma|detect|payload|config|source]  复制内置资源到下载目录
    hma dump|apply|restore <id>|targets-refresh
    zn set memory|linker|denylist|enforce|klog <value>
    ksu feature <id> <0|1> / wireless <0|1> [--all]
    omk keybox <builtin|tmp|路径>
    b64-write <path> <base64> / backup / restore <id> / export
    backups / jobs-clear / denylist scan|apply
    omk keybox <builtin|tmp|路径> | omk injector-get | omk config-get | omk restart
    logclear / logexport / autoapply <on|off> / profile <name>
    targets-set <pkg,...> / presets-set <...> / extras-set <...>
    open <hma|lsposed|ksu|magisk|包名> / reboot --yes
    job start|status|log|clean
EOF
}

# ---------- 其它配置命令 ----------
c_autoapply() {
  case "${1-}" in on|1) lx_conf_set autoApply 1 ;; off|0) lx_conf_set autoApply 0 ;; *) lx_fail 12 "用法：autoapply on|off" ;; esac
  lx_echo INFO "开机自动应用：$(lx_conf_get autoApply 0)"
  printf 'DONE autoapply\n'
}

c_profile() {
  case "${1-}" in recommended|aggressive|custom) ;; *) lx_fail 12 "用法：profile recommended|aggressive|custom" ;; esac
  lx_conf_set profile "$1"
  lx_echo INFO "配置方案：$1"
  printf 'DONE profile\n'
}

c_targets_set() {
  _v=${1-}
  : > "$(lx_targets_file)"
  printf '%s\n' "$_v" | tr ',' '\n' | while IFS= read -r _p; do
    case "$_p" in ''|*[!A-Za-z0-9._]*) continue ;; esac
    printf '%s\n' "$_p" >> "$(lx_targets_file)"
  done
  lx_conf_set targets "$_v"
  lx_echo INFO "隐藏目标已保存：$(lx_current_targets | wc -l | tr -d ' ') 个"
  printf 'DONE targets\n'
}

c_presets_set() {
  _v=${1-}
  lx_conf_set presets "$_v"
  lx_echo INFO "预设已保存：$_v"
  printf 'DONE presets\n'
}

c_extras_set() {
  _v=${1-}
  lx_conf_set extras "$_v"
  lx_echo INFO "自定义隐藏名单已保存"
  printf 'DONE extras\n'
}

c_omk() {
  _sub=${1:-}
  shift 2>/dev/null || true
  case "$_sub" in
    keybox)
      lx_is_root || lx_fail 11 "需要 root 权限"
      lx_core_installed oh_my_keymint || lx_fail 30 "OhMyKeymint 未安装，请先在组件页补装"
      _src_arg=${1:-builtin}
      case "$_src_arg" in
        builtin) _src="$MODDIR/data/keybox-default.xml" ;;
        tmp) _src="$LX_STATE/tmp/keybox.xml" ;;
        *)
          _src=$(lx_path_check "$_src_arg") || lx_fail 32 "keybox 路径不在允许范围"
          ;;
      esac
      [ -f "$_src" ] || lx_fail 31 "keybox 文件不存在：$_src"
      _sz=$(lx_size "$_src")
      [ "${_sz:-0}" -le 65536 ] 2>/dev/null || lx_fail 31 "keybox 超过 64KB"
      grep -q '<AndroidAttestation' "$_src" 2>/dev/null || lx_fail 31 "keybox 格式异常：缺少 AndroidAttestation"
      grep -q '<PrivateKey' "$_src" 2>/dev/null || lx_fail 31 "keybox 格式异常：缺少 PrivateKey"
      grep -q '<Certificate' "$_src" 2>/dev/null || lx_fail 31 "keybox 格式异常：缺少 Certificate"
      grep -q '<Keybox' "$_src" 2>/dev/null || lx_fail 31 "keybox 格式异常：缺少 Keybox"
      lx_lock keybox || lx_fail 23 "操作进行中"
      mkdir -p "$LX_OMK_DIR" 2>/dev/null || { lx_unlock keybox; lx_fail 33 "无法创建 OMK 目录"; }
      _bk=$(lx_backup_dir keybox)
      [ -f "$LX_OMK_DIR/keybox.xml" ] && cp -a "$LX_OMK_DIR/keybox.xml" "$_bk/keybox.xml.bak" 2>/dev/null || true
      cp -f "$_src" "$LX_OMK_DIR/keybox.xml.tmp" 2>/dev/null || { lx_unlock keybox; lx_fail 31 "复制 keybox 失败"; }
      chmod 600 "$LX_OMK_DIR/keybox.xml.tmp" 2>/dev/null || true
      mv -f "$LX_OMK_DIR/keybox.xml.tmp" "$LX_OMK_DIR/keybox.xml" 2>/dev/null || { lx_unlock keybox; lx_fail 31 "写入 keybox 失败"; }
      chmod 600 "$LX_OMK_DIR/keybox.xml" 2>/dev/null || true
      chown 1017:1017 "$LX_OMK_DIR/keybox.xml" 2>/dev/null || true
      _owner=$(stat -c '%u:%g' "$LX_OMK_DIR/keybox.xml" 2>/dev/null)
      lx_log INFO "keybox: owner=$_owner mode=$(stat -c '%a' "$LX_OMK_DIR/keybox.xml" 2>/dev/null)"
      mkdir -p "$LX_OMK_STATE" 2>/dev/null || true
      touch "$LX_OMK_STATE/restart.keymint" "$LX_OMK_STATE/restart.all" 2>/dev/null || true
      lx_unlock keybox
      lx_state_set lastKeybox "$(lx_now)"
      lx_echo INFO "keybox 已替换（与原文件大小一致：$_sz 字节），keymint 将自动重启"
      lx_section keybox
      lx_keybox_summary "$LX_OMK_DIR/keybox.xml"
      printf 'DONE omk keybox\n'
      ;;
    injector-get)
      lx_section injector
      lx_kv path "$LX_OMK_DIR/injector.toml"
      lx_kv exists "$([ -f "$LX_OMK_DIR/injector.toml" ] && echo 1 || echo 0)"
      if [ -f "$LX_OMK_DIR/injector.toml" ]; then
        printf 'data=%s\n' "$(lx_b64_enc < "$LX_OMK_DIR/injector.toml")"
      fi
      ;;
    config-get)
      lx_section config
      lx_kv path "$LX_OMK_DIR/config.toml"
      lx_kv exists "$([ -f "$LX_OMK_DIR/config.toml" ] && echo 1 || echo 0)"
      if [ -f "$LX_OMK_DIR/config.toml" ]; then
        printf 'data=%s\n' "$(lx_b64_enc < "$LX_OMK_DIR/config.toml")"
      fi
      ;;
    restart)
      lx_core_installed oh_my_keymint || lx_fail 30 "OhMyKeymint 未安装"
      mkdir -p "$LX_OMK_STATE" 2>/dev/null || true
      touch "$LX_OMK_STATE/restart.all" "$LX_OMK_STATE/restart.keymint" 2>/dev/null || lx_fail 40 "无法写入重启标记"
      lx_echo INFO "已请求重启 keymint / injector（数秒后生效）"
      lx_section omkRestart
      lx_kv requested 1
      printf 'DONE omk restart\n'
      ;;
    *)
      lx_fail 12 "用法：omk keybox <builtin|tmp|路径> | omk injector-get"
      ;;
  esac
}

# ---------- 分发 ----------
dispatch() {
  _cmd=${1:-help}
  shift 2>/dev/null || true
  case "$_cmd" in
    env) c_env ;;
    cores) c_cores ;;
    hide) c_hide ;;
    detect) c_detect ;;
    apps) c_apps ;;
    targets) c_targets ;;
    keybox) c_keybox ;;
    files) c_files "$@" ;;
    log) c_log "$@" ;;
    logclear) c_logclear ;;
    logexport) c_logexport ;;
    config-get) c_configget ;;
    b64-read) c_b64read "$@" ;;
    b64-write) c_b64write "$@" ;;
    selfcheck) c_selfcheck ;;
    install) c_install "$@" ;;
    download) c_download "$@" ;;
    hma) c_hma "$@" ;;
    zn) c_zn "$@" ;;
    ksufeat) c_ksufeat ;;
    ksu) c_ksu "$@" ;;
    wireless) c_wireless "$@" ;;
    omk) c_omk "$@" ;;
    keybox-builtin) c_omk keybox builtin ;;
    backups) c_backups ;;
    denylist) c_denylist "$@" ;;
    jobs-clear) c_jobs_clear ;;
    backup) c_backup ;;
    restore) c_restore "$@" ;;
    export) c_export ;;
    import) c_import "$@" ;;
    open) c_open "$@" ;;
    reboot) c_reboot "$@" ;;
    job) c_job "$@" ;;
    boot) c_boot ;;
    init) c_init ;;
    autoapply) c_autoapply "$@" ;;
    profile) c_profile "$@" ;;
    targets-set) c_targets_set "$@" ;;
    presets-set) c_presets_set "$@" ;;
    extras-set) c_extras_set "$@" ;;
    __run) c_run "$@" ;;
    help|-h|--help) c_help ;;
    *) lx_fail 12 "未知命令：$_cmd（运行 lx.sh help 查看用法）" ;;
  esac
}

dispatch "$@"
exit $?
