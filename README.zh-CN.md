# Casting

开源的 `chassis` 基础软件栈配置工具，Racket 实现。读取一份 ECU 配置文件，按各模块的参数模式校验，然后生成栈编译时使用的 `<Module>_Cfg.h` 和 `<Module>_Cfg.c`。

**当前状态：阶段 1。** 支持各模块的标量参数和 Can、CanIf、PduR、CanTp、Dcm（协议行、会话、安全等级、DID、服务）的表；Dem 与 Com 的表在后续阶段。现在还没有达到可用程度。

本仓库按 Apache License 2.0 授权，见 `LICENSE`。可在该许可条款下使用、修改和分发本软件；软件不提供任何担保。

## 用法

命令行程序是 `casting-cli`。每条命令都输出 JSON：成功退出码 0，操作失败 1，命令行本身写错 2。

```bash
racket casting-cli.rkt version
racket casting-cli.rkt check path=examples/lidar-demo.rkt
racket casting-cli.rkt generate path=examples/lidar-demo.rkt out=config/generated
racket casting-cli.rkt explain module=CanTp
```

| 操作 | 输入 | 输出 | 权限 |
| --- | --- | --- | --- |
| `version` | — | 版本字符串 | 读 |
| `check` | `path` | 问题列表（模块、可选参数名、说明） | 读 |
| `generate` | `path`，可选 `out`（默认 `config/generated`） | 写出的文件列表 | 写 |
| `explain` | 可选 `module`、可选 `parameter` | 模块说明：每个参数和每个表的字段，含宏名、类型、默认值和含义 | 读 |

同一组操作以 Racket 操作表的形式放在 `casting/core.rkt`（`call-operation`），agent 和后续的桌面界面调用的就是命令行调用的那一份。也可以安装为包，得到 `casting` 命令：

```bash
raco pkg install --link <本目录>
casting check path=examples/lidar-demo.rkt
```

## Agent

`casting-cli --help` 以 JSON 输出整张操作表。每条问题都带出错条目的 `line`、`column`，并给出最接近的合法名字（`did you mean ...?`），agent 不读模式也能把配置改对；`explain` 就是模式本身。同一张表也通过 MCP（stdio）提供：

```bash
racket casting-mcp.rkt
```

工作流、输出约定和权限模型写在 `docs/agent.md`。

## 目录

| 路径 | 内容 |
| --- | --- |
| `casting/core.rkt` | 操作表：输入、输出、权限、错误码 |
| `casting/schema.rkt` | 参数模式：参数名、C 宏名、类型、默认值、范围、含义 |
| `casting/config.rkt` | 配置文件的读取与校验 |
| `casting/generate.rkt` | 生成 `<Module>_Cfg.h` 和 `<Module>_Cfg.c` |
| `casting/main.rkt` | 基于 `keel/cli` 的命令行适配层 |
| `casting-cli.rkt` | 可执行入口 |
| `examples/` | 合成的示例配置 |
| `docs/config-format.md` | 配置文件格式与命令行 |

## 测试

```bash
raco test casting/ test/
```
