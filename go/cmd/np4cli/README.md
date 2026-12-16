# np4cli

Np4Protocol P2P 匿名通信客户端。基于 libp2p，使用 Noise 协议加密传输（X25519 + ChaCha20-Poly1305）；消息经**定长 cell + 洋葱分层 + 入口/中继两侧 MixEngine 批量混洗**路由，默认永不回退到明文直连。

## 构建

```bash
cd go
go build -o bin/np4cli ./cmd/np4cli/
go build -o bin/bootstrap ./cmd/bootstrap/
```

## 快速开始

### 单服务器模式（bootstrap 兼任 relay，最小网络）

bootstrap 自此版本起同时作为 mix relay：所有流量经它分发，客户端只需出站连接它（NAT 后无需公网 IP）。此模式下匿名性完全取决于对 bootstrap 运营者的信任（见 bootstrap README 的信任边界）。

```bash
# 1. 公网服务器上启动 bootstrap（兼任唯一 relay）
./bin/bootstrap start --port 4000 --identity ./boot.id
# 记录输出中的 multiaddr；云服务器需把内网 IP 换成公网 IP

# 2. 双方进入 chat（--hops 1：唯一的 relay 就是 bootstrap）
./bin/np4cli --port 4004 --bootstrap $BOOT --hops 1 --identity ./a.id chat
./bin/np4cli --port 4005 --bootstrap $BOOT --hops 1 --identity ./b.id chat
```

### 多 relay 模式（匿名性更好）

最小可用网络 = 1 bootstrap + N 个 relay（N ≥ `--hops`，默认 3）+ 通信双方。

### 1. 启动 bootstrap 节点

```bash
./bin/bootstrap start --port 4000 --web 0 --identity ./boot.id
# 记录输出中的 Peer ID 和 multiaddr
```

### 2. 启动 relays（示例开 3 个，与默认 --hops 3 匹配）

```bash
BOOT=/ip4/127.0.0.1/tcp/4000/p2p/<boot-peer-id>
./bin/np4cli --port 4001 --bootstrap $BOOT --identity ./ra.id relay
./bin/np4cli --port 4002 --bootstrap $BOOT --identity ./rb.id relay
./bin/np4cli --port 4003 --bootstrap $BOOT --identity ./rc.id relay
```

### 3. 双方进入 chat

```bash
# 终端 A（chat 启动时会自动向 DHT 发布 key，使自己可被寻址）
./bin/np4cli --port 4004 --bootstrap $BOOT --identity ./a.id chat

# 终端 B
./bin/np4cli --port 4005 --bootstrap $BOOT --identity ./b.id chat
```

### 4. 发送

终端 A 中（用 B 的 Peer ID）：
```
> send 12D3KooW... 你好，B
Sent (mix) to 12D3KooW...
```

终端 B 中：
```
[14:32:01] ✓ 12D3KooW...（A 的 Peer ID）: 你好，B
```

网络与 relay 只看得到 `anonymous`；接收端通过 sender-auth 标签归属到
联系人并显示 `✓ 已验证`（无标签/标签不匹配则显示
`⚠ ... (unverified)`，消息照常投递）。

## 子命令

| 命令 | 说明 |
|------|------|
| `np4cli id` | 显示本节点的 Peer ID 和地址 |
| `np4cli peers` | 通过 DHT rendezvous 发现在线节点 |
| `np4cli relay` | 作为 mix relay 运行（在 DHT 广告，参与路径选择） |
| `np4cli send <peer-id> <消息>` | 走 mix 发送（自动发布并广告发送者 key）；`--insecure` 显式直连（**无匿名性**，输出有 WARNING） |
| `np4cli chat` | 交互式聊天；mix 模式自动发布 key；`--insecure` 直连模式 |

## 全局参数

| 参数 | 默认值 | 说明 |
|------|--------|------|
| `--port` | `0`（随机） | TCP 监听端口 |
| `--bootstrap` | 无 | Bootstrap 节点的 multiaddr（启用 DHT；**mix 模式必填**） |
| `--hops` | `3` | 洋葱路径的中间 relay 数（需 ≤ 在线 relay 数；bootstrap 兼任 relay 时算一个） |
| `--rendezvous` | `np4-network` | DHT rendezvous 字符串 |
| `--identity` | `~/.np4/identity` | 持久身份文件（配套 `.keys` 子密钥侧车） |
| `--dummy-rate` | `1.0` | cover traffic 均值 cell/s（0=关闭） |
| `--ingress-rate` | `100` | per-peer 洋葱入口令牌桶 cell/s（0=不限） |

## 语义与限制（重要）

- **离线即丢**：对方不在线或未完成 key 发布 → 消息丢失（无 presence、无离线队列）。
- **送达回执**：已验证消息送达后 chat 打印 `✓✓ 已送达 <对方>`（经 mix 回执，见 spec「端到端送达回执」）；未验证/匿名发送无回执。
- **单发 key 发布**：非 `--insecure` 的 `np4cli send` 发送前会自动发布 key 并同步完成一次 `np4-peers` 广告，使该身份后续可被接收端联系人缓存发现并验证（首个消息仍取决于接收端下一次 30s 刷新）。
- **冷启动延迟**：新节点加入后 DHT 路由表需要数秒预热；路径选择会自动重试（最长 25s）。
- 节点发现使用 Kademlia DHT；relay 发现使用 `np4-relay` rendezvous。
