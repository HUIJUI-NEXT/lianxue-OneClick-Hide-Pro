#!/bin/sh
# 12 — WebUI 静态审查 + jsdom 冒烟（SPEC §8；ui-dev 产物）
#      无外部资源、node --check、无 eval、转义策略、必备特性；jsdom 演示模式冒烟。
#      jsdom 装在仓外（/tmp/lx-qa-node），未安装时 SKIP 并提示安装命令。

_webroot() { printf '%s/module/webroot' "$LXPRO"; }

# ---------------------------------------------------------------------------
# 静态：文件与外部资源
# ---------------------------------------------------------------------------
register_test "12/webui-无外部资源" tc_webui_no_external
tc_webui_no_external() {
    _root=$(_webroot)
    [ -f "$_root/index.html" ] || skip "module/webroot/index.html 尚未实现"
    assert_file "app.js" "$_root/app.js"
    # 允许 SVG 命名空间（非网络请求）/ XML 命名空间
    _ext=$(grep -RInE 'https?://' "$_root" 2>/dev/null \
        | grep -vE 'w3\.org|xmlns' || true)
    if [ -n "$_ext" ]; then
        printf '%s\n' "$_ext" | head -n 40
        tb_fail "WebUI 引用了外部资源（见上，必须全离线）"
    fi
    # 不应有 <link rel=stylesheet href=http...> / <script src=http...>
    _remote=$(grep -RInE '<(script|link)[^>]+(src|href)="https?:' "$_root" 2>/dev/null || true)
    [ -z "$_remote" ] || tb_fail "存在远程 script/link：$_remote"
}

# ---------------------------------------------------------------------------
# 静态：JS 语法与危险 API
# ---------------------------------------------------------------------------
register_test "12/webui-JS语法与危险API" tc_webui_js_static
tc_webui_js_static() {
    _root=$(_webroot)
    [ -f "$_root/app.js" ] || skip "module/webroot/app.js 尚未实现"
    node --check "$_root/app.js" 2> "$WORK/nodecheck.err" \
        || tb_fail "node --check app.js 失败：$(cat "$WORK/nodecheck.err")"
    _eval=$(grep -RInE '\beval[[:space:]]*\(|new[[:space:]]+Function[[:space:]]*\(' "$_root" 2>/dev/null || true)
    [ -z "$_eval" ] || tb_fail "WebUI 不得使用 eval/new Function：$_eval"
    # 必须有转义手段（textContent / createTextNode / 自定义 escape）
    if ! grep -REq 'textContent|createTextNode|escapeHtml|escapeHTML|esc\(' "$_root"/app.js; then
        tb_fail "app.js 未发现任何转义手段（textContent/createTextNode/escapeHtml）"
    fi
    # innerHTML 仅作人工审查提示：输出出现位置供 REVIEW
    _ih=$(grep -RInE 'innerHTML' "$_root"/app.js | wc -l | tr -d ' ')
    printf '    innerHTML 出现 %s 处（需人工确认拼接内容均已转义/为常量模板）\n' "$_ih"
}

# ---------------------------------------------------------------------------
# 静态：SPEC §8 必备特性
# ---------------------------------------------------------------------------
register_test "12/webui-必备特性" tc_webui_features
tc_webui_features() {
    _root=$(_webroot)
    [ -f "$_root/index.html" ] || skip "module/webroot/index.html 尚未实现"
    _html=$(cat "$_root/index.html")
    assert_contains "viewport meta" 'name="viewport"' "$_html"
    assert_contains "闭合 </html>" "</html>" "$_html"
    assert_contains "展示 一键隐藏 Pro" "一键隐藏" "$_html"
    _all=$(cat "$_root/index.html" "$_root/app.js" "$_root/style.css" 2>/dev/null)
    for _kw in demo prefers-reduced-motion safe-area-inset localStorage; do
        assert_contains "WebUI 应实现 $_kw" "$_kw" "$_all"
    done
    # 320px 兼容的媒体查询（接受任意 <=480px 的 max-width）
    _mq=$(printf '%s' "$_all" | grep -Eo 'max-width:[[:space:]]*[0-9]+px' | grep -Eo '[0-9]+' | sort -n | head -n 1)
    [ -n "$_mq" ] || tb_fail "未发现窄屏 max-width 媒体查询"
    [ "$_mq" -le 480 ] || tb_fail "最窄媒体查询为 ${_mq}px，未覆盖 320px 窄屏"
    # 5 个页面名必须出现
    _body_text="$_html$_all"
    for _p in 总览 组件 隐藏 工具 关于; do
        assert_contains "缺少页面：$_p" "$_p" "$_body_text"
    done
    # 演示模式开关
    printf '%s' "$_all" | grep -Eq 'demo=1|demoMode|isDemo' \
        || tb_fail "未发现演示模式（?demo=1）逻辑"
}

# ---------------------------------------------------------------------------
# jsdom 冒烟：演示模式无 JS 报错、页面可切换
# ---------------------------------------------------------------------------
register_test "12/webui-jsdom演示模式冒烟" tc_webui_jsdom
tc_webui_jsdom() {
    _root=$(_webroot)
    [ -f "$_root/app.js" ] || skip "module/webroot 尚未实现"
    [ -f "$TEST_ROOT/ui-smoke.mjs" ] || skip "tests/ui-smoke.mjs 未就绪"

    _jsdom_dir=${JSDOM_DIR:-/tmp/lx-qa-node/node_modules/jsdom}
    if [ ! -d "$_jsdom_dir" ]; then
        skip "jsdom 未安装；执行：npm install --prefix /tmp/lx-qa-node jsdom（或设 JSDOM_DIR）"
    fi
    JSDOM_PATH="$_jsdom_dir" node "$TEST_ROOT/ui-smoke.mjs" "$_root" > "$WORK/ui-smoke.out" 2>&1
    _rc=$?
    cat "$WORK/ui-smoke.out"
    [ "$_rc" -eq 0 ] || tb_fail "jsdom 冒烟失败（见上）"
}

# ---------------------------------------------------------------------------
# 移动端 320px 布局人工审查清单（自动部分：没有固定 px 宽度导致溢出）
# ---------------------------------------------------------------------------
register_test "12/webui-移动端布局粗检" tc_webui_layout
tc_webui_layout() {
    _root=$(_webroot)
    [ -f "$_root/style.css" ] || skip "module/webroot/style.css 尚未实现"
    _css=$(cat "$_root/style.css")
    # 固定宽度告警：只对「非 position:absolute 的块」告警；
    # 绝对定位装饰层（如被 overflow:hidden 容器裁剪的光斑）不算布局溢出。
    _fixed=$(awk '
        { if (block == "") selector = $0; block = block $0 "\n" }
        /}/ {
            decorative = (selector ~ /glow|bg-layer|decor|backdrop/)
            if (block ~ /(^|[^-])width:[[:space:]]*(4[0-9][0-9]|[5-9][0-9][0-9]|[0-9]{4,})px/ \
                && block !~ /position:[[:space:]]*absolute/ && !decorative) {
                printf "%s", block
            }
            block = ""
        }
    ' "$_root/style.css")
    if [ -n "$_fixed" ]; then
        printf '    固定宽度告警（可能造成 320px 横向溢出）：\n%s\n' "$_fixed"
        tb_fail "存在非装饰层的大固定宽度，320px 屏幕可能横向溢出"
    fi
    assert_contains "内容区允许滚动 overflow" "overflow" "$_css"
    printf '%s' "$_css" | grep -Eq 'overflow-x:[[:space:]]*hidden|overflow:[[:space:]]*hidden' \
        || tb_fail "缺少 overflow-x:hidden 之类的横向溢出防护"
}
