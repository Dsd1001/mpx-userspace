# 使用指南

第一次安装请看[从零开始的教程](TUTORIAL.zh-CN.md)。这里是更详细的说明。

## 出口：mpx-landing

一般用一键脚本 `install.sh` 安装，端口可以直接写在命令里：`bash install.sh install --port 24001`。

脚本会核对程序的 SHA-256，并让系统在开机时加载 BBR。

想自己控制每一步，可以直接使用程序：不带参数运行会进入中文菜单，也可以准备好配置文件安装（[示例](examples/landing.json)）：

```sh
chmod 600 landing.json
sudo ./mpx-landing-linux-amd64 install --config landing.json --yes --start
```

| 内容 | 位置 |
|---|---|
| 程序 | `/usr/local/bin/mpx-landing` |
| 配置 | `/etc/mpx-landing/config.json` |
| 服务 | `mpx-landing.service` |

常用命令：`status`、`logs`、`doctor`、`config --show-key`、`config --edit`、`restart`。

升级：`sudo mpx-landing upgrade --source ./新文件 --sha256 <发布页的 SHA-256>`；不正常时 `sudo mpx-landing rollback`。

卸载：`sudo mpx-landing uninstall --yes`，加 `--purge` 会同时删除配置和密钥。

一台设备占用一个会话，断开的会话最多保留 30 秒，`max_sessions` 要留出余量。防火墙需要放行监听端口，最好只允许中转机的地址。

配置里的 `routes` 是可选的，用来给目的地起名字，客户端可以只报名字而不知道地址。桌面版不使用它。

## 中转机

中转机只要把 TCP 端口原样转发到出口，用什么工具都可以。例如 HAProxy：

```text
listen mpx
    mode tcp
    bind :24001
    server exit 203.0.113.10:24001
```

或者 nftables（需要 `net.ipv4.ip_forward=1`）：

```text
table ip mpx {
    chain prerouting { type nat hook prerouting priority dstnat; tcp dport 24001 dnat to 203.0.113.10:24001; }
    chain postrouting { type nat hook postrouting priority srcnat; ip daddr 203.0.113.10 tcp dport 24001 masquerade; }
}
```

不要在中转机上做 TLS、协议识别或限速，也不要把密钥放在上面。

## 拥塞控制

出口、目标服务器和用 HAProxy 这类程序转发的中转机，建议系统默认使用 BBR：

```sh
echo tcp_bbr | sudo tee /etc/modules-load.d/bbr.conf && sudo modprobe tcp_bbr
printf 'net.core.default_qdisc = fq\nnet.ipv4.tcp_congestion_control = bbr\n' | sudo tee /etc/sysctl.d/99-bbr.conf
sudo sysctl -p /etc/sysctl.d/99-bbr.conf
```

`mpx-landing` 会自己为隧道连接选择 BBR，内核不支持时使用 CUBIC。用 nftables 转发的中转机不受这项设置影响。

## 桌面客户端

- 落地可以随时增删和开关，不影响其他落地；改动隧道会重连一次。
- 调度模式选 Weighted 时，每台中转机都要填下行 Mbps。不确定就用 Auto。各模式见 [调度模式](SCHEDULER-MODES.md)。
- 「后台常驻」会随登录启动，并在唤醒、断网或引擎异常后自动恢复。
- macOS 版没有经过 Apple 公证时，第一次打开需要在「系统设置 › 隐私与安全性」里允许；更新之后，系统可能再问一次是否允许读取钥匙串，选「始终允许」。

## Linux 客户端：mpx-client

配置文件与桌面版导出的相同（[示例](examples/client.json)），权限必须是 `0600`：

```sh
./mpx-client-linux-amd64 validate --config client.json
./mpx-client-linux-amd64 run --config client.json
```

`local` 里每一项是一个落地：`listen_port` 是本机端口，`address` 是目标（IPv6 要加方括号，如 `[2001:db8::1]:443`），`name` 可以不填。运行状态以每行一个 JSON 输出。

不带 `--config` 时从标准输入读取配置；之后写入的每一份新配置会替换正在使用的配置。

用 systemd 运行：

```ini
[Unit]
Description=MPX Userspace client
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/local/bin/mpx-client run --config /etc/mpx-client.json
Restart=on-failure
RestartSec=3
LimitNOFILE=16384

[Install]
WantedBy=multi-user.target
```

## 故障排查

| 现象 | 检查 |
|---|---|
| 所有线路都离线 | 出口 `sudo mpx-landing status` 是否在运行；防火墙；中转机是否转发到正确的端口 |
| 提示认证失败 | 两端密钥是否相同 |
| 只有一台离线 | 那台中转机的转发和线路 |
| 线路在线，某个落地打不开 | 在出口上测试能否连到目标地址；域名由出口解析 |
| 下载慢 | 先单独测出口到目标的速度，再确认上面的 BBR 设置；看「线路」页哪台没有跑满 |
| 本地端口无法打开 | 端口被其他程序占用，换一个 |
