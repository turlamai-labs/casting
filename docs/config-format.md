# 配置文件格式

配置文件是一个文本文件，内容是一个 S 表达式，按数据读取，不执行任何内容。

## 结构

```racket
(ecu <ECU 名>
  (module <模块名>
    (<参数名> <值>)
    ...)
  ...)
```

- ECU 名是符号，以字母开头，只含字母、数字、`-`、`_`。
- 模块名与 chassis 的模块名一致（`Can`、`Dcm`、`Dem`……），每个可配置模块都必须出现，哪怕没有写任何参数。
- 参数名与 `blueprint/schema.rkt` 里的名字一致；没写的参数取默认值。

## 值的类型

| 类型 | 写法 | 生成结果 |
| --- | --- | --- |
| 布尔 | `#t` 或 `#f` | `STD_ON` 或 `STD_OFF` |
| 整数 | 十进制整数，须在范围内 | `(500U)` |
| 枚举 | 符号，须是列出的选项之一 | 对应的 C 宏名 |
| 字符串 | 非空字符串 | 带引号的 C 字符串 |

注意布尔值是 `#t` / `#f`，不是 `true` / `false`。

## 校验规则

`blueprint check` 报告以下问题，任一问题存在时退出码为 1，`generate` 拒绝生成：

- 未知的模块或参数
- 同一参数写了两次
- 值的类型不符或超出范围
- 缺少某个可配置模块

## 示例

`examples/lidar-demo.rkt`：

```racket
(ecu lidar-demo
  (module Can
    (CanDevErrorDetect #t)
    (CanVersionInfoApi #t))
  (module Dcm
    (DcmDslDiagReqTimeoutMs 50)
    (DcmDslDiagResTimeoutMs 100))
  (module Dem
    (DemMaxEventEntries 64)))
```

## 后续

当前每个模块只有一层标量参数。下一步需要支持有多个实例的配置（CAN 控制器、通道、帧、信号），以及从 DBC、LDF、ODX 导入，再往后是 ARXML 导入导出，用来和主机厂的工具交换配置。
