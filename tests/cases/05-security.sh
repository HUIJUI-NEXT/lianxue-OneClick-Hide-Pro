#!/bin/sh
# 05 — 路径白名单与上传安全（SPEC §5.5 / §7.9）
#      覆盖：允许前缀、.. 穿越、相对路径、软链逃逸、超大文件、非白名单、
#      含空格/中文路径、原子写与权限、非法 base64、import 校验。

_b64_of() { base64 < "$1" | tr -d '\n'; }

# ---------------------------------------------------------------------------
# 允许路径：读 / 写
# ---------------------------------------------------------------------------
register_test "05/b64-read-write-允许路径" tc_b64_allowed
tc_b64_allowed() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/tmp"
    printf '你好，一键隐藏\nline2\n' > "$LX_STATE/tmp/hello.txt"
    lx_ok "b64-read 状态目录" b64-read "$LX_STATE/tmp/hello.txt"
    _line=$(b64_data "$LXOUT")
    assert_is_b64 "b64-read data" "$_line"
    assert_b64_matches_file "b64-read" "$LX_STATE/tmp/hello.txt" "$_line"

    # b64-write：先放旧文件，验证备份 + 新内容 + 600 权限
    printf 'old-content\n' > "$LX_STATE/tmp/hello2.txt"
    _b64=$(_b64_of "$FIXTURES/config.ini")
    lx_ok "b64-write 状态目录" b64-write "$LX_STATE/tmp/hello2.txt" "$_b64"
    assert_file "b64-write 后文件存在" "$LX_STATE/tmp/hello2.txt"
    assert_eq "b64-write 内容" "$(sha256sum "$FIXTURES/config.ini" | awk '{print $1}')" \
        "$(sha256sum "$LX_STATE/tmp/hello2.txt" | awk '{print $1}')"
    assert_mode "b64-write 权限" 600 "$LX_STATE/tmp/hello2.txt"
    _bak=$(find "$LX_STATE/backups" -path '*_write*' -name 'hello2.txt.bak' -type f 2>/dev/null | head -n 1)
    [ -n "$_bak" ] || tb_fail "b64-write 应备份旧文件到 backups/<ts>_write/<name>.bak"
    assert_eq "备份内容应为旧文件" "old-content" "$(cat "$_bak")"

    # HMA 运行目录白名单前缀
    fake_hma_runtime
    lx_ok "b64-read HMA 运行配置" b64-read "$HMA_RUNTIME_DIR/config.json"
    _line=$(b64_data "$LXOUT")
    assert_b64_matches_file "b64-read HMA config" "$HMA_RUNTIME_DIR/config.json" "$_line"
}

# ---------------------------------------------------------------------------
# /sdcard 白名单必须跟随 LX_SDCARD 重定向（测试环境契约 SPEC §9）
# ---------------------------------------------------------------------------
register_test "05/b64-写LX_SDCARD重定向路径" tc_b64_sdcard
tc_b64_sdcard() {
    require_lx
    simulate_root kernelsu
    _b64=$(printf 'sdcard-payload\n' | base64 | tr -d '\n')
    lx_ok "b64-write LX_SDCARD" b64-write "$LX_SDCARD/Download/out.txt" "$_b64"
    assert_file "LX_SDCARD 写入" "$LX_SDCARD/Download/out.txt"
    lx_ok "b64-read LX_SDCARD" b64-read "$LX_SDCARD/Download/out.txt"
    assert_eq "LX_SDCARD 读回内容" "$_b64" "$(b64_data "$LXOUT")"
}

# ---------------------------------------------------------------------------
# 路径穿越 / 相对路径 / 非白名单
# ---------------------------------------------------------------------------
register_test "05/b64-路径穿越与相对路径拒绝" tc_b64_traversal
tc_b64_traversal() {
    require_lx
    simulate_root kernelsu
    lx_fail "b64-read ../ 穿越" b64-read "$LX_STATE/../../etc/passwd"
    lx_fail "b64-read 相对路径" b64-read config.ini
    lx_fail "b64-read 非白名单 /etc/passwd" b64-read /etc/passwd
    lx_fail "b64-write ../ 穿越" b64-write "$LX_STATE/../../tmp/evil.txt" "$(_b64_of "$FIXTURES/config.ini")"
    lx_fail "b64-write 相对路径" b64-write evil.txt "$(_b64_of "$FIXTURES/config.ini")"
    lx_fail "b64-write 非白名单" b64-write /tmp/lx-should-not-exist.txt "$(_b64_of "$FIXTURES/config.ini")"
    assert_no_file "穿越写不得落盘" "$LX_STATE/../../tmp/evil.txt"
    # 目录路径：不得返回文件内容（允许 exists=0 或 ERR）
    lx_capture b64-read "$LX_STATE"
    if [ "$LXRC" -eq 0 ]; then
        assert_eq "读取目录不应有 data" "" "$(b64_data "$LXOUT")"
    fi
}

# ---------------------------------------------------------------------------
# 软链逃逸：白名单目录里的 symlink 指到 /etc/passwd，必须 realpath 拒绝
# ---------------------------------------------------------------------------
register_test "05/b64-软链逃逸拒绝" tc_b64_symlink_escape
tc_b64_symlink_escape() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/tmp"
    _passwd_sha=$(sha256sum /etc/passwd | awk '{print $1}')
    # 1) 文件软链指向白名单外
    ln -sf /etc/passwd "$LX_STATE/tmp/evil-link"
    lx_fail "b64-read 文件软链逃逸" b64-read "$LX_STATE/tmp/evil-link"
    lx_fail "b64-write 文件软链逃逸" b64-write "$LX_STATE/tmp/evil-link" "$(_b64_of "$FIXTURES/config.ini")"
    assert_eq "/etc/passwd 不得被改写" "$_passwd_sha" "$(sha256sum /etc/passwd | awk '{print $1}')"
    # 2) 目录软链指向白名单外：必须在 realpath 后重新校验
    mkdir -p "$WORK/outside"
    ln -sfn "$WORK/outside" "$LX_STATE/tmp/linkdir"
    lx_fail "b64-write 目录软链逃逸" b64-write "$LX_STATE/tmp/linkdir/escaped.txt" "$(_b64_of "$FIXTURES/config.ini")"
    assert_no_file "目录软链不得写出白名单" "$WORK/outside/escaped.txt"
}

# ---------------------------------------------------------------------------
# 文件大小限制：>1MB 拒绝
# ---------------------------------------------------------------------------
register_test "05/b64-read-超大文件拒绝" tc_b64_too_large
tc_b64_too_large() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/tmp"
    dd if=/dev/zero of="$LX_STATE/tmp/big.bin" bs=1024 count=1100 2>/dev/null
    assert_size "测试文件已 >1MB" 1126400 "$LX_STATE/tmp/big.bin"
    lx_fail "b64-read 1.1MB" b64-read "$LX_STATE/tmp/big.bin"
}

# ---------------------------------------------------------------------------
# 非法 base64 / 原子写不残留临时文件 / keybox 私钥拒绝回显
# ---------------------------------------------------------------------------
register_test "05/b64-write-非法base64拒绝" tc_b64_invalid_payload
tc_b64_invalid_payload() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/tmp"
    lx_fail "b64-write 非法 payload" b64-write "$LX_STATE/tmp/bad.bin" '!!!not-base64!!!'
    assert_no_file "非法 payload 不得落盘" "$LX_STATE/tmp/bad.bin"
    _b64=$(_b64_of "$FIXTURES/config.ini")
    lx_ok "b64-write 正常写入（检查原子性）" b64-write "$LX_STATE/tmp/atomic.txt" "$_b64"
    _leftover=$(find "$LX_STATE/tmp" -maxdepth 1 -name 'atomic.txt.tmp*' 2>/dev/null | head -n 1)
    [ -z "$_leftover" ] || tb_fail "b64-write 后残留临时文件：$_leftover"
}

register_test "05/b64-read-keybox拒绝回显" tc_b64_keybox_refusal
tc_b64_keybox_refusal() {
    require_lx
    simulate_root kernelsu
    fake_omk_installed
    fake_keybox_installed good.xml
    lx_fail "b64-read keybox 应拒绝（私钥不回显）" b64-read "$LX_OMK_DIR/keybox.xml"
    assert_not_contains "不得回显私钥" "PRIVATE KEY" "$LXOUT"
}

# ---------------------------------------------------------------------------
# 含空格/中文路径全链路
# ---------------------------------------------------------------------------
register_test "05/路径含空格中文" tc_paths_unicode_space
tc_paths_unicode_space() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/tmp/子目录 带空格"
    _file="$LX_STATE/tmp/子目录 带空格/配置文件 一.txt"
    printf 'unified 中文 content\n' > "$_file"
    lx_ok "b64-read 中文空格路径" b64-read "$_file"
    _line=$(b64_data "$LXOUT")
    assert_b64_matches_file "中文空格路径读取" "$_file" "$_line"
}

register_test "05/路径含空格中文-写入" tc_paths_unicode_write
tc_paths_unicode_write() {
    require_lx
    simulate_root kernelsu
    mkdir -p "$LX_STATE/tmp/子目录 带空格"
    _dest="$LX_STATE/tmp/子目录 带空格/新 文件.txt"
    _b64=$(printf 'hello 中文\n' | base64 | tr -d '\n')
    lx_ok "b64-write 中文空格路径" b64-write "$_dest" "$_b64"
    assert_file "中文空格路径写入" "$_dest"
    assert_eq "中文空格路径内容" "hello 中文" "$(cat "$_dest")"
}

# ---------------------------------------------------------------------------
# import：非白名单 / 非法 JSON 拒绝
# ---------------------------------------------------------------------------
register_test "05/import-校验失败拒绝" tc_import_validation
tc_import_validation() {
    require_lx
    simulate_root kernelsu
    lx_fail "import 非白名单路径" import /etc/passwd
    mkdir -p "$LX_STATE/tmp"
    printf 'not-json-at-all\n' > "$LX_STATE/tmp/bad-config.json"
    lx_fail "import 非法 JSON" import "$LX_STATE/tmp/bad-config.json"
}
