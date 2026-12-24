# Agent 使用约定

本文件告诉 agent 如何在不读源码的情况下把 casting 用对。所有内容都能用命令行或 MCP 验证；以工具输出为准，不以本文为准。

## 入口

| 入口 | 启动 | 适用 |
| --- | --- | --- |
| CLI | `racket casting-cli.rkt <operation> key=value` | 脚本、CI、一次性修改 |
| MCP | `racket casting-mcp.rkt`（stdio） | 常驻会话，agent 自己发现工具 |

两个入口调用的是同一张操作表 `casting/core.rkt`：参数、输出、权限、错误码完全一致。`racket casting-cli.rkt --help` 输出整张表的 JSON，包含每个操作的描述、参数类型和可能错误码。

## 工作流

1. **先问结构，不要猜**：`explain module=<M>` 返回该模块每个参数、每张表和每个字段的类型、默认值和含义；`explain module=<M> parameter=<P>` 只看一项。写配置前先查，不要凭记忆写参数名。
2. **写配置**：按 `docs/config-format.md` 的格式写一个 `.rkt` 文件。配置文件是纯数据，不会被求值。
3. **校验**：`check path=<file>`。返回空数组表示合法；每一项问题都带 `module`、`parameter`、`message`、`line`、`column`。`message` 里的 “did you mean X?” 是编辑距离最近的合法名字，直接采信。
4. **生成**：`generate path=<file> out=<dir>`。只有配置没有任何问题时才写文件；否则返回 `invalid-config`，`data` 里是同一套问题。
5. **读结果**：生成的 C 文件按配置顺序排列，每个值后面注释它在配置里的字段名；`explain` 里的 `macro` 就是生成文件里出现的宏。

## 输出约定

- 所有输出都是 JSON，键按字节序排序；同一输入在同一版本下的输出逐字节相同，可以直接比较或缓存。
- 成功退出码 0，操作失败 1，命令行写错 2。
- 失败时输出 `{"error":{"code","message","data"}}`。`code` 是稳定的字符串，`data` 是结构化信息（例如 `invalid-config` 带问题列表，`unknown-module` 带已知模块名）。只按 `code` 分支，不要解析 `message`。

## 权限与信任边界

- `explain`、`check`、`version` 只读；`generate` 写文件，并且只写入调用方通过 `out` 指定的目录（默认 `config/generated`）。MCP 默认开放全部操作；需要限制时在宿主侧按权限过滤，不要改操作表。
- 配置文件按数据读取，不执行其中任何内容；配置里的符号会原样进入生成的 C 文件（例如 CanIf 的帧宏名），所以生成文件仍需通过编译器的检查。

## 修改配置

当前版本只读配置，不提供“改一处”的操作。agent 修改配置的方式是：读文件、改文本、再 `check`。保留注释和排版由调用方负责。`set`（改一个参数或字段并保留注释）与 `diff`（两份配置的结构化差异）在路线里。
