#!/bin/sh
# QA 调试工具：在与用例相同的 fake 沙箱里执行 lx.sh 命令并打印结果。
# 用法：tests/tools/dump.sh [root实现: kernelsu|magisk|apatch|none] <lx.sh 命令...>
# 可选环境变量 DEBUG_SEED=/path/to/seed.sh：在 init 之后、执行命令前 source 它做数据准备。
set -u
TEST_ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
LXPRO=$(cd -- "$TEST_ROOT/.." && pwd)
export TEST_ROOT LXPRO
export LX_SH="${LX_SH:-$LXPRO/module/bin/lx.sh}"
export ORIG_PATH="${ORIG_PATH:-$PATH}"
export REAL_TIMEOUT="${REAL_TIMEOUT:-/usr/bin/timeout}"
. "$TEST_ROOT/lib/common.sh"

IMPL=${1:-kernelsu}
[ $# -gt 0 ] && shift
setup_base_env "debug-$$"
simulate_root "$IMPL"
if [ -n "${DEBUG_SEED:-}" ] && [ -f "$DEBUG_SEED" ]; then
    # shellcheck disable=SC1090
    . "$DEBUG_SEED"
fi
printf '%s\n' "----- WORK=$WORK"
printf '%s\n' "----- 命令: lx.sh $*"
lx_capture "$@"
printf '%s\n' "$LXOUT"
printf '%s\n' "----- exit=$LXRC"
[ -s "$WORK/.lx.err" ] && { printf '%s\n' '----- stderr:'; cat "$WORK/.lx.err"; }
[ -s "$FAKE_LOG" ] && { printf '%s\n' '----- fakebin 调用:'; cat "$FAKE_LOG"; }
