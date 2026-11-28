# 更新记录

## v2.1 fix（versionCode 20100，2026-11-28）

- 版本号升级：模块/WebUI 显示统一为 **v2.1 fix**（versionCode 20100）。
- 公开刷入包**内置维护者提供的 keybox**（公开共用，注意隐私与风控风险；可在 WebUI 换用自己的）。
- 包含 rev2 全部修复：WebUI 加载兜底与诊断页、安装判定加固（必须存在 module.prop）、
  补装自动等待开机完成、移除热刷入请求、installReport 组件状态。
- 建议：覆盖安装本包后**重启一次**再打开 WebUI。

## v2.0 Pro · rev2（2026-11-28 修复版）

针对真机反馈「WebUI 一直加载」与「补装要重启 2–3 次」的修复与加固：

- **WebUI 不再无限等待**：4 秒先渲染骨架；单条命令超时从 25s 降到 12s；加载失败显示
  「WebUI 加载失败」诊断页（可复制诊断信息 / 一键进入演示模式 / 重新加载）。
- **兼容更多管理器**：`ksu.exec` 支持回调、返回 Promise、以及两参数签名三种实现。
- **安装判定更严格**：组件必须存在 `module.prop` 才算已安装，避免安装中断留下的空目录
  被误判，从而反复「看起来装了但没生效」。
- **补装自动等待开机**：系统还没启动完时最多等 120 秒再安装，避免刚重启点补装必然失败。
- **移除热刷入请求**：刷完统一重启一次，避免不同管理器的热刷入差异导致 WebUI 打不开、
  组件状态错乱；行为更可预期。
- **安装报告**：完成时输出 `[installReport]`，标记每个组件 `active/staged/broken/missing`。
- 根管理器二进制识别增加 PATH 兜底（`ksud` / `magisk` / `apd`）。

## v2.0 Pro（versionCode 20000）

相对旧「一键隐藏」v2.1 骨架的整体重写版本。旧骨架只有单页 + 几个按钮；v2.0 Pro 是完整的模块 + 可视化控制台。

### 新增

- **一体化模块骨架**：KernelSU / Magisk / APatch 通用安装协议；`customize.sh` 校验组件包 sha256；`service.sh` 开机自动应用；`action.sh` 模块页状态摘要；`uninstall.sh` 只清理自身状态、保留用户数据与组件。
- **内置 4 个组件并一键部署**：Zygisk Next 1.5.3、HMA-OSS（Zygisk + UID）、LSPosed v2.2.1、OhMyKeymint R1；安装顺序固定、单组件失败不中断、最后汇总（ERR|22）、支持 `--force` 重装。
- **WebUI 控制台（5 页）**：总览 / 组件 / 隐藏 / 工具 / 关于；暗色赛博玻璃拟态、响应式、全离线零 CDN。
- **总览评分环**：基于自检 12 项计算 0–100 隐藏评分（`round(100×(pass+0.5×warn)/total)`）。
- **HMA 隐藏配置向导**：目标选择（检测软件自动 / 全部第三方 / 自定义）、预设多选、隐藏安装来源、开发者选项伪装、extras、保留未知字段的合并逻辑、即时生效。
- **keybox 管理**：内置 keybox、从手机存储选择、粘贴 XML；服务端校验标签与 64KB 上限；替换前备份；自动触发 keymint 重启。
- **Zygisk Next 强化**：匿名内存 / 默认内存、内置 linker、denylist 策略、klog 开关。
- **KernelSU feature**：selinux_hide / sulog / adb_root / kernel_umount（仅 KernelSU 3.x+ 支持时显示）。
- **denylist 辅助**：Magisk 自动写入排除列表；KernelSU / APatch 输出需手动排除的清单。
- **系统加固**：无线调试开关（默认关，需二次确认；可选同时关 USB 调试）。
- **后台任务与实时日志**：`job start/status/log`，增量偏移读取，15 分钟无输出自动判失败。
- **备份 / 恢复 / 导入 / 导出**：配置备份（config.ini、state.ini、hma_last.json、HMA 运行配置、keybox、日志尾）；一键恢复；JSON 配置包导出到 `/sdcard/Download/一键隐藏/`。
- **日志系统**：统一格式 `[时间] [级别] 消息`；512KB 滚动；清空先备份；导出诊断。
- **自检**：12 项固定检查（env.root / files.bundle / cores.installed / cores.active / hma.service / hma.config / hma.targets / keybox / zn.hardening / omk.service / detect.coverage / state.pending），pass/warn/fail + 评分。
- **内置检测软件库**：45 个 detector 类型 + 13 个管理器/框架类型（HMA、LSPosed、Magisk Manager 等），用于目标推荐与覆盖度自检。
- **演示模式**：`?demo=1` 或检测不到 WebUI 桥接时使用内置 mock 数据，写操作仅提示，便于浏览器预览。
- **安全与稳定**：所有写操作加锁、原子写、先备份；路径白名单（拒绝 `..`、相对路径、`realpath` 软链逃逸）；`b64-read` 拒绝回显 keybox 私钥；绝不自动重启、绝不删除用户数据。

### 变更

- 模块 id 固定为 `oneclick_hide`，安装路径 `/data/adb/modules/oneclick_hide`。
- 运行时状态目录统一为 `/data/adb/oneclickhide/`（config.ini / state.ini / hma_last.json / log / backups / jobs / tmp / lock）。
- WebUI 桥接改为标准 `ksu.exec` + Promise 封装，兼容 KernelSU / Magisk 容器。
- 组件版本信息改由构建时生成的 `data/cores.ini` 提供（避免运行时依赖 unzip）。
- 日志、错误、结构化数据统一为 `LOG|` / `ERR|code|msg` / `[section]` + `key=value` 协议。

### 修复 / 已知限制

- Zygisk Next / HMA / LSPosed / OhMyKeymint 的安装需要重启后才生效；HMA 配置可即时生效。
- LSPosed 首次激活可能需要联网申请 license。
- 非 arm64 设备不支持（内置组件包仅 arm64）。
- 使用第三方 keybox 存在风险，详见 `docs/使用说明.md` 第 5 节。

### 测试与文档

- 新增 `tests/`：fake-root 离线测试环境（fakebin + fixtures）、88 个契约/边界/安全用例、`tests/REPORT.md` 用例表与 bug 清单。
- 新增 `docs/使用说明.md`、`module/docs/快速上手.txt`。
