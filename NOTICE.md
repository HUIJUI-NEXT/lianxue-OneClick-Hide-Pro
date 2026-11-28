# 第三方组件说明（Third-Party Notices）

「一键隐藏 Pro」是一个**集成/自动化模块**：它自己不实现隐藏，而是把社区里成熟的 4 个组件打
包，并提供一键部署、可视化配置、自检与恢复能力。本仓库只包含本项目的脚本、WebUI 与文档，
**不包含**下列组件的二进制文件（版权、体积、许可证与安全原因）。

| 组件 | 上游项目 | 许可证 | 在本项目中的角色 |
|---|---|---|---|
| Zygisk Next | [LSPosed/ZygiskNext](https://github.com/LSPosed/ZygiskNext) | GPL-3.0 | Zygisk 框架，其余组件的前置 |
| HMA-OSS | [frknkrc44/HMA-OSS](https://github.com/frknkrc44/HMA-OSS) | AGPL-3.0 | 应用列表隐藏（Zygisk 系统服务） |
| LSPosed | [LSPosed/LSPosed](https://github.com/LSPosed/LSPosed) | GPL-3.0 | Xposed 框架（可选基础设施） |
| OhMyKeymint | [qianxiao88/OhMyKeymint-R1](https://github.com/qianxiao88/OhMyKeymint-R1) | General License Agreement v4 + Oh My Keymint License | KeyMint/TEE 伪造、keybox 管理 |

- 各组件的版权归其作者所有；本项目仅做打包、安装顺序编排、配置注入与 UI 集成。
- 刷入包中的组件保持原样，未修改其代码；组件自身的许可证文件随组件包保留。
- 使用、分发、二次开发前请阅读并遵守各组件的许可证。
- 若你是组件作者且不希望你的作品被打包，请开 issue，我们会立即移除对应组件。

## 许可证原文

- 第三方组件许可证原文与说明：[`third_party_licenses/`](third_party_licenses/)
- Zygisk Next 上游未声明标准许可证，详见清单中的说明

## 本项目的许可证

本项目自身代码（模块脚本、WebUI、测试、文档）以 **GPL-3.0** 发布，见 [LICENSE](../LICENSE)。
选择 GPL-3.0 是为了与内置的 GPL 组件生态保持兼容；如果你只想引用其中一小段思路，注明出处即可。
