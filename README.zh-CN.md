# Blueprint

私有的 `chassis` 基础软件栈配置工具，Racket 实现。读取一份 ECU 配置文件，按各模块的参数模式校验，然后生成栈编译时使用的 `<Module>_Cfg.h` 和 `<Module>_Cfg.c`。

**当前状态：阶段 0。** 只支持每个模块的一层标量参数；控制器、通道、帧、信号等多实例配置在后续阶段。现在还没有达到可用程度。

本仓库为专有软件，版权归 Ren Ji (ren.ji) 所有，保留所有权利。访问本仓库不构成任何许可，详见 `LICENSE.txt`。

## 用法

```bash
racket blueprint.rkt version
racket blueprint.rkt check examples/lidar-demo.rkt
racket blueprint.rkt generate examples/lidar-demo.rkt --out config/generated
```

也可以安装为包，得到 `blueprint` 命令：

```bash
raco pkg install --link <本目录>
blueprint check examples/lidar-demo.rkt
```

## 目录

| 路径 | 内容 |
| --- | --- |
| `blueprint/schema.rkt` | 参数模式：参数名、C 宏名、类型、默认值、范围 |
| `blueprint/config.rkt` | 配置文件的读取与校验 |
| `blueprint/generate.rkt` | 生成 `<Module>_Cfg.h` 和 `<Module>_Cfg.c` |
| `blueprint/main.rkt` | 命令行 |
| `examples/` | 合成的示例配置 |
| `docs/config-format.md` | 配置文件格式 |

## 测试

```bash
raco test blueprint/ test/
```
