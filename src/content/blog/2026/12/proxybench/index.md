---
title: 'Mihomo 代理状态查询与 VPS 网络质量测试'
publishDate: '2026-12-12'
description: 'Mihomo 代理状态查询与 VPS 网络质量测试'
tags:
  - Proxy
language: '中文'
heroImage:
  src: './hero.webp'
  alt: '三台服务器通过两条发光线路连接，上方显示延迟波形'
---

自建代理的体验主要取决于网络线路、延迟、丢包、抖动和实际吞吐量，而非 VPS 的 CPU 或内存配置。本文整理 macOS 和 Ubuntu 下常用的 Mihomo 管理及网络质量测试命令，并以普通电信 163 线路和 CN2 GIA 线路为例进行对比。

## 1. 测试环境

- 客户端：macOS / Ubuntu
- 代理内核：Mihomo（Clash），本次使用 v1.19.34
- 代理协议：VLESS + REALITY，TCP 443
- HTTP/SOCKS 混合代理端口：7890
- RESTful API：Ubuntu 使用 9090，macOS 使用 9093（以实际配置为准）

先设置两个 VPS 的地址。下列 IP 为文档示例地址，执行前需要替换为实际地址。

```bash
export VPS67="192.0.2.67"
export VPS95="192.0.2.95"
export PROXY_URL="http://127.0.0.1:7890"
export MIHOMO_API="http://127.0.0.1:9090"
# macOS 如使用 9093：
# export MIHOMO_API="http://127.0.0.1:9093"
```

## 2. Mihomo 服务管理

Ubuntu 上通过 systemd 管理服务（服务名以实际环境为准）：

```bash
systemctl status clash
sudo systemctl restart clash
systemctl cat clash
sudo ss -lntp | grep -E '7890|9090|9093|mihomo|clash'
sudo journalctl -u clash -f
sudo journalctl -u clash -n 100
```

查看版本和检查配置：

```bash
mihomo -v
mihomo -t -f /opt/clash/config.yaml
```

可执行文件名及配置路径需要根据 `systemctl cat clash` 的实际启动参数调整。

## 3. 查看当前使用的代理节点

### 3.1 RESTful API

查询代理组的类型、当前节点和候选节点：

```bash
curl -fsS "$MIHOMO_API/proxies/PROXY" | jq '{type, now, all}'
```

示例输出：

```json
{
  "type": "Fallback",
  "now": "xray67",
  "all": ["xray67", "xray95"]
}
```

仅查询当前节点：

```bash
curl -fsS "$MIHOMO_API/proxies/PROXY" | jq -r '.now'
```

持续监控（需要安装 watch）：

```bash
watch -n 2 'curl -fsS "$MIHOMO_API/proxies/PROXY" | jq "{type, now}"'
```

若设置了 API secret，需要添加请求头：

```bash
curl -fsS "$MIHOMO_API/proxies/PROXY" \
  -H "Authorization: Bearer $MIHOMO_SECRET" | jq '{type, now, all}'
```

Web UI 与 RESTful API 相互独立，不安装网页控制台也可以查询 API。仅需本机管理时，建议将管理接口绑定到回环地址：

```yaml
external-controller: 127.0.0.1:9090
```

### 3.2 实际出口 IP

```bash
# HTTP 代理
curl -fsS -x "$PROXY_URL" https://api.ipify.org; echo

# SOCKS5 代理，由代理端解析域名
curl -fsS -x socks5h://127.0.0.1:7890 https://api.ipify.org; echo
```

注意：显式使用代理端口不代表一定走远端 VPS，Mihomo 仍可能按规则选择 DIRECT。需要确认目标域名命中代理规则，且 VPS 没有其他出口 NAT。

### 3.3 查看具体请求的路由

一个终端查看日志：

```bash
sudo journalctl -u clash -f
```

另一个终端发起请求：

```bash
curl -x "$PROXY_URL" -I https://www.google.com
```

在日志中查看类似 `using PROXY[xray67]` 的记录。

## 4. 代理组策略

| 类型       | 行为                                           |
| ---------- | ---------------------------------------------- |
| `select`   | 手动选择节点                                   |
| `url-test` | 根据健康检查延迟自动选择，可能受容差等设置影响 |
| `fallback` | 按列表顺序优先选择健康节点                     |

家庭网关适合采用主备策略：

```yaml
proxy-groups:
  - name: PROXY
    type: fallback
    proxies:
      - xray67
      - xray95
    url: https://www.gstatic.com/generate_204
    interval: 60
    lazy: false
    timeout: 5000
    expected-status: 204
```

健康检查并不保证业务请求一定成功；切换也不保证已有 TCP 长连接能够无缝迁移。

## 5. VPS 基础网络测试

```bash
ping -c 100 "$VPS67"
ping -c 100 "$VPS95"

traceroute "$VPS67"
traceroute "$VPS95"
```

Ping 用于观察 ICMP 往返延迟和响应丢失；Traceroute 用于观察网络路径。

## 6. MTR 网络质量测试

MTR 将持续探测和路由追踪结合起来，可以同时观察各跳的延迟、响应丢失率和波动。

### 6.1 安装

```bash
# macOS
brew install mtr

# Ubuntu
sudo apt install mtr-tiny
```

macOS 下 MTR 通常需要 root 权限，否则可能出现 `Failure to open IPv4 sockets`。

### 6.2 ICMP 模式

```bash
sudo mtr -rwzc 100 "$VPS67"
sudo mtr -rwzc 100 "$VPS95"
```

### 6.3 TCP 443 模式

对于使用 TCP 443 的代理，TCP SYN 探测更贴近实际连接建立过程：

```bash
sudo mtr -4 -T -P 443 -rwzc 100 "$VPS67"
sudo mtr -4 -T -P 443 -rwzc 100 "$VPS95"
```

### 6.4 晚高峰长时间测试

建议在两个 tmux pane 中同时执行，尽量保持测试环境一致：

```bash
sudo mtr -4 -T -P 443 -rwzc 300 "$VPS67"
sudo mtr -4 -T -P 443 -rwzc 300 "$VPS95"
```

### 6.5 实时交互模式

```bash
sudo mtr -4 -T -P 443 -z "$VPS67"
sudo mtr -4 -T -P 443 -z "$VPS95"
```

### 6.6 参数说明

| 参数     | 含义                |
| -------- | ------------------- |
| `-4`     | 使用 IPv4           |
| `-T`     | TCP SYN 探测        |
| `-P 443` | 目标端口 443        |
| `-r`     | 报告模式            |
| `-w`     | 宽屏输出            |
| `-z`     | 显示 ASN            |
| `-c 100` | 探测 100 轮         |
| `-n`     | 不进行反向 DNS 解析 |
| `-i 1`   | 探测间隔 1 秒       |

### 6.7 输出指标与解读

| 指标  | 含义           |
| ----- | -------------- |
| Loss% | 探测响应丢失率 |
| Snt   | 已发送探测次数 |
| Last  | 最近一次 RTT   |
| Avg   | 平均 RTT       |
| Best  | 最低 RTT       |
| Wrst  | 最高 RTT       |
| StDev | RTT 标准差     |

分析时优先关注最终目标节点。中间路由器可能对 ICMP 响应限速或降低其优先级，因此中间节点响应丢失或延迟尖峰不一定代表实际转发丢包。最终节点的 ICMP 响应丢失也不能直接等同于 TCP 业务丢包。

MTR 展示的是探测去程路径和往返响应耗时，不能单独证明回程路径。TCP MTR 也不能完整衡量已建立连接的数据传输质量。

测试 VPS 公网地址时，应确保流量没有被 TUN 或其他透明代理接管。

## 7. 代理应用层性能测试

### 7.1 HTTPS 请求阶段耗时

```bash
curl -x "$PROXY_URL" -sS -o /dev/null \
  -w 'HTTP:  %{http_code}\nDNS:   %{time_namelookup}\nConn:  %{time_connect}\nTLS:   %{time_appconnect}\nTTFB:  %{time_starttransfer}\nTotal: %{time_total}\n' \
  https://www.gstatic.com/generate_204
```

| 指标  | 含义                 |
| ----- | -------------------- |
| DNS   | 名称解析完成时间     |
| Conn  | TCP 连接建立完成时间 |
| TLS   | TLS 握手完成时间     |
| TTFB  | 收到响应首字节的时间 |
| Total | 请求总耗时           |

以上都是从请求开始累计的时间，单位为秒。通过本地 HTTP 代理访问 HTTPS 时，DNS 和 Conn 主要反映客户端到代理的阶段，不能直接当作 VPS 的 DNS 或 TCP RTT。TLS 时间还包含代理隧道建立等前置耗时。

### 7.2 连续请求稳定性

```bash
for i in $(seq 1 30); do
  curl -x "$PROXY_URL" \
    --connect-timeout 5 --max-time 10 \
    -sS -o /dev/null \
    -w 'HTTP: %{http_code} TLS: %{time_appconnect} TTFB: %{time_starttransfer} Total: %{time_total}\n' \
    https://www.gstatic.com/generate_204
  sleep 1
done
```

关注 HTTP 状态是否为 204、curl 是否报错，以及是否出现超时和延迟尖峰。长期统计应同时记录成功率、P50、P95、P99，而不是只看平均值。

### 7.3 下载带宽

使用 Cloudflare 测速端点下载约 50 MB 数据：

```bash
curl -x "$PROXY_URL" -fL -o /dev/null \
  -w '\nSpeed: %{speed_download} bytes/s\n' \
  'https://speed.cloudflare.com/__down?bytes=50000000'
```

换算为 Mbps（1 Mbps = 1,000,000 bit/s）：

```bash
speed=$(curl -x "$PROXY_URL" -fsSL -o /dev/null \
  -w '%{speed_download}' \
  'https://speed.cloudflare.com/__down?bytes=50000000') && \
  printf '%s\n' "$speed" | awk '{printf "Download: %.2f Mbps\n", $1 * 8 / 1000000}'
```

需要确保测速域名命中代理规则。测试结果反映该次应用层下载吞吐量，不是 VPS 网卡的理论速率。频繁测速会消耗流量额度。

### 7.4 实际使用体验

可以分别观察 ChatGPT、Codex、GitHub、Homebrew 等应用，重点记录流式连接中断、请求失败和下载速度。单次网页请求耗时受到服务器处理时间、响应大小等因素影响，不宜直接视为网络 RTT。

## 8. VPS 资源与 TCP 统计

在 VPS 上通过 SSH 执行：

```bash
lscpu
free -h
df -h /
uptime
top
ss -s
ss -ti
nstat -az | grep -E 'TcpRetransSegs|TcpOutSegs|TcpExtTCPTimeouts'
```

`nstat -az` 显示系统绝对累计计数，比较测试前后的增量才有意义。这些计数包含系统其他 TCP 流量，不能直接等同于单条代理连接的丢包率。

## 9. 实测案例：普通 163 与 CN2 GIA

测试日期：2026-12-12，北京时间上午。从上海电信网络分别对两台洛杉矶方向的 VPS 进行探测。

| 指标                   | xray67（普通 163） | xray95（CN2 GIA） |
| ---------------------- | -----------------: | ----------------: |
| 年化费用               |                $18 |           $199.60 |
| ICMP 平均 RTT          |           166.3 ms |          130.3 ms |
| ICMP 最低 RTT          |           154.9 ms |          128.8 ms |
| ICMP 最高 RTT          |           169.7 ms |          133.7 ms |
| ICMP RTT 标准差        |             1.9 ms |            0.7 ms |
| ICMP 终点响应丢失率    |                 8% |                0% |
| TCP 443 平均 RTT       |             待测试 |          133.4 ms |
| TCP 443 终点响应丢失率 |             待测试 |                0% |

路由特征：

- 普通 163：经过 AS4134、202.97.x.x，并进入 AS25820。
- CN2 GIA：经过 59.43.x.x，进入带有 cn2gia 标识的 AS25820 路由器。

两者均出现 CSLA2 相关路由器名称，推测接入同一区域的机房网络，但未独立验证物理机房和回程路由。

本次 CN2 GIA 的 ICMP 平均 RTT 低 36 ms，终点探测表现也更稳定。但三次测试并非同时执行，且没有覆盖晚高峰；普通线路的 8% ICMP 响应丢失尚不能证明 TCP 业务存在同等丢包。

## 10. Zsh 快捷命令

将以下内容加入 `~/.zshrc`，先将示例 IP 替换为实际 VPS 地址：

```bash
export VPS67="192.0.2.67"
export VPS95="192.0.2.95"
export PROXY_URL="http://127.0.0.1:7890"
export MIHOMO_API="http://127.0.0.1:9090"
# macOS 按实际情况改为 9093

proxyip() {
  curl -fsS -x "$PROXY_URL" https://api.ipify.org && echo
}

proxynow() {
  curl -fsS "$MIHOMO_API/proxies/PROXY" | jq '{type, now, all}'
}

alias mtr67='sudo mtr -rwzc 100 "$VPS67"'
alias mtr95='sudo mtr -rwzc 100 "$VPS95"'
alias tcp67='sudo mtr -4 -T -P 443 -rwzc 100 "$VPS67"'
alias tcp95='sudo mtr -4 -T -P 443 -rwzc 100 "$VPS95"'
alias tcp67long='sudo mtr -4 -T -P 443 -rwzc 300 "$VPS67"'
alias tcp95long='sudo mtr -4 -T -P 443 -rwzc 300 "$VPS95"'

proxyspeed() {
  local speed
  speed=$(curl -x "$PROXY_URL" -fsSL -o /dev/null \
    -w '%{speed_download}' \
    'https://speed.cloudflare.com/__down?bytes=50000000') || return
  printf '%s\n' "$speed" | awk '{printf "Download: %.2f Mbps\n", $1 * 8 / 1000000}'
}
```

重新加载配置：

```bash
source ~/.zshrc
```

| 命令                      | 用途                |
| ------------------------- | ------------------- |
| `proxyip`                 | 查询实际出口 IP     |
| `proxynow`                | 查询当前代理节点    |
| `proxyspeed`              | 下载带宽测试        |
| `mtr67` / `mtr95`         | ICMP 路由测试       |
| `tcp67` / `tcp95`         | TCP 443 路由测试    |
| `tcp67long` / `tcp95long` | 长时间 TCP 路由测试 |

如果 API 启用了认证，需要在 `proxynow` 中增加 Authorization 请求头。不要将真实 secret 或代理认证信息提交到公开博客仓库。

## 11. 长期对比测试建议

- 两台 VPS 在相同时间、相同客户端和相同目标下测试。
- 覆盖工作日、周末及北京时间 20:00–23:00 的晚高峰。
- 同时统计延迟分位数、请求成功率和实际下载吞吐量。
- 使用固定节点的独立代理入口进行对照，避免切换家庭网关影响其他设备。
- 优先关注业务长连接稳定性，而不是单纯追求最低延迟。
- 可以利用 systemd timer 定时采集，使用 SQLite 存储历史数据。

## 总结

优化线路的价值不仅是更低的 RTT，更重要的是高峰期的稳定性和性能可预测性。对于自建代理，需要通过长期的应用层测试判断线路差异是否值得额外的成本。MTR 是定位网络问题的工具，而不是衡量代理体验的唯一依据。

## 参考资料

- [Mihomo 官方文档](https://wiki.metacubex.one/)
- [Mihomo fallback 代理组](https://wiki.metacubex.one/config/proxy-groups/fallback/)
- [MTR 项目](https://github.com/traviscross/mtr)
- [curl 命令手册](https://curl.se/docs/manpage.html)
