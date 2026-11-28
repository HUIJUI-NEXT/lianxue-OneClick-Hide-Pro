# 测试说明

本目录是「一键隐藏 Pro」的**无真机**测试基线：用 fake-root 环境（桩程序 + 环境变量重定向）
跑契约测试与 WebUI 冒烟测试。

## 前置条件

```bash
# 1) 4 个第三方组件 zip（部分用例会用到；缺失时相关用例自动 SKIP）
bash scripts/prepare-components.sh

# 2) shellcheck（可选，但 CI 会跑）
sudo apt-get install -y shellcheck

# 3) jsdom（WebUI 冒烟）
npm install --prefix /tmp/lx-qa-node jsdom
```

> 仓库不包含第三方组件与 keybox。缺组件包时，`02-install` / 部分 `11-bundle` 用例会 SKIP，
> 其余 88 个用例中的大部分仍可运行。缺 `module/data/keybox-default.xml` 时，内置 keybox
> 相关用例会 SKIP。

## 运行

```bash
bash tests/run.sh               # 全量
bash tests/run.sh 03/           # 只跑 HMA 组
bash tests/run.sh env           # 只跑名字含 env 的用例
bash tests/run.sh --list        # 列出所有用例
bash tests/run.sh --pre         # 核心未就绪时的基线模式（缺 lx.sh 记 SKIP）
```

WebUI 冒烟：

```bash
JSDOM_PATH=/tmp/lx-qa-node/node_modules/jsdom node tests/ui-smoke.mjs
```

## 环境隔离

每个用例在独立沙箱 + 独立子 shell 中执行，全程通过环境变量重定向，**不会碰真机路径**：

| 变量 | 默认（真机） | 测试中指向 |
|---|---|---|
| `LX_ADB` / `LX_DATA` | `/data/adb` | `tests/tmp/cases/<case>/data/adb` |
| `LX_STATE` | `/data/adb/oneclickhide` | 沙箱内 |
| `LX_MODS` / `LX_MODS_UPDATE` | `/data/adb/modules(_update)` | 沙箱内 |
| `LX_MISC` | `/data/misc` | 沙箱内 |
| `LX_OMK_DIR` / `LX_OMK_STATE` | OMK 配置/状态目录 | 沙箱内 |
| `LX_SDCARD` / `LX_DOWNLOAD` / `LX_EXPORT_DIR` | 手机存储 | 沙箱内 |
| `LX_MODDIR` | 模块目录（由 `$0` 推导） | 仓库 `module/` |

`tests/fakebin/` 里是 `getprop / ksud / magisk / apd / pm / settings / am / cmd / pidof / timeout`
等桩程序，调用记录写到 `$FAKE_LOG`，行为由 `FAKE_ROOT_IMPL`、`FAKE_*_FAIL` 等变量控制。

## 写用例

1. 在 `tests/cases/NN-*.sh` 里 `register_test "NN/名称" tc_xxx`；
2. 函数内先 `require_lx`，需要第三方资源的再加 `require_bundle` / `require_builtin_keybox`；
3. 用 `lx_ok` / `lx_fail` / `assert_kv` / `assert_section` / `assert_owner_if_possible` 等断言；
4. 失败返回非 0 即 FAIL，`skip "原因"` 返回 77 即 SKIP。

## 注意

- **不要同时跑两个 `tests/run.sh`**：它们共用 `tests/tmp/cases` 沙箱名，会互相删除文件导致假失败。
- 测试不会修改真机任何路径；但测试里会执行 `chown 1000:1000` 等（proot 下可能失败，已用
  `assert_owner_if_possible` 自动跳过）。
- 最近一次完整回归结果见 [REPORT.md](REPORT.md)。
