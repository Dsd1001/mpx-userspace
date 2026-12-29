# MPX Userspace

把多台中转机合成一条加密隧道，从电脑连到你自己的出口服务器。所有设置都手动填写，不需要配置服务器、账号或面板。

[English](README.md)

```text
应用 ─ 本机端口 ─ 客户端 ═╦═ 中转机 1 ═╦═ mpx-landing（出口） ─ 你填写的目标地址
                          ╠═ 中转机 2 ═╣
                          ╚═ 中转机 … ═╝   （最多 8 台）
```

- 一个下载可以同时用上所有中转机的带宽；某台变慢或断开时，数据改走其他线路。
- 全程在应用层完成，不需要内核 MPTCP。中转机只转发 TCP，不需要安装任何程序，也拿不到密钥。
- TCP 和 UDP 都支持。
- 客户端：macOS 13 及以上、Windows 10/11（amd64）、Linux 命令行。出口：一键脚本安装，推荐 Debian 12 或 Ubuntu 22.04 以上（amd64、arm64，需要 systemd）。

它不是系统代理，也不会接管整台电脑的网络：每个「落地」是 `127.0.0.1` 上的一个端口，你的应用连接这个端口，流量就从出口发往对应的目标地址。

## 开始使用

**第一次用，请看[从零开始的教程](docs/TUTORIAL.zh-CN.md)。** 熟悉的话：

1. **出口服务器**：登录服务器，粘贴下面这行，按两次回车就能装完。记下显示的端口和密钥。

   ```sh
   curl -fsSLO https://github.com/Dsd1001/mpx-userspace/releases/latest/download/install.sh && bash install.sh
   ```

   服务商后台有「安全组」或「防火墙」的，要放行这个 TCP 端口。以后再运行 `bash install.sh`，可以查看密钥、重启、看日志、更新或卸载。

2. **中转机**：不用装任何东西，把一个 TCP 端口转发到「出口 IP:隧道端口」就行，用什么转发方法都可以。
3. **电脑**：[下载](#下载)并打开 MPX Userspace，在「设置」里填写密钥和每台中转机的 IPv4 地址、端口，保存。
4. 在首页「添加落地」：本地端口、目标地址、目标端口。目标由出口去连接，所以 `127.0.0.1` 指出口那台服务器自己。
5. 点「启动」。

换一台电脑时，可以在设置里「导出」再「导入」。导出的文件包含密钥，请妥善保管。

## 下载

都在[发布页](https://github.com/Dsd1001/mpx-userspace/releases/latest)：

| 用在 | 文件 |
|---|---|
| Mac（Apple 芯片和 Intel） | `MPX-Userspace-版本-macOS.dmg` |
| Windows | `MPX-Userspace-版本-Windows-Setup.exe`，免安装版是 `Windows-Portable.zip` |
| Linux 电脑 | `mpx-client-linux-amd64` 或 `arm64` |
| 出口服务器 | 用上面的一行命令，不用手动下载 |

Mac 和 Windows 第一次打开时可能会拦截，处理方法见[教程第 3 步](docs/TUTORIAL.zh-CN.md#第-3-步先不用中转机测试一下)。

Linux 客户端、中转机转发示例、拥塞控制、升级和故障排查见 [使用指南](docs/GUIDE.zh-CN.md)。

## 安全

- 拿到密钥的人可以经出口访问出口能连到的任何地址，包括出口的内网和本机服务。不要把密钥发给别人，也不要放到中转机上。
- 密钥在 macOS 上保存在钥匙串，在 Windows 上用 DPAPI 加密，在 Linux 上保存在权限 `0600` 的文件里。日志不记录密钥。

## 更多

- [从源码构建](docs/BUILDING.md)
- [协议实现说明](docs/PROTOCOL.md) · [调度模式](docs/SCHEDULER-MODES.md) · [MPX/4 协议](https://github.com/Dsd1001/MPX-4)

隧道引擎的部分性能改进（批量发送、待发数据扫描、对端帧大小限制）来自 [@nemomafu](https://github.com/nemomafu)。

许可证：[BSD 3-Clause](LICENSE)
