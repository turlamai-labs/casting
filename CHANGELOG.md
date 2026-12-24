# Changelog

## [Unreleased]

### Added

- 仓库基础：专有许可、配置文件格式说明、CI。
- 参数模式（`blueprint/schema.rkt`）：Can、Dcm、Dem 三个模块的标量参数，含 C 宏名、类型、默认值和范围。
- 命令行：`version`、`check`、`generate`。
- 生成 `<Module>_Cfg.h`：布尔值生成为 `STD_ON` / `STD_OFF`，整数值带 `U` 后缀，枚举值生成为对应的 C 宏。
