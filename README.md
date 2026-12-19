# yamabiko-node-install

在全新 Debian / Ubuntu（systemd）VPS 上一键部署 tsubasa（Yamabiko）节点：装二进制、写 systemd 服务、开端口跳跃、打印分享链接。

## 用法

```bash
curl -fsSL https://raw.githubusercontent.com/jidori0527/yamabiko-node-install/main/yamabiko-node-install.sh | sudo bash -s -- --name MyNode
```

（raw 访问慢的话可用同一份的镜像：`https://dl.1122275.xyz/yamabiko-node-install.sh`）

## 选项

| 选项 | 说明 | 默认 |
| --- | --- | --- |
| `--name NAME` | 节点名（分享链接 `#` 后面） | hostname |
| `--port N` | UDP 监听端口 | `15300` |
| `--hop A-B` | 端口跳跃范围，`off` 关闭 | `15000-15999` |
| `--sni NAME` | 握手伪装域名（`look-site`） | `www.cloudflare.com` |
| `--look quic / off` | 握手伪装；`off` 退回 `-obfs -obfs-prefix none` | `quic` |
| `--password PW` | 连接密钥 | 随机生成（重跑保留） |
| `--wan-if IF` | WAN 网卡 | 默认路由网卡 |
| `--status` / `--link` / `--uninstall` | 查状态 / 打印链接 / 卸载 | |

重跑是幂等的：没显式给的参数和密钥沿用上一次的值。

## 它做什么

- 从 `dl.1122275.xyz/yamabiko-node` 下载带 idle-quiesce 补丁的 tsubasa 1.0.0-rc.3 节点二进制（linux amd64 / arm64，sha256 校验），装到 `/usr/local/bin/tsubasa-tun`
- 写 `/etc/tsubasa/tun.env`（600）：密钥 + `-mode server -listen :15300 -tun-addr 10.9.0.1/24 -gateway -multi -streams -fec -look quic -look-site www.cloudflare.com:443`
- 安装 systemd 单元 `tsubasa-tun.service` 与 `/usr/local/bin/tsubasa-net.sh`（iptables 端口跳跃 REDIRECT + tsub0 FORWARD 放行）
- 启动并等 `tsub0` 起来，打印 `tsubasa://…?look=quic&sni=www.cloudflare.com&hop=15000-15999` 分享链接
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
