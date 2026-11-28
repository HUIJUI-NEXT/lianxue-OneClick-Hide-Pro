#!/bin/sh
# 11 — 构建完整性 / 静态检查 / 打包验收（SPEC §9）
#      cores.ini 与四个组件 zip 逐字段一致；shellcheck；数据文件格式；
#      zips 完整性；最终 package zip 结构。

# 从 zip 读取 module.prop（Info-ZIP 不支持 XZ，回退 7z）
_zip_prop() {
    _z=$1
    _p=$(unzip -p "$_z" module.prop 2>/dev/null)
    if [ -z "$_p" ]; then
        _p=$(7z e -so "$_z" module.prop 2>/dev/null)
    fi
    printf '%s' "$_p"
}

_expected_cores="zygisksu hma_oss_zygisk zygisk_lsposed oh_my_keymint"

# ---------------------------------------------------------------------------
# module.prop 与模块脚本基本结构
# ---------------------------------------------------------------------------
register_test "11/module-prop-元数据" tc_module_prop
tc_module_prop() {
    _mp="$LXPRO/module/module.prop"
    assert_file "module.prop" "$_mp"
    _content=$(cat "$_mp")
    assert_contains "id" "id=oneclick_hide" "$_content"
    assert_contains "name" "name=一键隐藏 Pro" "$_content"
    assert_contains "version" "version=v2.1 fix" "$_content"
    assert_contains "versionCode" "versionCode=20100" "$_content"
    assert_contains "author" "author=" "$_content"
    assert_contains "description" "description=" "$_content"
}

register_test "11/脚本存在性与语法" tc_scripts_syntax
tc_scripts_syntax() {
    _found=0
    for _f in "$LXPRO/module/customize.sh" "$LXPRO/module/service.sh" \
        "$LXPRO/module/action.sh" "$LXPRO/module/uninstall.sh" \
        "$LXPRO/module/bin/lib.sh" "$LXPRO/module/bin/lx.sh"; do
        [ -f "$_f" ] || continue
        _found=1
        sh -n "$_f" 2> "$WORK/syntax.err" || tb_fail "sh -n 失败：$_f；$(cat "$WORK/syntax.err")"
    done
    [ "$_found" -eq 1 ] || skip "模块脚本尚未实现"
}

# ---------------------------------------------------------------------------
# 用 shellcheck -s sh 检查（Lead 脚本 + 测试脚本/桩程序）
# ---------------------------------------------------------------------------
register_test "11/shellcheck-全部脚本" tc_shellcheck
tc_shellcheck() {
    command -v shellcheck >/dev/null 2>&1 || skip "本机无 shellcheck"
    _files=
    for _f in "$LXPRO"/module/*.sh "$LXPRO"/module/bin/*.sh; do
        [ -f "$_f" ] && _files="$_files $_f"
    done
    for _f in "$TEST_ROOT"/fakebin/* "$TEST_ROOT"/lib/*.sh "$TEST_ROOT"/run.sh "$TEST_ROOT"/cases/*.sh; do
        [ -f "$_f" ] && _files="$_files $_f"
    done
    # 说明：非 .sh 后缀的桩程序也显式传给 shellcheck
    # shellcheck disable=SC2086
    _out=$(shellcheck -S warning -s sh $_files 2>&1)
    _rc=$?
    if [ "$_rc" -ne 0 ]; then
        printf '%s\n' "$_out" | head -n 120
        tb_fail "shellcheck 存在 warning/error（见上，最多 120 行）"
    fi
}

# ---------------------------------------------------------------------------
# cores.ini 与内置 zip 一致性（构建正确性）
# ---------------------------------------------------------------------------
register_test "11/cores.ini与zip一致" tc_cores_ini
tc_cores_ini() {
    require_bundle
    _ini="$LXPRO/module/data/cores.ini"
    assert_file "data/cores.ini（bundledVersion 数据源）" "$_ini"
    grep -Ev '^[[:space:]]*(#|$)' "$_ini" > "$WORK/cores.lines"
    _n=$(wc -l < "$WORK/cores.lines" | tr -d ' ')
    assert_eq "cores.ini 应有 4 行" 4 "$_n"
    _seen=
    while IFS='|' read -r _id _name _ver _code _zipfile _size _sha; do
        [ -n "$_id" ] || continue
        _seen="$_seen $_id"
        case " $_expected_cores " in
            *" $_id "*) ;;
            *) tb_fail "cores.ini 出现未知组件 id=$_id" ;;
        esac
        [ -n "$_name" ] || tb_fail "cores.ini(${_id}) name 为空"
        [ -n "$_ver" ] || tb_fail "cores.ini(${_id}) version 为空"
        [ -n "$_code" ] || tb_fail "cores.ini(${_id}) versionCode 为空"
        _zip=
        for _cand in "$LXPRO/module/$_zipfile" "$LXPRO/module/zips/$_zipfile" \
            "$LXPRO/module/zips/$(basename "$_zipfile")"; do
            [ -f "$_cand" ] && { _zip=$_cand; break; }
        done
        [ -n "$_zip" ] || tb_fail "cores.ini(${_id}) 指向的 zip 不存在：$_zipfile"
        _real_sha=$(sha256sum "$_zip" | awk '{print $1}')
        _real_size=$(stat -c '%s' "$_zip")
        assert_eq "cores.ini(${_id}) sha256" "$_real_sha" "$_sha"
        assert_eq "cores.ini(${_id}) size" "$_real_size" "$_size"
        _prop=$(_zip_prop "$_zip")
        _prop_ver=$(printf '%s\n' "$_prop" | sed -n 's/^version=//p' | head -n 1)
        _prop_code=$(printf '%s\n' "$_prop" | sed -n 's/^versionCode=//p' | head -n 1)
        _prop_id=$(printf '%s\n' "$_prop" | sed -n 's/^id=//p' | head -n 1)
        assert_eq "cores.ini 的 id 与 zip 内 module.prop 一致（$_zip）" "$_prop_id" "$_id"
        assert_eq "cores.ini(${_id}) version 与 zip 一致" "$_prop_ver" "$_ver"
        assert_eq "cores.ini(${_id}) versionCode 与 zip 一致" "$_prop_code" "$_code"
    done < "$WORK/cores.lines"
    for _id in $_expected_cores; do
        case " $_seen " in
            *" $_id "*) ;;
            *) tb_fail "cores.ini 缺少组件 $_id" ;;
        esac
    done
}

# ---------------------------------------------------------------------------
# detector-apps.ini 格式
# ---------------------------------------------------------------------------
register_test "11/detector-ini格式" tc_detector_ini
tc_detector_ini() {
    _f="$LXPRO/module/data/detector-apps.ini"
    assert_file "data/detector-apps.ini" "$_f"
    _lines=$(grep -Ev '^[[:space:]]*(#|$)' "$_f")
    _n=$(printf '%s\n' "$_lines" | awk 'NF' | wc -l | tr -d ' ')
    [ "$_n" -ge 6 ] || tb_fail "detector-apps.ini 至少应有 6 条内置检测包，实际 $_n"
    # 实现为 5 列（pkg|label|cat|source|type）；兼容 4 列旧格式
    _bad=$(printf '%s\n' "$_lines" | awk -F'|' '(NF!=4 && NF!=5) || $1=="" || $2=="" || $3=="" || $4==""')
    [ -z "$_bad" ] || tb_fail "detector-apps.ini 存在字段数不合法行：$_bad"
    _cat_bad=$(printf '%s\n' "$_lines" | awk -F'|' '$3!="应用列表" && $3!="环境检测" && $3!="Native" && $3!="完整性" && $3!="Root" && $3!="Root管理器" && $3!="Xposed" && $3!="其他" && $3!="综合检测" && $3!="系统"')
    [ -z "$_cat_bad" ] || tb_fail "detector-apps.ini 分类不在枚举内：$_cat_bad"
    _type_bad=$(printf '%s\n' "$_lines" | awk -F'|' 'NF==5 && $5!="" && $5!="detector" && $5!="manager" && $5!="system" && $5!="xposed"')
    [ -z "$_type_bad" ] || tb_fail "detector-apps.ini type 列不合法：$_type_bad"
    _dup=$(printf '%s\n' "$_lines" | cut -d'|' -f1 | sort | uniq -d)
    [ -z "$_dup" ] || tb_fail "detector-apps.ini 包名重复：$_dup"
}

# ---------------------------------------------------------------------------
# 内置 keybox 合法性
# ---------------------------------------------------------------------------
register_test "11/内置keybox" tc_builtin_keybox
tc_builtin_keybox() {
    require_builtin_keybox
    _f="$LXPRO/module/data/keybox-default.xml"
    assert_file "data/keybox-default.xml" "$_f"
    _size=$(stat -c '%s' "$_f")
    [ "$_size" -le 65536 ] || tb_fail "内置 keybox 超过 64KB：$_size"
    for _tag in AndroidAttestation Keybox PrivateKey Certificate; do
        assert_contains "内置 keybox 应含 <${_tag}" "<$_tag" "$(cat "$_f")"
    done
}

# ---------------------------------------------------------------------------
# 四个内置组件 zip 完整性
# ---------------------------------------------------------------------------
register_test "11/zips完整性" tc_zips_integrity
tc_zips_integrity() {
    require_bundle
    for _name in zygisk_next hma_oss lsposed ohmykeymint; do
        _zip="$LXPRO/module/zips/${_name}.zip"
        assert_file "zips/${_name}.zip" "$_zip"
        [ "$(stat -c '%s' "$_zip")" -gt 1000 ] || tb_fail "zips/${_name}.zip 过小"
        # 7z t 支持 zstd/xz 等全部压缩方法
        if command -v 7z >/dev/null 2>&1; then
            7z t "$_zip" > /dev/null 2>&1 || tb_fail "7z t 失败：zips/${_name}.zip"
        fi
        # Info-ZIP 已知不支持 LSPosed 官方包的 XZ 条目（method 95），其余必须通过
        if ! unzip -t "$_zip" > /dev/null 2>&1; then
            case "$_name" in
                lsposed)
                    printf '    注意：lsposed.zip 含 XZ 压缩条目，Info-ZIP unzip -t 返回非 0（官方包特性，非本项目打包问题）\n'
                    ;;
                *) tb_fail "unzip -t 失败：zips/${_name}.zip" ;;
            esac
        fi
    done
}

# ---------------------------------------------------------------------------
# 最终打包 zip（package/）验收：结构、体积、unzip -t
# ---------------------------------------------------------------------------
register_test "11/最终package验收" tc_package_zip
tc_package_zip() {
    _pkg=$(ls "$LXPRO"/dist/*.zip "$LXPRO"/package/*.zip 2>/dev/null | head -n 1)
    [ -n "$_pkg" ] || skip "dist/ 或 package/ 尚未产出最终 zip"
    unzip -t "$_pkg" > /dev/null 2>&1 || tb_fail "最终包 unzip -t 失败：$_pkg"
    _size=$(stat -c '%s' "$_pkg")
    [ "$_size" -lt $((250 * 1024 * 1024)) ] || tb_fail "最终包超过 250MB：$_size"
    _list=$(unzip -l "$_pkg")
    for _entry in module.prop customize.sh bin/lx.sh webroot/index.html \
        zips/zygisk_next.zip zips/hma_oss.zip zips/lsposed.zip zips/ohmykeymint.zip \
        META-INF/com/google/android/update-binary; do
        assert_contains "包内应含 $_entry" "$_entry" "$_list"
    done
    # sha256 清单
    if [ -f "${_pkg%/*}/SHA256SUMS" ]; then
        _line=$(grep -F "$(basename "$_pkg")" "${_pkg%/*}/SHA256SUMS")
        [ -n "$_line" ] || tb_fail "SHA256SUMS 中缺少 $(basename "$_pkg")"
        _want=$(printf '%s' "$_line" | awk '{print $1}')
        _got=$(sha256sum "$_pkg" | awk '{print $1}')
        assert_eq "SHA256SUMS 校验" "$_want" "$_got"
    fi
}

# ---------------------------------------------------------------------------
# 文档交付物存在
# ---------------------------------------------------------------------------
register_test "11/文档交付物" tc_docs_exist
tc_docs_exist() {
    for _f in "$LXPRO/docs/使用说明.md" "$LXPRO/docs/CHANGELOG.md" \
        "$LXPRO/module/docs/快速上手.txt"; do
        assert_file "文档 $_f" "$_f"
        [ "$(stat -c '%s' "$_f")" -gt 200 ] || tb_fail "文档 $_f 内容过少"
    done
}
