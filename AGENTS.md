# Casting agent contract

## 家族入口

- 使用 `tlai-product/SKILL.md` 定位当前任务规则（家族规范、共享 Racket Core 与 Keel 契约）。

## 定位

`chassis` 基础软件栈（`turlamai-labs/chassis`，开源，C）的配置工具，Racket 实现：读取一份 ECU 配置，按各模块的参数模式校验，生成 `<Module>_Cfg.h` 和 `<Module>_Cfg.c`。不解决 ARXML 导入导出、通信矩阵数据库管理；这些在路线里按需再加。使用者是配置 chassis 的工程师和替他们干活的 agent。

## 平台与入口

| 入口 | 技术栈 | 目录 | 状态 |
| --- | --- | --- | --- |
| agent 入口（CLI） | Racket + `keel/cli` | `casting-cli.rkt`（可执行名 `casting-cli`） | 可用：`version`、`check`、`generate`、`explain`、`set`、`diff`；表：Can、CanIf、PduR、CanTp |
| agent 入口（MCP） | Racket + `mcp-stdio` | `casting-mcp.rkt`（stdio） | 可用：与 CLI 同一张操作表，每个操作一个工具 |
| 桌面界面 | Glaze | `gui/` | 规划 |

核心用例都在 `casting/core.rkt` 的操作表上（用例名、输入结构、输出 JSON、权限）；CLI、MCP 与 GUI 都只是它的薄适配层，不单独持有逻辑。agent 的使用方式见 `docs/agent.md`：先 `explain` 问结构，新配置写文件，已有配置用 `set` 改一处、`diff` 比较两份，再 `check`、`generate`；只按错误码分支。

## 源码地图

- `casting/core.rkt` — 操作表 `casting-table` 与输出记录（问题、参数说明、生成文件、编辑结果、差异）；错误码也只在这里定义。
- `casting/schema.rkt` — 配置模式：标量参数，以及表（字段、C 结构、数组、标识宏前缀、跨字段规则）和根结构。校验、生成、`explain` 都从这里取。
- `casting/edit.rkt` — `set` 的文本编辑：按字符偏移替换一个条目，或在模块段/实例末尾按缩进补一个；值按类型转成配置文件的写法。
- `casting/diff.rkt` — `diff` 的比较：按有效值（含默认）比较参数、实例和字段。
- `casting/config.rkt` — 配置文件读取（保留每个条目的位置）与校验（参数、表实例、引用、表内重复键），输出 `problem` 列表。
- `casting/generate.rkt` — 渲染 `<Module>_Cfg.h` / `<Module>_Cfg.c`。
- `casting/main.rkt` — `keel/cli` 的 `operations-cli` 薄壳，不自写参数解析和 help。
- `casting-mcp.rkt` — `mcp-stdio` 把操作表列成 MCP 工具，不另写协议层。
- `docs/config-format.md` — 配置文件格式与命令行；`docs/agent.md` — agent 使用约定。

## 必须通过的验证

```bash
raco test casting/ test/
racket casting-cli.rkt check path=examples/lidar-demo.rkt
```

新增一个参数或表的字段必须同时补：模式定义（含 `doc`）、一个合法值和一个非法值的测试；新增一个表还要在 `docs/config-format.md` 和示例里出现；跨模块引用（如 PduR 引用 CanIf 的 PDU 宏）暂时不校验目标，Dcm 的 PDU 表进入配置后补上。新增一个操作必须同时补：`core.rkt` 表项与错误码、`test/core-test.rkt` 的表级测试和命令行测试（改配置的操作在 `test/edit-test.rkt`）、`docs/config-format.md` 与两份 README 的操作表。

## 家族契约

- 依赖 `keel`（`keel/cli`、`keel/operation`、`keel/schema`、`keel/error`），CI 固定到一个提交安装；`keel` 接口变了就跟着改，不在本仓包一层。依赖 `mcp-stdio` 的 `tools-from-operations` 暴露操作表，不手写 MCP 协议。
- CLI 不加载任何界面运行环境；GUI（Glaze）只能调用 `casting/core.rkt`，不得复制逻辑。
- 配置文件按数据读取，不执行其中任何内容；生成物只写入命令行指定的目录，测试只写临时目录。
- 不提交 `compiled/`、`config/generated/`；仓库里不出现公司名、客户名、内部文档编号和真实通信矩阵，示例一律合成。
- 公共文档英文默认，`*.zh-CN.md` 对等。

## 本仓不变式

- 配置文件按数据读取，不执行其中任何内容。
- agent 优先：任何新能力先进操作表（参数有类型、输出有结构、失败有稳定错误码和结构化 `data`），再由 CLI、MCP、GUI 适配；校验问题必须能让 agent 直接修——带文件位置，未知名字附最近的合法名。
- 生成的宏名、结构体成员顺序必须与 chassis 各模块头文件（`<Module>_Types.h`）一致；两边改同一参数时在各自 CHANGELOG 登记版本对应关系。
- 生成的 C 文件必须能对照配置文件阅读：数组按配置顺序，每个值带字段名注释；表名与字段名一律小写，不与参数名混淆。
- 开发走分支和 PR，CI 通过后合并到 `main`；提交说明英文、祈使句，前缀 `schema:`、`cli:`、`generate:`、`docs:`、`ci:`。

## 当前决策

- 工具名 casting、栈名 chassis、FBL 同仓放在 chassis `src/boot/`（见 chassis 仓库 AGENTS.md）。
