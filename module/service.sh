#!/system/bin/sh
# 一键隐藏 Pro v2.1 fix 全量版 - 开机脚本
# 只负责拉起 lx.sh boot（内部处理 autoApply 开关），绝不阻塞开机。
# shellcheck disable=SC2034,SC3043

MODDIR=${0%/*}
LX_ADB=${LX_ADB:-/data/adb}
STATE=${LX_STATE:-$LX_ADB/oneclickhide}

mkdir -p "$STATE/log" 2>/dev/null || true
chmod 700 "$STATE" 2>/dev/null || true

if [ ! -f "$MODDIR/bin/lx.sh" ]; then
  echo "[$(date '+%Y-%m-%d %H:%M:%S')] lx.sh 缺失，跳过开机任务" >> "$STATE/log/boot.log" 2>/dev/null
  exit 0
fi

# 后台执行，避免拖慢开机；boot.log 记录执行体日志
nohup sh "$MODDIR/bin/lx.sh" boot >> "$STATE/log/boot.log" 2>&1 &
exit 0
