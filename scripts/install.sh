#!/usr/bin/env bash
# MPX Userspace 隧道出口：一键安装、更新和卸载。
#   bash install.sh             打开菜单
#   bash install.sh install     安装（--port 端口 可跳过提问）
#   bash install.sh info        显示连接信息
#   bash install.sh update      更新到最新版
#   bash install.sh uninstall   卸载
# scripts/build-linux.sh 会填入版本和校验值，请使用发布页里的 install.sh。
set -euo pipefail

VERSION=@@VERSION@@
SHA256_amd64=@@SHA256_amd64@@
SHA256_arm64=@@SHA256_arm64@@
RELEASES=https://github.com/Dsd1001/mpx-userspace/releases
BIN=/usr/local/bin/mpx-landing
CONFIG=/etc/mpx-landing/config.json
MANAGED=/etc/mpx-landing/managed.json
SELF=$(readlink -f "$0")
WORK=

say() { printf '%s\n' "$*"; }
good() { printf '\033[32m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*"; }
die() { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }
make_work() { WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT; }

ask() { # 提示 默认值
    local answer
    read -r -p "$1 [$2]：" answer </dev/tty || die "没有可用的输入，已取消。"
    printf '%s' "${answer:-$2}"
}

installed() { grep -Eq '"installed": *true' "$MANAGED" 2>/dev/null; }
setting() { sed -n "s/^ *\"$1\": *\"\\([^\"]*\\)\".*/\\1/p" "$CONFIG"; }

check_system() {
    [[ $(uname -s) == Linux ]] || die "只能装在 Linux 服务器上。"
    case $(uname -m) in
        x86_64 | amd64) ARCH=amd64 SHA256=$SHA256_amd64 ;;
        aarch64 | arm64) ARCH=arm64 SHA256=$SHA256_arm64 ;;
        *) die "不支持这种处理器：$(uname -m)。需要 x86_64 或 arm64。" ;;
    esac
    [[ -d /run/systemd/system ]] || die "这个系统没有使用 systemd。建议重装为 Debian 12 或 Ubuntu 22.04 以上。"
    local systemd
    systemd=$(systemctl --version | sed -n '1s/^systemd \([0-9]*\).*/\1/p')
    ((systemd >= 237)) || die "系统版本太旧（systemd $systemd）。建议重装为 Debian 12 或 Ubuntu 22.04 以上。"
}

fetch() { # 网址 文件
    if command -v curl >/dev/null; then
        curl -fL --retry 3 --connect-timeout 15 --progress-bar -o "$2" "$1"
    elif command -v wget >/dev/null; then
        wget -q --tries=3 --timeout=15 -O "$2" "$1"
    else
        die "请先安装 curl。"
    fi || die "下载失败：$1"$'\n'"也可以在自己电脑上下载这个文件，传到 $SELF 所在的文件夹，再运行一次。"
}

# 把校验过的程序放到 $WORK/mpx-landing。脚本旁边有同名文件时不下载。
get_program() {
    local name=mpx-landing-linux-$ARCH beside
    beside=$(dirname "$SELF")/$name
    [[ $SHA256 =~ ^[0-9a-f]{64}$ ]] || die "这是源码里的脚本，请使用发布页里的 install.sh。"
    make_work
    if [[ -f $beside ]] && echo "$SHA256  $beside" | sha256sum -c --status; then
        cp "$beside" "$WORK/mpx-landing"
    else
        say "正在下载 $name $VERSION …"
        fetch "$RELEASES/download/v$VERSION/$name" "$WORK/mpx-landing"
    fi
    echo "$SHA256  $WORK/mpx-landing" | sha256sum -c --status || die "文件校验不通过，没有安装。请重新运行。"
    chmod 755 "$WORK/mpx-landing"
}

port_busy() { command -v ss >/dev/null && [[ -n $(ss -Hltn "sport = :$1") ]]; }
valid_port() { [[ $1 =~ ^[1-9][0-9]{3,4}$ ]] && (($1 >= 1024 && $1 <= 65535)); }

open_firewall() {
    if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q '^Status: active'; then
        ufw allow "$1/tcp" >/dev/null && say "已在 ufw 里放行 TCP $1。"
    elif command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
        firewall-cmd -q --add-port="$1/tcp" && firewall-cmd -q --permanent --add-port="$1/tcp" && say "已在 firewalld 里放行 TCP $1。"
    elif command -v iptables >/dev/null && iptables -S INPUT 2>/dev/null | grep -Eq '^-P INPUT DROP|-j (DROP|REJECT)'; then
        warn "这台服务器有自己的 iptables 规则，如果连不上，请放行 TCP $1。"
    fi || warn "防火墙没有自动放行，请手动放行 TCP $1。"
}

do_install() {
    installed && { say "已经装好了。"; do_info; return; }
    [[ ! -e $BIN ]] || die "$BIN 已经存在，但不是用这个脚本装的，没有改动它。"
    local port=${PORT:-} key config
    if [[ -z $port ]]; then
        say "隧道端口：中转机要转发到的端口。不确定就直接回车。"
        while port=$(ask "端口" 24001); do
            valid_port "$port" || { warn "请填 1024 到 65535 之间的数字。"; continue; }
            port_busy "$port" && { warn "端口 $port 已被其他程序占用，请换一个。"; continue; }
            break
        done
    fi
    valid_port "$port" || die "端口需要在 1024 到 65535 之间。"
    ! port_busy "$port" || die "端口 $port 已被其他程序占用，请换一个。"
    get_program
    umask 077
    config=$WORK/config.json
    if [[ -f $CONFIG ]]; then # 卸载时保留下来的
        say "找到上次保留的配置，继续使用原来的密钥。"
        sed "s/^\\( *\"listen\": *\"\\).*:[0-9]*\"/\\10.0.0.0:$port\"/" "$CONFIG" >"$config"
    else
        key=$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')
        printf '{"schema_version":2,"listen":"0.0.0.0:%s","transport_key":"%s","max_sessions":32,"scheduler_mode":"auto"}\n' "$port" "$key" >"$config"
    fi
    # 服务自己没有权限加载 BBR，所以在这里加载，并在开机时加载。
    if modprobe tcp_bbr 2>/dev/null; then echo tcp_bbr >/etc/modules-load.d/mpx-landing.conf; chmod 644 /etc/modules-load.d/mpx-landing.conf; fi
    "$WORK/mpx-landing" install --config "$config" --yes --start >"$WORK/log" 2>&1 || { cat "$WORK/log"; journalctl -u mpx-landing -n 10 -o cat --no-pager 2>/dev/null || true; die "安装没有成功，已撤销。"; }
    open_firewall "$port"
    say
    good "安装完成，已经在运行，重启服务器后会自动启动。"
    do_info
}

do_info() {
    installed || die "还没有安装。"
    local port address
    port=$(setting listen)
    port=${port##*:}
    # 只看本机网卡，不向外部网站查询。
    address=$(ip -4 route get 192.0.2.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p') || true
    case $address in
        "" | 10.* | 127.* | 192.168.* | 169.254.* | 172.1[6-9].* | 172.2[0-9].* | 172.3[01].* | 100.6[4-9].* | 100.[7-9][0-9].* | 100.1[01][0-9].* | 100.12[0-7].*)
            address="这台服务器的公网 IP（在服务商面板里看）" ;;
    esac
    say
    say "──────────────── 连接信息 ────────────────"
    say "出口地址：$address"
    say "隧道端口：$port（TCP）"
    say "隧道密钥：$(setting transport_key)"
    say "──────────────────────────────────────────"
    say "1. 服务商面板里有「安全组」或「防火墙」的，要放行 TCP $port。"
    say "2. 在每台中转机上，把一个 TCP 端口转发到「出口地址:$port」。"
    say "3. 在客户端「设置」里填隧道密钥，和每台中转机的 IP、端口。"
    warn "密钥等于这台服务器的通行证，不要发给别人，也不要截图。"
    systemctl is-active --quiet mpx-landing || warn "注意：出口现在没有运行。在菜单里选「重启」，或查看日志。"
}

do_update() {
    installed || die "还没有安装。"
    make_work
    say "正在检查新版本…"
    fetch "$RELEASES/latest/download/install.sh" "$WORK/install.sh"
    bash -n "$WORK/install.sh" && grep -q '^SHA256_amd64=[0-9a-f]\{64\}$' "$WORK/install.sh" || die "下载的脚本不完整，没有更新。"
    cat "$WORK/install.sh" >"$SELF"
    rm -rf "$WORK"
    exec bash "$SELF" apply-update
}

apply_update() {
    installed || die "还没有安装。"
    if echo "$SHA256  $BIN" | sha256sum -c --status; then good "已经是最新版（$VERSION）。"; return; fi
    get_program
    "$WORK/mpx-landing" upgrade --source "$WORK/mpx-landing" --sha256 "$SHA256" || die "更新没有成功，仍在使用原来的版本。"
    good "已更新到 $VERSION，密钥和端口不变。"
}

do_uninstall() {
    installed || die "还没有安装。"
    local port purge=()
    port=$(setting listen)
    if [[ -z $YES ]]; then
        [[ $(ask "确定卸载？所有设备都会断开。输入 yes 继续" no) == yes ]] || { say "已取消。"; return; }
        [[ $(ask "同时删除密钥和配置？输入 yes 删除，回车保留" no) != yes ]] || purge=(--purge)
    fi
    "$BIN" uninstall --yes ${purge[@]+"${purge[@]}"} >/dev/null || die "卸载没有完成。"
    rm -f /etc/modules-load.d/mpx-landing.conf
    good "已卸载。"
    say "防火墙里放行的 TCP ${port##*:} 没有收回，不再需要可以自己删除。"
}

menu() {
    local state choice
    while true; do
        state="未安装"
        if installed; then state="已停止"; systemctl is-active --quiet mpx-landing && state="运行中"; fi
        say
        say "MPX Userspace 隧道出口 $VERSION   当前：$state"
        say "  1  安装"
        say "  2  查看连接信息（含密钥）"
        say "  3  重启"
        say "  4  查看日志"
        say "  5  更新"
        say "  6  卸载"
        say "  0  退出"
        choice=$(ask "请输入数字" "$(installed && echo 2 || echo 1)") || return 0
        case $choice in
            1) (do_install) || true ;;
            2) (do_info) || true ;;
            3) "$BIN" restart && good "已重启。" || true ;;
            4) journalctl -u mpx-landing -n 40 --no-pager || true ;;
            5) (do_update) || true; exec bash "$SELF" ;;
            6) (do_uninstall) || true ;;
            0) return ;;
            *) warn "没有这个选项。" ;;
        esac
    done
}

COMMAND=menu PORT= YES=
if [[ $# -gt 0 && $1 != -* ]]; then COMMAND=$1; shift; fi
while (($#)); do
    case $1 in
        --port) PORT=${2:-}; [[ -n $PORT ]] || die "--port 后面要写端口。"; shift 2 ;;
        --yes) YES=1; shift ;;
        -h | --help) COMMAND=help; shift ;;
        *) die "不认识的参数：$1" ;;
    esac
done
[[ $COMMAND != help ]] || { sed -n '2,8p' "$SELF" | sed 's/^# \{0,1\}//'; exit 0; }
if ((EUID != 0)); then
    command -v sudo >/dev/null || die "请用 root 用户运行。"
    say "需要管理员权限，可能会要求输入当前用户的密码。"
    exec sudo bash "$SELF" "$COMMAND" ${PORT:+--port "$PORT"} ${YES:+--yes}
fi
check_system
case $COMMAND in
    menu) menu ;;
    install) do_install ;;
    info) do_info ;;
    update) do_update ;;
    apply-update) apply_update ;;
    uninstall) do_uninstall ;;
    *) die "不认识的命令：$COMMAND" ;;
esac
