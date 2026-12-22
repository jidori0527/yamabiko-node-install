#!/usr/bin/env bash
# yamabiko-node-install.sh — 一键在 Debian/Ubuntu（systemd）VPS 部署 tsubasa (Yamabiko) 节点
#
# 用法:
#   bash yamabiko-node-install.sh [选项]
#   bash yamabiko-node-install.sh --status | --link | --uninstall
#
# 选项:
#   --name NAME       节点名（分享链接 # 后面），默认沿用已装的或 hostname
#   --port N          UDP 监听端口，默认 15300
#   --hop A-B         端口跳跃范围，默认 15000-15999；--hop off 关闭
#   --sni NAME        握手伪装域名（look quic 的 look-site），默认 www.cloudflare.com
#   --look quic|off   握手伪装，默认 quic；off 改回 -obfs -obfs-prefix none
#   --tun-addr CIDR  节点 TUN 内网地址，默认 10.9.0.1/24（同机已有 10.9.0.0/24 或 /30 的 TUN 时换开，如 10.9.2.1/24）；
#                     可逗号加 IPv6（如 10.9.2.1/24,fd09::1/64），节点同时承载 IPv6 + NAT66
#   --password PW     连接密钥，默认随机（重跑保留原有密钥）
#   --wan-if IF       WAN 网卡，默认取默认路由的网卡
#   -h, --help        本帮助
#
# 默认装上游 tsubasa 310.29 二进制（GitHub release 镜像到 dl.1122275.xyz，sha256 校验）。
set -euo pipefail

BIN_BASE="${YAMABIKO_BIN_BASE:-https://dl.1122275.xyz/yamabiko-node}"
VER="310.29"
ENV_FILE=/etc/tsubasa/tun.env
UNIT=/etc/systemd/system/tsubasa-tun.service
BIN=/usr/local/bin/tsubasa-tun
NETSH=/usr/local/bin/tsubasa-net.sh
SVC=tsubasa-tun.service

NAME=""; PORT=""; HOP=""; SNI=""; LOOK=""; PASSWORD=""; WAN_IF=""; TUN_ADDR=""
ACTION=install

die() { echo "错误: $*" >&2; exit 1; }
as_root() { [ "$(id -u)" -eq 0 ] || die "需要 root 运行（sudo bash $0）"; }
env_get() { sed -n "s/^$1=//p" "$ENV_FILE" 2>/dev/null | head -1; }

print_link() {
  local pw port hop sni look name ip q tun t4 tc
  pw=$(env_get TSUBASA_PASSWORD); port=$(env_get YAMABIKO_PORT); hop=$(env_get YAMABIKO_HOP)
  sni=$(env_get YAMABIKO_SNI); look=$(env_get YAMABIKO_LOOK); name=$(env_get YAMABIKO_NODE_NAME)
  [ -n "$pw" ] || die "没有 $ENV_FILE，先跑安装"
  [ -n "$port" ] || port=15300
  ip=$(curl -4 -fsS --max-time 8 https://api.ipify.org 2>/dev/null || true)
  if [ -z "$ip" ]; then
    ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' || true)
  fi
  [ -n "$ip" ] || ip="<公网IP>"
  if [ "$look" = "quic" ] && [ -n "$sni" ]; then q="look=quic&sni=$sni"; else q="obfs=quic"; fi
  if [ -n "$hop" ] && [ "$hop" != "off" ]; then q="$q&hop=$hop"; fi
  # 节点 --tun-addr 不是默认 10.9.0.1/24 时，客户端默认的 10.9.0.2/24 不在节点网关网段里，
  # 流量会被丢；把客户端该用的 .2/24 写进链接的 tun= 参数（App 导入后填入「内网地址」）。
  tun=$(env_get YAMABIKO_TUN_ADDR)
  if [ -n "$tun" ] && [ "$tun" != "10.9.0.1/24" ]; then
    t4="${tun%%,*}"
    tc=$(printf '%s' "$t4" | sed -E 's#^([0-9]+\.[0-9]+\.[0-9]+)\.1/([0-9]+)$#\1.2/\2#')
    if [ -n "$tc" ] && [ "$tc" != "$t4" ]; then q="$q&tun=$tc"; fi
  fi
  echo "tsubasa://$pw@$ip:$port?$q#$name"
}

do_install() {
  as_root
  command -v systemctl >/dev/null 2>&1 || die "没有 systemd（容器环境请用 docker 配方）"
  [ -d /etc/apt ] || die "这个脚本只面向 Debian/Ubuntu"
  local arch
  case "$(uname -m)" in
    x86_64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) die "不支持的架构: $(uname -m)" ;;
  esac

  local need=()
  command -v curl >/dev/null 2>&1 || need+=(curl ca-certificates)
  command -v iptables >/dev/null 2>&1 || need+=(iptables)
  command -v ip >/dev/null 2>&1 || need+=(iproute2)
  if [ "${#need[@]}" -gt 0 ]; then
    echo "== 安装依赖: ${need[*]}"
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${need[@]}"
  fi

  # 已装过的值：重跑没显式给就用原来的
  if [ -f "$ENV_FILE" ]; then
    [ -n "$NAME" ] || NAME=$(env_get YAMABIKO_NODE_NAME || true)
    [ -n "$PORT" ] || PORT=$(env_get YAMABIKO_PORT || true)
    [ -n "$HOP" ] || HOP=$(env_get YAMABIKO_HOP || true)
    [ -n "$SNI" ] || SNI=$(env_get YAMABIKO_SNI || true)
    [ -n "$LOOK" ] || LOOK=$(env_get YAMABIKO_LOOK || true)
    [ -n "$WAN_IF" ] || WAN_IF=$(env_get YAMABIKO_WAN_IF || true)
    [ -n "$TUN_ADDR" ] || TUN_ADDR=$(env_get YAMABIKO_TUN_ADDR || true)
  fi
  [ -n "$NAME" ] || NAME=$(hostname -s 2>/dev/null || hostname)
  [ -n "$PORT" ] || PORT=15300
  [ -n "$HOP" ] || HOP=15000-15999
  [ -n "$SNI" ] || SNI=www.cloudflare.com
  [ -n "$LOOK" ] || LOOK=quic
  [ -n "$TUN_ADDR" ] || TUN_ADDR=10.9.0.1/24
  [ -n "$WAN_IF" ] || WAN_IF=$(ip -4 route show default | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
  [ -n "$WAN_IF" ] || die "找不到默认路由网卡，用 --wan-if 指定"
  case "$PORT" in (*[!0-9]*|'') die "端口不对: $(echo "$PORT" | tr -d '0-9' | head -c 8)";; esac
  if [ "$HOP" != "off" ]; then
    case "$HOP" in (*-*-*|*-*' '-*|'') die "hop 格式应为 15000-15999 或 off" ;; esac
    case "${HOP/-/}" in (*[!0-9]*) die "hop 格式应为 15000-15999 或 off" ;; esac
  fi
  [ "$LOOK" = "quic" ] || [ "$LOOK" = "off" ] || die "--look 只能是 quic 或 off"
  case "${TUN_ADDR%%,*}" in ([0-9]*.[0-9]*.[0-9]*.[0-9]*/[0-9]*) ;; (*) die "tun-addr 格式应为 a.b.c.d/24 或 a.b.c.d/24,fd09::1/64: $TUN_ADDR" ;; esac

  local f="tsubasa-tun-$VER-linux-$arch" tmp
  tmp=$(mktemp -d)
  echo "== 下载 $f"
  curl -fsSL --retry 3 --connect-timeout 15 -o "$tmp/$f" "$BIN_BASE/$f" || die "下载失败: $BIN_BASE/$f"
  curl -fsSL --retry 3 --connect-timeout 15 -o "$tmp/sums" "$BIN_BASE/SHA256SUMS-$VER.txt" || die "下载校验文件失败"
  ( cd "$tmp" && grep -F " $f" sums | sha256sum -c - >/dev/null ) || die "sha256 校验失败"

  install -m 0755 "$tmp/$f" "$BIN.new"
  [ -f "$BIN" ] && cp -a "$BIN" "$BIN.bak"
  mv -f "$BIN.new" "$BIN"
  "$BIN" -version | head -1
  rm -rf "$tmp"

  local pw="$PASSWORD"
  if [ -z "$pw" ]; then
    if [ -f "$ENV_FILE" ] && grep -q '^TSUBASA_PASSWORD=' "$ENV_FILE"; then
      pw=$(env_get TSUBASA_PASSWORD)
    else
      pw=$(od -An -tx1 -N12 /dev/urandom | tr -d ' \n')
    fi
  fi

  # 跳跃开着时让 tsubasa 自己监听一段端口（FIRST-LAST，最多 64 个），
  # 跳跃进来的 UDP 分散到这段端口上；关着时只监听 $PORT。
  local lookpart flags listenpart portrange
  listenpart=":$PORT"; portrange="$PORT"
  if [ "$HOP" != "off" ]; then listenpart=":$PORT-$((PORT+7))"; portrange="$PORT-$((PORT+7))"; fi
  if [ "$LOOK" = "quic" ]; then lookpart="-look quic -look-site $SNI:443"; else lookpart="-obfs -obfs-prefix none"; fi
  flags="-mode server -listen $listenpart -tun-addr $TUN_ADDR -gateway -multi -streams -fec -conn-window 64M $lookpart"

  mkdir -p /etc/tsubasa
  umask 077
  cat > "$ENV_FILE" <<EOF
TSUBASA_PASSWORD=$pw
TSUBASA_FLAGS=$flags
YAMABIKO_PORT=$PORT
YAMABIKO_HOP=$HOP
YAMABIKO_SNI=$SNI
YAMABIKO_LOOK=$LOOK
YAMABIKO_WAN_IF=$WAN_IF
YAMABIKO_TUN_ADDR=$TUN_ADDR
YAMABIKO_NODE_NAME=$NAME
EOF
  chmod 600 "$ENV_FILE"
  umask 022

  local hopt="" hopn=""
  [ "$HOP" = "off" ] || hopt="${HOP/-/:}"
  [ "$HOP" = "off" ] || hopn="${HOP/-/-}"
  cat > "$NETSH" <<EOF
#!/bin/sh
# tsubasa-net: 端口跳跃重定向 + tsub0 FORWARD 放行（幂等；由 yamabiko-node-install.sh 生成）
# tsubasa 监听 $listenpart；跳跃 dport 用 nft 分散到这段端口（没有 nft 退回 iptables 到首端口）。
PORT=$PORT
PORTS=$portrange
HOP="$hopt"
HOPN="$hopn"
WAN_IF="$WAN_IF"
if [ -n "\$HOP" ]; then
  if command -v nft >/dev/null 2>&1; then
    nft delete table ip tsubasa_hop 2>/dev/null || true
    printf 'table ip tsubasa_hop {\n\tchain prerouting {\n\t\ttype nat hook prerouting priority dstnat; policy accept;\n\t\tiifname "%s" udp dport %s counter redirect to :%s\n\t}\n}\n' "\$WAN_IF" "\$HOPN" "\$PORTS" | nft -f -
  else
    iptables -t nat -C PREROUTING -i "\$WAN_IF" -p udp -m multiport --dports "\$HOP" -j REDIRECT --to-ports "\$PORT" 2>/dev/null \\
      || iptables -t nat -A PREROUTING -i "\$WAN_IF" -p udp -m multiport --dports "\$HOP" -j REDIRECT --to-ports "\$PORT"
  fi
fi
iptables -C FORWARD -i tsub0 -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i tsub0 -j ACCEPT
iptables -C FORWARD -o tsub0 -j ACCEPT 2>/dev/null || iptables -I FORWARD 2 -o tsub0 -j ACCEPT
EOF
  chmod 755 "$NETSH"

  cat > "$UNIT" <<EOF
[Unit]
Description=tsubasa TUN VPN (Yamabiko node $NAME)
Documentation=https://github.com/AFK-in-RL/tsubasa
After=network-online.target
Wants=network-online.target

[Service]
Type=exec
EnvironmentFile=$ENV_FILE
ExecStartPre=$NETSH
ExecStart=$BIN \$TSUBASA_FLAGS
Restart=on-failure
RestartSec=5s
KillSignal=SIGTERM
TimeoutStopSec=20s
LimitNOFILE=1048576
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW
DeviceAllow=/dev/net/tun rw
NoNewPrivileges=yes
ProtectHome=yes
ProtectControlGroups=yes
RestrictNamespaces=yes
LockPersonality=yes

[Install]
WantedBy=multi-user.target
EOF

  systemctl daemon-reload
  systemctl enable "$SVC" >/dev/null 2>&1 || true
  systemctl restart "$SVC"
  local i ok=""
  for i in $(seq 1 30); do
    if systemctl is-active --quiet "$SVC" && ip link show tsub0 >/dev/null 2>&1; then ok=1; break; fi
    sleep 0.5
  done
  if [ -z "$ok" ]; then
    echo "!! 服务没起来，最近日志:" >&2
    journalctl -u "$SVC" -n 20 --no-pager >&2 || true
    exit 1
  fi

  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
    echo "== ufw 已启用，放行 UDP $PORT / $HOP"
    ufw allow "$PORT"/udp >/dev/null || true
    [ "$HOP" = "off" ] || ufw allow "${HOP/-/:}"/udp >/dev/null || true
  fi

  echo
  echo "== 部署完成: $SVC active, UDP $listenpart, 伪装 $LOOK, 跳跃 $HOP, 网卡 $WAN_IF, tun $TUN_ADDR"
  echo "== 分享链接:"
  print_link
}

do_status() {
  as_root
  systemctl is-active "$SVC" || true
  systemctl status "$SVC" --no-pager -n 5 2>/dev/null | head -12 || true
  ip -4 addr show tsub0 2>/dev/null | head -3 || echo "(没有 tsub0)"
  [ -f "$ENV_FILE" ] && print_link
}

do_uninstall() {
  as_root
  local port hop wan pw
  port=$(env_get YAMABIKO_PORT || true); hop=$(env_get YAMABIKO_HOP || true); wan=$(env_get YAMABIKO_WAN_IF || true)
  systemctl disable --now "$SVC" 2>/dev/null || true
  if [ -n "$port" ] && [ -n "$wan" ] && [ -n "$hop" ] && [ "$hop" != "off" ]; then
    iptables -t nat -D PREROUTING -i "$wan" -p udp -m multiport --dports "${hop/-/:}" -j REDIRECT --to-ports "$port" 2>/dev/null || true
  fi
  nft delete table ip tsubasa_hop 2>/dev/null || true
  iptables -D FORWARD -i tsub0 -j ACCEPT 2>/dev/null || true
  iptables -D FORWARD -o tsub0 -j ACCEPT 2>/dev/null || true
  rm -f "$UNIT" "$NETSH" "$BIN" "$BIN.bak"
  rm -rf /etc/tsubasa
  systemctl daemon-reload
  echo "== 已卸载 tsubasa-tun"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --name) NAME="${2:?}"; shift 2 ;;
    --port) PORT="${2:?}"; shift 2 ;;
    --hop) HOP="${2:?}"; shift 2 ;;
    --sni) SNI="${2:?}"; shift 2 ;;
    --look) LOOK="${2:?}"; shift 2 ;;
    --password) PASSWORD="${2:?}"; shift 2 ;;
    --wan-if) WAN_IF="${2:?}"; shift 2 ;;
    --tun-addr) TUN_ADDR="${2:?}"; shift 2 ;;
    --status) ACTION=status; shift ;;
    --link) ACTION=link; shift ;;
    --uninstall) ACTION=uninstall; shift ;;
    -h|--help) sed -n '2,25p' "$0" 2>/dev/null || true; exit 0 ;;
    *) die "未知参数: $1（--help 看用法）" ;;
  esac
done

case "$ACTION" in
  install) do_install ;;
  status) do_status ;;
  link) as_root; print_link ;;
  uninstall) do_uninstall ;;
esac
