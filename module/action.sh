#!/system/bin/sh
# 一键隐藏 Pro v2.1 fix 全量版 - 模块操作按钮（KernelSU 模块页的「执行」按钮）
# 只输出状态摘要，不修改任何东西；完整操作请打开 WebUI。
# shellcheck disable=SC3043

MODDIR=${0%/*}
export LX_MODDIR="$MODDIR"

echo "===== 一键隐藏 Pro v2.1 fix 全量版 ====="
if [ -x "$MODDIR/bin/lx.sh" ]; then
  sh "$MODDIR/bin/lx.sh" env 2>/dev/null
  echo
  sh "$MODDIR/bin/lx.sh" cores 2>/dev/null
  echo
  echo "提示：打开模块 WebUI 可一键补装组件、应用隐藏配置、替换 keybox、查看日志。"
else
  echo "! lx.sh 缺失，模块文件可能不完整，请重新安装模块。"
fi
