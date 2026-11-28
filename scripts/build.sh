#!/bin/bash
# 一键隐藏 Pro · 构建脚本
#
# 用法：
#   bash scripts/prepare-components.sh        # 先检查 4 个第三方组件 zip 是否齐全
#   bash scripts/build.sh                     # 公开构建：不包含 keybox（可安全发布）
#   bash scripts/build.sh --with-keybox       # 个人构建：把 data/keybox-default.xml 打进包里
#
# 产物：
#   dist/一键隐藏Pro-v2.1-fix.zip
#   dist/SHA256SUMS
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MOD="$ROOT/module"
DIST="$ROOT/dist"
OUT="$DIST/一键隐藏Pro-v2.1-fix.zip"
CORE_MAP="zygisksu:zygisk_next.zip hma_oss_zygisk:hma_oss.zip zygisk_lsposed:lsposed.zip oh_my_keymint:ohmykeymint.zip"
WITH_KEYBOX=0
for arg in "$@"; do
  case "$arg" in
    --with-keybox) WITH_KEYBOX=1 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "未知参数：$arg（支持 --with-keybox）" >&2; exit 2 ;;
  esac
done

read_zip_file() {
  # 兼容 zstd/xz 压缩的 zip（Info-ZIP unzip 不支持）
  local z="$1" e="$2" out=""
  out="$(unzip -p "$z" "$e" 2>/dev/null | tr -d '\r')" || true
  if [ -z "$out" ] && command -v 7z >/dev/null 2>&1; then
    out="$(7z e -so "$z" "$e" 2>/dev/null | tr -d '\r')" || true
  fi
  if [ -z "$out" ] && command -v bsdtar >/dev/null 2>&1; then
    out="$(bsdtar -xOf "$z" "$e" 2>/dev/null | tr -d '\r')" || true
  fi
  printf '%s' "$out"
}

gen_cores() {
  local tmp
  tmp="$(mktemp)"
  echo '# 一键隐藏 Pro 内置组件清单（构建时生成，请勿手改）' > "$tmp"
  echo '# id|name|version|versionCode|zip|size|sha256' >> "$tmp"
  local pair id zip prop zid name ver code size sha
  for pair in $CORE_MAP; do
    id="${pair%%:*}"
    zip="${pair##*:}"
    if [ ! -f "$MOD/zips/$zip" ]; then
      echo "!! 缺少组件包：module/zips/$zip" >&2
      echo "!! 先运行：bash scripts/prepare-components.sh" >&2
      exit 1
    fi
    prop="$(read_zip_file "$MOD/zips/$zip" module.prop)"
    zid="$(printf '%s\n' "$prop" | sed -n 's/^id=//p' | head -1)"
    name="$(printf '%s\n' "$prop" | sed -n 's/^name=//p' | head -1)"
    ver="$(printf '%s\n' "$prop" | sed -n 's/^version=//p' | head -1)"
    code="$(printf '%s\n' "$prop" | sed -n 's/^versionCode=//p' | head -1)"
    size="$(stat -c '%s' "$MOD/zips/$zip")"
    sha="$(sha256sum "$MOD/zips/$zip" | cut -d' ' -f1)"
    if [ "$zid" != "$id" ]; then
      echo "!! 组件 id 不匹配：期望 $id，压缩包内为 $zid（$zip）" >&2
      exit 1
    fi
    printf '%s|%s|%s|%s|%s|%s|%s\n' "$id" "$name" "$ver" "$code" "$zip" "$size" "$sha" >> "$tmp"
    printf '   %-18s %-26s -> %s\n' "$id" "$ver" "$zip"
  done
  mv -f "$tmp" "$MOD/data/cores.ini"
  echo "已生成 module/data/cores.ini"
}

build_zip() {
  [ -f "$MOD/webroot/index.html" ] || { echo "!! 缺少 module/webroot/index.html" >&2; exit 1; }
  [ -f "$MOD/bin/lx.sh" ] || { echo "!! 缺少 module/bin/lx.sh" >&2; exit 1; }
  mkdir -p "$DIST"
  rm -f "$OUT"
  if [ "$WITH_KEYBOX" = "1" ] && [ -f "$MOD/data/keybox-default.xml" ]; then
    echo "   !! --with-keybox：把 module/data/keybox-default.xml 打进包里（仅限个人使用，切勿公开发布）"
    ( cd "$MOD" && zip -r9 -q "$OUT" . )
  elif [ -f "$MOD/data/keybox-default.xml" ]; then
    echo "   -- 默认构建：不包含 keybox（可安全发布）；个人需要内置 keybox 请加 --with-keybox"
    ( cd "$MOD" && zip -r9 -q "$OUT" . -x "data/keybox-default.xml" )
  else
    echo "   -- 未提供 module/data/keybox-default.xml，包内无内置 keybox"
    ( cd "$MOD" && zip -r9 -q "$OUT" . )
  fi
  echo "已生成 $OUT"
  ls -la "$OUT"
  echo "--- 结构检查 ---"
  local f
  for f in module.prop customize.sh service.sh action.sh uninstall.sh META-INF/com/google/android/update-binary \
           META-INF/com/google/android/updater-script bin/lx.sh bin/lib.sh data/cores.ini data/detector-apps.ini \
           webroot/index.html webroot/style.css webroot/app.js \
           zips/zygisk_next.zip zips/hma_oss.zip zips/lsposed.zip zips/ohmykeymint.zip; do
    unzip -l "$OUT" "$f" >/dev/null 2>&1 || { echo "!! zip 内缺少：$f" >&2; exit 1; }
  done
  echo "结构检查通过"
  unzip -t -q "$OUT" >/dev/null && echo "unzip -t 通过"
  ( cd "$DIST" && sha256sum "$(basename "$OUT")" ) | tee "$DIST/SHA256SUMS"
}

gen_cores
build_zip

# 在手机上构建时顺手复制到下载目录
if [ -d /sdcard/Download ]; then
  DEST=/sdcard/Download/DSH-Go
  mkdir -p "$DEST" 2>/dev/null || true
  cp -f "$OUT" "$DIST/SHA256SUMS" "$DEST/" 2>/dev/null || true
  echo "已复制到 $DEST"
fi
