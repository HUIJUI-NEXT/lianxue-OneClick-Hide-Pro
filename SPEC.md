# 一键隐藏 Pro v2.1 fix 全量版 — 开发规格（Single Source of Truth）

> 本文件是模块核心、WebUI、测试三条线的唯一契约。凡与本文件冲突的实现，以本文件为准；需要变更契约时先改本文件并在群里说明。

## 1. 目标

把用户给的「一键隐藏」骨架（`index.html` v2.1）升级为 **一键隐藏 Pro v2.1 fix 全量版**：
一个 KernelSU / Magisk / APatch 通用的一体化隐藏模块，内置并一键部署 4 个核心组件：

| 组件 | 模块 id | 内置 zip | 作用 |
|---|---|---|---|
| Zygisk Next | `zygisksu` | `zips/zygisk_next.zip` | Zygisk 框架（其他组件的前置） |
| HMA-OSS | `hma_oss_zygisk` | `zips/hma_oss.zip` | 应用列表隐藏（Zygisk 系统服务，不需要 LSPosed） |
| LSPosed | `zygisk_lsposed` | `zips/lsposed.zip` | Xposed 框架（可选基础设施） |
| OhMyKeymint | `oh_my_keymint` | `zips/ohmykeymint.zip` | KeyMint/TEE 伪造 + keybox + props 加固 |

外加本模块本身的 WebUI 控制台，做到：
- **隐藏性加强**：HMA 应用列表隐藏（预设 root_apps / detector_apps / xposed / sus_apps + 安装来源隐藏 + 开发者选项伪装）、Zygisk Next 匿名内存 / 内置 linker / denylist 策略、keybox 替换、KernelSU feature（若支持）、无线调试开关（默认关，谨慎）。
- **稳定性加强**：所有写操作先备份、原子/幂等、锁、超时、失败不破坏旧配置、绝不自动重启、绝不删用户数据。
- **丰富**：总览评分、组件状态/安装/升级、隐藏配置向导、target 选择器、keybox 管理、配置备份/恢复/导出、日志实时查看、自检、检测软件库、高级文件编辑。
- **美化**：暗色赛博玻璃拟态 UI，动效、图表、图标、响应式，全离线、零 CDN。

## 2. 工程结构与写作用域（禁止越界写）

```
/root/workspace/lxpro/
├── SPEC.md                  # 本文件（Lead 维护）
├── module/                  # 模块源码树 = 待打包内容
│   ├── module.prop          # Lead
│   ├── customize.sh         # Lead
│   ├── service.sh           # Lead
│   ├── action.sh            # Lead
│   ├── uninstall.sh         # Lead
│   ├── bin/lib.sh           # Lead
│   ├── bin/lx.sh            # Lead
│   ├── data/detector-apps.ini   # Lead（QA 可提 patch）
│   ├── data/keybox-default.xml  # Lead（用户自带 keybox）
│   ├── zips/*.zip           # Lead（四个组件原包，不可改动）
│   ├── docs/*.md            # QA
│   └── webroot/**           # ui-dev（index.html / style.css / app.js / assets/*）
├── tests/**                 # QA（fixtures、测试脚本、报告）
├── research/**              # QA/Lead 只读研究资料
├── docs/**                  # QA（对外使用说明、版本记录）
└── package/                 # Lead（最终 zip + sha256）
```

- 写作用域外只读。需要动别人的文件 → 发消息给 Lead。
- Lead 负责 `module/{module.prop,customize.sh,service.sh,action.sh,uninstall.sh,bin/**,data/**,zips/**}` 与 `package/**`。
- ui-dev 只写 `module/webroot/**`。
- QA 只写 `tests/**`、`module/docs/**`、`docs/**`。

## 3. 模块信息

`module/module.prop`：

```
id=oneclick_hide
name=一键隐藏 Pro
version=v2.1 fix
versionCode=20100
author=LianXue
description=一键部署 Zygisk Next / HMA-OSS / LSPosed / OhMyKeymint；应用列表隐藏 · keybox · Root 痕迹加固 · 可视化控制台
```

- 模块安装路径固定 `/data/adb/modules/oneclick_hide`（WebUI 与脚本都按这个 id 定位）。
- 支持 Android 8.0+（API≥26），HMA-OSS/OMK 需 API≥29；arm64 模块（HMA-OSS 内置包为 arm64），非 arm64 在 customize.sh 直接 abort 并提示。
- 最低建议：Android 12+。

## 4. 运行时状态目录

`/data/adb/oneclickhide/`（脚本里 `LX_STATE`，默认该路径，测试可覆盖）：

```
config.ini            # 本模块配置（ini，见 §6.1）
hma_last.json         # 最近一次生成的 HMA config.json（用于开机自动应用）
state.ini             # 安装/应用/待重启等状态（脚本维护，UI 只读）
log/run.log           # 主日志（滚动：run.old.log）
log/boot.log          # 开机自动应用日志
log/jobs/<jobid>/     # 后台任务：cmd、log、status、pid
backups/<ts>_<topic>/ # 每次危险写前的备份
tmp/                  # b64 上传/临时文件
lock/                 # mkdir 锁
```

启动时 `lx.sh init` 保证目录、config.ini、log 存在；所有脚本必须幂等。

## 5. Shell 命令契约（`bin/lx.sh`）

调用方式（WebUI）：`sh /data/adb/modules/oneclick_hide/bin/lx.sh <command> [args...]`
- 脚本自行 `MODDIR=${0%/*}/..`，不要假设 cwd。
- 所有命令：成功 exit 0；失败 exit 非 0，最后一行输出 `ERR|<code>|<message>`。
- 普通过程输出：`LOG|<text>`（单行，不换行符）；WebUI 把它们当日志显示。
- 结构化数据：`[section]` 行 + `key=value` 行（value 可含空格，不可含换行；JS 按第一个 `=` 切分）。
- 列表项：`- item`，或用 `|` 分隔字段（如 `pkg|label|cat`）。
- 需要写多行文本（日志、配置）给 UI 时：输出 base64（单行）或原始文本（专用命令），见下。

### 5.1 只读命令

| 命令 | 输出 |
|---|---|
| `env` | `[env]` 段：`root`(kernelsu/magisk/apatch/unknown)、`rootVer`、`android`、`sdk`、`arch`、`device`、`model`、`moduleVersion`、`stateDir`、`boot`(0/1)、`pendingReboot`(0/1)、`autoApply`(0/1)、`webui`(1) |
| `cores` | 每个组件一段 `[core.zygisksu]` / `[core.hma_oss_zygisk]` / `[core.zygisk_lsposed]` / `[core.oh_my_keymint]`：`installed`、`active`、`enabled`、`version`、`versionCode`、`bundledVersion`、`bundledCode`、`updateAvailable`、`needsReboot`、`path`、`notes` |
| `hide` | `[hma]` workMode(0-4)、dataDir、configExists、configVersion、targets(数量)、lastBackup、service=`ok|loading|nohook|crashed|absent`；`[zn]` installed、policy、enforce、memory、linker、klog、statusRaw；`[omk]` installed、daemon、injector、keyboxPath、keyboxSha、keyboxAlg、keyboxDeviceId、keyboxEntries、keyboxRestartPending；`[ksu]` featuresSupported、features=逗号列表、selinuxHide、sulog、adbRoot、kernelUmount（无则空）；`[wireless]` adbWifi、adbEnabled、usbDebug（只读查询，不修改） |
| `detect` | `[installed]` `pkg|label|cat`；`[missing]` 同格式；`[summary]` installed=、total= |
| `apps` | 每行 `pkg`（`pm list packages -3`，排序去重） |
| `targets` | `[hmaTargets]` 每行 `pkg`：当前 HMA 配置里被本模块管理（有 scope 且应用了预设）的目标 |
| `keybox` | `[keybox]` path、exists、size、sha256、deviceId、algos、entries、certs、mtime；`[builtin]` path、size、sha256、deviceId、algos、entries |
| `files <dir> [ext]` | `[files]` 每行 `name|size|mtime`（仅普通文件，最多 200 条；`dir` 必须在白名单：`/sdcard`、`/storage/emulated/0`、`/data/adb/oneclickhide`、`/data/local/tmp`） |
| `job` | 见 §5.4 |
| `log <n>` | `[log]` 段：`path`、`size`，日志行以 `- ` 前缀直接放在该段内（最近 n 行，默认 60，只读 run.log） |
| `logclear` | 清空 run.log（先备份） |
| `logexport` | 导出日志到 `/sdcard/Download/一键隐藏/log-<ts>.txt`，输出路径 `[export] path=` |
| `config-get` | 原样输出 `/data/adb/oneclickhide/config.ini`（无 section 包装） |
| `b64-read <path>` | stdout 为纯 base64 单行（WebUI 直接 b64decode）；文件不存在输出空、exit 0；路径白名单见 §5.5，>1MB 拒绝，OMK keybox 拒绝读取 |
| `selfcheck` | `[item]` 每项：`id`、`name`、`status`(pass/warn/fail)、`detail`；最后 `[summary]` pass=、warn=、fail=、score= |

### 5.2 写操作（全部需先备份、幂等、加锁）

| 命令 | 行为 |
|---|---|
| `install <id|all>` | 用 root 管理器 CLI 安装内置组件：KernelSU→`ksud module install <zip>`；Magisk→`magisk --install-module <zip>`；APatch→`apd module install <zip>`；均已装且版本相同则跳过（`--force` 可强制）。每步 `LOG|`；HMA 安装后若 manager APK 未装则 `pm install --user 0 -r`。最后写 `state.ini pendingReboot=1`。必须是后台任务（见 §5.4）。 |
| `hma apply` | 把 `hma_last.json` 写入 HMA 运行配置：定位 `/data/misc/hide_my_applist_*`（唯一取第一个；若无则创建 `/data/misc/hide_my_applist_<16位随机小写>`，owner system:system 0700）；备份旧 config；in-place 写入（`cat tmp > config.json`）触发 HMA FileObserver 热重载；chown 1000:1000、chmod 600；等待≤6s 读 `status.json` 的 workMode 并回报 `[hmaApply] mode=`、`reloaded=`(0/1)。 |
| `hma dump` | stdout 为纯 base64（HMA 运行 config.json）；不存在输出空、exit 0 |
| `hma targets-refresh` | 扫描已安装应用，输出建议目标（`[target]` 每行 `pkg|reason`：detector/rootmanager/bank/game/手动），只读 |
| `zn set <memory|linker|denylist|enforce|klog> <value>` | 调 `/data/adb/modules/zygisksu/bin/zygiskd ...`（存在才做），写 state 记录；非法值拒绝 |
| `omk keybox <builtin|tmp|路径>` | 校验 XML（含 `<AndroidAttestation`、`<PrivateKey`、≤64KB）→ 备份旧 keybox → 写 `/data/misc/keystore/omk/keybox.xml`（chown 1017:1017 chmod 600）→ `touch /data/adb/omk/restart.all` → 记录 state；OMK 未安装则报错。 |
| `omk restart` | touch restart.all/restart.keymint，重启 keymint/injector 服务 |
| `omk config-get` / `omk injector-get` | 输出 `[config]` / `[injector]` 段的 path + data(base64) |
| `dnsl` | 无（保留） |
| `ksu feature <id> <0|1>` | 仅当 `ksud feature list` 支持该 id；否则 ERR。 |
| `wireless <0|1> [--all]` | 写 `settings put global adb_wifi_enabled <0|1>`；`--all` 时同时关 `adb_enabled`。危险操作，UI 必须二次确认。 |
| `denylist scan|apply` | Magisk 下用 `magisk --denylist add` 自动写入检测软件；KernelSU/APatch 输出清单与人工指引（mode=manual） |
| `b64-write <path> <b64>` | 白名单路径原子写（tmp→mv），自动备份同类旧文件，600 权限；单文件≤1MB；用于 keybox 粘贴、HMA 配置、注入配置、导出 JSON。 |
| `backups` | `[backups]` 每行 `id|epoch|sizeKB`，`[meta] count=`；配合 `restore <id>` |
| `jobs-clear` | 清空 `jobs/` 任务记录 |
| `keybox-builtin` | 等价 `omk keybox builtin` |
| `import <path>` | 导入 export 生成的配置包 JSON：先备份，提取 config 覆盖 config.ini，有 hma 字段则写 hma_last.json 并 hma apply |
| `backup` | 打包备份（tar.gz）：config.ini、state.ini、hma_last.json、HMA 运行配置、OMK keybox/配置、modules 快照、logs 尾 200 行 → `backups/<ts>_manual/`，输出 `[backup] id=`。 |
| `restore <id>` | 从备份恢复（恢复前先自动做一次 `backup`），危险，UI 二次确认。 |
| `export` | 导出「配置包」到 `/sdcard/Download/一键隐藏/config-<ts>.json`（含 config.ini 与 hma_last）。 |
| `import <path>` | 从配置包导入（校验字段），危险。 |
| `reboot` | `sync; svc power reboot`（仅 UI 二次确认后调用；脚本不做任何事前写入）。 |

### 5.3 开关

- `autoapply <on|off>`：改 config.ini。
- `profile <recommended|aggressive|custom>`：改 config.ini。
- `targets-set <pkg,pkg...>`：设置目标列表（空表示 detector 自动）。
- `presets-set <root_apps,detector_apps,xposed,sus_apps>`。
- `extras-set <pkg,pkg...>`。
- `keybox-builtin`：等同 `omk keybox builtin`。

### 5.4 后台任务（长操作）

- `job start <action> [args...]`：创建 jobid（`<ts>-<rand>`），`nohup sh bin/lx.sh __run <jobid> <action...> >/dev/null 2>&1 &`，立即输出 `[job] id= state=started`。
- `job-status <id> [offset]`：输出 `[jobStatus] state=running|done|failed code=0 size=N`；若 `state!=running` 且 `[jobLog]` 独立命令读取内容。
- `job-log <id> <offset>`：输出 `[jobLog] next=<新offset>` + `- ` 行（原始日志行）。UI 轮询 offset 递增，实现滚动日志。
- 超时保护：install 单组件 `timeout 300`；job 超过 15 分钟无输出视为 `failed`（脚本写 status 时判断）。
- job 状态文件：`jobs/<id>/state`（`running|done|failed`）、`code`、`log`、`cmd`、`pid`。

### 5.5 路径白名单（已存在目标需 realpath 后二次校验，拒绝软链逃逸）（b64-read/b64-write/files/import）

允许前缀：
`/sdcard/`、`/storage/emulated/0/`、`/data/adb/oneclickhide/`、`/data/local/tmp/`、
`/data/misc/hide_my_applist_`、`/data/misc/keystore/omk/`、`/data/adb/omk/`、`/data/adb/modules/`、`/data/data/org.frknkrc44.hma_oss/`。
禁止 `..` 路径穿越；路径必须绝对路径；解析后 `realpath` 再校验（目标不存在时校验父目录 + basename 不含 `..`）。

### 5.6 日志格式

`[2026-11-28 21:00:01] [INFO] message` 写 `run.log`；`LOG|` 输出同时写日志。错误 `[ERROR]` 并附 code。日志滚动：>512KB 时 `mv run.log run.old.log`。

## 6. 数据格式

### 6.1 config.ini（本模块配置，纯 ini，键=值，无 section）

```
autoApply=0
profile=recommended
targets=                      # 逗号分隔；空=自动（所有已装 detector）
presets=root_apps,detector_apps,xposed,sus_apps
settingsPresets=dev_options
extras=
znMemory=anonymous            # anonymous|default（默认 anonymous）
znLinker=0                    # 0/1，默认 0（兼容优先）
znEnforce=                    # 空=不改；disabled|enabled|just_umount
ksuSelinuxHide=0
ksuSulog=0
omkKeyboxBuiltin=1            # 是否在应用配置时把内置 keybox 装上（1/0）
hideInstallSource=1
```

- 脚本读取用 `sed`/`awk`（值不含空格时）；UI 通过 `config-get` 读、通过具体 set 命令改。

### 6.2 state.ini（脚本写，UI 只读）

```
pendingReboot=0
installedCores=zygisksu,h...
lastApplyHma=2026-11-28T21:00:00
lastInstall=...
lastBackup=...
```

### 6.3 HMA 配置合并规则（由 WebUI 的 JS 执行，Shell 只负责写）

UI 读 `hma dump`（base64→JSON）得到现有配置（可能不存在 → 用默认骨架），然后：
1. 顶层保留未知字段；确保 `configVersion` 为 int（取现有值，否则 95）；`detailLog=false`、`errorOnlyLog=true`、`maxLogSize=256`、`forceMountData=true`、`skipSystemAppDataIsolation=true`；`altAppDataIsolation=false`、`altVoldAppDataIsolation=false`、`disableActivityLaunchProtection=false`（保守）。
2. `templates`/`settingsTemplates`/`disabledHooks`/`ignoredPackagesForPresets`/`defaultConfig` **原样保留**。
3. 目标应用集合 T = 配置的 `targets`（空则=已装 detector）∪ 手动列表。
4. 对每个 t∈T：`scope[t]` 合并：
   - `useWhitelist=false`、`excludeSystemApps=true`
   - `hideInstallationSource=true`（config `hideInstallSource=1`）
   - `hideSystemInstallationSource=true`
   - `applyPresets` = config presets（去重）
   - `applySettingsPresets` = config settingsPresets（如 `dev_options`）
   - `applyTemplates` 保留原有 + 我们的（通常空）
   - `extraAppList` 保留原有 ∪ `extras`（如 HMA 自身、用户补充）
   - 其余字段保留/默认
5. 生成 JSON 写入 `hma_last.json`（b64-write），再调 `hma apply`；UI 在成功前不改 config.ini。
6. 备份由 shell 的 `hma apply` 自动做。

目标应用选择器数据：`detect`（已装检测软件）、`apps`（第三方应用列表）、`files` 不涉及。

### 6.4 detector-apps.ini（内置检测软件库）

格式（`|` 分隔）：
```
pkg|显示名|分类|来源
icu.nullptr.applistdetector|Applist Detector|应用列表|内置检测包
com.zhenxi.hunter|Hunter|综合检测|内置检测包
luna.safe.luna|Luna|环境检测|内置检测包
icu.nullptr.nativetest|Native Test++|Native|内置检测包
com.envdetector|小骨检测|环境检测|内置检测包
com.chunqiunativecheck|春秋 Native Check|Native|内置检测包
...（HMA detector_apps 预设里的其余常见包，分类 root/环境/完整性）
```
分类取值：`应用列表`、`环境检测`、`Native`、`完整性`、`Root`、`Root管理器`、`Xposed`、`其他`。

### 6.5 keybox

- 内置：`data/keybox-default.xml`（用户提供，5.7KB，EC keybox）。
- 校验：XML 含 `<AndroidAttestation`、`<Keybox`、`<PrivateKey`、`<Certificate`，≤64KB。
- 安装目标：`/data/misc/keystore/omk/keybox.xml`，`chown 1017:1017`、`chmod 600`，备份旧文件到 `backups/<ts>_keybox/`。
- 重启：`touch /data/adb/omk/restart.all`（脚本存在才做），UI 提示「keymint 服务将在数秒内重启，注入器约 1-2 分钟生效」。

## 7. 安全 / 稳定性红线

1. **绝不自动重启**；重启只能由用户在 UI 二次确认后触发。
2. **绝不删除用户数据**；只改本模块状态、HMA 配置、OMK keybox、系统 settings（用户显式操作）。
3. 每次改 HMA 配置 / keybox / 系统设置之前：备份到 `backups/`；改失败自动回滚（尽量）。
4. 所有外部命令加 `timeout`（300s）；所有循环有上限；不使用无限 wait。
5. 组件安装严格顺序：`zygisksu` → `hma_oss_zygisk` → `zygisk_lsposed` → `oh_my_keymint`；单组件失败不中断后续，最后汇总（部分失败给明确原因 + 重试按钮）。
6. 任何脚本都不得在无 root 时破坏系统；检测 `/data/adb` 可写。
7. 危险开关（无线调试、KernelSU feature、清空日志、恢复备份）必须 UI 二次确认；`reboot` 必须输入/确认。
8. 不改 `module.prop` id；不写 `disable`/`remove` 标记；不碰其他模块目录（只读状态查询）。
9. 日志不记录 keybox 私钥内容；`b64-read` 不用于回显 keybox 私钥给 UI（keybox 详情只显示摘要）。

## 8. WebUI 规格（ui-dev）

### 8.1 技术约束

- 文件：`module/webroot/index.html` + `style.css` + `app.js` + `assets/*`（SVG/内联）。**不得**引用任何外网资源（CDN/字体/头像）。
- 纯原生 HTML/CSS/JS（ES2019 语法，Chrome/WebView 90+ 兼容）；不用框架、不用构建步骤。`app.js` 用 IIFE 或 `'use strict'`，`node --check` 通过。
- 桥接层（关键）：不要依赖 npm 包，直接实现：
  ```js
  function exec(cmd) {
    return new Promise((resolve, reject) => {
      if (typeof ksu === 'undefined') return reject(new Error('not-in-webui'));
      const cb = '__lx_cb_' + (++cbid);
      window[cb] = (errno, stdout, stderr) => { delete window[cb]; resolve({errno, stdout, stderr}); };
      try { ksu.exec(cmd, '{}', cb); } catch (e) { delete window[cb]; reject(e); }
    });
  }
  ```
  兼容 `ksu.exec` 不存在时进入演示模式；`ksu.toast` 可用则用之，否则自绘 toast。
- 所有来自 shell 的内容必须转义后再插入 DOM（禁止 innerHTML 拼接未转义文本；需要富文本时用 createElement/textContent）。
- 演示模式：URL 带 `?demo=1` 或 3 秒内探测不到 `window.ksu` → 使用内置 mock 数据（真实感：评分 86、4 组件已装、HMA workMode=1 等），顶部显示「演示模式 · 仅界面预览」，写操作仅弹 toast 不执行。便于在浏览器直接打开预览。
- 尺寸：手机竖屏为主，兼容 320–900px；`padding` 结合 `env(safe-area-inset-*)`；底部导航固定；滚动仅在内容区。
- 性能：首屏骨架 → 数据加载后渐显；避免同时 60fps 动画 + 大量重排；`prefers-reduced-motion` 时关闭动画。
- 无 `:has()`、无 `dvh` 依赖（可加 fallback）、无外部字体。

### 8.2 视觉语言

- 暗色赛博玻璃：背景 `#060913` + 两层径向渐变（靛蓝 `#5B7CFF`、青 `#3FE0C5`，透明度 ≤0.18）+ 细微网格；卡片 `rgba(255,255,255,.045)`，边框 `rgba(255,255,255,.08)`，圆角 18–22px，`backdrop-filter: blur(16px)`。
- 主渐变 `linear-gradient(135deg,#6D8BFF,#43E3C8)`；危险 `#FF5C7A`；警告 `#FFC857`；成功 `#3FE0C5`；文字主 `#E8EEFF`、次 `rgba(232,238,255,.62)`。
- 字号：标题 20–24，卡片标题 15，正文 13–14，说明 11–12；数字用 `font-variant-numeric: tabular-nums`。
- 图标：内联 SVG symbol（shield/eye-off/cube/key/layers/terminal/refresh/download/upload/power/bug/check/warn/x/info/chevron/spark/settings/device/cpu/lock），统一 1.5 线宽。
- 动效：页面切换 180ms 淡入上移；卡片 stagger 30ms；按钮按下缩放 0.97；状态点呼吸；评分环加载时 stroke 动画；骨架 shimmer。
- 主题：默认暗色；可选浅色（右上角图标切换，localStorage 记忆）。浅色为柔和白灰+同色系强调，不要纯白刺眼。
- 空状态/错误状态/加载状态必须有专门 UI（不能白屏或 undefined）。

### 8.3 结构

顶栏：`logo + 一键隐藏 Pro`、右侧：设备芯片（`Android 15 · arm64`）、刷新、更多菜单（导出配置/导入配置/备份/恢复/清空日志/关于）。
底部导航（5）：`总览`、`组件`、`隐藏`、`工具`、`关于`。
内容区顶部可选「待重启条」「演示模式条」「错误条」。

**页面 1 总览**
- Hero：大评分环（0–100，按 selfcheck 计算，颜色按分数段）、`隐藏评分`、`状态：良好/需处理`、副标题（root 实现 + 设备）。
- 快捷操作 4 个（图标+文字）：`一键补装`、`一键应用隐藏`、`运行自检`、`重启设备`（危险样式）。
- 组件状态 4 卡（ZN/HMA/LSPosed/OMK）：图标、名称、状态胶囊（运行中/已安装待重启/未安装/未启用）、版本、右侧箭头 → 组件页。
- 检测软件卡：已装检测软件 `x/6`，列出前 3 个 + 「去自检」，点击项可 `打开`。
- 最近日志 3 行 + 查看全部。

**页面 2 组件**
- 顶部说明卡：当前 root 实现、安装顺序、总大小。
- 4 个可展开卡：状态/版本对比（内置 vs 已装）/路径/操作按钮（安装/升级/打开、打开管理界面、查看日志）。
- LSPosed 卡额外：显示 Xposed 模块数（若 lspctl 可用）+ 「打开 LSPosed」。
- HMA 卡额外：「打开 HMA 管理器」、workMode 状态。
- OMK 卡额外：「打开 OhMyKeymint WebUI」说明（本 WebUI 不能跳转，显示模块页路径提示）。
- 底部：`一键补装缺失组件`（后台任务 + 实时日志面板 + 结果徽章 + 需重启提示）。
- 安装任务面板：出现时覆盖半屏（或卡片展开），显示进度步骤 4 行（pending/running/done/failed）+ 实时日志滚动 + 完成后「重启生效」按钮。

**页面 3 隐藏**
- 顶部：隐藏评分小环 + 一句话结论（读 `hide` 段）。
- 卡片 A「应用列表隐藏（HMA-OSS）」：目标应用选择（默认=检测软件自动，可切「全部第三方」「自定义」）；预设 chips（root_apps/detector_apps/xposed/sus_apps 可多选，默认全选+说明）；开关：隐藏安装来源、开发者选项伪装（dev_options）；`应用隐藏配置`（主按钮）→ 生成→写入→回报即时生效/重启。摘要行：当前目标数、HMA workMode、最近应用时间。
- 卡片 B「Zygisk Next 强化」：内存方式（匿名/默认）、内置 linker、denylist 策略、klog 开关；逐项保存并 toast；显示 ZN 状态原文（折叠）。
- 卡片 C「Keybox（OhMyKeymint）」：当前 keybox 摘要（DeviceID 前 8 位、算法、条目/证书数、SHA 前 12 位）；`使用内置 keybox`、`从手机存储选择（列 /sdcard/Download + /sdcard 的 xml）`、`粘贴 XML`（文本域，前端校验 XML 后 base64 上传）；操作前确认。成功后提示。
- 卡片 D「系统加固（可选）」：KernelSU features（若支持，开关：selinux_hide / sulog / adb_root，带说明与风险）、无线调试开关（默认关；红色风险说明「会断开 DSH ADB」；二次确认）。
- 卡片 E「自定义隐藏名单」：extras 多选/输入（包名），chip 展示。

**页面 4 工具**
- 配置卡片：开机自动应用（开关 + 说明）、配置方案（推荐/激进/自定义）、导入配置/导出配置/备份/恢复（列表弹窗）。
- 日志卡片：级别过滤（全部/信息/警告/错误）、自动刷新开关、清空、导出、「复制」。
- 高级卡片：HMA 配置查看（只读 JSON 美化，`hma dump`）、OMK injector.toml 只读查看、当前 state.ini、重新初始化状态目录。
- 维护卡片：清空任务记录、重建 HMA 备份、重启相关服务（keymint 重启）。

**页面 5 关于**
- 版本信息、组件版本清单、内置检测软件库说明、使用方法 4 步（刷入→重启→补装→应用隐藏）、FAQ（HMA 即时生效 vs ZN/OMK 需重启、keybox 风险、模块卸载会怎样、LSPosed 需要联网申请 license）、免责声明、「复制诊断信息」按钮（汇总 env/errors 到剪贴板或 toast）。

### 8.4 交互与状态

- 全局单例 store：`{env, cores, hide, detect, apps, keybox, config, logs, job}`；`refreshAll()` 并行（Promise.all）调用只读命令，失败单项降级并显示「部分数据获取失败」。
- 后台任务：`job start` → 每 700ms `job-status` + `job-log offset`，日志实时追加；任务完成显示 `done/failed` + 结果行；失败给「重试」「复制日志」。
- 所有写操作：loading 态按钮（spinner + 禁用）、成功 toast + 自动刷新相关数据、失败 modal（显示 stderr/最后 20 行 + 复制）。
- 确认弹窗：危险操作（重启、恢复、清空、关无线调试、KSU feature 修改）必须确认，文案明确后果；重启需点击「确认重启」按钮（不做输入框，保持手机体验）。
- 键盘/滚动：不出现横向滚动；长文本（日志/JSON）用 `<pre>` + 自动换行。
- 可访问性：按钮 ≥44px 高，图标按钮 aria-label，颜色对比 ≥4.5:1（正文）。

### 8.5 自测要求

- `node --check app.js`、`node --check` 内联脚本分开文件则不必；HTML 结构用简单校验（无未闭合标签可用 `node` + 正则粗检或 HTMLHint 若有）。
- 在 `?demo=1` 下所有页面可切换、所有按钮有反馈、无 JS 报错（用 jsdom 冒烟测试：`npm i jsdom` 若可用，脚本放 `tests/ui-smoke.mjs`，由 QA 编写；ui-dev 保证不依赖网络）。
- 无外部请求（`grep -E 'https?://' webroot/**` 为空，注释除外）。
- 不得包含 `eval`、`innerHTML` 拼接未转义数据。

## 9. 测试与验收

- Shell：`shellcheck -s sh` 通过（可屏蔽合理项）；`sh -n` 通过。
- 测试环境：`tests/` 提供 fake root：用 `LX_STATE`、`LX_MODS`、`LX_MISC`、`LX_OMK` 等环境变量重定向；`PATH` 前置 `tests/fakebin/{getprop,ksud,magisk,pm,settings,am,svc,reboot}` 桩程序，记录调用并返回可控结果；fixtures：HMA config 样例、keybox、模块目录树。
- QA 必测用例：env/cores/hide/detect 输出格式、install 缺依赖/重复安装/失败汇总、hma apply（有/无 dataDir、write 失败回滚）、keybox 校验（合法/非法/超大）、b64-read/write 白名单（含 `..` 攻击）、job 生命周期、日志滚动、自检评分、卸载脚本不删用户数据、路径含空格/中文。
- 打包验收：zip 可被 KernelSU 安装（结构：module.prop + customize.sh + bin/ + webroot/index.html + zips/ + META-INF）；`unzip -t` 通过；体积 < 60MB；`customize.sh` 在模拟环境（fake）跑通。
- QA 产出：`tests/REPORT.md`（用例表、结果、发现的 bug + 复现命令），bug 交给 Lead 修。

## 10. 交付物

1. `dist/一键隐藏Pro-v2.1-fix-全量包.zip` + `dist/一键隐藏Pro-v2.1-fix-源码.zip` + `dist/SHA256SUMS`。
2. 预览：`module/webroot/index.html?demo=1` 可直接浏览器打开（说明在 docs/）。
3. `docs/使用说明.md`（安装 4 步、功能说明、FAQ、风险与免责声明）。
4. `docs/CHANGELOG.md`（v2.1 fix 相对 v2.1 的改动清单）。
5. `/sdcard/Download/DSH-Go/` 放最终 zip + 说明，供用户直接刷入。
