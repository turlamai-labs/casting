# Changelog

## [0.3.0] - 2026-12-24

### Added

- `set`：就地修改一个参数或一个表的字段，只替换该条目的字符，注释与排版保留；文件里没有的参数或字段按缩进补到所属模块段或实例末尾；写回前重新校验，目标条目有问题返回 `invalid-value` 且不写文件。
- `diff`：两份配置的结构化差异（`added`、`removed`、`changed`），按含默认值的有效值比较参数、实例和字段。
- 配置解析记录每个条目的位置（行列与字符偏移），`config.rkt` 新增 `parse-text` 与 `place-of`。
- 错误码新增 `unknown-target`、`invalid-value`。

## [0.2.0] - 2026-12-24

### Added

- 仓库基础：专有许可、配置文件格式说明、CI。
- 参数模式（`casting/schema.rkt`）：Can、Dcm、Dem 三个模块的标量参数，含 C 宏名、类型、默认值和范围。
- 命令行：`version`、`check`、`generate`。
- 生成 `<Module>_Cfg.h`：布尔值生成为 `STD_ON` / `STD_OFF`，整数值带 `U` 后缀，枚举值生成为对应的 C 宏。
- 操作表 `casting/core.rkt`：`version`、`check`、`generate`、`explain` 四个操作，结构化输出与错误码（`config-unreadable`、`config-invalid`、`invalid-config`、`unknown-module`、`unknown-parameter`、`write-failed`）。
- 命令行改为 `casting-cli`：基于家族库 `keel/cli`，参数 `key=value`，输出 JSON，退出码 0 成功 / 1 操作失败 / 2 命令行写错。
- 参数模式新增每个参数的含义说明，`explain` 按模块和参数查询。
- CI 安装固定提交的 keel，并运行命令行入口。
- 配置表：CanTp 的 `channel`、`rx-sdu`、`tx-sdu`，含字段类型、默认值、引用和跨字段规则；生成 `CanTp_Cfg.h/.c` 的表数组、计数宏、实例标识宏和根结构。
- `explain` 输出表的字段说明。
- 校验问题带文件位置（`line`、`column`，从 1 起），未知或引用错误的名字附上“did you mean”最近合法名。
- MCP 服务器 `casting-mcp.rkt`（stdio，基于 `mcp-stdio`）：操作表里的每个操作是一个工具，参数、输出、错误码与命令行一致。
- `docs/agent.md`：agent 使用约定（入口、工作流、输出与权限）。

### Changed

- 校验问题从字符串改为结构化记录（模块、参数名、说明）。
- 删除旧入口 `casting.rkt`。
