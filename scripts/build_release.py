#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""一键隐藏 Pro 全量包 / 源码包构建器（不依赖 zip 命令）。

用法：
    python3 scripts/build_release.py
产物：
    dist/一键隐藏Pro-v2.1-fix-全量包.zip
    dist/一键隐藏Pro-v2.1-fix-源码.zip
    dist/SHA256SUMS
"""
from __future__ import annotations

import hashlib
import os
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "module"
DIST = ROOT / "dist"
MODULE_OUT = DIST / "一键隐藏Pro-v2.1-fix-全量包.zip"
SOURCE_OUT = DIST / "一键隐藏Pro-v2.1-fix-源码.zip"
FIXED_TIME = (2025, 1, 1, 0, 0, 0)

CORES = [
    ("zygisksu", "zygisk_next.zip", None),
    ("hma_oss_zygisk", "hma_oss.zip", None),
    ("zygisk_lsposed", "lsposed.zip", {
        "id": "zygisk_lsposed",
        "name": "LSPosed",
        "version": "v2.2.1 (7912)",
        "versionCode": "7912",
    }),
    ("oh_my_keymint", "ohmykeymint.zip", None),
]

SOURCE_TOP = {
    "README.md", "SPEC.md", "LICENSE", "NOTICE.md", ".gitignore",
    "docs", "scripts", "tests", "module", ".github", "third_party_licenses",
}
SOURCE_SKIP_DIRS = {
    "module/data/apps", "module/data/detect", "module/data/hma", "module/zips",
    "tests/tmp", "dist", ".git", "__pycache__",
}
SOURCE_SKIP_FILES = {
    "module/data/keybox-default.xml", "module/data/source.zip",
    "module/data/cores.ini",
}


def zip_info(rel: str, mode: int, compress: int) -> zipfile.ZipInfo:
    info = zipfile.ZipInfo(rel.replace(os.sep, "/"), FIXED_TIME)
    info.external_attr = ((0o100000 | mode) & 0xFFFF) << 16
    info.compress_type = compress
    info.create_system = 3
    return info


def file_mode(rel: str) -> int:
    if (rel.startswith("bin/") or rel.endswith(".sh")
            or rel.startswith("tests/fakebin/")
            or rel.startswith("scripts/")
            or rel.startswith("module/bin/")):
        return 0o755
    if rel in ("META-INF/com/google/android/update-binary",
               "META-INF/com/google/android/updater-script"):
        return 0o755
    return 0o644


def read_prop(zpath: Path, fallback: dict | None) -> dict:
    prop: dict[str, str] = {}
    try:
        with zipfile.ZipFile(zpath) as z:
            raw = z.read("module.prop").decode("utf-8", "replace")
        for line in raw.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                prop[k.strip()] = v.strip()
    except Exception:
        if not fallback:
            raise
        prop = dict(fallback)
    return prop


def gen_cores() -> None:
    lines = [
        "# 一键隐藏 Pro 内置组件清单（构建时生成，请勿手改）",
        "# id|name|version|versionCode|zip|size|sha256",
    ]
    for cid, zname, fallback in CORES:
        zpath = MOD / "zips" / zname
        if not zpath.is_file():
            raise SystemExit(f"缺少组件包：{zpath}")
        prop = read_prop(zpath, fallback)
        zid = prop.get("id", "")
        if zid != cid:
            raise SystemExit(f"组件 id 不匹配：期望 {cid}，实际 {zid}（{zname}）")
        for key in ("name", "version", "versionCode"):
            if not prop.get(key):
                raise SystemExit(f"组件 {zname} 缺少 {key}")
        data = zpath.read_bytes()
        sha = hashlib.sha256(data).hexdigest()
        lines.append("|".join([
            cid, prop["name"], prop["version"], prop["versionCode"],
            zname, str(len(data)), sha,
        ]))
        print(f"  {cid:18} {prop['version']:26} -> {zname}")
    (MOD / "data" / "cores.ini").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("已生成 module/data/cores.ini")


def source_allowed(rel: str) -> bool:
    parts = rel.split("/")
    if parts[0] not in SOURCE_TOP:
        return False
    if rel in SOURCE_SKIP_FILES:
        return False
    for d in SOURCE_SKIP_DIRS:
        if rel == d or rel.startswith(d + "/"):
            return False
    if parts[-1] in (".DS_Store",) or "__pycache__" in parts:
        return False
    return True


def build_source() -> None:
    SOURCE_OUT.parent.mkdir(parents=True, exist_ok=True)
    SOURCE_OUT.unlink(missing_ok=True)
    count = 0
    with zipfile.ZipFile(SOURCE_OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for p in sorted(ROOT.rglob("*")):
            if not p.is_file():
                continue
            rel = p.relative_to(ROOT).as_posix()
            if not source_allowed(rel):
                continue
            z.writestr(zip_info(rel, file_mode(rel), zipfile.ZIP_DEFLATED), p.read_bytes())
            count += 1
    print(f"已生成源码包：{SOURCE_OUT.name}（{count} 个文件，{SOURCE_OUT.stat().st_size} B）")


def build_module() -> None:
    MODULE_OUT.parent.mkdir(parents=True, exist_ok=True)
    MODULE_OUT.unlink(missing_ok=True)
    count = 0
    with zipfile.ZipFile(MODULE_OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for p in sorted(MOD.rglob("*")):
            if not p.is_file():
                continue
            rel = p.relative_to(MOD).as_posix()
            compress = zipfile.ZIP_STORED if p.suffix.lower() in (".apk", ".zip", ".png", ".jpg", ".jpeg", ".webp") else zipfile.ZIP_DEFLATED
            z.writestr(zip_info(rel, file_mode(rel), compress), p.read_bytes())
            count += 1
    print(f"已生成全量包：{MODULE_OUT.name}（{count} 个文件，{MODULE_OUT.stat().st_size} B）")


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    print("== 1/3 生成 cores.ini ==")
    gen_cores()
    print("== 2/3 打包源码 ==")
    build_source()
    # 把源码包装进模块，供 WebUI「下载源码」使用；源码包本身不含自己
    import shutil
    shutil.copyfile(SOURCE_OUT, MOD / "data" / "source.zip")
    print("已放入 module/data/source.zip")
    print("== 3/3 打包全量模块 ==")
    build_module()

    req = [
        "module.prop", "customize.sh", "service.sh", "action.sh", "uninstall.sh",
        "META-INF/com/google/android/update-binary",
        "META-INF/com/google/android/updater-script",
        "bin/lx.sh", "bin/lib.sh", "data/cores.ini", "data/detector-apps.ini",
        "data/keybox-default.xml", "data/source.zip", "data/apps/hma-oss.apk",
        "webroot/index.html", "webroot/style.css", "webroot/app.js", "webroot/hma-bw.js",
        "zips/zygisk_next.zip", "zips/hma_oss.zip", "zips/lsposed.zip", "zips/ohmykeymint.zip",
        "zips/playintegrityfix.zip",
    ]
    with zipfile.ZipFile(MODULE_OUT) as z:
        bad = [x for x in req if x not in z.namelist()]
        if bad:
            raise SystemExit("全量包缺少：" + ", ".join(bad))
        corrupt = z.testzip()
        if corrupt:
            raise SystemExit(f"全量包 CRC 校验失败：{corrupt}")
        detect = [n for n in z.namelist() if n.startswith("data/detect/") and n.endswith(".apk")]
        print(f"检测软件 APK：{len(detect)} 个")

    sums = []
    for p in (MODULE_OUT, SOURCE_OUT):
        sums.append(f"{sha256(p)}  {p.name}")
    (DIST / "SHA256SUMS").write_text("\n".join(sums) + "\n", encoding="utf-8")
    print("\n".join(sums))
    return 0


if __name__ == "__main__":
    sys.exit(main())
