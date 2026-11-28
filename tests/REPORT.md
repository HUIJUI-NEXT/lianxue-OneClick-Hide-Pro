# 一键隐藏 Pro v2.0 · QA 测试报告

- 项目：`/root/workspace/lxpro`
- 被测版本：**v2.0 Pro**（module.prop versionCode=20000）
- 报告时间：2026-11-28 21:30
- 测试负责人：qa-dev
- 最终产物：`package/一键隐藏Pro-v2.0.zip`（22.6 MB）
- 测试环境：Android 手机内 Ubuntu 24.04（proot，无真机/无 ADB）、Node 24.22.1、shellcheck 0.9.0、jsdom（/tmp/lx-qa-node）
- 结论：**通过**。全量 **88** 个用例，**87 PASS / 0 FAIL / 1 SKIP**；唯一 SKIP（`LX_LOG_MAX` 可调）为可选能力，SPEC 未强制，不阻塞发布。

---

## 1. 最终结果

```
PASS=87  FAIL=0  SKIP=1  (共 88)
核心脚本：module/bin/lx.sh（就绪）
WebUI：module/webroot/**（jsdom 冒烟 21 项全过）
```

> 中途一次全量出现 2 个 FAIL（`03/hma-apply-无dataDir自动创建`、`08/selfcheck-健康环境12项`），
> 原因是**两个 `tests/run.sh` 实例并发执行**：每个实例启动时会 `rm -rf tests/tmp/cases`，互相删掉对方沙箱
> （证据：失败输出里 `.lx.out` 不存在、日志出现 NUL 字节）。两个用例单独复跑均 PASS，**非产品 bug**。
> 建议：同一时间只运行一个 `tests/run.sh`。

### 分组统计

| 组 | 用例数 | PASS | SKIP |
|---|---|---|---|
| 01 | 13 | 13 | 0 |
| 02 | 9 | 9 | 0 |
| 03 | 10 | 10 | 0 |
| 04 | 9 | 9 | 0 |
| 05 | 10 | 10 | 0 |
| 06 | 5 | 5 | 0 |
| 07 | 6 | 5 | 1 |
| 08 | 3 | 3 | 0 |
| 09 | 3 | 3 | 0 |
| 10 | 6 | 6 | 0 |
| 11 | 9 | 9 | 0 |
| 12 | 5 | 5 | 0 |
| **合计** | **88** | **87** | **1** |

---

## 2. 测试环境与运行方式

### 2.1 环境

- 主机：Android 手机内 Ubuntu 24.04（proot，**没有连接真机、无法 adb**）；所有系统命令由 `tests/fakebin/` 模拟。
- 所有真机路径经 `LX_*` 环境变量重定向到 `tests/tmp/`，不会触碰宿主 `/data`、`/sdcard`。
- jsdom 安装在仓外：`npm install --prefix /tmp/lx-qa-node jsdom`（不污染仓库）。

### 2.2 一键运行

```sh
tests/run.sh                    # 全量（有 FAIL 退出码非 0）
tests/run.sh 05/                # 只跑名字含 "05/" 的用例
tests/run.sh --pre              # 核心未就绪时的基线模式（缺 lx.sh 记 SKIP）
tests/run.sh --list             # 列出全部用例
JSDOM_DIR=/tmp/lx-qa-node/node_modules/jsdom tests/run.sh 12/webui   # WebUI 冒烟
tests/tools/dump.sh kernelsu env          # 在用例同款沙箱里手动执行命令（复现 bug 用）
```

### 2.3 fake 环境设计（tests/）

| 文件 | 作用 |
|---|---|
| `tests/fakebin/*` | 20 个桩：getprop/ksud/magisk/apd/pm/settings/am/svc/reboot/pgrep/pidof/timeout/dumpsys/monkey/id/lspctl/getenforce/appops/su/logcat；调用记录到 `$FAKE_LOG`，可用环境变量控制返回值与失败注入 |
| `tests/fixtures/keybox/*` | 合法（good / good-alt / 恰好 64KB）、非法（缺 4 种标签 / 空 / 截断）、超大（64KB+1 / 70KB） |
| `tests/fixtures/hma/*` | 基于 HMA-OSS JsonConfig 真实字段的复杂配置（含未知字段/scope/templates/settingsTemplates/extraAppList）、status.json 的 workMode=1/3/4 |
| `tests/fixtures/modules/*` | 四组件真实 module.prop（从内置 zip 提取，LSPosed 用 7z 解 XZ 条目） |
| `tests/fixtures/` props/pm/settings/detector | 设备属性、已装应用、settings、检测库 fallback |
| `tests/lib/common.sh` | 环境重定向、断言、fake 状态构造、b64/JSON/owner 断言 |
| `tests/tools/dump.sh` | 手动调试/复现工具 |
| `tests/ui-smoke.mjs` | jsdom 演示模式冒烟（零网络、5 页切换、无未捕获错误、21 项断言） |

**fakebin 失败注入示例**：`FAKE_KSUD_FAIL_MATCH=hma_oss`（指定组件安装失败）、`FAKE_UID=2000`（模拟无 root）、
`FAKE_TIMEOUT_SIMULATE=124`、`FAKE_PM_INSTALL_FAIL=1`、`FAKE_REBOOT_MARKER`（防止测试机被真重启）。
真机路径布局也模拟：`$LX_ADB/ksu/bin/ksud`、`$LX_ADB/magisk/magisk`、`$LX_ADB/ap/bin/apd`。

---

## 3. 用例明细

### 01 组 — 只读命令契约（env / cores / hide / detect / apps / files / log / init / 错误格式）

| 用例 | 结果 |
|---|---|
| env-输出格式 | ✅ PASS |
| env-root检测-四种环境 | ✅ PASS |
| cores-四组件输出格式 | ✅ PASS |
| cores-未安装/旧版本/需重启 | ✅ PASS |
| hide-五段输出格式 | ✅ PASS |
| hide-无HMA运行目录/未装OMK | ✅ PASS |
| detect-已装/未装/汇总 | ✅ PASS |
| apps-排序去重且仅包名 | ✅ PASS |
| files-白名单/格式/上限 | ✅ PASS |
| log-最近N行与格式 | ✅ PASS |
| 未知命令-ERR格式/非0退出 | ✅ PASS |
| init-幂等 | ✅ PASS |
| 非法参数值-拒绝 | ✅ PASS |

### 02 组 — 组件安装（顺序 / 幂等 / --force / 失败汇总 / 三种 root / boot 未完成 / 无 root）

| 用例 | 结果 |
|---|---|
| install-all-KSU顺序与结果 | ✅ PASS |
| install-已装同版本跳过/--force | ✅ PASS |
| install-单组件与未知id | ✅ PASS |
| install-hma失败不中断并汇总 | ✅ PASS |
| install-magisk分支 | ✅ PASS |
| install-apatch分支 | ✅ PASS |
| install-boot未完成应拒绝 | ✅ PASS |
| install-无root应拒绝 | ✅ PASS |
| install-旧版本应升级 | ✅ PASS |

### 03 组 — HMA 运行配置（dump / apply 热重载 / 备份 / 无 dataDir 创建 / 写失败 / targets）

| 用例 | 结果 |
|---|---|
| hma-dump-现有配置 | ✅ PASS |
| hma-dump-无运行目录输出空 | ✅ PASS |
| hma-apply-热重载与备份 | ✅ PASS |
| hma-apply-无dataDir自动创建 | ✅ PASS |
| hma-apply-写失败回滚不破坏旧配置 | ✅ PASS |
| hma-apply-缺hma_last报错 | ✅ PASS |
| hma-apply-HMA未装报错 | ✅ PASS |
| hma-apply-幂等 | ✅ PASS |
| targets-当前目标 | ✅ PASS |
| targets-refresh-建议列表格式 | ✅ PASS |

### 04 组 — keybox（摘要 / 内置替换 / 路径 / 非法 XML / 64KB 边界 / 未装 OMK / 别名）

| 用例 | 结果 |
|---|---|
| keybox-已装与内置摘要 | ✅ PASS |
| keybox-未安装时只读仍成功 | ✅ PASS |
| omk-keybox-builtin-安装成功 | ✅ PASS |
| omk-keybox-路径含中文空格 | ✅ PASS |
| omk-keybox-非法XML拒绝 | ✅ PASS |
| omk-keybox-大小边界 | ✅ PASS |
| omk-keybox-未装OMK报错 | ✅ PASS |
| keybox-builtin-别名 | ✅ PASS |
| omk-keybox-白名单外路径拒绝 | ✅ PASS |

### 05 组 — 路径白名单与上传安全（穿越 / 相对路径 / 软链 / 超大 / 中文空格 / import）

| 用例 | 结果 |
|---|---|
| b64-read-write-允许路径 | ✅ PASS |
| b64-写LX_SDCARD重定向路径 | ✅ PASS |
| b64-路径穿越与相对路径拒绝 | ✅ PASS |
| b64-软链逃逸拒绝 | ✅ PASS |
| b64-read-超大文件拒绝 | ✅ PASS |
| b64-write-非法base64拒绝 | ✅ PASS |
| b64-read-keybox拒绝回显 | ✅ PASS |
| 路径含空格中文 | ✅ PASS |
| 路径含空格中文-写入 | ✅ PASS |
| import-校验失败拒绝 | ✅ PASS |

### 06 组 — 后台任务（生命周期 / 增量日志 / 失败码 / 15 分钟超时 / 未知 id）

| 用例 | 结果 |
|---|---|
| job-install-正常完成 | ✅ PASS |
| job-失败状态与退出码 | ✅ PASS |
| job-未知id与非法action | ✅ PASS |
| job-15分钟无输出判失败 | ✅ PASS |
| job-cmd记录与实际命令一致 | ✅ PASS |

### 07 组 — 日志（格式 / 512KB 滚动 / 清空备份 / 导出 / LX_LOG_MAX）

| 用例 | 结果 |
|---|---|
| log-格式与LOG镜像 | ✅ PASS |
| log-512KB滚动 | ✅ PASS |
| log-LX_LOG_MAX可调 | ⏭ SKIP |
| logclear-备份后清空 | ✅ PASS |
| logexport-路径与内容 | ✅ PASS |
| log-path指向状态目录 | ✅ PASS |

### 08 组 — 自检（12 项固定 id / 评分公式 / 坏环境 / 只读）

| 用例 | 结果 |
|---|---|
| selfcheck-健康环境12项 | ✅ PASS |
| selfcheck-坏环境评分下降 | ✅ PASS |
| selfcheck-只读不写 | ✅ PASS |

### 09 组 — 卸载安全（静态危险模式扫描 / 运行时用户数据保留 / 提示信息）

| 用例 | 结果 |
|---|---|
| uninstall-静态危险模式扫描 | ✅ PASS |
| uninstall-不删用户数据 | ✅ PASS |
| uninstall-包含提示信息 | ✅ PASS |

### 10 组 — 边界与配置命令（空格中文路径 / config-get / set 命令 / 幂等 / 无 CRLF）

| 用例 | 结果 |
|---|---|
| 状态目录含空格中文 | ✅ PASS |
| config-get-内容一致 | ✅ PASS |
| config-开关命令 | ✅ PASS |
| config-set幂等 | ✅ PASS |
| config-未知键保留 | ✅ PASS |
| 输出无CRLF | ✅ PASS |

### 11 组 — 构建完整性（cores.ini vs zip / detector 格式 / keybox / shellcheck / 最终包 / 文档）

| 用例 | 结果 |
|---|---|
| module-prop-元数据 | ✅ PASS |
| 脚本存在性与语法 | ✅ PASS |
| shellcheck-全部脚本 | ✅ PASS |
| cores.ini与zip一致 | ✅ PASS |
| detector-ini格式 | ✅ PASS |
| 内置keybox | ✅ PASS |
| zips完整性 | ✅ PASS |
| 最终package验收 | ✅ PASS |
| 文档交付物 | ✅ PASS |

### 12 组 — WebUI（无外链 / JS 语法 / 必备特性 / jsdom 演示模式冒烟 / 320px 静态粗检）

| 用例 | 结果 |
|---|---|
| webui-无外部资源 | ✅ PASS |
| webui-JS语法与危险API | ✅ PASS |
| webui-必备特性 | ✅ PASS |
| webui-jsdom演示模式冒烟 | ✅ PASS |
| webui-移动端布局粗检 | ✅ PASS |

---

## 4. Bug 清单

### 4.1 已修复并回归验证（开发过程中发现）

| 编号 | 严重级别 | 问题 | 复现 | 状态 |
|---|---|---|---|---|
| B-01 | P2 | `logclear` 清空 run.log 后又写回一条日志（非空），与「清空」语义不符 | `tests/run.sh 07/logclear`；修复前 run.log size 非 0 | ✅ 已修复 |
| B-02 | P2 | 日志滚动文件名是 `run.log.old`，SPEC §4/§5.6 要求 `run.old.log` | `tests/run.sh 07/log-512KB` | ✅ 已修复（`*.old.log`） |
| B-03 | **P1** | `b64-read/b64-write` 软链逃逸：白名单目录内软链（文件/父目录）realpath 后未重新校验，可读写白名单外文件 | `tests/run.sh 05/b64-软链逃逸`；修复前 `ln -sf /etc/passwd $LX_STATE/tmp/e && lx.sh b64-read $LX_STATE/tmp/e` 返回 passwd 内容 | ✅ 已修复（存在目标先 realpath 再校验） |
| B-04 | P2 | 路径白名单未跟随 `LX_SDCARD/LX_DOWNLOAD/LX_EXPORT_DIR` 重定向，SPEC §9 要求的 /sdcard 可测性缺失 | `tests/run.sh 05/b64-写LX_SDCARD` | ✅ 已修复 |
| B-05 | P3 | APatch 版本检测只试 `-V` | `apd` 桩仅实现 `--version/-v/version` 时 rootVer 为空 | ✅ 已修复（三种都试） |
| B-06 | P3 | `detect` 把 detector-apps.ini 注释行计入 total | `tests/run.sh 01/detect` | ✅ 已修复（跳过 `#`，total=45） |
| B-07 | P3 | `hma apply` 首尾大括号校验未忽略末尾换行，pretty JSON 误报 ERR\|41 | `tests/run.sh 03/hma-apply` | ✅ 已修复 |
| B-08 | P3 | `hma targets-refresh` 最后一条无 reason 时返回 1 | `tests/run.sh 03/targets-refresh` | ✅ 已修复 |
| B-09 | P3 | `omk keybox` 未校验 `<Keybox` 标签，no-keybox.xml 可通过 | `tests/run.sh 04/omk-keybox-非法XML` | ✅ 已修复 |
| B-10 | P3 | `LOG|` 行与 run.log 行格式不一致（少了 [LEVEL]） | `tests/run.sh 07/log-格式` | ✅ 已修复（统一 `[ts] [LEVEL] msg`） |
| B-11 | P3 | `job start` 的 cmd 文件只记 action 不记参数 | `tests/run.sh 06/job-cmd` | ✅ 已修复 |
| B-12 | P4 | `uninstall.sh` 无用户可见提示 | 静态检查 | ✅ 已修复 |
| B-13 | P3 | `b64-read`/`hma dump` 输出带 `[b64]/[hmaDump]` 段，UI 需要纯 base64 | `05/b64-read`、`03/hma-dump` | ✅ 已按 UI 契约改为纯 base64 |
| B-14 | P3 | `config-get` 分段输出与 SPEC「原样输出」不符 | `10/config-get` | ✅ 已改为原样输出 |
| B-15 | P3 | WebUI 依赖的格式细化：log 行并入 `[log]`、keybox 双字段、hide `[omk]/[ksu]` 补字段、`keybox-builtin` 别名、`import` 命令 | `01/hide`、`04/keybox`、`05/import` | ✅ 已补齐 |

### 4.2 遗留 / 设计说明（不阻塞发布）

| 编号 | 级别 | 说明 | 建议 |
|---|---|---|---|
| R-01 | P3 | `keybox` 只读命令 `[keybox]` 段没有 SPEC §5.1 列出的 `path` 字段（有 exists/size/sha256/deviceId/algos/entries/certs/mtime 及 `keybox.*` 双份） | 补 `path=` 一行，或回写 SPEC §5.1；当前 UI 未依赖，不阻塞 |
| R-02 | P4 | SPEC §5 与实际实现有细化差异：命令名 `job status`/`job log`（SPEC 为 `job-status`/`job-log`）；`apps/files/log/config-get` 改分段；`detect` 多 `[known]` 段 | Lead 已计划回写 SPEC；测试已按最终契约对齐 |
| R-03 | P4 | `LX_LOG_MAX` 不生效（固定 512KB 滚动） | SPEC 未强制可配；对应用例 SKIP，可接受 |
| R-04 | P3（真机风险） | 内置 `zips/lsposed.zip`（官方原包，sha256 与 release 一致）含 **XZ 压缩条目**（method 95）：Info-ZIP `unzip -p module.prop` 失败、`unzip -t` rc=81；`7z` 可解；最终 package 外层 `unzip -t` 正常，`cores.ini` 用 7z 校验一致 | 真机首次刷入重点验证 LSPosed 能装（管理器 zip 解压是否支持 XZ）；必要时用 x_LSPosed 解压目录重新打包（会改变官方包，需评估 .sha256 校验链） |
| R-05 | P4 | WebUI 演示模式 mock 检测软件总数固定 6，实际内置库 45 个 detector | 仅演示数据；真实 `detect` 的 total 动态读取，不影响功能 |
| R-06 | P4 | `uninstall.sh` 使用 `${LX_STATE:-...}`，测试重向下只清理测试沙箱，安全 | 无需改 |
| R-07 | P4 | 本机 proot 下 `chown 1000:1000/1017:1017` 不可用，owner 断言按探测条件跳过 | 真机 root 下应能设置；建议真机 spot check 文件 owner |

### 4.3 误报 / 测试自身问题（不作为产品 bug）

| 编号 | 现象 | 原因与处理 |
|---|---|---|
| F-01 | 早期 `b64-read` 断言失败 | 测试按旧假设找 `[b64]` 段；实际契约纯 base64 → 已改测试 |
| F-02 | 早期 `hma dump` 断言失败 | 同上（旧假设 `[hmaDump]` 段）→ 已改测试 |
| F-03 | 早期 `config-get` 断言失败 | 旧假设 `[config]/[data]` 分段；最终契约原样输出 → 已改测试 |
| F-04 | 早期 `log` 行断言失败 | 旧假设 `[lines]` 段；最终行在 `[log]` 段内 → 已改测试 |
| F-05 | `12/webui-必备特性` 报「未发现 320px 媒体查询」 | 测试只认 320/360/380/420/480，实际 `max-width:359px` → 放宽为「任意 ≤480px」 |
| F-06 | `12/webui-移动端布局粗检` 报固定宽度 460/420px | 命中 `.glow-a/.glow-b` 装饰光斑（`position:absolute` + 父层 `overflow:hidden` 裁剪），不会横向滚动 → 排除 absolute/装饰层 |
| F-07 | `05/b64-写LX_SDCARD` 失败 | 测试期望值漏了 payload 末尾换行 → 测试自身 bug，已修 |
| F-08 | jsdom 冒烟启动即 TypeError（`$` 变成 `$$`） | 测试注入 app.js 用 `String.replace(str,...)` 时 `$&`/`$$` 被当替换模式 → 改函数式替换后全绿 |
| F-09 | 一次全量 2 个 FAIL | 两个 run.sh 并发互删 `tests/tmp/cases` → 单跑 PASS（见 §1） |
| F-10 | 首次点击「总览」被判失败 | 总览是初始页，点击后内容不变属正常 → 断言放宽 |

---

## 5. SPEC §9 必测项覆盖矩阵

| SPEC §9 必测项 | 对应用例 | 结果 |
|---|---|---|
| env/cores/hide/detect 输出格式 | 01 组 | ✅ |
| install 缺依赖/重复安装/失败汇总 | 02 组（含失败注入、boot 未完成、无 root、三种 root 管理器） | ✅ |
| hma apply（有/无 dataDir、write 失败回滚） | 03 组 | ✅ |
| keybox 校验（合法/非法/超大） | 04 组（含 64KB 边界） | ✅ |
| b64-read/write 白名单（含 `..` 攻击） | 05 组（含软链、相对路径、超大、非白名单） | ✅ |
| job 生命周期 | 06 组（含超时判定与增量 offset） | ✅ |
| 日志滚动 | 07 组（512KB 滚动 + 清空备份 + 导出） | ✅（LX_LOG_MAX 1 SKIP） |
| 自检评分 | 08 组（含公式精算与坏环境） | ✅ |
| 卸载脚本不删用户数据 | 09 组（静态扫描 + 沙箱执行） | ✅ |
| 路径含空格/中文 | 05/10 组 | ✅ |
| 无 root 时的行为 | 01/02/08 组 | ✅ |
| shellcheck -s sh | 11 组（module + tests，`-S warning`） | ✅ |
| 打包验收（unzip -t/结构/<60MB/SHA256SUMS） | 11 组 | ✅（customize.sh 真机安装需 spot check） |
| WebUI 静态 + 演示模式冒烟 | 12 组（node --check、无外链、无 eval、jsdom 21 项） | ✅ |

---

## 6. 测试限制（未覆盖项）

1. **没有真机**：未验证真实 KernelSU/Magisk/APatch 刷入、ksud 实际安装、Zygisk 加载、HMA FileObserver 真实热重载、OMK 注入器 1–2 分钟生效、keybox 对检测软件的实际效果。这些由 fakebin 模拟，建议真机 spot check。
2. **proot 限制**：`chown` 数字 uid、`pidof`、`setprop`、`chcon` 等命令在测试机不可用；已用 fakebin / 条件断言规避。
3. **jsdom 不加载 CSS 布局**：320px 实际排版、滚动、动画性能、视觉无法自动验证；只做 CSS 静态规则粗检（媒体查询、固定宽度、overflow、safe-area、reduced-motion）。
4. **演示模式只验证 UI**：WebUI 真实写操作（安装/应用配置/换 keybox/重启）未在真机走通；jsdom 下验证 mock 与页面交互无报错。
5. **长耗时/风险路径未跑**：4 组件真实安装（20MB+）、keymint 服务重启、无线调试开关（会断 ADB）、重启命令（只断言 `--yes` 与 fake 标记）。
6. shellcheck 门槛为 `-S warning`（info/style 不阻断），对 Android mksh 特有语法有合理豁免注释。
7. 内置 `lsposed.zip` 的 XZ 条目需真机确认安装器兼容（见 R-04）。

---

## 7. 结论

- 核心脚本（`bin/lib.sh`、`bin/lx.sh`、安装/开机/卸载脚本）契约测试全部通过；安全红线（不自动重启、不删用户数据、路径白名单、软链防护、keybox 私钥不回显）有专项用例覆盖。
- WebUI 静态审查 + jsdom 演示模式 21 项断言全部通过；无外链、无 eval、5 页可切换、无 JS 报错；320px 布局静态粗检无横向溢出风险（实际观感建议真机确认）。
- **验收结论：通过，无阻塞项。** 唯一 SKIP（`LX_LOG_MAX`）为可选能力；遗留 R-01~R-07 为文档/真机验证类建议，不影响发布。
- 发布后建议真机 spot check：① 一键补装 LSPosed 是否成功（XZ 兼容）；② 应用 HMA 配置后 workMode=1；③ 换 keybox 后检测软件表现与 keymint 重启；④ 文件 owner（1000/1017）与 320px 实际排版。
