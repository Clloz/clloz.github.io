---
title: '个人工作流搭建'
publishDate: '2026-05-30 14:06:34'
description: '个人终端工作流搭建'
tags:
  - Linux
  - Mac
language: '中文'
---

## 前言

经过一段时间的整理，我最终形成了一套比较稳定的开发环境方案：

- 主力开发机：MacBook Pro M1 Max
- 家庭服务器：Ubuntu 24.04（NUC）
- 代码托管：Gitea
- 配置管理：Git + Stow
- 编辑器：Neovim（LazyVim）
- 终端：Ghostty + tmux
- Python：pyenv + uv
- 版本管理：Gitea

整个方案的目标是：

1. Mac 作为主力开发环境
2. Ubuntu 作为 Linux 学习与实验环境
3. 所有配置可快速迁移与重建
4. 新机器半小时内恢复工作环境

---

## 整体架构

```text
Mac
├── Homebrew
├── aerospace
├── Ghostty(zsh + zinit + starship)
├── Neovim
└── Git

        │

        ▼

SSH (Ubuntu)

        │

        ▼

Ubuntu Server
├── Homebrew
├── zsh + init + starship
├── tmux
├── Neovim
├── Docker
├── Gitea
```

---

## 终端配置

之前的终端使用的是 iterm2 + oh-my-zsh + p10k，感觉配置比较重，并且有点卡。
在进行一番比较之后选择了 ghostty + zinit + starship 的配置

zinit 管理插件
starship prompt
atuin 历史记录
zoxide 目录跳转
eza 代替 ls
bat 代替 cat
git-delta 设置为默认 delta
fzf

> ubuntu 大多数软件都是通过 apt 安装，但是部分软件官方的版本落后太多，还是通过 homebrew 安装，
> 包括 autin, starship, zoxide, eza, lazygit, neovim

```bash
# mac
# homebrew
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
# ghostty
brew install ghostty
# zinit
bash -c "$(curl -fsSL https://raw.githubusercontent.com/zdharma-continuum/zinit/HEAD/scripts/install.sh)"
# starship
brew install starship
# other
brew install autin zoxide eza bat git-delta fzf

# ubuntu
# homebrew
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
# zinit
bash -c "$(curl -fsSL https://raw.githubusercontent.com/zdharma-continuum/zinit/HEAD/scripts/install.sh)"
```

---

## Dotfiles 管理

所有配置统一放入 Git 仓库：
我的 dotfiles [repo](https://github.com/Clloz/dotfiles)

```text
dotfiles
├── git
├── zsh
├── tmux
├── config
│   └── .config
│       ├── ghostty
│       ├── lazygit
│       └── starship.toml
└── README.md
```

使用 GNU Stow 管理：

```bash
# mac
brew install stow
# ubuntu
sudo apt install stow
```

部署：

```bash
cd ~/dotfiles

stow git
stow zsh
stow tmux
stow ghostty
stow config
```

优点：

- 不需要软链接脚本
- 配置结构清晰
- 可跨平台复用

---

## Git 与 Gitea

### Gitea 部署

目录：

```text
/srv/gitea
├── docker-compose.yml
├── gitea
└── git
```

Docker 容器：

```bash
docker ps
```

```text
gitea/gitea:latest
```

访问：

```text
http://gitea.home:3001
```

---

### Hosts 配置

Mac：

```text
192.168.xx.xx gitea.home
```

Ubuntu：

```text
127.0.0.1 localhost gitea.home
```

这样：

```bash
git clone git@gitea.home:clloz/project.git
```

在两台机器都能工作。

---

### 开发模式

推荐：

```text
Mac
    ↓ push

Gitea
    ↓ pull

Ubuntu
```

即：

Mac：

```bash
git push
```

Ubuntu：

```bash
git pull
```

保持两个独立工作副本。

---

## SSH 与 tmux

### SSH 自动进入 tmux

配置：

```zsh
if [[ -o login ]] &&
   [[ -n "$SSH_CONNECTION" ]] &&
   [[ -z "$TMUX" ]] &&
   [[ -t 1 ]] &&
   command -v tmux >/dev/null 2>&1; then

    if tmux has-session -t main 2>/dev/null; then
        exec tmux attach-session -t main
    else
        exec tmux new-session -s main
    fi
fi
```

效果：

```bash
ssh homeserver
```

自动进入：

```text
tmux session: main
```

---

### tmux 常用配置

前缀：

```text
Ctrl-a
```

分屏：

```text
|   水平分屏
-   垂直分屏
```

固定比例：

```tmux
bind | split-window -h -l 20%
bind - split-window -v -l 25%
```

兼容 tmux 3.4 与 3.6。

---

## Neovim

### 安装

采用官方 Release：

```bash
curl -LO https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz
```

安装到：

```text
/opt/nvim
```

加入 PATH。

不使用 Ubuntu 仓库版本。

---

### LazyVim

配置目录：

```text
~/.config/nvim
```

直接纳入 dotfiles。

---

### OSC52 剪贴板

解决：

```text
Mac
SSH
Ubuntu
Neovim
```

系统剪贴板同步问题。

配置：

```lua
local is_ssh =
  vim.env.SSH_TTY ~= nil or
  vim.env.SSH_CONNECTION ~= nil

if is_ssh then
  vim.g.clipboard = {
    name = "OSC 52",
    copy = {
      ["+"] = require("vim.ui.clipboard.osc52").copy("+"),
      ["*"] = require("vim.ui.clipboard.osc52").copy("*"),
    },
    paste = {
      ["+"] = require("vim.ui.clipboard.osc52").paste("+"),
      ["*"] = require("vim.ui.clipboard.osc52").paste("*"),
    },
  }

  vim.opt.clipboard = "unnamedplus"
end
```

效果：

```vim
yy
```

直接进入 Mac 系统剪贴板。

---

## Python

### 系统 Python

安装：

```bash
sudo apt install \
  python3 \
  python3-pip \
  python3-venv
```

作用：

- Mason
- 系统工具
- Ubuntu 软件

不用于项目开发。

---

### pyenv

安装：

```bash
git clone https://github.com/pyenv/pyenv.git ~/.pyenv
```

更新：

```bash
cd ~/.pyenv
git pull
```

---

### uv

安装：

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
```

更新：

```bash
uv self update
```

---

### Python 工作流

统一：

```bash
pyenv install 3.12.8

uv init

uv add requests

uv sync
```

不再使用：

```text
virtualenv
pipenv
poetry
```

---

## Docker

安装来源：

```text
Docker 官方 apt 仓库
```

已安装：

```text
docker-ce
docker-ce-cli
containerd.io
docker-buildx-plugin
docker-compose-plugin
```

查看：

```bash
docker info
```

数据目录：

```text
/var/lib/docker
```

---

### 更新 Docker

```bash
sudo apt update
sudo apt upgrade
```

或者：

```bash
sudo apt install --only-upgrade \
  docker-ce \
  docker-ce-cli \
  containerd.io
```

---

## Ubuntu 学习环境

Ubuntu 主要用于：

- CSAPP
- Linux
- GDB
- ELF
- 系统编程
- 网络编程

安装：

```bash
sudo apt install \
  build-essential \
  clang \
  gdb \
  cmake \
  valgrind \
  strace \
  ltrace \
  binutils \
  elfutils \
  flex \
  bison
```

---

## Mac 与 Ubuntu 分工

最终形成：

### Mac

```text
Rust
WASM
Python
WebGPU
前端开发
AI工具
```

### Ubuntu

```text
Gitea
Docker
CSAPP
Linux
系统编程
服务部署
```

遵循原则：

> 非 Linux 专属开发在 Mac 完成；
> Linux、CSAPP、系统编程在 Ubuntu 完成。

这样既能利用 Mac 的优秀开发体验，也能保留真实 Linux 环境用于学习和实验。
