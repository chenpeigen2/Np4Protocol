# np4_pyqt — PyQt6 桌面客户端

NP4Protocol 的 **Windows / macOS / Linux** 桌面客户端。复用与 Flutter 客户端完全相同的原生库（`go/cmd/np4bridge` 的四符号 JSON ABI），Python 侧用 `ctypes` 直连——协议逻辑零复制、无需任何 SDK/Xcode，解释器直接跑。

> 移动端（Android/iOS）用 `clients/flutter`。

## 运行

```bash
cd clients/pyqt
python3 -m venv .venv && source .venv/bin/activate    # Windows: .venv\Scripts\activate
pip install -r requirements.txt
# 国内加速：pip install -r requirements.txt -i https://pypi.tuna.tsinghua.edu.cn/simple

python main.py
```

首次运行前需要原生库（任选其一）：

```bash
../flutter/tool/build_native.sh          # 全部平台里能编的都编（自动复用）
NP4_LIB=/path/to/libnp4bridge.dylib python main.py   # 或手动指定
```

加载顺序：环境变量 `NP4_LIB` → `clients/pyqt/native/<os>/` → `clients/flutter/native/<os>/`（开发时复用 Flutter 客户端的产物）。

## 与服务器配对

公网服务器跑 `bootstrap start`（bootstrap 兼任 relay，见 `go/cmd/bootstrap/README.md`），连接页填 multiaddr、hops 填 1。对方 Peer ID 填进输入框上方的栏位即可互发；消息经 sender-auth 标签归属——验证通过显示 **✓ 已验证 · 对方 ID**，否则显示 **⚠ 未验证来源**（照常投递，不静默丢弃）。

上次校验通过的 bootstrap 与跳数会被记住（`NP4_BOOTSTRAP` 环境变量优先级更高），下次启动自动预填。

演示模式（跳过手动连接）：

```bash
NP4_BOOTSTRAP=/ip4/1.2.3.4/tcp/4000/p2p/12D3KooW... NP4_AUTOCONNECT=1 python main.py
```

## 结构

| 文件 | 职责 |
|---|---|
| `np4_bridge.py` | ctypes 绑定：四符号、JSON envelope、错误翻译、库查找 |
| `np4_worker.py` | `QThread` 工作者：所有原生调用在此线程（UI 永不阻塞），25ms 轮询事件 → Qt 信号 |
| `main.py` | 连接页 + 聊天页 UI（暗色设计系统 QSS、空状态、联系人提示、身份复制、真聊天气泡） |
| `np4_aliases.py` | 本地联系人备注（`<identity>.aliases.json`，仅显示用途，发送仍用完整 Peer ID） |
| `tests/` | 无头 UI 行为测试（历史恢复/回执/校验/输入保持/联系人备注） |

匿名语义与协议一致：`send` 走 mix 且硬失败，无静默直连回退；
发出后显示 **已进入匿名队列**，收到对方的验证回执后翻转为 **已送达 ✓✓**。

## 测试

```bash
cd clients/pyqt
QT_QPA_PLATFORM=offscreen python -m unittest discover -s tests -v
```

覆盖：重启后送达/验证状态恢复、迟到 ACK 关联、跨天日期分隔与完整时间持久化、
清空记录与迟到 ACK、发送中防重复/行内错误/未知目的地确认、窄窗口无横向溢出、
发送期间继续输入不被清空、上次连接配置恢复、非法 bootstrap / 跳数在发起原生连接前被拒绝。

## 调试与验收钩子

| 环境变量 | 作用 |
|---|---|
| `NP4_SELFTEST_SEND_TO=<peer-id>` | 联系人出现后自动发一条消息（双窗口无人值守测试） |
| `NP4_SCREENSHOT=<path>` | 启动后自动截窗保存（`NP4_SCREENSHOT_DELAY_MS` 控制延时），无需屏幕录制权限 |

## 聊天记录持久化

联系人备注保存在身份文件旁（`<identity>.aliases.json`，最多 500 条、单条截断 32 字符，仅本机可见）；聊天页「备注」按钮可设置或留空清除，重新选择/收到已验证消息时显示别名。

会话消息保存在身份文件旁（`<identity>.chatlog`，JSONL，保留最近 500 条），
重启后自动恢复显示；跨天消息显示日期分隔。**明文存储**：能读到身份文件的人
本来就能读你的聊天记录——聊天页右上角「清空记录」可在确认后直接删除该文件。

聊天页在窄窗口下也不会出现横向滚动条，气泡会自动限制在可视区域内。

聊天输入框 **Ctrl+Enter** 直接发送（普通 Enter 换行）。品牌图标由
`clients/tools/gen_icon.py` 生成（`assets/icon.png`，窗口/任务栏/Dock 共用）。

## 打包分发（可选）

```bash
tool/package.sh              # 本机平台：macOS .app / Windows 目录 / Linux 目录
tool/package.sh console      # 带控制台输出的诊断版
```

PyInstaller 打包（需 `.venv` 里装 `pyinstaller`）。脚本会自动识别 host 并打包对应原生库：
- macOS：`dist/np4chat.app`（`.venv/bin/python` + `libnp4bridge.dylib`）
- Windows：`dist/np4chat/np4chat.exe`（`.venv/Scripts/python.exe` + `np4bridge.dll`）
- Linux：`dist/np4chat/np4chat`（`.venv/bin/python` + `libnp4bridge.so`）

原生库自动打进去并经 `np4_bridge._candidate_dirs` 的 `_MEIPASS` 路径找到；
windowed 版所有 `[np4]` 日志重定向到应用数据目录（macOS 为
`~/Library/Application Support/np4chat/np4chat.log`，stdout 在 --windowed
下是空写入器，必须走文件才可排查）。PyInstaller 不交叉编译，三平台由
Release 工作流分别在各自 runner 上打包。
