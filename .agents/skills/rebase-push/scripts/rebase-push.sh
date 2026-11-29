#!/usr/bin/env bash
# rebase-push.sh — 把当前（或指定）分支 rebase 到最新目标分支（默认 develop）并强制推送远端。
#
# ⚠️ 本操作包含 force push，会改写远端分支历史。脚本在任何破坏性操作前都会：
#   1) 记录【旧的本地 SHA】和【旧的远端 SHA】到恢复日志文件；
#   2) 打印明确的【恢复命令】，万一 rebase 出错或推错，可一键回滚。
# 不做 MR，这一步交给其它流程。
#
# 用法：
#   rebase-push.sh plan   [flags]   # 只分析、记录旧 SHA、打印恢复命令，不动任何东西（默认）
#   rebase-push.sh run    [flags]   # 真正执行：fetch -> rebase -> force push
#   rebase-push.sh recovery-info    # 打印最近一次记录的旧 SHA 与恢复命令
#
# flags：
#   --onto <branch>     目标基底分支，默认 develop（fetch 后用 origin/<branch>）
#   --branch <branch>   要操作的分支，默认当前分支
#   --remote <name>     远端名，默认 origin
#   --no-fetch          跳过 git fetch
#   --no-push           只本地 rebase，不推送
#   --hard-force        用 `git push --force`（默认用更安全的 --force-with-lease）
#   --autostash         rebase 前自动 stash 未提交改动，结束后自动 pop
#
# 退出码：0 成功 / 计划已输出；2 需用户处理（未确认/冲突/工作区脏）；3 git 环境异常；4 参数错误。

set -uo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
RECOVERY_LOG="$ROOT/.git/rebase-push-recovery.log"

log() { printf '%s\n' "$*" >&2; }

ONTO="develop"; BRANCH=""; REMOTE="origin"; DO_FETCH=1; DO_PUSH=1; HARD_FORCE=0; AUTOSTASH=0

parse_flags() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --onto) ONTO="$2"; shift ;;
      --branch) BRANCH="$2"; shift ;;
      --remote) REMOTE="$2"; shift ;;
      --no-fetch) DO_FETCH=0 ;;
      --no-push) DO_PUSH=0 ;;
      --hard-force) HARD_FORCE=1 ;;
      --autostash) AUTOSTASH=1 ;;
      *) log "未知参数：$1"; return 4 ;;
    esac
    shift
  done
}

git_q() { git -C "$ROOT" "$@"; }

resolve_ctx() {
  CUR_BRANCH="$(git_q rev-parse --abbrev-ref HEAD 2>/dev/null)"
  [ -n "$CUR_BRANCH" ] && [ "$CUR_BRANCH" != "HEAD" ] || { log "无法确定当前分支（detached HEAD?）。"; return 3; }
  TARGET_BRANCH="${BRANCH:-$CUR_BRANCH}"
  OLD_LOCAL_SHA="$(git_q rev-parse "$TARGET_BRANCH" 2>/dev/null)"
  [ -n "$OLD_LOCAL_SHA" ] || { log "找不到分支 $TARGET_BRANCH 的本地 SHA。"; return 3; }
  OLD_REMOTE_SHA="$(git_q rev-parse "$REMOTE/$TARGET_BRANCH" 2>/dev/null || echo '(远端暂无该分支)')"
  DIRTY="$(git_q status --porcelain 2>/dev/null)"
}

print_recovery_block() {
  log "================ ⚠️ 强制推送前的恢复信息（请务必留存）================"
  log "分支            : $TARGET_BRANCH"
  log "旧·本地 SHA     : $OLD_LOCAL_SHA"
  log "旧·远端 SHA     : $OLD_REMOTE_SHA  ($REMOTE/$TARGET_BRANCH)"
  log "恢复日志文件    : $RECOVERY_LOG"
  log "-------- 万一出错，按需执行以下恢复命令 --------"
  log "# 1) 回滚本地分支到旧提交："
  log "git -C \"$ROOT\" checkout $TARGET_BRANCH && git -C \"$ROOT\" reset --hard $OLD_LOCAL_SHA"
  if [ "$OLD_REMOTE_SHA" != "(远端暂无该分支)" ]; then
    log "# 2) 回滚远端分支到旧提交（覆盖刚才的强推）："
    log "git -C \"$ROOT\" push --force $REMOTE $OLD_LOCAL_SHA:refs/heads/$TARGET_BRANCH"
    log "#   （若本地已回滚，也可：git -C \"$ROOT\" push --force $REMOTE $TARGET_BRANCH）"
  fi
  log "# 3) 还可用 reflog 找回：git -C \"$ROOT\" reflog $TARGET_BRANCH"
  log "==================================================================="
}

record_recovery() {
  mkdir -p "$(dirname "$RECOVERY_LOG")"
  {
    printf '[%s] branch=%s old_local_sha=%s old_remote_sha=%s remote=%s onto=%s\n' \
      "$(date '+%Y-%m-%d %H:%M:%S')" "$TARGET_BRANCH" "$OLD_LOCAL_SHA" "$OLD_REMOTE_SHA" "$REMOTE" "$ONTO"
    printf '  recover-local : git -C "%s" checkout %s && git -C "%s" reset --hard %s\n' "$ROOT" "$TARGET_BRANCH" "$ROOT" "$OLD_LOCAL_SHA"
    if [ "$OLD_REMOTE_SHA" != "(远端暂无该分支)" ]; then
      printf '  recover-remote: git -C "%s" push --force %s %s:refs/heads/%s\n' "$ROOT" "$REMOTE" "$OLD_LOCAL_SHA" "$TARGET_BRANCH"
    fi
  } >>"$RECOVERY_LOG"
}

cmd_plan() {
  resolve_ctx || return $?
  log "================ Rebase + Push 计划 ================"
  log "操作分支        : $TARGET_BRANCH$([ "$TARGET_BRANCH" != "$CUR_BRANCH" ] && echo "  (当前在 $CUR_BRANCH，run 时会先切换)")"
  log "目标基底        : $REMOTE/$ONTO  (fetch=$([ $DO_FETCH = 1 ] && echo yes || echo no))"
  log "推送            : $([ $DO_PUSH = 1 ] && echo "force push 到 $REMOTE/$TARGET_BRANCH" || echo "不推送(--no-push)")"
  log "强推方式        : $([ $HARD_FORCE = 1 ] && echo "--force (硬强推)" || echo "--force-with-lease (默认/更安全)")"
  if [ -n "$DIRTY" ]; then
    log "工作区          : ⚠️ 有未提交改动$([ $AUTOSTASH = 1 ] && echo "（将 autostash）" || echo "（需加 --autostash，否则 rebase 会被阻止）")"
    printf '%s\n' "$DIRTY" | sed 's/^/      /' >&2
  else
    log "工作区          : 干净"
  fi
  record_recovery
  print_recovery_block
  log "ℹ️ 以上为计划，未执行。旧 SHA 已记录。确认后执行： rebase-push.sh run [相同 flags]"
  return 0
}

cmd_recovery_info() {
  [ -f "$RECOVERY_LOG" ] || { log "暂无恢复记录（$RECOVERY_LOG 不存在）。"; return 0; }
  log "最近的恢复记录（$RECOVERY_LOG）："
  tail -n 12 "$RECOVERY_LOG" >&2
}

cmd_run() {
  resolve_ctx || return $?

  # 脏工作区处理
  local stashed=0
  if [ -n "$DIRTY" ]; then
    if [ "$AUTOSTASH" = "1" ]; then
      log "[run] autostash：暂存未提交改动..."
      git_q stash push -u -m "rebase-push autostash $(date '+%s')" >/dev/null || { log "stash 失败。"; return 2; }
      stashed=1
    else
      log "✋ 工作区有未提交改动，已停止。加 --autostash 自动暂存后 rebase。"; return 2
    fi
  fi

  # 记录旧 SHA + 恢复信息（破坏性操作前）
  record_recovery
  print_recovery_block

  # 切到目标分支
  if [ "$TARGET_BRANCH" != "$CUR_BRANCH" ]; then
    log "[run] 切换分支：git switch $TARGET_BRANCH"
    git_q switch "$TARGET_BRANCH" || { log "切换分支失败。"; [ $stashed = 1 ] && git_q stash pop; return 2; }
  fi

  # fetch
  if [ "$DO_FETCH" = "1" ]; then
    log "[run] git fetch $REMOTE"
    git_q fetch "$REMOTE" --prune || { log "fetch 失败。"; [ $stashed = 1 ] && git_q stash pop; return 2; }
  fi

  # rebase
  log "[run] git rebase $REMOTE/$ONTO"
  if ! git_q rebase "$REMOTE/$ONTO"; then
    log "✋ rebase 出现冲突，已自动 abort 以保持分支可用状态。请手动解决冲突或检查后重试。"
    git_q rebase --abort 2>/dev/null
    [ $stashed = 1 ] && { log "[run] 恢复之前的 stash"; git_q stash pop; }
    log "（你的旧 SHA 仍是 $OLD_LOCAL_SHA，远端未被改动。）"
    return 2
  fi
  local new_sha; new_sha="$(git_q rev-parse HEAD)"
  log "[run] rebase 完成：$OLD_LOCAL_SHA -> $new_sha"

  # 恢复 stash
  if [ "$stashed" = "1" ]; then
    log "[run] git stash pop（恢复未提交改动）"
    git_q stash pop || log "⚠️ stash pop 有冲突，请手动处理（你的改动仍在 stash 中）。"
  fi

  # push
  if [ "$DO_PUSH" = "1" ]; then
    local force_flag="--force-with-lease"; [ "$HARD_FORCE" = "1" ] && force_flag="--force"
    log "[run] git push $force_flag $REMOTE $TARGET_BRANCH"
    if ! git_q push "$force_flag" "$REMOTE" "$TARGET_BRANCH"; then
      log "✋ 强推失败。"
      if [ "$HARD_FORCE" != "1" ]; then
        log "   可能远端有他人新提交（--force-with-lease 拦截）。确认要覆盖请加 --hard-force 重跑 run。"
      fi
      log "   远端仍为旧 SHA：$OLD_REMOTE_SHA"
      return 2
    fi
    log "[run] ✅ 强推完成。远端 $REMOTE/$TARGET_BRANCH：$OLD_REMOTE_SHA -> $new_sha"
  else
    log "[run] 跳过推送（--no-push）。本地新 SHA：$new_sha"
  fi

  log "ℹ️ 如需回滚见上面的恢复命令；旧 SHA 也已存于 $RECOVERY_LOG"
  return 0
}

main() {
  local action="${1:-plan}"; shift || true
  case "$action" in
    plan)          parse_flags "$@" || exit $?; cmd_plan; exit $? ;;
    run)           parse_flags "$@" || exit $?; cmd_run;  exit $? ;;
    recovery-info) cmd_recovery_info; exit $? ;;
    -h|--help) sed -n '2,32p' "$0"; exit 0 ;;
    *) log "未知 action：$action（支持 plan|run|recovery-info）"; exit 4 ;;
  esac
}

main "$@"
