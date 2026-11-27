# Hostinger Tunnel

A minimal macOS menu bar app for an SSH SOCKS5 tunnel. Configure your own SSH server, connect, and point a SOCKS-capable client at `127.0.0.1`. Works with an ordinary SSH server, including one you manage on Hostinger.

一个轻量 macOS 菜单栏 SSH SOCKS5 隧道工具。填写自己的 SSH 服务器，连接后让支持 SOCKS 的客户端使用本地 `127.0.0.1` 端口。支持普通 SSH 服务器，包括自行管理的 Hostinger 服务器。

- macOS 13 or later / macOS 13 及以上
- Chinese and English interface / 中文与英文界面
- Configurable host, SSH port, username, identity file, network interface, and SOCKS port / 可设置主机、SSH 端口、用户名、私钥文件、网络接口及 SOCKS 端口
- Uses macOS `/usr/bin/ssh`; no bundled server or subscription / 使用 macOS 自带 SSH，无内置服务器或订阅

## Setup / 使用方法

1. Prepare SSH access using an existing key or SSH agent. Independently verify the server host-key fingerprint with your server provider or administrator, then establish the trusted host entry using Terminal, for example `ssh -p 22 user@ssh.example.com`. The app uses strict host-key verification and noninteractive authentication; it cannot answer password, passphrase, or host-key prompts. Do not disable host-key verification to bypass a connection error.
2. Open the app and its settings. Enter an actual hostname or IP address and username, and adjust the SSH port if needed. The app ignores `~/.ssh/config`, so SSH aliases are not supported. Leave the identity file blank to use default SSH identity files or your agent; otherwise select your existing private key. Leave the bind interface blank for normal routing, or enter an existing interface such as `en0` when needed. The default local SOCKS port is `19181`.
3. Save, then connect from the menu bar. Configure your consumer to use SOCKS5 at `127.0.0.1:19181` (or your chosen port). Disconnect or quit from the menu when finished.

1. 先准备可用的 SSH 密钥或 SSH agent。通过服务器提供商或管理员独立核对服务器主机密钥指纹，然后在终端使用如 `ssh -p 22 user@ssh.example.com` 的命令建立可信主机记录。App 严格校验主机密钥，并使用非交互认证，无法处理密码、密钥口令或主机指纹确认提示。不要通过关闭主机密钥校验来绕过连接错误。
2. 打开 App 设置，填写真实主机名或 IP 地址与用户名，按需修改 SSH 端口。App 忽略 `~/.ssh/config`，不支持其中的 SSH 别名。私钥文件留空时使用默认 SSH 私钥文件或 agent，否则选择已有私钥。绑定接口留空时使用正常路由；有需要时填写实际存在的接口，例如 `en0`。本地 SOCKS 默认端口为 `19181`。
3. 保存后从菜单栏连接，在使用方配置 SOCKS5 地址 `127.0.0.1:19181`，或使用自行设置的端口。结束使用时从菜单断开或退出。

Settings are stored locally at `~/Library/Application Support/HostingerTunnel/config.json`. The app stores an identity-file path, not a copy of your private key. Keep personal settings, keys, logs, and server details out of source control and issue reports.

设置保存在本机 `~/Library/Application Support/HostingerTunnel/config.json`。App 保存私钥路径，不复制私钥。不要把个人设置、密钥、日志或服务器信息提交到代码仓库或公开 issue。

The app exposes only a loopback SSH SOCKS listener. It does not configure system proxies, PAC, DNS, routing rules, or a VPN. Your consuming client controls which traffic uses the tunnel. SSH dynamic forwarding carries TCP; the example disables UDP. Choose a trusted SSH server and use it only where you are authorized.

App 仅提供本机回环地址上的 SSH SOCKS 监听，不配置系统代理、PAC、DNS、分流规则或 VPN。哪些流量经过隧道由使用方客户端决定。SSH 动态转发承载 TCP，示例已关闭 UDP。请使用可信且获准使用的 SSH 服务器。

## Clash example / Clash 示例

[examples/clash-proxy.yaml](examples/clash-proxy.yaml) contains a generic SOCKS node. Merge it into your own client's configuration and select or reference `Local-SSH` using that client's normal workflow. Match its port to the app settings. The file intentionally contains no server address, credentials, subscriptions, or organization-specific rules.

[examples/clash-proxy.yaml](examples/clash-proxy.yaml) 提供通用 SOCKS 节点。按客户端的配置方式合并，随后选择或引用 `Local-SSH`，并确保端口与 App 一致。示例不含服务器地址、凭据、订阅或组织内部规则。

## Build / 构建

Install Apple's Xcode Command Line Tools, then run:

安装 Apple Xcode Command Line Tools 后运行：

```sh
./build.sh
# Universal: Apple Silicon + Intel / 同时包含两种架构
./build.sh --universal
# Optional staging directory / 可选输出目录
./build.sh --universal --output-dir /tmp/hostinger-tunnel-release
```

Default outputs / 默认产物：

- `dist/Hostinger Tunnel.app`
- `dist/Hostinger-Tunnel-macOS.zip`

The script compiles only `Sources/*.swift`, copies `Resources`, signs the bundle ad hoc, verifies its signature, and creates a ZIP with `ditto`. Build products and local tests are excluded from version control. If the output app or ZIP already exists, choose a fresh `--output-dir`; the script preserves existing outputs. It does not replace an installed app or start a tunnel.

脚本仅编译 `Sources/*.swift`，复制 `Resources`，进行 ad-hoc 签名与签名校验，再通过 `ditto` 生成 ZIP。构建产物和本地测试不纳入版本控制。如果输出目录已有同名 App 或 ZIP，请通过 `--output-dir` 选择新目录；脚本保留已有产物，不替换已安装 App，也不会开启隧道。

These builds are **not Apple notarized** and do not carry a Developer ID signature. macOS may require explicit permission to open a downloaded build. Review the source or build locally; keep macOS security protections enabled.

产物使用 **ad-hoc 签名，未经 Apple 公证**，不含 Developer ID 签名。macOS 可能要求明确允许打开下载的 App。可审阅源码并自行构建，请保持系统安全保护开启。

## License / 许可证

[MIT](LICENSE), copyright 2026 CherryKing199304.
