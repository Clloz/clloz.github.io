---
title: "acme.sh 自动签发 Let's Encrypt 证书并部署至阿里云 CDN"
publishDate: '2026-12-12'
description: '使用 acme.sh、阿里云 RAM、DNS-01 验证及 CDN Deploy Hook 实现 SSL 证书的自动签发、续期和部署'
tags:
  - Linux
  - SSL
  - HTTPS
  - acme.sh
  - CDN
  - Aliyun
language: '中文'
heroImage:
  src: './hero.webp'
  alt: '玻璃锁与环形箭头，连向三个云端节点'
---

## 前言

我的个人博客使用 GitHub Pages 托管，域名在阿里云购买，同时使用阿里云 CDN 加速国内访问。

之前使用的是 DigiCert 签发的 DV SSL 证书，有效期为一年，需要手动申请和部署。由于没有设置到期提醒，证书过期后很长一段时间才发现。

GitHub Pages 本身支持自定义域名的 HTTPS 证书自动签发和续期，但是由于网站使用了阿里云 CDN，浏览器实际访问的是 CDN 边缘节点，因此 CDN 需要单独配置 HTTPS 证书。

为了避免以后重复手动申请、下载和部署证书，使用 acme.sh 配合 Let's Encrypt 和阿里云 OpenAPI，实现证书全生命周期的自动化管理。

## 网站架构

当前网站的访问架构如下：

```text
Browser
   |
   | DNS Resolution
   v
Aliyun DNS
   |
   | CNAME
   v
Aliyun CDN
   |
   | HTTPS Origin Request
   v
GitHub Pages
```

域名解析配置如下：

| 主机记录 | 记录类型 | 记录值                         |
| -------- | -------- | ------------------------------ |
| @        | CNAME    | clloz.com.w.kunlunaq.com       |
| www      | CNAME    | <www.clloz.com.w.kunlunaq.com> |

其中：

- 阿里云 DNS 负责域名解析。
- 阿里云 CDN 负责静态资源缓存、HTTPS 终止和访问加速。
- GitHub Pages 负责网站内容托管。
- GitHub Pages 的 HTTPS 证书与 CDN 的 HTTPS 证书相互独立。

因此，即使 GitHub Pages 的证书能够自动续期，阿里云 CDN 上的证书也需要单独管理。

## ACME 协议

ACME（Automatic Certificate Management Environment）是一种用于自动化数字证书管理的协议，由 RFC 8555 定义。

ACME 协议将传统的人工证书申请流程自动化，包括：

- 注册 CA 账户。
- 生成私钥。
- 验证域名所有权。
- 申请证书。
- 更新证书。
- 吊销证书。

Let's Encrypt 是支持 ACME 协议的免费证书颁发机构（Certificate Authority，CA）。

常见的 ACME 客户端包括：

| 客户端   | 实现语言 | 特点                                |
| -------- | -------- | ----------------------------------- |
| Certbot  | Python   | 应用广泛，支持 Web Server 自动配置  |
| acme.sh  | Shell    | 轻量级，支持大量 DNS API 和部署钩子 |
| lego     | Go       | 单二进制文件，易于集成              |
| Caddy    | Go       | Web Server 内置自动 HTTPS 管理      |
| win-acme | C#       | 适用于 Windows 环境                 |

对于需要通过 DNS API 验证域名，并将证书部署到第三方 CDN 的场景，acme.sh 非常合适。

## ACME 域名验证方式

CA 在签发证书前，需要验证申请者是否拥有对应域名的控制权。

ACME 常见的验证方式有以下三种：

| 验证方式    | 原理                       | 使用条件                     | 支持通配符证书 |
| ----------- | -------------------------- | ---------------------------- | -------------- |
| HTTP-01     | 通过 HTTP 访问指定验证文件 | 能够控制域名的 HTTP 服务     | 否             |
| DNS-01      | 在 DNS 中添加指定 TXT 记录 | 能够修改域名解析记录         | 是             |
| TLS-ALPN-01 | 通过 TLS 握手完成验证      | 能够控制 443 端口的 TLS 服务 | 否             |

由于我的网站由 GitHub Pages 托管，无法直接控制 Web Server，因此选择 DNS-01 验证。

DNS-01 验证不依赖网站的实际部署位置，也不要求运行 ACME 客户端的机器具有公网 IP。

只需要能够通过 DNS 服务商的 API 添加和删除 TXT 记录即可。

验证过程中会临时创建类似下面的记录：

```text
_acme-challenge.clloz.com
_acme-challenge.www.clloz.com
```

记录类型为 TXT，记录值由 ACME 验证流程生成。

证书签发完成后，acme.sh 会清理临时验证记录。

## 自动化方案

使用家里的 Ubuntu homeserver 运行 acme.sh，完成证书签发和部署。

```mermaid
flowchart TD
    A[Cron 定时任务] --> B[acme.sh]
    B --> C{是否需要续期}
    C -->|否| D[结束任务]
    C -->|是| E[Let's Encrypt ACME API]
    E --> F[阿里云 DNS API]
    F --> G[创建 TXT 验证记录]
    G --> H[CA 验证域名所有权]
    H --> I[签发证书]
    I --> J[清理 TXT 记录]
    J --> K[ali_cdn Deploy Hook]
    K --> L[阿里云 CDN API]
    L --> M[部署 clloz.com]
    L --> N[部署 www.clloz.com]
```

整个流程不需要开放 homeserver 的任何入站端口。

homeserver 只需要满足以下条件：

- 能够访问互联网。
- 能够访问 Let's Encrypt ACME API。
- 能够访问阿里云 DNS 和 CDN API。
- Cron 服务正常运行。
- 阿里云 AccessKey 保持有效。

## 创建阿里云 RAM 用户

RAM（Resource Access Management）是阿里云提供的资源访问控制服务，可以通过 RAM 用户和权限策略实现细粒度的资源授权。

不建议直接使用阿里云主账号的 AccessKey，因为主账号通常具有整个云账号的管理权限，一旦密钥泄露，影响范围非常大。

### 创建独立 RAM 用户

进入 [阿里云 RAM 控制台](https://ram.console.aliyun.com/users)，创建专门用于证书自动化管理的 RAM 用户。

配置如下：

| 配置项     | 配置值                     |
| ---------- | -------------------------- |
| 登录名称   | acme-sh                    |
| 显示名称   | SSL Certificate Automation |
| 控制台访问 | 不开启                     |
| API 访问   | 开启                       |

该用户仅用于通过 API 管理 DNS 验证记录和 CDN 证书。

### 创建 AccessKey

进入 RAM 用户的认证管理或凭证管理页面，创建 AccessKey。

使用场景选择 CLI，并确认创建。

AccessKey 包含两个字段：

```text
AccessKey ID
AccessKey Secret
```

需要注意：

- AccessKey ID 可以在创建后再次查看。
- AccessKey Secret 仅在创建时显示。
- 如果忘记保存 AccessKey Secret，需要重新创建 AccessKey。
- 删除 AccessKey 不会删除 RAM 用户及其权限策略。
- 不要将 AccessKey 提交到 Git 仓库。
- 建议使用 Bitwarden 等密码管理工具保存。

## 配置 RAM 权限策略

### 最小权限原则

acme.sh 需要访问两个阿里云服务：

1. 阿里云 DNS，用于 DNS-01 验证。
2. 阿里云 CDN，用于证书部署。

可以直接使用以下系统权限策略：

```text
AliyunDNSFullAccess
AliyunCDNFullAccess
```

但是这两个策略的权限范围比较大，因此采用自定义权限策略。

### 创建自定义权限策略

进入 [RAM 权限策略管理页面](https://ram.console.aliyun.com/policies)。

选择：

```text
权限管理 → 权限策略 → 创建权限策略 → 脚本编辑
```

创建以下权限策略：

```json
{
  "Version": "1",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "alidns:DescribeDomains",
        "alidns:DescribeDomainRecords",
        "alidns:AddDomainRecord",
        "alidns:DeleteDomainRecord"
      ],
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": ["cdn:SetCdnDomainSSLCertificate"],
      "Resource": "*"
    }
  ]
}
```

策略名称：

```text
AcmeCertificateAutomation
```

策略备注：

```text
acme.sh 自动签发证书及 CDN 证书部署
```

各项权限的作用如下：

| API 权限                       | 用途                       |
| ------------------------------ | -------------------------- |
| alidns:DescribeDomains         | 查询域名列表               |
| alidns:DescribeDomainRecords   | 查询 DNS 解析记录          |
| alidns:AddDomainRecord         | 创建 DNS 验证记录          |
| alidns:DeleteDomainRecord      | 删除 DNS 验证记录          |
| cdn:SetCdnDomainSSLCertificate | 更新 CDN 域名的 HTTPS 证书 |

这里的策略限制了 API 操作类型，但资源范围仍然为 `*`，并不是严格意义上的域名级最小权限。

如果需要进一步提高安全性，可以根据阿里云各个 API 支持的资源级授权能力，将权限限制到指定域名。

不同版本的 acme.sh 也可能调用不同的查询接口，遇到权限不足时，应根据具体 API 错误补充权限，而不是直接授予全部管理权限。

### 为 RAM 用户授权

创建权限策略后，需要将权限策略绑定到 RAM 用户。

进入：

```text
RAM 用户管理
  → acme-sh
  → 权限管理
  → 新增授权
  → 自定义策略
  → AcmeCertificateAutomation
```

授权完成后，RAM 用户才能使用该策略允许的 API。

### 权限策略与网络访问限制策略的区别

配置过程中容易误入 AccessKey 的网络访问限制策略页面。

两种策略的作用不同：

| 策略             | 作用                                            |
| ---------------- | ----------------------------------------------- |
| RAM 权限策略     | 控制用户可以执行哪些 API 操作                   |
| 网络访问限制策略 | 控制 AccessKey 可以从哪些网络或 IP 地址发起请求 |

本次需要配置的是 RAM 权限策略。

由于 homeserver 使用家庭宽带，出口 IP 地址可能发生变化，因此暂时不配置固定 IP 的网络访问限制策略，避免影响自动续期。

## 安装 acme.sh

acme.sh 是一个使用 Shell 编写的 ACME 客户端，不需要 Docker，也不需要运行常驻服务。

项目地址：

<https://github.com/acmesh-official/acme.sh>

### 安装依赖

Ubuntu 环境下执行：

```bash
sudo apt update

sudo apt install -y \
  curl \
  openssl \
  cron \
  ca-certificates
```

启用 Cron 服务：

```bash
sudo systemctl enable --now cron
```

检查 Cron 服务状态：

```bash
systemctl is-active cron
```

预期输出：

```text
active
```

### 安装 acme.sh

使用普通用户执行：

```bash
curl https://get.acme.sh | sh -s email=YOUR_EMAIL
```

将 `YOUR_EMAIL` 替换为自己的邮箱地址。

对于安全要求较高的环境，可以先下载并审查安装脚本，再执行安装。

默认安装目录为：

```text
~/.acme.sh/
```

如果使用 Bash，可以重新加载 Shell 配置：

```bash
source ~/.bashrc
```

如果使用 Zsh：

```bash
source ~/.zshrc
```

也可以直接使用绝对路径执行，无需依赖 Shell alias。

```bash
~/.acme.sh/acme.sh --version
```

查看帮助：

```bash
~/.acme.sh/acme.sh --help
```

## 配置证书颁发机构

acme.sh 支持多个 CA，不同版本的默认 CA 可能不同。

这里显式指定 Let's Encrypt：

```bash
~/.acme.sh/acme.sh --set-default-ca \
  --server letsencrypt
```

注册 ACME 账户：

```bash
~/.acme.sh/acme.sh --register-account \
  --server letsencrypt \
  -m YOUR_EMAIL
```

Let's Encrypt 的生产环境 ACME Directory 地址为：

```text
https://acme-v02.api.letsencrypt.org/directory
```

## 配置阿里云 API 凭证

acme.sh 的阿里云 DNS 插件名称为 `dns_ali`。

该插件使用以下环境变量获取 AccessKey：

```bash
export Ali_Key="YOUR_ACCESS_KEY_ID"
export Ali_Secret="YOUR_ACCESS_KEY_SECRET"
```

环境变量名称区分大小写。

如果不希望密钥被记录到 Shell history，可以在 Bash 中通过交互方式输入：

```bash
read -r -p "AccessKey ID: " Ali_Key
read -r -s -p "AccessKey Secret: " Ali_Secret
echo

export Ali_Key Ali_Secret
```

acme.sh 会在使用 DNS API 的过程中持久化保存相关凭证，供后续自动续期使用。

全局配置文件位于：

```text
~/.acme.sh/account.conf
```

因此不需要将 AccessKey 写入 `.bashrc`、`.zshrc` 或 crontab。

## 申请 SSL 证书

### 普通多域名证书

这里申请一张同时覆盖以下两个域名的证书：

```text
clloz.com
www.clloz.com
```

执行：

```bash
~/.acme.sh/acme.sh --issue \
  --server letsencrypt \
  --dns dns_ali \
  -d clloz.com \
  -d www.clloz.com \
  --keylength ec-384
```

参数说明：

| 参数                 | 作用                    |
| -------------------- | ----------------------- |
| --issue              | 签发证书                |
| --server letsencrypt | 指定证书颁发机构        |
| --dns dns_ali        | 使用阿里云 DNS API 验证 |
| -d                   | 指定证书覆盖的域名      |
| --keylength ec-384   | 使用 ECDSA P-384 密钥   |

acme.sh 会自动创建 DNS 验证记录、等待验证完成、申请证书并清理验证记录。

### 关于 ECC 密钥长度

最初使用了以下参数：

```bash
--keylength ec-256
```

但是当前安装的 acme.sh 版本提示：

```text
--keylength ec-256 is no longer recommended,
please use ec-384 instead.

Add '--force' if you really want to use ec-256.
```

因此最终使用：

```bash
--keylength ec-384
```

常见的证书密钥类型及近似经典密码学安全强度如下：

| 参数   | 算法        | 安全强度 |
| ------ | ----------- | -------- |
| ec-256 | ECDSA P-256 | 128 bit  |
| ec-384 | ECDSA P-384 | 192 bit  |
| ec-521 | ECDSA P-521 | 256 bit  |
| 2048   | RSA 2048    | 112 bit  |
| 3072   | RSA 3072    | 128 bit  |

ECC 可以使用相对较短的密钥达到较高的安全强度。

需要注意，这里的安全强度是密码学意义上的近似值，并不表示整个 HTTPS 连接的实际安全强度完全由证书密钥长度决定。

当前版本 acme.sh 的推荐发生了变化，但这并不意味着 P-256 已经被破解。

### 通配符证书

DNS-01 验证也支持申请通配符证书。

例如：

```bash
~/.acme.sh/acme.sh --issue \
  --server letsencrypt \
  --dns dns_ali \
  -d clloz.com \
  -d '*.clloz.com' \
  --keylength ec-384
```

这张证书可以覆盖：

```text
clloz.com
www.clloz.com
```

需要注意，`*.clloz.com` 本身不覆盖 `clloz.com`，因此需要分别指定根域名和通配符域名。

通配符证书也不覆盖多级子域名，例如 `a.b.clloz.com`。

考虑到不同子域名可能由不同服务器和服务管理，并且共享证书私钥会增加密钥泄露的影响范围，因此本次只申请博客使用的两个域名。

## 证书文件

签发完成后，证书默认保存在：

```text
~/.acme.sh/clloz.com_ecc/
```

查看文件：

```bash
ls -l ~/.acme.sh/clloz.com_ecc/
```

主要文件如下：

| 文件           | 作用             |
| -------------- | ---------------- |
| clloz.com.cer  | 终端实体证书     |
| clloz.com.key  | 证书私钥         |
| ca.cer         | CA 中间证书      |
| fullchain.cer  | 完整证书链       |
| clloz.com.conf | 域名证书管理配置 |
| clloz.com.csr  | 证书签名请求     |

其中 `fullchain.cer` 包含网站证书及相关中间证书，通常用于服务器或 CDN 的 HTTPS 证书配置。

证书私钥 `clloz.com.key` 必须妥善保管。

### 查看证书信息

```bash
openssl x509 \
  -in ~/.acme.sh/clloz.com_ecc/fullchain.cer \
  -noout \
  -subject \
  -issuer \
  -dates \
  -ext subjectAltName
```

查看证书覆盖的域名：

```bash
openssl x509 \
  -in ~/.acme.sh/clloz.com_ecc/fullchain.cer \
  -noout \
  -ext subjectAltName
```

预期结果：

```text
X509v3 Subject Alternative Name:
    DNS:clloz.com, DNS:www.clloz.com
```

现代浏览器主要通过 SAN（Subject Alternative Name）判断证书是否覆盖当前访问的域名，而不是只检查 CN（Common Name）。

因此，即使访问 `www.clloz.com` 时看到证书的 CN 为 `clloz.com`，只要 SAN 包含该域名，就是合法的证书配置。

## 自动部署证书到阿里云 CDN

acme.sh 支持 Deploy Hook，可以在证书签发或续期后，将证书部署到指定服务。

传统阿里云 CDN 对应的部署钩子为：

```text
ali_cdn
```

部署脚本位于：

```text
~/.acme.sh/deploy/ali_cdn.sh
```

可以直接查看脚本实现：

```bash
nvim ~/.acme.sh/deploy/ali_cdn.sh
```

### 配置部署目标

使用空格分隔多个 CDN 域名：

```bash
export DEPLOY_ALI_CDN_DOMAIN="clloz.com www.clloz.com"
```

执行部署：

```bash
~/.acme.sh/acme.sh --deploy \
  -d clloz.com \
  --ecc \
  --deploy-hook ali_cdn
```

参数说明：

| 参数                  | 作用                    |
| --------------------- | ----------------------- |
| --deploy              | 部署已经签发的证书      |
| -d clloz.com          | 选择本地管理的证书      |
| --ecc                 | 使用 ECC 证书           |
| --deploy-hook ali_cdn | 使用阿里云 CDN 部署钩子 |

这里的 `-d clloz.com` 用于选择本地证书，不代表只部署到 `clloz.com`。

实际部署目标由 `DEPLOY_ALI_CDN_DOMAIN` 指定。

部署钩子通过阿里云 CDN API 更新对应域名的 HTTPS 证书，无需手动上传证书文件和私钥。

相关 API：

```text
SetCdnDomainSSLCertificate
```

首次部署成功后，acme.sh 会保存部署钩子配置，后续续期时再次执行部署。

需要注意，传统 CDN、DCDN 和 ESA 使用的 API 可能不同，本次配置针对传统阿里云 CDN。

## 验证 CDN 证书

证书部署完成后，需要验证 CDN 节点实际提供的证书，而不是仅检查本地证书文件。

### 使用 OpenSSL 查看远程证书

```bash
for domain in clloz.com www.clloz.com; do
  echo "========== $domain =========="

  echo | openssl s_client \
    -connect "$domain:443" \
    -servername "$domain" 2>/dev/null \
    | openssl x509 -noout -issuer -subject -dates
done
```

本次实际输出：

```text
========== clloz.com ==========
issuer=C=US, O=Let's Encrypt, CN=YE1
subject=CN=clloz.com
notBefore=Dec 12 02:07:32 2026 GMT
notAfter=Mar 12 02:07:31 2027 GMT

========== www.clloz.com ==========
issuer=C=US, O=Let's Encrypt, CN=YE1
subject=CN=clloz.com
notBefore=Dec 12 02:07:32 2026 GMT
notAfter=Mar 12 02:07:31 2027 GMT
```

可以看到，两个域名均已使用新的 Let's Encrypt 证书。

本次证书有效期为 90 天。

上述命令主要用于读取证书信息，并不等同于完整的证书信任链和域名验证。

如果需要进一步验证，可以执行：

```bash
openssl s_client \
  -connect clloz.com:443 \
  -servername clloz.com \
  -verify_hostname clloz.com \
  -verify_return_error \
  </dev/null
```

正常情况下应看到：

```text
Verify return code: 0 (ok)
```

### 使用 curl 验证 HTTPS

```bash
curl -I https://clloz.com
```

实际响应节选：

```http
HTTP/2 200
server: Tengine
content-type: text/html; charset=utf-8
content-length: 59138
cache-control: max-age=600
x-github-edge-region: southeastasia
x-cache: MISS TCP_MISS dirn:-2:-2
```

说明主域名 HTTPS 访问正常。

检查 www 域名：

```bash
curl -I https://www.clloz.com
```

实际响应节选：

```http
HTTP/2 301
server: Tengine
location: https://clloz.com/
cache-control: max-age=600
```

说明 www 域名 HTTPS 访问正常，并正确重定向至主域名。

需要注意，不要使用 `curl -k` 或 `curl --insecure` 验证证书，因为这两个参数会跳过 TLS 证书验证。

### 排除代理的影响

如果 curl 输出中包含：

```http
HTTP/1.1 200 Connection established
```

通常说明 curl 通过 HTTP CONNECT 代理建立了 HTTPS 隧道。

可以查看代理环境变量：

```bash
env | grep -i proxy
```

如果希望测试不经过代理的直接访问：

```bash
curl --noproxy '*' -I https://clloz.com

curl --noproxy '*' -I https://www.clloz.com
```

这样可以区分代理网络路径和本地直接访问路径的差异。

## 配置自动续期

### 查看 Cron 定时任务

acme.sh 安装时会自动创建 Cron 定时任务。

执行：

```bash
crontab -l
```

当前实际配置如下：

```cron
21 1,7,13,19 * * * "/home/username/.acme.sh"/acme.sh --cron --home "/home/username/.acme.sh" > /dev/null
```

表示每天执行四次证书续期检查。

由于 homeserver 使用 UTC 时间，对应北京时间如下：

| UTC   | UTC+8      |
| ----- | ---------- |
| 01:21 | 09:21      |
| 07:21 | 15:21      |
| 13:21 | 21:21      |
| 19:21 | 次日 03:21 |

可以使用以下命令检查系统时区：

```bash
timedatectl
```

Cron 定时任务并不是每次都申请新的证书，而是根据证书的续期状态判断是否需要执行签发操作。

未达到续期时间时，会直接跳过。

### 查看证书列表

```bash
~/.acme.sh/acme.sh --list
```

实际输出：

```text
Main_Domain  KeyLength  SAN_Domains    Profile  CA               Created               Renew
clloz.com    "ec-384"   www.clloz.com          LetsEncrypt.org  2026-12-12T03:06:04Z  2027-02-09T19:57:02Z
```

其中：

- Main_Domain：证书主域名。
- KeyLength：密钥类型和长度。
- SAN_Domains：额外覆盖的域名。
- CA：证书颁发机构。
- Created：acme.sh 记录的创建时间。
- Renew：下一次计划续期时间。

### 手动执行 Cron 检查

```bash
~/.acme.sh/acme.sh --cron \
  --home ~/.acme.sh
```

实际输出：

```text
===Starting cron===
Renew: clloz.com
Renewing: 'clloz.com'
Renewing using Le_API=https://acme-v02.api.letsencrypt.org/directory
Skipping. Next renewal time is: 2027-02-09T19:57:02Z
Add '--force' to force renewal.
Skipped clloz.com_ecc
===End cron===
```

由于证书刚刚签发，还没有达到续期时间，因此跳过续期是正常行为。

该输出说明续期检查能够正常执行，但尚不能证明未来真正的证书续期和 CDN 重新部署一定能够成功。

### 证书生命周期

本次证书的生命周期如下：

```text
2026-12-12             2027-02-10           2027-03-12
    |                       |                    |
    v                       v                    v
  证书签发                计划续期              证书到期
    |<------ 约 60 天 ------>|<---- 约 30 天 ----->|
```

日期按北京时间展示。

acme.sh 在证书到期前安排续期，预留足够的失败重试时间。

实际续期时间由 acme.sh 版本、证书有效期以及 CA 的续期策略决定，应以 `--list` 的输出为准。

### 检查部署钩子持久化配置

自动续期和自动部署是两个不同的环节。

为了确保续期后的证书能够自动部署，需要检查域名配置文件中的 Deploy Hook。

```bash
grep -E '^(Le_DeployHook|Le_NextRenewTimeStr)=' \
  ~/.acme.sh/clloz.com_ecc/clloz.com.conf
```

预期包含类似配置：

```bash
Le_DeployHook='ali_cdn,'
```

检查 CDN 部署目标是否已经保存：

```bash
grep 'DEPLOY_ALI_CDN_DOMAIN' \
  ~/.acme.sh/clloz.com_ecc/clloz.com.conf \
  ~/.acme.sh/account.conf
```

预期配置中包含：

```text
clloz.com www.clloz.com
```

不同版本的 acme.sh 保存变量的名称和格式可能有所区别。

需要根据本地部署脚本和配置文件进行确认。

## 配置运行日志

### 永久开启日志

编辑全局配置文件：

```bash
nvim ~/.acme.sh/account.conf
```

添加或者取消注释以下配置：

```bash
LOG_FILE="/home/clloz/.acme.sh/acme.sh.log"
LOG_LEVEL=1
```

日志级别：

| 配置        | 作用             |
| ----------- | ---------------- |
| LOG_LEVEL=1 | 常规运行日志     |
| LOG_LEVEL=2 | 更详细的调试日志 |

长期运行建议使用 `LOG_LEVEL=1`，遇到问题时再提高日志级别。

### 临时指定日志参数

也可以在执行具体命令时通过参数开启日志：

```bash
~/.acme.sh/acme.sh --cron \
  --log ~/.acme.sh/acme.sh.log \
  --log-level 2
```

需要注意，acme.sh 不存在 `--set-log` 参数。

执行以下命令会报错：

```bash
~/.acme.sh/acme.sh --set-log \
  --log ~/.acme.sh/acme.sh.log
```

错误信息：

```text
Unknown parameter: --set-log
```

正确的方式是修改 `account.conf`，或者在具体命令中使用 `--log` 参数。

查看当前版本支持的日志选项：

```bash
~/.acme.sh/acme.sh --help | grep -i log
```

### 查看日志

查看最近 100 行日志：

```bash
tail -n 100 ~/.acme.sh/acme.sh.log
```

实时查看日志：

```bash
tail -f ~/.acme.sh/acme.sh.log
```

使用 less 查看并搜索日志：

```bash
less ~/.acme.sh/acme.sh.log
```

搜索续期失败相关信息：

```bash
grep -Ei 'error|failed|invalid|denied' \
  ~/.acme.sh/acme.sh.log
```

调试日志可能包含敏感请求参数，不建议直接公开完整的调试日志。

长期运行时，还应检查日志文件大小，必要时配置日志轮转。

## 安全配置

### 文件权限

acme.sh 的配置目录中包含以下敏感数据：

- ACME 账户私钥。
- SSL 证书私钥。
- 阿里云 AccessKey ID。
- 阿里云 AccessKey Secret。
- CDN 部署配置。

建议限制相关文件的访问权限：

```bash
chmod 700 ~/.acme.sh

chmod 700 ~/.acme.sh/clloz.com_ecc

chmod 600 ~/.acme.sh/account.conf

chmod 600 ~/.acme.sh/clloz.com_ecc/clloz.com.key

chmod 600 ~/.acme.sh/clloz.com_ecc/clloz.com.conf
```

如果日志文件已经生成：

```bash
chmod 600 ~/.acme.sh/acme.sh.log
```

不要将整个 `~/.acme.sh` 目录直接同步到公开的 dotfiles 仓库。

### AccessKey 管理

建议遵循以下原则：

- 使用独立 RAM 用户。
- 仅授予必要的 API 权限。
- 不使用主账号 AccessKey。
- 不将密钥写入公开脚本。
- 定期检查 AccessKey 的使用情况。
- 密钥泄露后立即轮换。
- 备份证书和配置时使用加密存储。

轮换 AccessKey 后，应更新 acme.sh 保存的相关凭证，并重新验证 DNS API 和 CDN API 是否能够正常调用。

不能只在阿里云控制台创建新 AccessKey，而不更新 acme.sh 的配置。

### 独立证书到期监控

自动续期系统本身也可能出现故障，例如：

- homeserver 长期离线。
- Cron 服务停止。
- AccessKey 被禁用。
- RAM 权限发生变化。
- DNS API 调用失败。
- CDN API 部署失败。
- CA 服务不可用。
- 网络连接异常。

因此，建议额外设置独立的证书到期监控。

也可以使用 OpenSSL 检查远程证书是否会在未来 30 天内过期：

```bash
echo | openssl s_client \
  -connect clloz.com:443 \
  -servername clloz.com 2>/dev/null \
  | openssl x509 -noout -checkend 2592000
```

其中：

```text
2592000 = 30 × 24 × 60 × 60
```

如果证书在未来 30 天内不会过期：

```text
Certificate will not expire
```

如果证书将在未来 30 天内过期：

```text
Certificate will expire
```

也可以通过 Shell 退出状态判断是否需要告警。

检查两个域名：

```bash
#!/usr/bin/env bash

set -o pipefail

for domain in clloz.com www.clloz.com; do
  if echo | openssl s_client \
    -connect "${domain}:443" \
    -servername "$domain" 2>/dev/null \
    | openssl x509 -noout -checkend 2592000; then

    echo "[OK] $domain certificate is valid for at least 30 days"
  else
    echo "[WARNING] $domain certificate expires soon or the check failed"
  fi
done
```

对于真正独立的监控，最好在不同于 acme.sh 所在 homeserver 的环境中运行检测，避免单点故障。

## 常用维护命令

### 查看 acme.sh 版本

```bash
~/.acme.sh/acme.sh --version
```

### 查看证书列表

```bash
~/.acme.sh/acme.sh --list
```

### 查看证书详细配置

```bash
~/.acme.sh/acme.sh --info \
  -d clloz.com \
  --ecc
```

输出可能包含敏感配置信息，不建议直接公开。

### 手动检查单张证书的续期状态

```bash
~/.acme.sh/acme.sh --renew \
  -d clloz.com \
  --ecc
```

### 检查所有证书的续期状态

```bash
~/.acme.sh/acme.sh --renew-all
```

### 手动执行 Cron

```bash
~/.acme.sh/acme.sh --cron \
  --home ~/.acme.sh
```

### 强制续期

```bash
~/.acme.sh/acme.sh --renew \
  -d clloz.com \
  --ecc \
  --force
```

Let's Encrypt 存在证书签发频率限制，不建议在没有必要的情况下频繁使用 `--force`。

如果只是 CDN 部署失败，不需要重新申请证书，可以直接重新执行部署命令。

### 重新部署已有证书

```bash
export DEPLOY_ALI_CDN_DOMAIN="clloz.com www.clloz.com"

~/.acme.sh/acme.sh --deploy \
  -d clloz.com \
  --ecc \
  --deploy-hook ali_cdn
```

这不会重新签发证书，也不会消耗新的证书签发额度。

### 更新 acme.sh

```bash
~/.acme.sh/acme.sh --upgrade
```

### 检查 Cron 服务

```bash
systemctl status cron
```

### 查看 Cron 日志

```bash
journalctl -u cron --since today
```

### 查看证书有效期

```bash
openssl x509 \
  -in ~/.acme.sh/clloz.com_ecc/fullchain.cer \
  -noout -dates
```

## 常见问题

### AccessKey Secret 忘记保存

AccessKey Secret 创建后无法再次查看。

解决方法是重新创建 AccessKey，并在确认旧密钥没有其他用途后禁用或删除旧密钥。

不需要重新创建 RAM 用户和权限策略。

### RAM 权限不足

可能出现以下错误：

```text
Forbidden
NoPermission
AccessDenied
```

首先检查：

- AccessKey 是否属于正确的 RAM 用户。
- 自定义权限策略是否已经授权给 RAM 用户。
- 当前 API 是否包含在权限策略中。
- 是否存在网络访问限制策略。
- 是否存在其他显式拒绝访问的策略。

根据具体错误补充必要权限，不要直接授予整个账号的管理权限。

### ec-256 不再推荐

错误信息：

```text
--keylength ec-256 is no longer recommended,
please use ec-384 instead.
```

使用：

```bash
--keylength ec-384
```

### Unknown parameter: --set-log

acme.sh 不支持 `--set-log`。

可以修改：

```text
~/.acme.sh/account.conf
```

或者使用：

```bash
~/.acme.sh/acme.sh --cron \
  --log ~/.acme.sh/acme.sh.log
```

### Cron 显示 Skipping

例如：

```text
Skipping. Next renewal time is: 2027-02-09T19:57:02Z
```

说明证书尚未达到续期时间，属于正常情况。

### CDN 部署后仍然显示旧证书

可能的原因：

- CDN 配置尚未同步至所有边缘节点。
- 访问的是其他 CDN 加速域名。
- DNS 缓存尚未更新。
- 本地代理使用了不同的网络路径。
- 证书部署 API 调用失败。
- CDN 部署目标配置不正确。

可以分别检查 CDN 控制台、本地证书以及远程 CDN 节点实际提供的证书。

不应该仅因为远程节点暂时仍然显示旧证书，就反复强制申请新证书。

### www 域名的证书 CN 为什么不是 <www.clloz.com>

一张证书可以通过 SAN 覆盖多个域名。

只要证书的 SAN 包含 `www.clloz.com`，即使 CN 为 `clloz.com`，也是合法的。

### 为什么不直接使用 GitHub Pages 的自动续期

GitHub Pages 管理的是自身服务节点的 HTTPS 证书。

当阿里云 CDN 位于浏览器和 GitHub Pages 之间时，浏览器建立 TLS 连接的对象是 CDN 节点，因此 CDN 必须提供自己的证书。

GitHub Pages 自动更新证书，并不会自动更新阿里云 CDN 上的证书。

## 总结

通过 acme.sh、Let's Encrypt、阿里云 DNS API 和阿里云 CDN Deploy Hook，可以实现以下自动化流程：

```text
定期检查证书
    |
    v
判断是否需要续期
    |
    v
DNS-01 域名所有权验证
    |
    v
Let's Encrypt 签发新证书
    |
    v
自动部署至阿里云 CDN
    |
    v
继续提供 HTTPS 服务
```

本次配置结果：

| 项目                         | 状态         |
| ---------------------------- | ------------ |
| RAM 独立用户                 | 已创建       |
| RAM 自定义权限策略           | 已授权       |
| DNS-01 验证                  | 成功         |
| Let's Encrypt 证书签发       | 成功         |
| ECDSA P-384 证书             | 成功         |
| clloz.com CDN 证书部署       | 成功         |
| <www.clloz.com> CDN 证书部署 | 成功         |
| HTTPS 访问验证               | 成功         |
| www 域名重定向               | 正常         |
| Cron 定时任务                | 已配置       |
| Cron 续期检查                | 正常         |
| Deploy Hook 持久化           | 需要最终确认 |
| 首次实际自动续期             | 尚未发生     |

整个方案不需要额外购买 SSL 证书，不需要新增服务器，也不需要修改 GitHub Pages 的部署流程。

证书自动化不只是自动申请证书，还需要考虑证书部署、密钥管理、失败重试、运行日志和独立监控。

只有将证书签发、部署和验证串联起来，才能真正实现 SSL 证书全生命周期的自动化管理。

## 参考资料

- [acme.sh GitHub Repository](https://github.com/acmesh-official/acme.sh)
- [acme.sh DNS API Documentation](https://github.com/acmesh-official/acme.sh/wiki/dnsapi)
- [acme.sh Deploy Hooks](https://github.com/acmesh-official/acme.sh/wiki/deployhooks)
- [Let's Encrypt](https://letsencrypt.org/)
- [Let's Encrypt Challenge Types](https://letsencrypt.org/docs/challenge-types/)
- [RFC 8555 - Automatic Certificate Management Environment](https://www.rfc-editor.org/rfc/rfc8555)
- [阿里云 RAM 控制台](https://ram.console.aliyun.com/)
- [阿里云 CDN 控制台](https://cdn.console.aliyun.com/)
- [阿里云 SetCdnDomainSSLCertificate API](https://help.aliyun.com/zh/cdn/developer-reference/api-cdn-2018-05-10-setcdndomainsslcertificate/)
- [GitHub Pages HTTPS Documentation](https://docs.github.com/en/pages/getting-started-with-github-pages/securing-your-github-pages-site-with-https)
