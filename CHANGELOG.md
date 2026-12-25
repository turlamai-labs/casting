# Changelog

## [Unreleased]

### Changed

- 仓库迁到 `turlamai-labs` 组织并公开（Apache-2.0），文档与 CI 里的仓库地址同步更新；CI 检出另一仓库时优先用 `CROSS_REPO_READ_TOKEN`，没有则用工作流自带的令牌（两个仓库均已公开）。
- 许可改为 Apache-2.0：`LICENSE` 为许可全文，`info.rkt` 声明许可，README 的许可说明同步修改。

### Added

- `PduR` 路由表接受 DoIP：`source` 新增 `doip-rx`、`doip-tx`（`PDUR_SOURCE_DOIP_RX`、`PDUR_SOURCE_DOIP_TX`），`dest-module` 新增 `doip`（`PDUR_DEST_DOIP`），供 chassis 的 DoIP 在 `Dcm` 与 `SoAd` 之间路由诊断报文。
- CI 的 `joint-build` 作业：用本分支的 casting 重新生成 `turlamai-labs/chassis` 主分支的 `test/config/chassis-test.rkt`，生成结果必须与 chassis 入库的配置文件一致，且 chassis 的主机测试在生成结果上通过（只读令牌 `CROSS_REPO_READ_TOKEN`）。

## [0.14.1] - 2026-12-25

### Fixed

- 生成的 `CanTp_Cfg.c` 按 `CanTp_RxNPduType`、`CanTp_TxNPduType` 的字段顺序写 N-SDU：标识符、CAN 接口的 PDU、通道。此前通道和 PDU 两个字段互换，生成的表初始化的是错误的字段，传输出错或越界。
- `casting version`、MCP 的版本号和包信息恢复一致（`version.rkt` 自 0.13.0 起停在 0.12.0）。

## [0.14.0] - 2026-12-25

### Added

- Dcm 的身份认证参数（0x29）：`DcmAuthCaKeyId`（信任锚所在的 Crypto 密钥槽）、`DcmAuthTesterKeyId`（测试者公钥导入的槽）、`DcmAuthLevel`（所有权证明授予的安全等级，0 关闭），写入 `Dcm_Configuration`。

## [0.13.0] - 2026-12-25

### Added

- Dcm 的下载保护参数：`DcmDownloadProtection`（`none`、`cmac` 或 `signature`，生成 `DCM_DOWNLOAD_PROTECTION_*`）、`DcmDownloadMacLength`（1..16，默认 8）和 `DcmDownloadKeyId`（Crypto 密钥槽，默认 0），写入 `Dcm_Configuration`，供 chassis 的 0x34/0x36/0x37 校验每个下载块。

## [0.12.0] - 2026-12-25

### Added

- `IdsM` 的配置与生成：参数 `IdsMDevErrorDetect`、`IdsMReaction`（项目反应函数，省略为 `NULL_PTR`），五张规则表 `bus-off`、`unexpected-frame`（控制器、`max-count`、`window`）、`rate`、`secoc`（PDU 宏、`max-count`、`window`）和 `security-access`（`level`、`max-count`、`window`），五张表都可以为空；生成 `IdsM_Cfg.h`（实例宏、各表 `_COUNT`）和 `IdsM_Cfg.c`。
- 派生宏增加 `(sum <表>...)`：`IDSM_RULE_COUNT` 是五张表的条数之和，IdsM 的状态数组按它定大小。

## [0.11.0] - 2026-12-25

### Added

- `SecOC` 的配置与生成：参数 `SecOCDevErrorDetect`，表 `tx-pdu` 和 `rx-pdu`（字段 `data-id`、`key`、`freshness-length`、`auth-length`、`max-length`），生成 `SecOC_Cfg.h`（实例宏、`SECOC_TX_PDU_COUNT`、`SECOC_RX_PDU_COUNT`）和 `SecOC_Cfg.c`。两张表都可以为空。
- 派生宏：`SECOC_TX_BUFFER_SIZE` 是最长的发送 PDU 加 20，`SECOC_RX_BUFFER_SIZE` 是最长的接收 PDU 加 6，由表算出，缓冲区与表不会不一致。
- `PduR` 的 `source` 增加 `secoc-tx`、`secoc-rx`，`dest-module` 增加 `secoc`，受保护的路由和普通路由写法相同。

## [0.10.0] - 2026-12-25

### Added

- `Crypto` 的配置与生成：`CryptoKeySlotMax`、`CryptoKeyLengthMax`（16..64，不能短于 AES-128 密钥）、`CryptoEngineContextSize`、`CryptoDevErrorDetect`，生成 `Crypto_Cfg.h`（没有表和根结构，`Crypto_Cfg.c` 只含头文件）。算法由项目绑定的引擎提供，配置里没有密钥。

## [0.9.0] - 2026-12-25

### Added

- `Fls`（参数）、`Fee`（`block` 表）和 `NvM`（`block` 表）的配置与生成：`Fls_Configuration`、`FeeBlocks`/`Fee_Configuration`、`NvMBlocks`/`NvM_Configuration`，块号宏 `FEE_BLOCK_<名字>`、`NVM_BLOCK_<名字>`。
- 跨模块规则：NvM 块与同号的 Fee 块配对，检查 Fee 块存在、`size` 不小于 `length`，`redundant` 指向配置里的 Fee 块。
- `index-field` 支持起始偏移，用于块号从 1 开始的表；新增 `hex-parameter`、`identifier-parameter`。

## [0.8.0] - 2026-12-25

### Added

- `Dem` 的 `event` 表：每个事件一个 `dtc`，生成 `DEM_EVENT_COUNT`、`DEM_EVENT_<名字>` 宏、`DemEvents` 数组与 `Dem_Configuration`；DTC 重复或缺失时报告问题，至少需要一个事件。原来的 `DemMaxEventEntries`、`DemClearBehavior` 两个参数没有对应的实现，已删除。

## [0.7.0] - 2026-12-25

### Added

- Dcm 的 `did` 表新增 `write-sessions`、`write-security`（默认 `all`、`locked`）和 `write`（省略时为只读数据，生成 `NULL_PTR`），供服务 0x2E 与 0x2F 使用。

## [0.6.2] - 2026-12-25

### Fixed

- Dcm 协议行表里接收缓冲区指针先于其长度，与 `Dcm_ProtocolRowType` 的成员顺序一致；此前的顺序过不了 C 编译。

## [0.6.1] - 2026-12-25

### Added

- 模块段里的 `(header "X.h")`：生成的 `<Module>_Cfg.c` 包含它，用来声明配置里引用的回调函数。
- `check` 与 `generate` 的 `modules=<M1,M2>`：只检查、只生成列出的模块，其余模块缺失或为空不再报错。

## [0.6.0] - 2026-12-25

### Added

- Dcm 的完整配置：`protocol-row`、`session`、`security`、`did`、`service` 五张表和 `DcmMainFunctionPeriodMs`、`DcmS3ServerMs`、`DcmSecurityAttemptsMax`、`DcmTxBufferSize` 参数，生成含 `Dcm_Configuration` 的 `Dcm_Cfg.c`；接收与发送缓冲区数组由工具生成。
- 字段新类型：掩码（会话或安全等级的列表，生成位宏的按位或）和缓冲区（按同一实例的长度字段生成的字节数组）。
- 表字段里的布尔值省略时为关闭；`security` 与 `did` 表允许为空（不生成数组，根结构里写空指针）。
- 去掉 `DcmDslDiagReqTimeoutMs`、`DcmDslDiagResTimeoutMs`：请求超时由 CanTp 的定时器负责，应答超时由会话表的 P2* 负责。

## [0.5.0] - 2026-12-24

### Added

- Dcm 的 `rx-pdu`、`tx-pdu` 表：只给标识符的表（没有字段，不生成数组），生成 `DCM_RX_SDU_*`、`DCM_TX_SDU_*` 与计数宏，PduR 的路由可以引用 Dcm 的 PDU。
- Can 的 `hrh` 表增加 `can-id` 字段（默认 0：接收控制器上的所有标识符）。
- CanTp 的 `rx-sdu`、`tx-sdu` 表生成结构体第一个成员（朝向 PduR 的标识，即实例在表里的位置）。
- 生成的 `CanTp_Cfg.h` 包含 `CanIf_Cfg.h`，`PduR_Cfg.h` 包含 `CanIf_Cfg.h`、`CanTp_Cfg.h`、`Dcm_Cfg.h`，跨模块引用的宏在生成的 C 文件里都有定义。
- 示例配置补齐 Dcm 的 PDU，PduR 的 Dcm 侧改用生成的宏。

## [0.4.0] - 2026-12-24

### Added

- 配置表：Can 的 `controller`、`hth`、`hrh`，CanIf 的 `controller`、`tx-pdu`、`rx-pdu`，PduR 的 `route`，生成 `Can_Cfg`、`CanIf_Cfg`、`PduR_Cfg` 的表数组、计数宏、实例标识宏和根结构（与 chassis 的 `Can_Types.h`、`CanIf_Types.h`、`PduR_Types.h` 一致）。
- 字段类型 `hex`（范围内的整数，生成大写十六进制 `(0x7E1U)`，用于 CAN 标识符和掩码）和 `index`（不配置，生成实例在表里的位置）。
- 表级规则：同一张表里两条记录的键相同报告为问题（Can 的硬件对象、CanIf 的发送 PDU 与接收标识、PduR 的路由）。
- 参数 `CanIfDevErrorDetect`、`CanIfVersionInfoApi`、`PduRDevErrorDetect`。
- 示例 `examples/lidar-demo.rkt` 补齐 Can、CanIf、PduR 的表，CanTp 的帧改为引用 CanIf 的 PDU 宏。

## [0.3.0] - 2026-12-24

### Added

- `set`：就地修改一个参数或一个表的字段，只替换该条目的字符，注释与排版保留；文件里没有的参数或字段按缩进补到所属模块段或实例末尾；写回前重新校验，目标条目有问题返回 `invalid-value` 且不写文件。
- `diff`：两份配置的结构化差异（`added`、`removed`、`changed`），按含默认值的有效值比较参数、实例和字段。
- 配置解析记录每个条目的位置（行列与字符偏移），`config.rkt` 新增 `parse-text` 与 `place-of`。
- 错误码新增 `unknown-target`、`invalid-value`。

## [0.2.0] - 2026-12-24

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
- 校验问题带文件位置（`line`、`column`，从 1 起），未知或引用错误的名字附上“did you mean”最近合法名。
- MCP 服务器 `casting-mcp.rkt`（stdio，基于 `mcp-stdio`）：操作表里的每个操作是一个工具，参数、输出、错误码与命令行一致。
- `docs/agent.md`：agent 使用约定（入口、工作流、输出与权限）。

### Changed

- 仓库迁到 `turlamai-labs` 组织并公开（Apache-2.0），文档与 CI 里的仓库地址同步更新；CI 检出另一仓库时优先用 `CROSS_REPO_READ_TOKEN`，没有则用工作流自带的令牌（两个仓库均已公开）。
- 校验问题从字符串改为结构化记录（模块、参数名、说明）。
- 删除旧入口 `casting.rkt`。
