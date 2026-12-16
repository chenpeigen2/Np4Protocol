# Changelog

## [Unreleased]

### Fixed
- `np4cli send` now publishes and synchronously advertises the sender key before a mix send, so persistent identities used only via one-shot `send` enter receivers' contact caches and subsequent messages verify.
- `PublishKeys` performs one synchronous `np4-peers` provider advertisement before returning; the TTL republish loop stays active for long-lived nodes.

## [0.0.3] - 2026-12-16

### Added
- Local contact aliases in both clients (`<identity>.aliases.json`): set/clear from the peer picker (Flutter) or composer「备注」button (PyQt), shown in picker, destination selector and verified sender labels; sending still uses the full Peer ID.
- Release pipeline now publishes Flutter desktop builds for Linux x64, macOS, and Windows x64.
- Release pipeline now publishes PyQt desktop builds for Linux x64, macOS, and Windows x64.

### Release notes
- CLI archives: Linux amd64/arm64, macOS amd64/arm64, Windows amd64.
- Android APKs use the project debug signing config; configure a release keystore before store distribution.
- macOS desktop builds are ad-hoc signed (not notarized); Linux/Windows desktop builds are unsigned, so the OS may show a warning on first launch.

## [0.0.2] - 2026-12-16

首个公开发布版本。

### Protocol & Privacy
- 定长 4096B cell + 恒定 8192B wire、洋葱逐跳加密、批量混洗与入口/中继限速。
- Forward secrecy：24h 轮换 X25519 子密钥、7 天保留窗口与持久化侧车。
- 生产 cover traffic 默认提升到 1.0 cell/s（实测将时序关联压回 chance 以下）；
  bootstrap 支持 `--cover-hops` 对齐多 relay 路径长度。
- 端到端送达回执（已验证消息 → mix 回传 ACK），未知/未验证来源显式徽标。
- 轮换记录新鲜度时间窗、DHT 最新签名 bucket 选择、批量删除容量计数修复。
- 联系人验证缓存合并 + 7 天 TTL + 4096 上限；严格 1×WireSize 入站读取与未知 cell type 拒绝。
- 路径选择候选去重；`WaitFlushed` 等待真实写出完成；host 默认资源/连接上限已有测试固化。

### Clients
- Flutter 与 PyQt 统一暗色设计语言、连接页/聊天页层级与空状态。
- 跨天消息分隔、完整 ISO 时间持久化、行内发送状态与错误、重复发送保护。
- 联系人与已验证发送者使用“前段…尾段”短 ID（发送仍使用完整 Peer ID）。
- 记住上次 bootstrap/跳数；清空聊天记录（带确认）与消息文本选中复制。
- 修复历史送达/验证状态恢复、ACK 历史重复、窄窗口横向溢出等问题。

### Release
- Go 二进制支持 `--version`；Flutter/PyQt 版本号统一为 `0.0.2`。
- 新增 tag 触发的 GitHub Release 工作流（Linux/macOS/Windows CLI 二进制 + Android APK + SHA256SUMS）。
