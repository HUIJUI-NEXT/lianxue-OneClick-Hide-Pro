#!/bin/sh
# 一键隐藏 Pro v2.1 fix 全量版 — 契约测试入口（SPEC §9）
#
# 用法：
#   tests/run.sh               # 跑全部用例；有 FAIL 则退出码非 0
#   tests/run.sh env           # 只跑名字含 "env" 的用例
#   tests/run.sh --pre         # 核心未就绪时的基线模式（缺 lx.sh 记 SKIP，不判阻塞）
#   tests/run.sh --list        # 列出所有用例名
#
# 设计：
#   - 每个用例在独立子 shell + 独立沙箱目录（tests/tmp/cases/<name>）中执行；
#   - 全程 LX_* 环境变量重定向 + PATH 前置 tests/fakebin，不触碰真机路径；
#   - 用例函数返回 0=PASS，77=SKIP，其它=FAIL（断言函数内部 exit 1）。

set -u

TEST_ROOT=$(cd -- "$(dirname -- "$0")" && pwd)
export TEST_ROOT
LXPRO=$(cd -- "$TEST_ROOT/.." && pwd)
export LXPRO
export LX_SH="${LX_SH:-$LXPRO/module/bin/lx.sh}"
export ORIG_PATH="${ORIG_PATH:-$PATH}"
export REAL_TIMEOUT="${REAL_TIMEOUT:-/usr/bin/timeout}"

MODE=normal
FILTER=
for arg in "$@"; do
    case "$arg" in
        --pre) MODE=pre ;;
        --list) MODE=list ;;
        --help|-h)
            sed -n '2,16p' "$0"
            exit 0
            ;;
        -*)
            printf '未知参数：%s\n' "$arg" >&2
            exit 2
            ;;
        *) FILTER=$arg ;;
    esac
done

. "$TEST_ROOT/lib/common.sh"

export REGISTRY="$TEST_ROOT/tmp/.registry"
mkdir -p "$TEST_ROOT/tmp"
rm -rf "$TEST_ROOT/tmp/cases"
: > "$REGISTRY"

# ---------- 预检 ----------
PREFLIGHT_FAIL=0
for _tool in getprop ksud magisk apd pm settings am svc reboot pgrep timeout dumpsys monkey id lspctl; do
    if [ ! -x "$TEST_ROOT/fakebin/$_tool" ]; then
        printf '预检失败：缺少可执行的 tests/fakebin/%s\n' "$_tool" >&2
        PREFLIGHT_FAIL=1
    fi
done
[ "$PREFLIGHT_FAIL" -eq 0 ] || exit 2

# ---------- 注册用例 ----------
CASES_DIR="$TEST_ROOT/cases"
export CASE_FILE=""
for _f in "$CASES_DIR"/*.sh; do
    [ -f "$_f" ] || continue
    CASE_FILE=$_f
    # shellcheck disable=SC1090
    . "$_f"
done

if [ "$MODE" = list ]; then
    while IFS='|' read -r _file _fn _name; do
        printf '%s\n' "$_name"
    done < "$REGISTRY"
    exit 0
fi

TOTAL=$(awk 'END { print NR }' "$REGISTRY")
if [ "$TOTAL" -eq 0 ]; then
    printf '没有注册任何用例（tests/cases/*.sh）\n' >&2
    exit 2
fi

# ---------- 执行 ----------
PASS=0
FAIL=0
SKIP=0
MATCHED=0
RESULT_FILE="$TEST_ROOT/tmp/results.tsv"
: > "$RESULT_FILE"
FAILED_SUMMARY=

while IFS='|' read -r _file _fn _name; do
    case "$_name" in
        *"$FILTER"*) ;;
        *) continue ;;
    esac
    MATCHED=$((MATCHED + 1))
    _start=$(date +%s)
    _out="$TEST_ROOT/tmp/.case-out"
    (
        export REGISTRY=/dev/null
        CASE_FILE=
        for _cf in "$CASES_DIR"/*.sh; do
            [ -f "$_cf" ] || continue
            export CASE_FILE="$_cf"
            # shellcheck disable=SC1090
            . "$_cf"
        done
        setup_base_env "$_name"
        "$_fn"
    ) > "$_out" 2>&1
    _rc=$?
    _dur=$(( $(date +%s) - _start ))

    if [ "$_rc" -eq 0 ]; then
        PASS=$((PASS + 1))
        printf 'PASS  %s (%ss)\n' "$_name" "$_dur"
        printf 'PASS\t%s\t%s\n' "$_name" "$_dur" >> "$RESULT_FILE"
    elif [ "$_rc" -eq 77 ]; then
        SKIP=$((SKIP + 1))
        printf 'SKIP  %s\n' "$_name"
        grep -E 'SKIP' "$_out" 2>/dev/null | sed 's/^/      /' || true
        printf 'SKIP\t%s\t%s\n' "$_name" "$_dur" >> "$RESULT_FILE"
    else
        FAIL=$((FAIL + 1))
        printf 'FAIL  %s (%ss)\n' "$_name" "$_dur"
        sed 's/^/      /' "$_out"
        printf 'FAIL\t%s\t%s\n' "$_name" "$_dur" >> "$RESULT_FILE"
        FAILED_SUMMARY="$FAILED_SUMMARY
  - $_name"
    fi
done < "$REGISTRY"

if [ "$MATCHED" -eq 0 ]; then
    printf '没有匹配 "%s" 的用例\n' "$FILTER" >&2
    exit 2
fi

# ---------- 汇总 ----------
printf '\n'
printf '==================================================\n'
printf '  一键隐藏 Pro v2.1 fix 全量版 · 契约测试汇总\n'
printf '  PASS=%s  FAIL=%s  SKIP=%s  (共 %s)\n' "$PASS" "$FAIL" "$SKIP" "$MATCHED"
printf '  核心脚本：%s\n' "$LX_SH"
if [ -f "$LX_SH" ]; then
    printf '  核心状态：已就绪\n'
else
    printf '  核心状态：缺失（Lead 实现中）\n'
fi
printf '==================================================\n'

if [ "$FAIL" -gt 0 ]; then
    printf '失败用例：%s\n' "$FAILED_SUMMARY"
    exit 1
fi

if [ "$MODE" != "pre" ] && [ ! -f "$LX_SH" ]; then
    printf '阻塞：核心脚本不存在，无法完成验收（基线模式请用 tests/run.sh --pre）\n' >&2
    exit 2
fi

if [ "$SKIP" -gt 0 ] && [ "$MODE" = "pre" ]; then
    printf '基线模式：%s 个用例因核心未就绪被跳过。\n' "$SKIP"
fi
exit 0
