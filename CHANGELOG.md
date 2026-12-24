# Changelog

## [Unreleased]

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

### Changed

- 校验问题从字符串改为结构化记录（模块、参数名、说明）。
- 删除旧入口 `casting.rkt`。
