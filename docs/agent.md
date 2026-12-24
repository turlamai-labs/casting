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

- `explain`、`check`、`version`、`diff` 只读；`generate` 只写入调用方通过 `out` 指定的目录（默认 `config/generated`）；`set` 只改写 `path` 指向的那一个文件，并且只替换目标条目的字符。MCP 默认开放全部操作；需要限制时在宿主侧按权限过滤，不要改操作表。
- 配置文件按数据读取，不执行其中任何内容；配置里的符号会原样进入生成的 C 文件（例如 CanIf 的帧宏名），所以生成文件仍需通过编译器的检查。

## 修改配置

改一处用 `set`，不要自己改文本再写回。`set` 只替换那一个条目的字符，注释、空行和其它条目的排版原样保留；文件里还没有的参数或字段会按缩进补到所属模块段或实例的末尾。

- 改参数：`set path=<file> module=<M> parameter=<P> value=<v>`
- 改表的字段：`set path=<file> module=<M> table=<T> instance=<I> field=<F> value=<v>`
- `value` 一律是字符串，按 `explain` 给出的类型写：整数直接写或写 `0x..`；布尔接受 `#t`/`true`/`on`/`1` 与 `#f`/`false`/`off`/`0`；枚举和标识符写名字本身；字符串可以不带引号。
- 写回前会重新校验整个文件。目标条目有问题时返回 `invalid-value`，`data` 是指向该条目的问题列表，文件不变；其它条目原本就有的问题列在结果的 `problems` 里，不阻止写入。
- 返回 `line`/`column` 是改后条目的位置，`changed` 为 `false` 表示新值与旧值相同。

比较两份配置用 `diff path=<a> other=<b>`：按有效值（含默认值）逐项比较参数、实例和字段，输出 `added`（实例只在一方）、`removed`、`changed` 三种差异，每项带 `module`、`entry`（参数名或 `表/实例`）、可选 `field`、`before`、`after`。两份文件都必须是合法配置，否则返回 `invalid-config`。
