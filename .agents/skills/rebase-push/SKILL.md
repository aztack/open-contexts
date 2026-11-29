---
name: rebase-push
description: 把当前（或指定）分支 rebase 到最新目标分支（默认 develop）并强制推送远端，不做 MR。强调安全：任何 force push 之前都会先记录【旧的本地 SHA】和【旧的远端 SHA】到恢复日志，并打印一键回滚命令，万一 rebase 出错或推错可恢复。适用于 agent 收到"把分支 rebase 到最新 develop 再 push -f / 更新远端分支 / 同步 develop 后强推"等请求。先用 plan 出计划并记录旧 SHA，确认后 run 执行；带 --autostash 处理未提交改动，默认用 --force-with-lease。
---

# Rebase + Push (rebase-push)

把功能分支 rebase 到最新目标分支（默认 `develop`）并强制推送远端。**不包含 MR 步骤**。

## 安全第一（force push 的核心约束）

force push 会改写远端历史，**风险点在于一旦推错/rebase 错，旧提交可能很难找回**。因此本 skill 在任何破坏性操作前都会：
1. 记录**旧的本地 SHA**和**旧的远端 SHA**到 `.git/rebase-push-recovery.log`；
2. 在终端打印明确的**恢复命令**（回滚本地 + 回滚远端 + reflog 兜底）。

> 务必在执行前把恢复信息留存给用户。回滚远端用记录的旧 SHA：
> `git push --force <remote> <old_sha>:refs/heads/<branch>`

## 脚本

| 命令 | 作用 |
| --- | --- |
| `scripts/rebase-push.sh plan [flags]` | 只分析 + 记录旧 SHA + 打印恢复命令，**不动任何东西**（默认） |
| `scripts/rebase-push.sh run [flags]` | 真正执行：fetch → rebase → force push |
| `scripts/rebase-push.sh recovery-info` | 打印最近一次记录的旧 SHA 与恢复命令 |

flags：
- `--onto <branch>` 目标基底，默认 `develop`（fetch 后用 `origin/<branch>`）
- `--branch <branch>` 要操作的分支，默认当前分支
- `--remote <name>` 远端名，默认 `origin`
- `--no-fetch` 跳过 fetch
- `--no-push` 只本地 rebase 不推送
- `--hard-force` 用 `git push --force`（默认 `--force-with-lease`，更安全）
- `--autostash` rebase 前自动 stash 未提交改动，结束后自动 pop

## 推荐流程（agent）

1. 先出计划 + 记录旧 SHA（把恢复信息展示给用户）：
   ```bash
   .agents/skills/rebase-push/scripts/rebase-push.sh plan
   ```
2. 用户确认后执行（有未提交改动加 `--autostash`）：
   ```bash
   .agents/skills/rebase-push/scripts/rebase-push.sh run --autostash
   ```
3. 如需回滚，按 plan/run 打印的恢复命令操作，或先看：
   ```bash
   .agents/skills/rebase-push/scripts/rebase-push.sh recovery-info
   ```

rebase 到别的基底：`--onto main`；只 rebase 不推：`--no-push`。

## 行为细节与安全护栏

- **冲突即 abort**：rebase 出现冲突会自动 `rebase --abort`，保持分支可用、远端不被改动，并提示旧 SHA 仍有效。
- **force-with-lease 默认**：若远端被他人推了新提交，默认会被拦截，避免误覆盖他人提交；确认要覆盖再加 `--hard-force`。
- **脏工作区**：默认阻止 rebase；加 `--autostash` 自动暂存并在结束后 pop（pop 冲突会提示，改动仍在 stash）。
- **跨分支操作**：`--branch` 与当前分支不同时，run 会先 `git switch` 过去。

## 退出码

- `0` 成功 / 计划已输出
- `2` 需用户处理：工作区脏未 autostash、rebase 冲突、强推被拦或失败、切分支失败
- `3` git 环境异常（detached HEAD / 找不到分支 SHA）
- `4` 参数错误
