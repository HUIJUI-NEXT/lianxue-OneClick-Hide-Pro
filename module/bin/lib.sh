#!/system/bin/sh
# 一键隐藏 Pro v2.1 fix 全量版 - 公共函数库（POSIX sh + Android mksh / busybox ash 兼容）
# 由 lx.sh source，不单独执行。
# shellcheck disable=SC3043,SC2039

# ---------- 路径与全局 ----------
LX_ADB=${LX_DATA:-${LX_ADB:-/data/adb}}
LX_STATE=${LX_STATE:-$LX_ADB/oneclickhide}
LX_MODS=${LX_MODS:-$LX_ADB/modules}
LX_MODS_UPDATE=${LX_MODS_UPDATE:-$LX_ADB/modules_update}
LX_MISC=${LX_MISC:-/data/misc}
LX_OMK_DIR=${LX_OMK_DIR:-/data/misc/keystore/omk}
LX_OMK_STATE=${LX_OMK:-${LX_OMK_STATE:-$LX_ADB/omk}}
LX_SDCARD=${LX_SDCARD:-/sdcard}
LX_DOWNLOAD=${LX_DOWNLOAD:-$LX_SDCARD/Download}
LX_EXPORT_DIR=${LX_EXPORT_DIR:-$LX_DOWNLOAD/一键隐藏}
LX_LOG_MAX=${LX_LOG_MAX:-524288}
LX_CONF="$LX_STATE/config.ini"
LX_STATE_INI="$LX_STATE/state.ini"
LX_RUNLOG="$LX_STATE/log/run.log"
# shellcheck disable=SC2034
LX_BOOTLOG="$LX_STATE/log/boot.log"

# 允许读写的路径前缀（b64-read / b64-write / files / import）
LX_ALLOWED_PREFIX="/sdcard/ /storage/emulated/0/ $LX_SDCARD/ $LX_DOWNLOAD/ $LX_EXPORT_DIR/ $LX_STATE/ $LX_ADB/ /data/local/tmp/ $LX_MISC/hide_my_applist_ $LX_OMK_DIR/ $LX_OMK_STATE/ $LX_MODS/ /data/data/org.frknkrc44.hma_oss/"

# ---------- 基础输出 ----------
lx_kv() { printf '%s=%s\n' "$1" "$(lx_clean "$2")"; }
lx_section() { printf '[%s]\n' "$1"; }
lx_item() { printf '%s\n' "$1"; }

lx_clean() {
  # 去掉换行/回车，限制 400 字符，避免污染 key=value 协议
  printf '%s' "${1-}" | tr -d '\r\n' | cut -c1-400
}

lx_now() { date '+%Y-%m-%d %H:%M:%S'; }

lx_size() {
  # 输出字节数；文件不存在输出 0
  if [ ! -e "${1-}" ]; then echo 0; return 0; fi
  stat -c '%s' "$1" 2>/dev/null || wc -c < "$1" 2>/dev/null | tr -d ' '
}

lx_mtime() {
  stat -c '%Y' "$1" 2>/dev/null || echo 0
}

lx_sha256() {
  if [ ! -f "${1-}" ]; then return 1; fi
  sha256sum "$1" 2>/dev/null | cut -d' ' -f1
}

lx_cmd() { command -v "$1" >/dev/null 2>&1; }

lx_timeout() {
  # lx_timeout <秒> <命令...>；无 timeout 时直接执行
  secs=$1
  shift
  if lx_cmd timeout; then timeout "$secs" "$@"; else "$@"; fi
}

lx_is_root() { [ "$(id -u 2>/dev/null)" = "0" ]; }

# ---------- 日志 ----------
lx_rotate() {
  _f=$1
  _max=${2:-$LX_LOG_MAX}
  [ -f "$_f" ] || return 0
  _sz=$(lx_size "$_f")
  [ "${_sz:-0}" -gt "$_max" ] 2>/dev/null || return 0
  case "$_f" in
    *.log) _old="${_f%.log}.old.log" ;;
    *) _old="$_f.old" ;;
  esac
  mv -f "$_f" "$_old" 2>/dev/null || true
}

lx_log() {
  # lx_log <LEVEL> <msg...> ：只写日志文件
  _lvl=$1
  shift
  lx_rotate "$LX_RUNLOG"
  printf '[%s] [%s] %s\n' "$(lx_now)" "$_lvl" "$*" >> "$LX_RUNLOG" 2>/dev/null || true
}

lx_echo() {
  # 同时写日志与 stdout（LOG| 行与 run.log 行内容一致，供 WebUI 实时显示）
  _lvl=$1
  shift
  _msg=$*
  lx_log "$_lvl" "$_msg"
  printf 'LOG|[%s] [%s] %s\n' "$(lx_now)" "$_lvl" "$_msg"
}

lx_fail() {
  # lx_fail <code> <msg>
  lx_log ERROR "$2"
  printf 'ERR|%s|%s\n' "$1" "$2"
  exit "$1"
}

# ---------- 配置 / 状态 ----------
lx_conf_get() {
  # lx_conf_get <key> [default]
  lx_ini_get "$LX_CONF" "$1" "${2-}"
}

lx_ini_get() {
  _file=$1
  _key=$2
  _def=${3-}
  [ -f "$_file" ] || { printf '%s' "$_def"; return 0; }
  _v=$(awk -v k="$_key" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' "$_file" 2>/dev/null)
  # 去掉行尾注释（我们约定值里不写注释，这里只做保守清理）
  _v=$(printf '%s' "$_v" | tr -d '\r')
  if [ -z "$_v" ] && [ -n "$_def" ]; then printf '%s' "$_def"; else printf '%s' "$_v"; fi
}

lx_conf_set() {
  # lx_conf_set <key> <value>：原子替换
  lx_ini_set "$LX_CONF" "$1" "$2"
}

lx_ini_set() {
  _file=$1
  _key=$2
  _val=$(lx_clean "$3")
  _tmp="$_file.tmp.$$"
  mkdir -p "${_file%/*}" 2>/dev/null || true
  awk -v k="$_key" -v v="$_val" '
    BEGIN { done = 0 }
    index($0, k "=") == 1 { print k "=" v; done = 1; next }
    { print }
    END { if (!done) print k "=" v }
  ' "$_file" > "$_tmp" 2>/dev/null || printf '%s=%s\n' "$_key" "$_val" > "$_tmp"
  mv -f "$_tmp" "$_file" 2>/dev/null || rm -f "$_tmp"
  chmod 600 "$_file" 2>/dev/null || true
}

lx_state_get() { lx_ini_get "$LX_STATE_INI" "$1" "${2-}"; }
lx_state_set() { lx_ini_set "$LX_STATE_INI" "$1" "$2"; }

lx_ensure_init() {
  mkdir -p "$LX_STATE/log" "$LX_STATE/tmp" "$LX_STATE/backups" "$LX_STATE/jobs" \
           "$LX_STATE/lock" 2>/dev/null || return 1
  chmod 700 "$LX_STATE" 2>/dev/null || true
  [ -f "$LX_CONF" ] || cat > "$LX_CONF" <<'EOF'
autoApply=0
profile=recommended
targets=
presets=root_apps,detector_apps,xposed,sus_apps
settingsPresets=dev_options
extras=
znMemory=anonymous
znLinker=1
znEnforce=just_umount
znDenylist=default
ksuSelinuxHide=0
ksuSulog=0
omkKeyboxBuiltin=1
hideInstallSource=1
EOF
  [ -f "$LX_STATE_INI" ] || : > "$LX_STATE_INI"
  [ -f "$LX_RUNLOG" ] || : > "$LX_RUNLOG"
  [ -f "$LX_STATE/log/.keep" ] || : > "$LX_STATE/log/.keep"
  chmod 600 "$LX_CONF" "$LX_STATE_INI" "$LX_RUNLOG" 2>/dev/null || true
  return 0
}

# ---------- 锁 ----------
lx_lock() {
  _name=$1
  _d="$LX_STATE/lock/$_name"
  if mkdir "$_d" 2>/dev/null; then
    echo $$ > "$_d/pid" 2>/dev/null || true
    return 0
  fi
  # 清理陈旧锁（>180s 或 pid 不存在）
  if [ -f "$_d/pid" ]; then
    _pid=$(cat "$_d/pid" 2>/dev/null)
    if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
      return 1
    fi
  fi
  rm -rf "$_d" 2>/dev/null || true
  mkdir "$_d" 2>/dev/null || return 1
  echo $$ > "$_d/pid" 2>/dev/null || true
  return 0
}

lx_unlock() { rm -rf "$LX_STATE/lock/${1-}" 2>/dev/null || true; }

# ---------- Root / 组件检测 ----------
lx_root_impl() {
  LX_ROOT=unknown
  LX_ROOT_BIN=
  LX_KSUD=
  LX_MAGISK=
  LX_APD=
  if [ -x "$LX_ADB/ksu/bin/ksud" ]; then LX_KSUD="$LX_ADB/ksu/bin/ksud";
  elif [ -x "$LX_ADB/ksud" ]; then LX_KSUD="$LX_ADB/ksud"; fi
  if [ -x "$LX_ADB/magisk/magisk" ]; then LX_MAGISK="$LX_ADB/magisk/magisk"; fi
  if [ -x "$LX_ADB/ap/bin/apd" ]; then LX_APD="$LX_ADB/ap/bin/apd";
  elif [ -x "$LX_ADB/apd" ]; then LX_APD="$LX_ADB/apd"; fi

  if [ -n "$LX_KSUD" ]; then
    LX_ROOT=kernelsu
    LX_ROOT_BIN=$LX_KSUD
  elif [ -n "$LX_APD" ]; then
    LX_ROOT=apatch
    LX_ROOT_BIN=$LX_APD
  elif [ -n "$LX_MAGISK" ]; then
    LX_ROOT=magisk
    LX_ROOT_BIN=$LX_MAGISK
  fi
  export LX_ROOT LX_ROOT_BIN LX_KSUD LX_MAGISK LX_APD
}

lx_root_version() {
  case "$LX_ROOT" in
    kernelsu)
      _v=$("$LX_KSUD" --version 2>/dev/null | head -1)
      printf '%s' "${_v#ksud }"
      ;;
    magisk)
      _vc=$("$LX_MAGISK" -V 2>/dev/null | head -1)
      _vn=$("$LX_MAGISK" -v 2>/dev/null | head -1)
      if [ -n "$_vn" ]; then printf '%s' "$_vn"; else printf '%s' "$_vc"; fi
      ;;
    apatch)
      for _flag in -v --version version; do
        _out=$("$LX_APD" "$_flag" 2>/dev/null | head -1)
        if [ -n "$_out" ]; then printf '%s' "$_out"; return 0; fi
      done
      printf ''
      ;;
    *) printf '' ;;
  esac
}

lx_mod_prop() {
  # lx_mod_prop <module_id> <key> [propfile_prefix]
  _id=$1
  _key=$2
  for _base in "$LX_MODS_UPDATE" "$LX_MODS"; do
    _f="$_base/$_id/module.prop"
    [ -f "$_f" ] || continue
    awk -v k="$_key" 'index($0, k "=") == 1 { print substr($0, length(k) + 2); exit }' "$_f" 2>/dev/null
    return 0
  done
  printf ''
}

lx_core_installed() {
  # 必须存在 module.prop 才算装好，避免安装中断留下的空目录被误判
  { [ -f "$LX_MODS/$1/module.prop" ] || [ -f "$LX_MODS_UPDATE/$1/module.prop" ]; }
}
lx_core_active_dir() {
  if [ -f "$LX_MODS/$1/module.prop" ]; then printf '%s' "$LX_MODS/$1"; return 0; fi
  if [ -f "$LX_MODS_UPDATE/$1/module.prop" ]; then printf '%s' "$LX_MODS_UPDATE/$1"; return 0; fi
  return 1
}
lx_core_enabled() {
  [ -d "$LX_MODS/$1" ] && [ ! -f "$LX_MODS/$1/disable" ] && [ ! -f "$LX_MODS/$1/remove" ]
}

# ---------- 打包内组件信息（data/cores.ini） ----------
lx_cores_ini() { printf '%s' "$MODDIR/data/cores.ini"; }
lx_core_meta() {
  # lx_core_meta <module_id> <字段: index|name|version|code|zip|size|sha>
  _f=$(lx_cores_ini)
  [ -f "$_f" ] || { printf ''; return 0; }
  awk -F'|' -v id="$1" -v idx="$2" '
    BEGIN { m["id"]=1; m["name"]=2; m["version"]=3; m["code"]=4; m["zip"]=5; m["size"]=6; m["sha"]=7 }
    $1 == id { print $m[idx]; exit }
  ' "$_f" 2>/dev/null
}

# ---------- 包管理 / 应用 ----------
lx_pm() {
  if lx_cmd pm; then pm "$@"; elif [ -x /system/bin/pm ]; then /system/bin/pm "$@"; else return 1; fi
}

lx_pkg_installed() {
  # 用一次 pm list packages 的缓存判断（缓存 30 秒）
  _pkg=$1
  _cache="$LX_STATE/tmp/pkglist.cache"
  _now=$(date +%s)
  _stamp=$(cat "$LX_STATE/tmp/pkglist.stamp" 2>/dev/null || echo 0)
  if [ ! -s "$_cache" ] || [ $((_now - _stamp)) -gt 30 ]; then
    lx_pm list packages 2>/dev/null | sed 's/^package://' | tr -d '\r' > "$_cache.tmp" 2>/dev/null
    if [ -s "$_cache.tmp" ]; then
      mv -f "$_cache.tmp" "$_cache"
      echo "$_now" > "$LX_STATE/tmp/pkglist.stamp"
    else
      rm -f "$_cache.tmp"
    fi
  fi
  grep -qx "$_pkg" "$_cache" 2>/dev/null
}

lx_pkg_list_user() {
  lx_pm list packages -3 2>/dev/null | sed 's/^package://' | tr -d '\r' | sort -u
}

lx_installed_any() {
  # lx_installed_any pkg1 pkg2 ... → 输出第一个已安装的包名
  for _p in "$@"; do
    [ -n "$_p" ] || continue
    if lx_pkg_installed "$_p"; then printf '%s' "$_p"; return 0; fi
  done
  return 1
}

lx_resolve_launcher() {
  # 输出可启动的组件名；失败返回 1
  _pkg=$1
  _act=$(cmd package resolve-activity --brief "$_pkg" 2>/dev/null | tail -1 | tr -d '\r')
  case "$_act" in
    */*) printf '%s' "$_act"; return 0 ;;
  esac
  return 1
}

# ---------- 路径白名单 ----------
lx_prefix_ok() {
  # lx_prefix_ok <绝对路径>：是否落在白名单前缀内
  _pp=$1
  for _pre in $(printf '%s' "$LX_ALLOWED_PREFIX" | tr ' ' '\n'); do
    [ -n "$_pre" ] || continue
    case "$_pp/" in
      "$_pre"*) return 0 ;;
    esac
  done
  return 1
}

lx_path_check() {
  # lx_path_check <path> → 输出规范化绝对路径；不合法返回 1
  # 安全要求：存在目标必须 realpath 后再校验前缀（防软链逃逸）
  _p=${1-}
  case "$_p" in
    /*) ;;
    *) return 1 ;;
  esac
  case "$_p" in
    *..*) return 1 ;;
  esac
  if [ -e "$_p" ] || [ -L "$_p" ]; then
    _rp=$(readlink -f "$_p" 2>/dev/null) || return 1
    [ -n "$_rp" ] || return 1
    lx_prefix_ok "$_rp" || return 1
    printf '%s' "$_rp"
    return 0
  fi
  _dir=${_p%/*}
  _base=${_p##*/}
  [ -n "$_base" ] || return 1
  if [ -d "$_dir" ]; then
    _rd=$(readlink -f "$_dir" 2>/dev/null) || return 1
    [ -n "$_rd" ] || return 1
    lx_prefix_ok "$_rd" || return 1
    printf '%s/%s' "$_rd" "$_base"
    return 0
  fi
  # 目标父目录不存在：仅允许在本模块 state 下创建
  case "$_p" in
    "$LX_STATE"/*) printf '%s' "$_p"; return 0 ;;
  esac
  return 1
}

lx_b64_enc() { base64 2>/dev/null | tr -d '\r\n'; }
lx_b64_dec() { base64 -d 2>/dev/null; }

# ---------- 备份 ----------
lx_backup_dir() {
  # lx_backup_dir <topic> → 输出目录
  _ts=$(date +%Y%m%d-%H%M%S)
  _d="$LX_STATE/backups/${_ts}_$1"
  mkdir -p "$_d" 2>/dev/null || return 1
  chmod 700 "$_d" 2>/dev/null || true
  # 只保留最近 40 个备份目录，避免无限增长
  _cnt=0
  # shellcheck disable=SC2045
  for _old in $(ls -1dt "$LX_STATE"/backups/*/ 2>/dev/null); do
    _cnt=$((_cnt + 1))
    if [ "$_cnt" -gt 40 ]; then rm -rf "$_old" 2>/dev/null || true; fi
  done
  printf '%s' "$_d"
}

lx_backup_touch_state() {
  lx_state_set lastBackup "$(lx_now)"
}

# ---------- HMA ----------
lx_hma_dirs() {
  for _d in "$LX_MISC"/hide_my_applist_*; do
    [ -d "$_d" ] || continue
    printf '%s\n' "$_d"
  done
}

lx_hma_datadir() {
  # 优先有 status.json 的；多个时取最新的；都没有取第一个
  _best=
  _best_m=0
  for _d in $(lx_hma_dirs); do
    [ -f "$_d/status.json" ] || continue
    _m=$(lx_mtime "$_d/status.json")
    if [ "${_m:-0}" -ge "$_best_m" ] 2>/dev/null; then
      _best_m=$_m
      _best=$_d
    fi
  done
  if [ -n "$_best" ]; then printf '%s' "$_best"; return 0; fi
  for _d in $(lx_hma_dirs); do
    printf '%s' "$_d"
    return 0
  done
  return 1
}

lx_hma_workmode() {
  _d=$1
  [ -f "$_d/status.json" ] || { printf '0'; return 0; }
  _m=$(sed -n 's/.*"workMode"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$_d/status.json" 2>/dev/null | head -1)
  printf '%s' "${_m:-0}"
}

lx_hma_mode_name() {
  case "$1" in
    1) printf 'ok' ;;
    2) printf 'nohook' ;;
    3) printf 'loading' ;;
    4) printf 'crashed' ;;
    *) printf 'absent' ;;
  esac
}

# ---------- keybox 摘要 ----------
lx_keybox_summary() {
  # lx_keybox_summary <文件>；以 key=value 输出（调用方加 section）
  _f=$1
  if [ ! -f "$_f" ]; then
    lx_kv exists 0
    return 0
  fi
  lx_kv exists 1
  lx_kv size "$(lx_size "$_f")"
  lx_kv sha256 "$(lx_sha256 "$_f")"
  lx_kv deviceId "$(sed -n 's/.*DeviceID="\([^"]*\)".*/\1/p' "$_f" 2>/dev/null | head -1)"
  lx_kv algos "$(sed -n 's/.*algorithm="\([^"]*\)".*/\1/p' "$_f" 2>/dev/null | sort -u | tr '\n' ',' | sed 's/,$//')"
  lx_kv entries "$(grep -c 'algorithm="' "$_f" 2>/dev/null || echo 0)"
  lx_kv certs "$(grep -c 'BEGIN CERTIFICATE' "$_f" 2>/dev/null || echo 0)"
  lx_kv mtime "$(lx_mtime "$_f")"
}

# ---------- 进程 ----------
lx_pid_running() {
  # lx_pid_running <pidfile>
  [ -f "$1" ] || return 1
  _pid=$(cat "$1" 2>/dev/null)
  [ -n "$_pid" ] || return 1
  kill -0 "$_pid" 2>/dev/null
}

lx_proc_running() {
  # lx_proc_running <进程名>
  pidof "$1" >/dev/null 2>&1
}

# ---------- 后台任务 ----------
lx_job_dir() { printf '%s/jobs/%s' "$LX_STATE" "$1"; }

lx_job_start() {
  # lx_job_start <action> [args...]
  _act=$1
  shift
  mkdir -p "$LX_STATE/jobs" 2>/dev/null || return 1
  _id="$(date +%Y%m%d%H%M%S)-$$"
  _d=$(lx_job_dir "$_id")
  mkdir -p "$_d" || return 1
  printf '%s' "$_act $*" > "$_d/cmd"
  printf 'running' > "$_d/state"
  printf '0' > "$_d/code"
  : > "$_d/log"
  nohup sh "$LX_LX" __run "$_id" "$_act" "$@" >> "$_d/log" 2>&1 &
  echo $! > "$_d/pid"
  printf '[job]\n'
  lx_kv id "$_id"
  lx_kv state started
}

lx_job_state() {
  _d=$(lx_job_dir "$1")
  [ -d "$_d" ] || { printf 'failed'; return 0; }
  _st=$(cat "$_d/state" 2>/dev/null)
  if [ "$_st" = "running" ]; then
    _pid=$(cat "$_d/pid" 2>/dev/null)
    if [ -n "$_pid" ] && ! kill -0 "$_pid" 2>/dev/null; then
      printf 'failed'
      return 0
    fi
    # 15 分钟无输出视为失败
    _m=$(lx_mtime "$_d/log")
    _now=$(date +%s)
    if [ "${_m:-0}" -gt 0 ] && [ $((_now - _m)) -gt 900 ]; then
      printf 'failed'
      return 0
    fi
    printf 'running'
    return 0
  fi
  printf '%s' "${_st:-failed}"
}

lx_job_log() {
  # lx_job_log <jobid> <起始行号(0-based)> [最多行]
  _d=$(lx_job_dir "$1")
  _off=${2:-0}
  _lim=${3:-200}
  _f="$_d/log"
  [ -f "$_f" ] || return 1
  _total=$(wc -l < "$_f" 2>/dev/null | tr -d ' ')
  printf '[jobLog]\n'
  if [ "${_total:-0}" -gt "$_off" ] 2>/dev/null; then
    tail -n +$((_off + 1)) "$_f" 2>/dev/null | head -n "$_lim" | sed 's/^/- /'
  fi
  lx_kv next "${_total:-0}"
}

lx_job_clean() {
  # 清理 3 天前的任务目录
  _now=$(date +%s)
  for _d in "$LX_STATE"/jobs/*; do
    [ -d "$_d" ] || continue
    _m=$(lx_mtime "$_d")
    [ "${_m:-0}" -gt 0 ] || continue
    if [ $((_now - _m)) -gt 259200 ]; then rm -rf "$_d" 2>/dev/null || true; fi
  done
}

# ---------- 版本比较 ----------
lx_version_gt() {
  # lx_version_gt A B → A > B 返回 0
  [ -n "$1" ] && [ -n "$2" ] || return 1
  [ "$1" -gt "$2" ] 2>/dev/null
}

lx_module_version() { lx_ini_get "$MODDIR/module.prop" version 'v2.1 fix 全量版' 2>/dev/null; }
