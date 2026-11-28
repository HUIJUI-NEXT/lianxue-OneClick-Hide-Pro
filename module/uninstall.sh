#!/system/bin/sh
# 一键隐藏 Pro v2.1 fix 全量版 - 卸载脚本
# 只清理本模块自己的状态目录；不碰组件模块、HMA/OMK 配置和用户数据。
# shellcheck disable=SC3043

LX_ADB=${LX_ADB:-/data/adb}
STATE=${LX_STATE:-$LX_ADB/oneclickhide}
case "$STATE" in
  /data/adb/oneclickhide) ;;
  *) exit 0 ;;
esac

# 保留最近的备份到临时目录，方便用户卸载后自行找回（不自动恢复任何东西）
if [ -d "$STATE/backups" ]; then
  mkdir -p /data/local/tmp/oneclickhide-backup 2>/dev/null || true
  cp -a "$STATE/backups/." /data/local/tmp/oneclickhide-backup/ 2>/dev/null || true
fi

echo "一键隐藏 Pro：正在清理模块状态目录 $STATE"
echo "组件模块（Zygisk Next / HMA-OSS / LSPosed / OhMyKeymint）不会被删除"
rm -rf "$STATE" 2>/dev/null || true
echo "一键隐藏 Pro：已卸载（备份已保留在 /data/local/tmp/oneclickhide-backup）"

# 说明：Zygisk Next / HMA-OSS / LSPosed / OhMyKeymint 是独立模块，卸载本模块不会删除它们。
# 如需彻底清理，请在管理器里分别卸载这些组件；HMA/OMK 的配置路径见使用说明。
exit 0
