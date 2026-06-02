---
title: '日志查看工作流'
publishDate: '2026-05-30 14:06:34'
description: ''
tags:
  - css
  - 编程技巧
language: '中文'
---

经过这几轮讨论，我觉得我们已经把很多工具的定位理顺了。

最大的收获其实不是学会了某个命令，而是发现：

> **不同类型的日志，需要不同的工作流。**

你最开始想用 Quickfix、Trouble 解决的问题，本质上其实是日志结构问题，而不是查看器问题。

---

# 一、工具定位总结

## 1. rg (ripgrep)

定位：

```text
日志过滤器
代码搜索器
```

作用：

```bash
rg '\[ROS\]' mapping-app.log
rg 'timeout'
rg 'ERROR'
rg '/database/config'
```

特点：

✅ 超快

✅ 支持正则

✅ 递归搜索

✅ 默认高亮

❌ 不负责阅读

❌ 不负责导航

---

我的理解：

```text
rg = SQL 的 WHERE
```

---

## 2. fd

定位：

```text
文件过滤器
```

作用：

```bash
fd log
fd mapping
fd '*.gz'
```

特点：

```text
find 的现代版
```

---

我的理解：

```text
fd = SQL 的 FROM
```

---

## 3. fzf

定位：

```text
交互式筛选器
```

作用：

```bash
fd | fzf
rg error | fzf
```

特点：

```text
二次过滤
```

---

我的理解：

```text
fzf = WHERE 之后再加一个搜索框
```

---

## 4. less

定位：

```text
超大文件阅读器
```

作用：

```bash
less mapping-app.log
```

搜索：

```text
/keyword
n
N
```

---

特点：

✅ 几GB日志不卡

✅ SSH环境都有

❌ 多文件分析不方便

❌ 时间线分析不方便

---

适合：

```text
Linux系统日志
Nginx日志
服务日志
```

---

## 5. Nvim

定位：

```text
分析平台
```

不是编辑器。

---

作用：

```bash
nvim mapping-app.log
```

或者：

```bash
nvim ros.log api.log timeline.log
```

---

特点：

✅ 多buffer

✅ 多window

✅ tmux配合

✅ 搜索

✅ 高亮

---

我的理解：

```text
Nvim = 日志分析工作台
```

---

# 二、Quickfix

定位：

```text
导航器
```

不是日志查看器。

---

内部数据：

```ts
{
  ;(filename, line, column, text)
}
```

---

来源：

```text
Telescope
rg
grep
make
eslint
tsc
pytest
```

---

查看：

```vim
:copen
```

---

跳转：

```vim
:cnext
:cprev
```

---

适合：

```text
发现30个异常
逐个检查
```

---

不适合：

```text
阅读日志
分析时间线
```

---

# 三、Trouble

定位：

```text
Quickfix高级UI
```

---

本质：

```text
Quickfix
+
漂亮界面
```

---

适合：

```text
代码错误
LSP诊断
搜索结果浏览
```

---

不适合：

```text
日志分析
```

---

对于你：

```text
可学
但优先级不高
```

---

# 四、Telescope

定位：

```text
搜索器
```

---

作用：

```text
leader /
```

---

特点：

```text
实时搜索
模糊匹配
预览
```

---

Ctrl-q：

```text
保存结果到Quickfix
```

---

# 五、lnav

定位：

```text
日志数据库
```

---

适合：

```text
Apache
Nginx
Systemd
```

---

不适合：

```text
krlog
自定义日志
```

---

# 六、你的 krlog 场景

这是最重要的。

---

原始：

```text
Android日志
+
WebLog
+
系统日志
+
JSON分段
+
乱序
```

---

问题：

```text
日志本身不可读
```

---

所以：

```text
先格式化
再分析
```

---

# 推荐工作流（krlog）

## 第一步

下载日志

```text
krlog/
```

---

## 第二步

提取

```bash
python krlog_extract.py krlog/
```

生成：

```text
mapping-app.log
```

---

作用：

```text
去Android噪音

还原分段日志

按id合并

按时间排序
```

---

## 第三步

专题日志

ROS：

```bash
rg '\[ROS\]' mapping-app.log > ros.log
```

---

API：

```bash
rg '\[API\]' mapping-app.log > api.log
```

---

时间点：

```bash
rg '15:24:' mapping-app.log > timeline.log
```

---

异常：

```bash
rg 'error|timeout|success\\":false' mapping-app.log > error.log
```

---

## 第四步

tmux

```text
┌─────────────┬─────────────┐
│ ros.log     │ api.log     │
├─────────────┼─────────────┤
│ timeline    │ error.log   │
└─────────────┴─────────────┘
```

---

打开：

```bash
nvim ros.log api.log timeline.log error.log
```

---

这才是我觉得最适合你的。

---

# 七、普通 Linux 日志

例如：

```text
journalctl
syslog
auth.log
kern.log
```

---

推荐：

```bash
journalctl -xe
journalctl -u nginx
```

---

过滤：

```bash
journalctl -u nginx | rg error
```

---

查看：

```bash
journalctl -u nginx | less -R
```

---

工作流：

```text
journalctl
↓
rg
↓
less
```

---

# 八、Nginx 日志

例如：

```text
access.log
error.log
```

---

查看：

```bash
less access.log
```

---

搜索：

```bash
rg '500'
```

---

统计：

```bash
rg '500' access.log | wc -l
```

---

实时：

```bash
tail -f access.log
```

---

工作流：

```text
tail -f
↓
rg
↓
less
```

---

# 九、后台服务日志

例如：

```text
SpringBoot
Go
Node
Python
```

---

如果格式规范：

```text
时间
级别
模块
消息
```

---

直接：

```bash
rg ERROR app.log
rg timeout app.log
```

---

然后：

```bash
less -R
```

或者：

```bash
nvim app.log
```

---

# 最终推荐

按照优先级：

## krlog（你的主战场）

```text
krlog_extract.py
↓
mapping-app.log
↓
rg
↓
专题日志
↓
tmux + nvim
```

⭐⭐⭐⭐⭐

---

## 普通 Linux/Nginx

```text
journalctl
tail -f
↓
rg
↓
less
```

⭐⭐⭐⭐⭐

---

## Quickfix/Trouble

```text
发现大量异常
↓
保存搜索结果
↓
逐个跳转检查
```

⭐⭐⭐

---

所以如果让我给你未来半年投入时间的顺序：

```text
1. krlog_extract.py ⭐⭐⭐⭐⭐

2. rg ⭐⭐⭐⭐⭐

3. tmux + nvim 多窗口 ⭐⭐⭐⭐⭐

4. Telescope ⭐⭐⭐⭐

5. less ⭐⭐⭐⭐

6. Quickfix ⭐⭐⭐

7. Trouble ⭐⭐
```

对于你的机器人建图日志场景，真正能提升排查效率的，不是 Trouble，而是：

```text
规范化日志
+
专题日志
+
多窗口时间线对照
```

这已经非常接近很多资深后端、SRE 最终形成的工作流了。
