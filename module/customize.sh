#!/system/bin/sh
# 一键隐藏 Pro v2.1 fix 全量版 - 安装脚本
# 兼容 KernelSU / Magisk / APatch 的模块安装协议（不设置 SKIPUNZIP，由安装器解压全部文件）

# shellcheck disable=SC2034,SC3043

ui_print "*******************************"
ui_print "   一键隐藏 Pro  v2.1 fix        "
ui_print "*******************************"

if [ "$API" -lt 29 ] 2>/dev/null; then
  abort "! 需要 Android 10（API 29）及以上，当前 API=$API"
fi
ui_print "- 系统版本：Android API $API"

if [ "$ARCH" != "arm64" ] && [ "$ARCH" != "arm64-v8a" ]; then
  abort "! 内置组件包仅支持 arm64，当前架构：$ARCH"
fi
ui_print "- 设备架构：$ARCH"

# 旧模块共存提醒（不自动删除，避免误删用户数据）
if [ -d /data/adb/modules/hide_bundle ]; then
  ui_print "! 检测到旧模块 hide_bundle（v1.4）"
  ui_print "! 两个模块同时启用会重复修改 HMA / keybox，建议先卸载旧模块并重启"
fi

# ---------- 检查必需文件 ----------
for _f in bin/lx.sh bin/lib.sh webroot/index.html data/detector-apps.ini data/cores.ini; do
  [ -f "$MODPATH/$_f" ] || abort "! 模块文件缺失：$_f（zip 可能损坏，请重新下载）"
done
for _f in zygisk_next.zip hma_oss.zip lsposed.zip ohmykeymint.zip; do
  [ -f "$MODPATH/zips/$_f" ] || abort "! 内置组件包缺失：zips/$_f"
done
ui_print "- 模块文件完整"

# ---------- 校验内置组件包 ----------
if command -v sha256sum >/dev/null 2>&1; then
  ui_print "- 校验内置组件包"
  _bad=0
  while IFS='|' read -r _id _name _ver _code _zip _size _sha; do
    case "$_id" in ''|\#*) continue ;; esac
    _real=$(sha256sum "$MODPATH/zips/$_zip" 2>/dev/null | cut -d' ' -f1)
    if [ "$_real" != "$_sha" ]; then
      ui_print "! 组件包校验失败：$_zip"
      _bad=$((_bad + 1))
    fi
  done < "$MODPATH/data/cores.ini"
  [ "$_bad" = 0 ] || abort "! $_bad 个内置组件包校验失败，已中止安装"
  ui_print "- 组件包校验通过"
else
  ui_print "- 跳过组件包校验（缺少 sha256sum）"
fi

# ---------- 权限 ----------
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm_recursive "$MODPATH/bin" 0 0 0755 0755
set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644
set_perm_recursive "$MODPATH/data" 0 0 0755 0644
set_perm_recursive "$MODPATH/zips" 0 0 0755 0644
chmod 0755 "$MODPATH/bin/lx.sh" "$MODPATH/bin/lib.sh" 2>/dev/null || true
chmod 0755 "$MODPATH/service.sh" "$MODPATH/action.sh" "$MODPATH/uninstall.sh" 2>/dev/null || true

# ---------- 初始化状态目录 ----------
ui_print "- 初始化状态目录"
LX_ADB=${LX_ADB:-/data/adb}
LX_STATE=${LX_STATE:-$LX_ADB/oneclickhide}
mkdir -p "$LX_STATE/log" "$LX_STATE/tmp" "$LX_STATE/backups" "$LX_STATE/jobs" "$LX_STATE/lock" 2>/dev/null || true
chmod 700 "$LX_STATE" 2>/dev/null || true
if [ -x "$MODPATH/bin/lx.sh" ]; then
  LX_MODDIR="$MODPATH" LX_STATE="$LX_STATE" sh "$MODPATH/bin/lx.sh" init >> "$LX_STATE/log/install.log" 2>&1 || true
fi
[ -f "$LX_STATE/log/install.log" ] || : > "$LX_STATE/log/install.log"
printf '[%s] 模块安装到 %s，版本 %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$MODPATH" "$(grep_prop version "$MODPATH/module.prop")" >> "$LX_STATE/log/install.log" 2>/dev/null || true

# 说明：刻意不请求「热刷入」。模块包含开机脚本与 WebUI，
# 统一要求「刷完重启一次」，避免不同管理器的热刷入差异导致
# WebUI 打不开 / 组件状态错乱。

ui_print " "
ui_print "- 安装完成！"
ui_print "- 打开模块 WebUI 即可一键补装组件"
ui_print "- 补装完成后需要重启设备使组件生效"
ui_print " "
