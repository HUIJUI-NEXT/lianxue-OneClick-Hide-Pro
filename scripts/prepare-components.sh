#!/bin/bash
# 一键隐藏 Pro · 第三方组件准备检查
#
# 由于版权、体积与许可原因，本仓库不包含 4 个第三方组件的二进制 zip。
# 从 Releases 下载完整刷入包的用户不需要本脚本；
# 想从源码构建的用户，需要把下面 4 个 zip 放进 module/zips/，并自备 keybox。
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ZIPS="$ROOT/module/zips"

say() { printf '%s\n' "$*"; }
hr() { printf '%s\n' '------------------------------------------------------------'; }

say "一键隐藏 Pro · 组件准备检查"
hr

missing=0
check() {
  local file="$1" desc="$2"
  if [ -f "$ZIPS/$file" ]; then
    printf '  [OK]   %-24s %s\n' "$file" "$desc"
  else
    printf '  [MISS] %-24s %s\n' "$file" "$desc"
    missing=$((missing + 1))
  fi
}

check "zygisk_next.zip"    "Zygisk Next（官方 v1.5.3，LSPosed/ZygiskNext）"
check "hma_oss.zip"        "HMA-OSS Zygisk + UID（frknkrc44/HMA-OSS 构建，或本组织发布的定制包）"
check "lsposed.zip"        "LSPosed（官方 zygisk release；注意本模块内置为较新构建）"
check "ohmykeymint.zip"    "OhMyKeymint（qianxiao88/OhMyKeymint-R1 或本组织发布的定制包）"

say ""
if [ -f "$ROOT/module/data/keybox-default.xml" ]; then
  say "  [OK]   module/data/keybox-default.xml（内置 keybox，仅你自己可见）"
else
  say "  [可选] module/data/keybox-default.xml（没有也能构建，只是 WebUI 的内置 keybox 按钮不可用）"
fi

hr
if [ "$missing" -gt 0 ]; then
  say "还缺 $missing 个组件包，把它们放到："
  say "    $ZIPS/"
  say ""
  say "获取渠道（请从对应官方发布页下载，遵守其许可证）："
  say "  Zygisk Next : https://github.com/LSPosed/ZygiskNext/releases"
  say "  LSPosed     : https://github.com/LSPosed/LSPosed/releases"
  say "  HMA-OSS     : https://github.com/frknkrc44/HMA-OSS/releases"
  say "  OhMyKeymint : https://github.com/qianxiao88/OhMyKeymint-R1"
  say ""
  say "提示：本模块内置的 HMA-OSS（UID3.1）与 LSPosed v2.2.1、OhMyKeymint R1 是特定构建，"
  say "     官方 Releases 里的包可能版本不同；使用其他版本时请先小范围验证。"
  say ""
  say "最省事的方式：直接使用 Releases 里已打包好的完整刷入包。"
  exit 1
fi

say "组件齐全，可以构建：bash scripts/build.sh"
exit 0
