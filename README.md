# yamabiko-node-install

在全新 Debian / Ubuntu（systemd）VPS 上一键部署 tsubasa（Yamabiko）节点：装二进制、写 systemd 服务、开端口跳跃、打印分享链接。

## 用法

```bash
curl -fsSL https://raw.githubusercontent.com/jidori0527/yamabiko-node-install/main/yamabiko-node-install.sh | sudo bash -s -- --name Node1
```

（raw 访问慢的话可用同一份的镜像：`https://dl.1122275.xyz/yamabiko-node-install.sh`）

## 选项

| 选项 | 说明 | 默认 |
| --- | --- | --- |
| `--name NAME` | 节点名（分享链接 `#` 后面） | hostname |
| `--port N` | UDP 监听端口 | `15300` |
| `--hop A-B` | 端口跳跃范围，`off` 关闭 | `15000-15999` |
| `--tun-addr ADDR` | 节点 TUN 内网地址；可逗号加 IPv6（如 `10.9.2.1/24,fd09::1/64`，节点同时承载 IPv6 + NAT66，要求机器有 IPv6 出口）。非默认时分享链接自动带 `&tun=10.9.2.2/24`；客户端若仍用默认 `10.9.0.2/24` 不在节点网关网段里，流量不通 | `10.9.0.1/24` |
| `--sni NAME` | 握手伪装域名（`look-site`） | `www.cloudflare.com` |
| `--look quic / off` | 握手伪装；`off` 退回 `-obfs -obfs-prefix none` | `quic` |
| `--password PW` | 连接密钥 | 随机生成（重跑保留） |
| `--wan-if IF` | WAN 网卡 | 默认路由网卡 |
| `--status` / `--link` / `--uninstall` | 查状态 / 打印链接 / 卸载 | |

重跑是幂等的：没显式给的参数和密钥沿用上一次的值。

## 它做什么

- 从 `dl.1122275.xyz/yamabiko-node` 下载上游 tsubasa **313.90** 节点二进制（wire protocol 2，客户端也须 310+，312/313 与 310 同代互通）（linux amd64 / arm64，sha256 校验），装到 `/usr/local/bin/tsubasa-tun`
- 写 `/etc/tsubasa/tun.env`（600）：密钥 + `-mode server -listen :15300-15307 -tun-addr 10.9.0.1/24 -gateway -multi -streams -fec -look quic -look-site www.cloudflare.com:443`；跳跃开着时监听 `:PORT`…`:PORT+7` 这 8 个端口（tsubasa 自己的端口范围），`--hop off` 时只监听 `:PORT`
- 安装 systemd 单元 `tsubasa-tun.service` 与 `/usr/local/bin/tsubasa-net.sh`：跳跃 dport 用 nft 分散到这段端口（没有 nft 退回 iptables REDIRECT 到首端口），并放行 `tsub0` 的 FORWARD；`--tun-addr` 带 IPv6 时网关同时做 IPv4/IPv6 NAT
- 启动并等 `tsub0` 起来，打印 `tsubasa://…?look=quic&sni=www.cloudflare.com&hop=15000-15999` 分享链接；`--tun-addr` 不是默认 `10.9.0.1/24` 时再带 `&tun=10.9.2.2/24`（客户端内网地址，对应服务端 `.1/24` + 客户端 `.2/24`）
- ufw 已启用时自动放行端口

## 要求

- Debian / Ubuntu + systemd，root 运行
- 内核支持 TUN（`/dev/net/tun`）
- 容器环境请用 docker 方案，不用本脚本

## 卸载

```bash
sudo bash yamabiko-node-install.sh --uninstall
```

## 上游

协议与核心：[AFK-in-RL/yamabiko](https://github.com/AFK-in-RL/yamabiko)（tsubasa）
