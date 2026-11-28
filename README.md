# 一键隐藏 Pro v2.1 fix 全量版

> 一体化 Android 隐藏模块：**Zygisk Next + HMA-OSS + LSPosed + OhMyKeymint** 一次装齐，
> 全量版另带 HMA-OSS 管理端 APK、7 个检测软件、keybox 与源码包；
> 自动应用列表隐藏 / 安装来源隐藏 / 开发者选项伪装 / keybox 替换 / Zygisk 强化，
> 自带一个全离线的 5 页可视化 WebUI。适配 **KernelSU / Magisk / APatch**。

![platform](https://img.shields.io/badge/platform-Android%2012%2B%20(arm64)-3DDC84?style=flat-square)
![root](https://img.shields.io/badge/root-KernelSU%20%7C%20Magisk%20%7C%20APatch-6D8BFF?style=flat-square)
![version](https://img.shields.io/badge/version-v2.1-fix%20full-43E3C8?style=flat-square)
![license](https://img.shields.io/badge/license-GPL--3.0-orange?style=flat-square)
![webui](https://img.shields.io/badge/WebUI-offline%20%C2%B7%205%20pages-9B8CFF?style=flat-square)
[![CI](https://github.com/HUIJUI-NEXT/OneClick-Hide-Pro/actions/workflows/ci.yml/badge.svg)](https://github.com/HUIJUI-NEXT/OneClick-Hide-Pro/actions/workflows/ci.yml)

---

## 这是什么

Root 之后的「收尾工程」通常很折腾：Zygisk Next 要装、HMA-OSS 要单独配、keybox 要换、denylist
要设、检测软件还要一个个对着测。**一键隐藏 Pro** 把这些步骤收进一个模块 + 一个 WebUI 里：

- **一个模块装齐 4 个组件**（内置包，一键补装，顺序固定，失败可单独重试）；
- **一个 WebUI 管全部**（组件状态、隐藏配置、keybox、Zygisk 强化、日志、自检、备份恢复）；
- **默认就安全**（所有写操作先备份 + 加锁 + 原子写；绝不自动重启；绝不删除用户数据）；
- **全量版额外内置** HMA-OSS 管理端 APK + 7 个检测软件 + keybox + 源码包，WebUI 可一键下载到手机。

它不是「一键变砖」，也不是「绕过一切检测」；它把隐藏链路里的**部署、配置、诊断**三件事
自动化，并且把每一步都做成可回滚、可查看的样子。

## 功能特性

### 组件部署
- 内置 4 个组件：Zygisk Next / HMA-OSS（Zygisk + UID）/ LSPosed / OhMyKeymint。
- 安装顺序固定：`zygisksu → hma_oss_zygisk → zygisk_lsposed → oh_my_keymint`。
- 安装前校验内置包 sha256；已装同版本自动跳过；单组件失败不中断，最后汇总错误。
- HMA-OSS 管理器 App 缺失时自动补装；支持 `--force` 强制重装。

### 隐藏（核心）
- **HMA 应用列表隐藏**：对检测软件隐藏 root 应用、Xposed 模块、可疑应用；
  可叠加预设 `root_apps` / `detector_apps` / `xposed` / `sus_apps`。
- **安装来源隐藏** + **开发者选项伪装**（对目标 App 伪装 `adb_enabled=0`、
  `development_settings_enabled=0` 等）。
- **Keybox 管理**：内置 keybox（需自己构建时打入）/ 从手机存储选择 / 粘贴 XML；服务端校验标签与 64KB 上限，
  写入前自动备份，自动触发 keymint 重启（只显示摘要，绝不回显私钥）。
- **Zygisk Next 强化**：匿名内存、内置 linker、denylist 策略、klog 开关。
- **KernelSU feature**（3.x+）：`selinux_hide` / `sulog` / `adb_root` / `kernel_umount` 开关。
- **denylist 辅助**：Magisk 自动写入排除列表；KernelSU / APatch 输出需手动排除的清单。
- **无线调试开关**：高风险操作，默认关，二次确认（会断开当前 ADB/DSH 连接）。

### WebUI（全离线，零 CDN）
5 个页面：**总览 / 组件 / 隐藏 / 工具 / 关于**
- 总览：隐藏评分环（12 项自检加权）、组件状态卡、快捷操作、检测软件覆盖、最近日志。
- 组件：版本对比（内置 vs 已装）、安装/升级、打开管理界面、一键补装（4 步进度 + 实时日志）。
- 隐藏：HMA 隐藏配置向导、目标应用选择器、ZN 强化、keybox、KSU feature、自定义隐藏名单。
- 工具：开机自动应用、配置导入/导出、备份/恢复、日志过滤/清空/导出、高级只读查看。
- 关于：使用步骤、FAQ、免责声明、复制诊断信息。
- 暗色赛博玻璃拟态 + 浅色主题、safe-area、320px 适配、`prefers-reduced-motion` 降级。

### 稳定性 / 安全设计
- 所有写操作：`mkdir` 锁 + 先备份 + 原子替换；失败尽量回滚。
- 路径白名单 + `realpath` 二次校验（拒绝 `..`、相对路径、软链逃逸）。
- 命令统一超时；后台任务 15 分钟无输出自动判失败。
- 日志滚动 `run.old.log`；导出诊断到 `/sdcard/Download/一键隐藏/`。
- 自检 12 项：root 环境、内置包完整性、组件安装/运行、HMA 服务/配置/目标、keybox、
  ZN 强化、OMK 服务、检测软件覆盖、待重启。
- **不自动重启**、**不删除用户数据**、**不改其他模块配置**；卸载只清理自身状态目录。

## 架构

```
┌──────────────────────────── WebUI (module/webroot) ────────────────────────────┐
│  index.html + style.css + app.js   （零依赖、零外链、演示模式 ?demo=1）            │
│  总览 / 组件 / 隐藏 / 工具 / 关于        ↓ window.ksu.exec()                     │
├────────────────────────────────  sh /data/adb/modules/oneclick_hide/bin/lx.sh ──┤
│  env cores hide detect apps targets keybox files log selfcheck ksufeat           │
│  install  hma dump/apply/restore   zn set   omk keybox/restart   ksu feature     │
│  wireless  denylist  backup/restore/export/import  job start/status/log  reboot  │
├──────────────────────────────────────────┬──────────────────────────────────────┤
│  /data/adb/modules/oneclick_hide         │  /data/adb/oneclickhide/             │
│  module.prop bin/ data/ webroot/ zips/   │  config.ini state.ini hma_last.json  │
│                                          │  log/ backups/ jobs/ tmp/ lock/      │
└──────────────────────────────────────────┴──────────────────────────────────────┘
        ↓ ksud/magisk/apd module install          ↓ 直接写配置 / 触发热重载
  ┌───────────┬────────────┬────────────┬────────────┐
  │ Zygisk    │ HMA-OSS    │ LSPosed    │ OhMyKeymint│
  │ Next      │ (Zygisk)   │            │ (keymint)  │
  └───────────┴────────────┴────────────┴────────────┘
```

## 快速开始

### 方式 A：直接用刷入包（推荐普通用户）

1. 从 [Releases](https://github.com/HUIJUI-NEXT/OneClick-Hide-Pro/releases) 下载
   `一键隐藏Pro-v2.1-fix-全量包.zip`（或使用维护者提供的包）。
2. KernelSU / Magisk / APatch 管理器 →「模块 → 从本地安装」→ 选择 zip。
3. 装完打开模块 WebUI → **组件 → 一键补装** → 装完 **重启**。
4. **隐藏 → 应用隐藏配置**（HMA 即时生效）→ **总览 → 运行自检**。
5. 用检测软件交叉验证：Applist Detector / Hunter / Luna / Native Test / 小骨 / 春秋。

> 详细步骤、每页按钮、FAQ 与风险说明见 [docs/使用说明.md](docs/使用说明.md)。

### 方式 B：从源码构建（开发者）

```bash
git clone https://github.com/HUIJUI-NEXT/OneClick-Hide-Pro.git
cd OneClick-Hide-Pro

# 1) 准备第三方组件（本仓库不包含二进制）
#    把 4 个 zip 放进 module/zips/：zygisk_next.zip hma_oss.zip lsposed.zip ohmykeymint.zip
bash scripts/prepare-components.sh

# 2) （可选）放入你自己的 keybox：module/data/keybox-default.xml
#    没有也能构建，只是 WebUI 的「内置 keybox」不可用

# 3) 构建（纯 Python 标准库，不依赖 zip/unzip，手机端也能跑）
python3 scripts/build_release.py
# 产物：dist/一键隐藏Pro-v2.1-fix-全量包.zip + dist/一键隐藏Pro-v2.1-fix-源码.zip + dist/SHA256SUMS
```

`scripts/build.sh` 是等价的薄包装。构建脚本会从 zip 内读取真实 `module.prop` 生成
`module/data/cores.ini`，并校验核心条目、7 个检测 APK 与源码包。组件获取渠道见
[NOTICE.md](NOTICE.md)。

## 目录结构

```
OneClick-Hide-Pro/
├── module/                    # 模块源码（最终打包内容）
│   ├── module.prop            # 模块元信息（id=oneclick_hide）
│   ├── customize.sh           # 安装脚本（校验组件包、初始化状态目录）
│   ├── service.sh             # 开机脚本（autoApply；后台拉起 lx.sh boot）
│   ├── action.sh              # 管理器「执行」按钮：状态摘要
│   ├── uninstall.sh           # 卸载：只清理自身状态，不删组件/用户数据
│   ├── bin/lib.sh             # 公共函数库（日志/锁/路径/备份/组件检测）
│   ├── bin/lx.sh              # 主命令入口（约 1500 行，WebUI 的唯一后端接口）
│   ├── data/detector-apps.ini # 内置检测软件库（45 detector + 13 manager）
│   ├── docs/快速上手.txt       # 一页纸步骤（刷完在模块目录可见）
│   ├── webroot/               # WebUI（index.html / style.css / app.js）
│   └── zips/                  # 第三方组件 zip（.gitignore，构建前自备）
├── scripts/
│   ├── prepare-components.sh  # 组件齐全性检查 + 获取渠道提示
│   └── build.sh               # 生成 cores.ini + 打包 dist/ + SHA256
├── tests/                     # fake-root 契约测试（88 用例）+ jsdom 冒烟
├── docs/                      # 使用说明 / CHANGELOG / 开发说明
├── SPEC.md                    # 接口与安全契约（Single Source of Truth）
└── NOTICE.md                  # 第三方组件与许可证
```

## 测试

测试**不需要真机**：用 fake-root 环境（`tests/fakebin` 桩 + `LX_*` 环境变量重定向）跑契约测试。

```bash
# 需要先把 4 个组件 zip 放进 module/zips/（部分用例会用到）
bash tests/run.sh              # 全量（约 5-8 分钟）
bash tests/run.sh 03/          # 只跑 HMA 组
bash tests/run.sh --list       # 列出全部用例

# WebUI 演示模式冒烟
npm install --prefix /tmp/lx-qa-node jsdom
JSDOM_PATH=/tmp/lx-qa-node/node_modules/jsdom node tests/ui-smoke.mjs
```

最近一次回归：**88 用例 → 87 PASS / 0 FAIL / 1 SKIP**。详见
[tests/REPORT.md](tests/REPORT.md)。CI 只跑无第三方依赖的检查（shellcheck、语法、jsdom）。

## 兼容性

| 项目 | 要求 |
|---|---|
| Root | KernelSU（含 Next/SukiSU 等分支）、Magisk 26+、APatch |
| Android | 12+（模块最低 API 29，内置 HMA/OMK 也要求 29+） |
| 架构 | arm64（arm64-v8a） |
| 存储 | 安装后约 60MB（含 4 个组件） |
| 显示 | WebUI 支持 320px+ 竖屏 |

## 已知限制

- **不会自动重启**：补装组件后需要手动重启才生效（HMA 配置写入可热重载）。
- LSPosed 安装时需要联网申请 license（官方机制），离线设备请重试或跳过 LSPosed。
- KernelSU 的 `ksud feature` 仅 3.x+ 支持，旧版 WebUI 会自动隐藏该卡片。
- 无线调试开关会立即断开 ADB/DSH 连接，操作前想清楚。
- 不同 ROM / 内核的隐藏效果差异很大；**检测软件结果仅作参考，不构成任何保证**。

## 安全与免责声明

- 本项目**仅供学习、研究与个人设备测试**，不得用于绕过合法安全检测、欺诈、作弊或违法用途。
- 刷机、改 Zygisk、改 KeyMint、换 keybox 都有风险（可能无法开机、Play Integrity 变化、
  银行 App 异常、账号风控）；**操作前请备份，后果由使用者自行承担**。
- 仓库内**不包含任何 keybox 或私钥**；`module/data/keybox-default.xml` 已被 `.gitignore`
  永久排除，请勿把 keybox 提交到任何公开仓库。
- 第三方组件的版权与许可证归其作者所有，详见 [NOTICE.md](NOTICE.md) 与
  [third_party_licenses/](third_party_licenses/)（含 GPL-3.0 / AGPL-3.0 / OMK 许可证原文）。

## Roadmap

- [ ] 内置组件包的可选下载/校验器（按需从官方 release 拉取，避免仓库分发二进制）
- [ ] WebUI 支持导出/导入隐藏配置模板（多套方案切换）
- [ ] 一键对比「隐藏前后」检测软件结果，生成诊断报告
- [ ] 更多 ROM 适配与 SELinux 上下文兜底
- [ ] 英文 README / WebUI 多语言

## 贡献

欢迎 issue / PR：提 issue 请附「设备 + Root 管理器版本 + WebUI 自检截图 + 导出的日志」；
改代码前先读 [SPEC.md](SPEC.md) 与 [docs/开发说明.md](docs/开发说明.md)，保持接口契约与安全红线。
注意：提交前请确认没有把 keybox、组件 zip、日志或本机路径带进 diff。

## 致谢

- [Zygisk Next](https://github.com/LSPosed/ZygiskNext) · [LSPosed](https://github.com/LSPosed/LSPosed)
- [HMA-OSS](https://github.com/frknkrc44/HMA-OSS)（及上游 Hide My Applist）
- [OhMyKeymint](https://github.com/qianxiao88/OhMyKeymint-R1)（及上游 qwq233/OhMyKeymint）
- HuijuiSU NEXT 社区与所有测试、反馈过这个模块的人

---

**一句话总结**：刷一个模块，打开一个网页，把隐藏链路从「折腾一晚上」变成「四步点完」。祝你玩得开心，也别忘了风险自负～
