---
title: 'git orphan 断根创建新仓库'
publishDate: '2026-06-09 14:06:34'
description: '个人终端工作流搭建'
tags:
  - Linux
  - Mac
language: '中文'
---

# Git 断根创建新仓库并迁移到 Gitea

## 背景

场景：

- 原仓库历史较长，不希望保留全部提交历史
- 希望从某个历史 Commit 开始作为新的仓库起点
- 保留该 Commit 对应的代码状态
- 后续提交继续保留（通过 Cherry-pick）
- 最终推送到 Gitea 新仓库

例如：

```text
A → B → C → D(a13ad8e0) → E → F → G
```

目标：

```text
INIT → E' → F' → G'
```

其中：

- `INIT` 为新的根提交
- 历史从 `a13ad8e0` 开始重建
- 丢弃 `a13ad8e0` 之前的所有历史

---

## 1. 切换到目标 Commit

例如：

```bash
git checkout a13ad8e0
```

此时会进入 Detached HEAD 状态：

```text
HEAD is now at a13ad8e0 ...
```

这是正常现象。

---

## 2. 创建 Orphan 分支

创建一个没有任何历史的新分支：

```bash
git checkout --orphan gitea-fastpixel
```

或者：

```bash
git switch --orphan gitea-fastpixel
```

检查状态：

```bash
git status
```

正常会看到：

```text
On branch gitea-fastpixel

No commits yet

Changes to be committed:
  new file: ...
```

说明：

- Git 历史为空
- 工作区内容来自 `a13ad8e0`
- 所有文件准备作为新的初始提交

---

## 3. 创建新的根提交

提交当前代码：

```bash
git commit -m "feat: init fastpixel"
```

如果 Pre-commit 修改了文件：

```bash
git add .
git commit -m "feat: init fastpixel"
```

如果被大文件检查拦截：

```bash
SKIP=check-added-large-files git commit -m "feat: init fastpixel"
```

验证：

```bash
git log --oneline
```

此时应该只看到：

```text
xxxxxxxx feat: init fastpixel
```

这就是新的根提交。

---

## 4. Cherry-pick 后续提交

原分支：

```text
1d7b8003
917000a4
88096330
656ecc94
a4c4b2ef
b2da68d7
9b9e9e2d
be07d678
5ac51f63
a13ad8e0
```

查看需要同步的提交：

```bash
git log --oneline --reverse a13ad8e0..fastpixel
```

结果：

```text
5ac51f63
be07d678
9b9e9e2d
...
1d7b8003
```

执行：

```bash
git cherry-pick a13ad8e0..fastpixel
```

等价于：

```text
Cherry-pick:
5ac51f63
be07d678
9b9e9e2d
...
1d7b8003
```

不包含：

```text
a13ad8e0
```

因为它已经作为新的根提交存在。

---

## 5. 处理冲突

如果出现冲突：

查看状态：

```bash
git status
```

解决冲突后：

```bash
git add .
git cherry-pick --continue
```

放弃整个过程：

```bash
git cherry-pick --abort
```

---

## 6. 修改主分支名称

Gitea 推荐使用 `main`：

```bash
git branch -m main
```

验证：

```bash
git branch
```

输出：

```text
* main
```

---

## 7. 创建 Gitea 仓库

在 Gitea 中创建新仓库：

```text
Repository Name:
fastpixel
```

推荐配置：

```text
Object Format: SHA-1
```

不要勾选：

```text
☐ README
☐ License
☐ .gitignore
```

保持空仓库。

---

## 8. 保留公司远程仓库

查看当前 Remote：

```bash
git remote -v
```

例如：

```text
origin  ssh://company.git
```

改名：

```bash
git remote rename origin company
```

验证：

```bash
git remote -v
```

结果：

```text
company  ssh://company.git
```

---

## 9. 添加 Gitea Remote

例如：

```bash
git remote add origin git@gitea.home:clloz/fastpixel.git
```

验证：

```bash
git remote -v
```

结果：

```text
company  ssh://company.git
origin   git@gitea.home:clloz/fastpixel.git
```

---

## 10. 推送到 Gitea

首次推送：

```bash
git push -u origin main
```

成功后：

```text
Branch 'main' set up to track remote branch 'main'
```

---

## 11. 验证历史

查看完整历史：

```bash
git log --oneline --graph --decorate
```

结果类似：

```text
* 1d7b8003 refactor: ...
* 917000a4 docs: ...
* 88096330 build: ...
...
* xxxxxxxx feat: init fastpixel
```

确认：

- 旧历史已断开
- 保留指定 Commit 之后的提交
- Gitea 仓库历史干净

---

## 常用命令

### 查看将要 Cherry-pick 的提交

```bash
git log --oneline a13ad8e0..fastpixel
```

按时间顺序：

```bash
git log --oneline --reverse a13ad8e0..fastpixel
```

### 查看所有分支关系

```bash
git log --oneline --graph --decorate --all
```

### 删除错误创建的分支

```bash
git branch -D gitea-fastpixel
```

### 取消暂存

```bash
git rm --cached -r .
```

仅移除暂存区，不删除文件。

---

## 最终流程

```bash
git checkout a13ad8e0

git checkout --orphan gitea-fastpixel

git commit -m "feat: init fastpixel"

git cherry-pick a13ad8e0..fastpixel

git branch -m main

git remote rename origin company

git remote add origin git@gitea.home:clloz/fastpixel.git

git push -u origin main
```
