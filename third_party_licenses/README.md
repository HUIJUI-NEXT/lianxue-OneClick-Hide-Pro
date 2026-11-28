# 第三方组件许可证原文（Third-Party Licenses）

本目录存放「一键隐藏 Pro」内置/依赖的第三方组件的许可证原文与说明。
各组件的版权归其作者所有；本模块仅做打包、安装顺序编排与 UI 集成。

| 组件 | 上游项目 | 许可证 | 原文文件 |
|---|---|---|---|
| Zygisk Next | https://github.com/LSPosed/ZygiskNext | 上游仓库未声明 SPDX 许可证（无 LICENSE 文件） | 见下方说明 |
| HMA-OSS | https://github.com/frknkrc44/HMA-OSS | **AGPL-3.0** | `AGPL-3.0.txt` |
| LSPosed | https://github.com/LSPosed/LSPosed | **GPL-3.0** | `GPL-3.0.txt` |
| OhMyKeymint | https://github.com/qianxiao88/OhMyKeymint-R1 | General License Agreement v4 + Oh My Keymint License | `OMK-LICENSE.md`、`OMK-LICENSE-2.txt` |
| OhMyKeymint 内嵌第三方 | AOSP、Duck-ToolBox、Tricky-Addon-Update-Target-List、rkp-v1-oracle、zygisk-api-0BSD | Apache-2.0 / 0BSD 等 | `AOSP-Apache-2.0.txt`、`OMK-third-party/` |

## 关于 Zygisk Next

Zygisk Next 上游仓库（LSPosed/ZygiskNext）当前**没有声明标准开源许可证，也没有 LICENSE 文件**。
本模块按其官方发布包原样打包（未修改二进制），并保留其模块元信息与更新地址。
如果你是 Zygisk Next 的作者并希望调整分发方式，请开 issue，我们会立即移除对应组件或按你的要求处理。

## 本项目的许可证

本项目自身代码（模块脚本、WebUI、测试、文档）以 **GPL-3.0** 发布，见仓库根目录 `LICENSE`。

## 再分发提醒

- 如果你要二次分发本项目的刷入包，请一并保留本目录与 `NOTICE.md`。
- HMA-OSS 为 AGPL-3.0：修改其代码并通过网络提供服务时需按 AGPL 开源相应修改。
- 本目录只做合规信息汇总，不构成法律意见；商用/大规模分发前请自行确认许可证要求。
