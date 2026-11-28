#!/bin/sh
# 一键隐藏 Pro · 构建入口（兼容旧调用）
#
# 真正的构建器是 scripts/build_release.py（纯 Python 标准库，不依赖 zip/unzip）。
# 它会生成：
#   dist/一键隐藏Pro-v2.1-fix-全量包.zip
#   dist/一键隐藏Pro-v2.1-fix-源码.zip
#   dist/SHA256SUMS
#
# 用法：
#   python3 scripts/build_release.py
#   sh scripts/build.sh            # 等价包装
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
exec python3 "$ROOT/scripts/build_release.py" "$@"
