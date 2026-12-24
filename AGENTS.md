# Blueprint agent contract

私有仓库。`chassis` 基础软件栈的配置工具（Racket）：读取一份 ECU 配置，校验后生成各模块的 `<Module>_Cfg.h` 和 `<Module>_Cfg.c`。

## 必读真源

- 参数模式：`blueprint/schema.rkt`。参数名、C 宏名、类型、默认值、取值范围只在这里定义，校验和生成都从这里取。
- 配置文件格式：`docs/config-format.md`。
- 配套代码栈：`turlamai/chassis`（私有，C）。本工具生成的宏必须与那边各模块头文件里的说明一致；两边改同一参数时在各自的 CHANGELOG 里登记版本对应关系。

## 硬性规则

- 配置文件按数据读取，不执行其中任何内容。
- 生成的文件只写入命令行指定的输出目录；测试生成的文件只写入临时目录。
- 不提交生成物和编译产物（`compiled/`、`config/generated/`）。
- 仓库里不出现任何公司的项目名、客户名、内部文档编号和真实的通信矩阵；示例配置一律是合成的。
- 开发走分支和 PR，CI 通过后合并到 `main`。

## 验证底线

```bash
raco test blueprint/ test/
racket blueprint.rkt check examples/lidar-demo.rkt
```

新增一个参数必须同时补：模式定义、一个合法值和一个非法值的测试。

## 常用命令

```bash
racket blueprint.rkt version
racket blueprint.rkt check <config>
racket blueprint.rkt generate <config> --out config/generated
```

## 提交说明

英文，祈使句，首行不超过 72 个字符，主题前缀 `schema:`、`cli:`、`generate:`、`docs:`、`ci:`。
