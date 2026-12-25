# 配置文件格式

配置文件是一个文本文件，内容是一个 S 表达式，按数据读取，不执行任何内容。

## 结构

```racket
(ecu <ECU 名>
  (module <模块名>
    (<参数名> <值>)              标量参数
    (<表名> <实例名>             表的一个实例
      (<字段名> <值>)
      ...)
    ...)
  ...)
```

- ECU 名是符号，以字母开头，只含字母、数字、`-`、`_`。
- 模块名与 chassis 的模块名一致（`Can`、`CanTp`、`Dcm`、`Dem`……），每个可配置模块都必须出现，哪怕没有写任何参数。
- 参数名与 `casting/schema.rkt` 里的名字一致；没写的参数取默认值。
- 表名（如 Can 的 `controller`、`hth`、`hrh`，CanIf 的 `tx-pdu`、`rx-pdu`，PduR 的 `route`，CanTp 的 `channel`、`rx-sdu`、`tx-sdu`）和字段名都是小写单词，不会与参数名混淆。实例名在同一个表内唯一，是其他字段引用它时用的名字。

## 值的类型

| 类型 | 写法 | 生成结果 |
| --- | --- | --- |
| 布尔 | `#t` 或 `#f` | `STD_ON` 或 `STD_OFF` |
| 整数 | 整数，须在范围内；`#xFF` 这样的写法按 Racket 读成整数 | `(500U)` |
| 枚举 | 符号，须是列出的选项之一 | 对应的 C 宏名 |
| 字符串 | 非空字符串 | 带引号的 C 字符串 |
| C 语句 | 字符串，内容原样写入宏 | 原样 |
| 标识符 | C 标识符或非负整数 | 原样或 `(0U)` |
| 十六进制 | 范围内的整数，建议写 `#x7E1` | `(0x7E1U)`，字母大写，用于 CAN 标识符和掩码 |
| 引用 | 同一模块里某个表实例的名字，或该实例生成的宏（跨模块引用） | 该实例的宏，如 `CANTP_TX_SDU_DIAG_RESPONSE` |
| 序号 | 不写 | 该实例在表里的位置，如 `(0U)` |

Dcm 的 `rx-pdu`、`tx-pdu` 是只给标识符的表：实例只有名字，没有字段，生成 `DCM_RX_SDU_<名字>`、`DCM_TX_SDU_<名字>` 和对应的 `_COUNT` 宏，供 PduR 和应用引用。诊断管理器自己的配置是 `protocol-row`（接收 PDU、发送 PDU、是否功能寻址、接收缓冲区长度）、`session`（ISO 14229 会话号、P2、P2*）、`security`（等级、种子长度、取种子与比密钥的 C 函数）、`did`（编号、可读的会话与安全等级、读数据的 C 函数；`write-sessions`、`write-security`、`write` 是写数据与输入输出控制用的权利和 C 函数，省略 `write` 时是只读数据）和 `service`（服务号、允许的会话与安全等级、最短请求长度、子功能抑制位、处理函数）；生成 `Dcm_Configuration`，缓冲区数组由工具放在协议行表和根结构之前。下载（0x34/0x36/0x37）的块保护由三个参数配置：`DcmDownloadProtection`（`none`、`cmac` 或 `signature`：每个 0x36 块的末尾带截断的 AES-CMAC，或对 SHA-256(地址‖数据) 的 ECDSA P-256 签名）、`DcmDownloadMacLength`（CMAC 比较的字节数，1..16）和 `DcmDownloadKeyId`（校验用的 Crypto 密钥槽）。身份认证（0x29）由三个参数配置：`DcmAuthCaKeyId`（签发测试者证书的信任锚所在的 Crypto 密钥槽）、`DcmAuthTesterKeyId`（认证通过后测试者公钥导入的槽，必须与信任锚不同）、`DcmAuthLevel`（所有权证明通过后授予的安全等级，0 表示关闭 0x29）。会话掩码写 `default`、`programming`、`extended`、`all` 的列表，安全掩码写 `locked`、`level-<n>`、`all` 的列表，生成 `DCM_SESSION_BIT`、`DCM_SECURITY_BIT` 的按位或。`security` 和 `did` 可以为空，其余四张表至少要有一个实例。

注意布尔值是 `#t` / `#f`，不是 `true` / `false`。

配置里引用的 C 函数（服务的处理函数、取种子与比密钥的回调、读数据的回调）要事先声明，否则生成的 `Dcm_Cfg.c` 过不了打开警告的编译。模块段里写 `(header "X.h")`，生成的 `<Module>_Cfg.c` 就在包含 `<Module>_Cfg.h` 之后包含它；一个段可以写多个，同一个头文件只写一次。示例的 Dcm 段因此带着 `(header "Diag_Cbk.h")`。

一份配置要包含全部模块；只想检查或生成其中几个（比如其余模块的配置由手写维护）时，给 `check` 和 `generate` 传 `modules=Can,Dcm`，列出的模块照常检查和生成，没列的模块既不检查，也不会因为缺失而报错。

每个参数和字段的类型、范围、默认值和含义都可以用 `explain` 查到：

```bash
racket casting-cli.rkt explain module=CanTp
```

## 校验规则

`check` 报告以下问题，任一问题存在时 `check` 的输出非空、`generate` 拒绝生成：

- 未知的模块、参数或表
- 同一参数、同一字段或同一实例名写了两次
- 值的类型不符或超出范围
- 缺少某个可配置模块、某个必需的字段，或某个表里一个实例都没有
- 引用了不存在的实例
- 同一张表里两条记录的键相同，例如 Can 的两个硬件对象用了同一个控制器和句柄，或 PduR 的两条路由源模块和源 PDU 都相同
- 跨字段的规则，例如 CanTp 的通道只有在只发送（`send-only`）时才可以不写 `flow-control`

## 示例

`examples/lidar-demo.rkt`：

```racket
(ecu lidar-demo
    (module Can
    (CanDevErrorDetect #t)
    (CanVersionInfoApi #t)
    (controller canc (baudrate 500000) (tx-queue-size 8))
    (hth diag-response (controller canc) (handle 0) (can-id #x7E8))
    (hrh diag (controller canc) (handle 0)))
  (module CanIf
    (CanIfDevErrorDetect #t)
    (controller canc)
    (tx-pdu diag-response (controller canc) (hth CAN_HTH_DIAG_RESPONSE) (can-id #x7E8))
    (rx-pdu diag-request-physical (controller canc) (hrh CAN_HRH_DIAG) (can-id #x7E1))
    (rx-pdu diag-request-functional (controller canc) (hrh CAN_HRH_DIAG) (can-id #x7DF)))
  (module PduR
    (PduRDevErrorDetect #t)
    (route request-physical (source canif-rx) (src-pdu CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL)
      (dest-pdu CANTP_RX_SDU_DIAG_REQUEST_PHYSICAL) (dest-module cantp))
    (route answer-frame-confirmed (source canif-tx) (src-pdu CANIF_TX_PDU_DIAG_RESPONSE)
      (dest-pdu CANTP_TX_SDU_DIAG_RESPONSE) (dest-module cantp))
    (route request-received-physical (source cantp-rx) (src-pdu CANTP_RX_SDU_DIAG_REQUEST_PHYSICAL)
      (dest-pdu DCM_RX_SDU_DIAG_REQUEST_PHYSICAL) (dest-module dcm))
    (route answer-request (source dcm-tx) (src-pdu DCM_TX_SDU_DIAG_RESPONSE)
      (dest-pdu CANTP_TX_SDU_DIAG_RESPONSE) (dest-module cantp))
    (route secured (source secoc-tx) (src-pdu SECOC_TX_PDU_SENSOR) (dest-pdu CANIF_TX_PDU_SENSOR) (dest-module canif))
    (route received (source canif-rx) (src-pdu CANIF_RX_PDU_SENSOR) (dest-pdu SECOC_RX_PDU_SENSOR) (dest-module secoc)))
  (module CanTp
    (CanTpDevErrorDetect #t)
    (CanTpPaddingByte #xAA)
    (channel diag
      (mode send-receive)
      (addressing normal)
      (flow-control diag-response)
      (wft-max 2)
      (stmin 5)
      (block-size 2)
      (n-as 100)
      (n-ar 100)
      (n-bs 1000)
      (n-cr 1000))
    (rx-sdu diag-request-physical
      (channel diag)
      (frame CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL)
      (addressing physical))
    (rx-sdu diag-request-functional
      (channel diag)
      (frame CANIF_RX_PDU_DIAG_REQUEST_FUNCTIONAL)
      (addressing functional))
    (tx-sdu diag-response
      (channel diag)
      (frame CANIF_TX_PDU_DIAG_RESPONSE)))
  (module Dcm
    (DcmMainFunctionPeriodMs 10)
    (DcmS3ServerMs 5000)
    (DcmSecurityAttemptsMax 3)
    (DcmTxBufferSize 32)
    (rx-pdu diag-request-physical)
    (rx-pdu diag-request-functional)
    (tx-pdu diag-response)
    (protocol-row physical (rx-pdu diag-request-physical) (tx-pdu diag-response) (rx-buffer-size 32))
    (protocol-row functional (rx-pdu diag-request-functional) (tx-pdu diag-response) (functional #t))
    (session default (id #x01))
    (session programming (id #x02))
    (session extended (id #x03))
    (security level-1 (level #x01) (get-seed Diag_GetSeed) (compare-key Diag_CompareKey))
    (did version-info (number #xF190) (read Diag_ReadVersionInfo))
    (service read-data-by-id (sid #x22) (min-length 3) (handler Dcm_DspReadDataByIdentifier)))
  (module Dem
    (event under-voltage (dtc #x123456))
    (event sensor-open (dtc #x123457))
    (event sensor-short (dtc #x000001)))
  (module Fls
    (FlsBaseAddress #x20000)
    (FlsTotalSize 262144)
    (FlsSectorSize 2048)
    (FlsPageSize 8))
  (module Fee
    (FeeBaseAddress #x30000)
    (FeeRegionSize 8192)
    (FeeSectorCount 4)
    (block calibration (size 64))
    (block counters (size 8))
    (block settings (size 256))
    (block counters-copy (size 8)))
  (module NvM
    (NvMJobEndNotification NvM_JobEnd)
    (NvMJobErrorNotification NvM_JobError)
    (block calibration (length 64) (data Calibration) (writable #t))
    (block counters (length 8) (data Counters) (init InitialCounters) (writable #t) (redundant FEE_BLOCK_COUNTERS_COPY))
    (block settings (length 256) (data Settings)))
  (module Crypto
    (CryptoKeySlotMax 6)
    (CryptoEngineContextSize 128)
  (module SecOC
    (tx-pdu sensor (data-id #x0102) (key 0) (freshness-length 2) (auth-length 8) (max-length 8))
    (rx-pdu sensor (data-id #x0102) (key 0) (freshness-length 2) (auth-length 8) (max-length 8)))
  (module IdsM
    (IdsMReaction Demo_IdsMReaction)
    (bus-off storm (controller CANIF_CONTROLLER_CANC) (max-count 3) (window 10))
    (rate diag (pdu CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL) (max-count 20) (window 50))))
```

`Dem` 的每个 `event` 只有一个字段 `dtc`（三字节的诊断故障码，同一配置里不能重复）；事件在表中的顺序就是 `Dem` 用的事件号：`under-voltage` 是 `DEM_EVENT_UNDER_VOLTAGE`（0），表的大小是 `DEM_EVENT_COUNT`，根结构是 `Dem_Configuration`。应用代码和 `Dcm` 的回调都用这些宏，不写数字。

`Fls` 只有参数：基地址、总大小、扇区大小、页大小和一次写入的最大长度，生成 `Fls_Configuration`。`Fee` 的每个 `block` 只有一个字段 `size`，顺序决定块号：`calibration` 是 `FEE_BLOCK_CALIBRATION`（1），表的大小是 `FEE_BLOCK_COUNT`。`NvM` 的每个 `block` 有 `length`、`data`（应用的 RAM 数组，C 标识符）、可选的 `init`（初值数组）、`writable`（默认 `#f`，只读）和 `redundant`（冗余副本所在的 Fee 块宏）。NvM 块与同号的 Fee 块配对，所以校验会检查：Fee 必须有第 N 个块且 `size` 不小于 `length`，`redundant` 必须是配置里存在的 Fee 块。两个回调 `NvMJobEndNotification`、`NvMJobErrorNotification` 是 C 函数名，省略时生成 `NULL_PTR`。

`Crypto` 只有参数：`CryptoKeySlotMax`（密钥槽个数，默认 4）、`CryptoKeyLengthMax`（一个槽能放的最长密钥，16 到 64 字节，默认 16，不能短于 AES-128 密钥）、`CryptoEngineContextSize`（留给引擎的工作区字节数，默认 112，引擎的工作区更大时 `Crypto_Init` 拒绝）和 `CryptoDevErrorDetect`（默认 `#t`）。算法由项目绑定的引擎提供（芯片安全模块或软件库），配置里没有密钥，密钥在运行时经 `Crypto_KeyImport` 等服务进入槽里。生成的 `Crypto_Cfg.c` 只包含头文件。

生成的 `CanTp_Cfg.h` 里，每个实例得到一个供上层引用的宏：通道 `diag` 是 `CANTP_CHANNEL_DIAG`，接收 N-SDU `diag-request-physical` 是 `CANTP_RX_SDU_DIAG_REQUEST_PHYSICAL`，以此类推；表的大小是 `CANTP_CHANNEL_COUNT`、`CANTP_RX_SDU_COUNT`、`CANTP_TX_SDU_COUNT`。`CanTp_Cfg.c` 里的数组按配置文件的顺序排列，每个值后面用注释标出它来自哪个字段，所以生成的文件可以对照配置文件直接阅读。

Can、CanIf、PduR 的生成结果遵循同样的规则：实例名变成宏（`CAN_CONTROLLER_CANC`、`CAN_HTH_DIAG_RESPONSE`、`CAN_HRH_DIAG`、`CANIF_TX_PDU_DIAG_RESPONSE`、`CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL`、`PDUR_ROUTE_REQUEST_PHYSICAL`），表的大小是 `<表名大写>_COUNT`，根结构是 `Can_Configuration`、`CanIf_Configuration`、`PduR_Configuration`。跨模块的引用直接写另一模块生成的宏，例如 CanIf 的 `hth` 写 `CAN_HTH_DIAG_RESPONSE`，PduR 的 `src-pdu` 写 `CANIF_RX_PDU_DIAG_REQUEST_PHYSICAL`。

PduR 的 `source` 取 `canif-rx`、`canif-tx`、`cantp-rx`、`cantp-tx`、`dcm-tx`、`secoc-tx`、`secoc-rx` 之一，表示这条路由从哪个模块的哪一侧收数据；`dest-module` 取 `canif`、`cantp`、`dcm`、`secoc`。两侧的 PDU 都写目标模块生成的宏：CanIf、CanTp 的 PDU 是 `CANIF_RX_PDU_...`、`CANTP_TX_SDU_...`，Dcm 的是 `DCM_RX_SDU_...`、`DCM_TX_SDU_...`，SecOC 的是 `SECOC_TX_PDU_...`、`SECOC_RX_PDU_...`。

`SecOC` 有一个参数 `SecOCDevErrorDetect`（默认 `#t`）和两张表 `tx-pdu`、`rx-pdu`，两张表都可以为空。每个 PDU 的字段是 `data-id`（十六进制的认证数据标识，0..65535，必填）、`key`（Crypto 的密钥槽，必填）、`freshness-length`（随帧发送的新鲜值字节数，1 到 4，默认 2）、`auth-length`（认证信息的字节数，4 到 16 的偶数，默认 8）和 `max-length`（受保护部分的最大长度，默认 8）。实例名变成宏（`SECOC_TX_PDU_SENSOR`、`SECOC_RX_PDU_SENSOR`），表的大小是 `SECOC_TX_PDU_COUNT`、`SECOC_RX_PDU_COUNT`，根结构是 `SecOC_Configuration`。生成器还从表里算出两个宏：`SECOC_TX_BUFFER_SIZE` 是最长的发送 PDU 加 20（数据标识、完整新鲜值和认证信息），`SECOC_RX_BUFFER_SIZE` 是最长的接收 PDU 加 6（数据标识和新鲜值），所以缓冲区总是够用，不需要手算。

`IdsM` 有两个参数：`IdsMDevErrorDetect`（默认 `#t`）和 `IdsMReaction`（项目反应函数的 C 函数名，省略时生成 `NULL_PTR`；写了函数名就要在模块段里用 `(header "X.h")` 让生成的 `IdsM_Cfg.c` 看到它的声明）。五张规则表都可以为空：`bus-off` 和 `unexpected-frame` 的字段是 `controller`（CanIf 生成的控制器宏，必填）、`max-count`（一个窗口内允许的次数，1..65535，默认 3）和 `window`（窗口长度，以 `IdsM_MainFunction` 的调用次数计，默认 10）；`rate` 和 `secoc` 的字段是 `pdu`（CanIf 接收 PDU 的宏或 SecOC 接收 PDU 的宏，必填）加同样的 `max-count` 和 `window`；`security-access` 的字段是 `level`（诊断安全等级，1..255，必填）加 `max-count` 和 `window`。同一张表里监视同一个对象的规则只能有一条。实例名变成宏（`IDSM_BUS_OFF_RULE_STORM`、`IDSM_RATE_RULE_DIAG`），各表的大小是 `<表名大写>_COUNT`，`IDSM_RULE_COUNT` 是五张表的条数之和，根结构是 `IdsM_Configuration`。生成的 `IdsM_Cfg.h` 包含 `CanIf_Cfg.h` 和 `SecOC_Cfg.h`，规则表里的宏来自这两个头。

## 命令行

命令行程序是 `casting-cli`（仓库内用 `racket casting-cli.rkt` 运行，安装后是 `casting`）。参数写成 `key=value`，结果一律是 JSON：操作成功退出码 0，操作失败 1，命令行写错 2。

| 操作 | 参数 | 成功时的输出 |
| --- | --- | --- |
| `version` | 无 | 版本字符串 |
| `check` | `path` | 问题列表，每项含 `module`、`parameter`（有参数名时才有）、`message`（未知名字时附 `did you mean`）、`line`、`column`（出错条目在文件里的位置，从 1 起） |
| `generate` | `path`，可选 `out`（默认 `config/generated`） | 写出的文件列表，每项含 `module`、`header`、`source` |
| `explain` | 可选 `module`、`parameter` | 模块说明：`parameters` 含每个参数的 `name`、`macro`、`type`、`default`、`doc`；`tables` 含每个表的 `name`、`macro`、`doc` 和 `fields`（字段同上，必需字段的 `default` 为空） |
| `set` | `path`、`module`，以及 `parameter` 或 `table` + `instance` + `field` 三者，`value` | 改动结果：`path`、`line`、`column`（改后条目的位置）、`changed`（新值是否与旧值不同）、`problems`（改后整个文件的问题列表） |
| `diff` | `path`、`other` | 差异列表，每项含 `kind`（`added`、`removed`、`changed`）、`module`、`entry`（参数名或 `表/实例`）、`field`（字段级差异才有）、`before`、`after`（新增或删除的实例没有） |

失败时输出 `{"error":{"code","message","data"}}`，`code` 是下列之一：`config-unreadable`（文件读不到）、`config-invalid`（不是合法的配置结构）、`invalid-config`（校验有问题，`generate` 与 `diff`）、`unknown-module`、`unknown-parameter`、`unknown-target`（`set`：模块、参数、表、实例或字段不存在，或参数组合不完整）、`invalid-value`（`set`：新值不合法，`data` 指向该条目，文件未改动）、`write-failed`。

`generate` 只在配置没有任何问题时才写文件。`set` 只替换目标条目的字符，注释和排版原样保留；文件里没有的参数或字段按缩进补到所属模块段或实例的末尾；`value` 按类型书写：整数可写 `0x..`，布尔接受 `#t`/`true`/`on`/`1` 与 `#f`/`false`/`off`/`0`，字符串可不带引号。

```bash
racket casting-cli.rkt explain module=Can parameter=CanMultiCore
racket casting-cli.rkt set path=examples/lidar-demo.rkt module=CanTp table=channel instance=diag field=stmin value=20
racket casting-cli.rkt diff path=examples/lidar-demo.rkt other=examples/other.rkt
racket casting-cli.rkt generate path=examples/lidar-demo.rkt out=config/generated
```

## 后续

下一步是 Com 的信号与 IPDU、SecOC 的传输协议型 PDU 与新鲜值持久化、跨模块引用的校验（确认引用的宏在目标模块的配置里存在），然后是从 DBC、LDF、ODX 导入，再往后是 ARXML 导入导出，用来和主机厂的工具交换配置。
