#!/bin/bash
# scripts/gates/lib/branch-ticket.sh — 工作分支 → 本票票號（LS-700）。給 branch-ticket-check.sh、pr-body-check.sh、ci.yml source。
#
# branch_ticket <branch> [<base ref>] [<head>]：stdout 印 LS-<n>；判不出來回 1、不印東西（呼叫端 fail closed）。
#   feature|fix|hotfix/LS-<n>-<slug>：取自分支名，不看 commit。
#   claude/<任意>（雲端 session 的分支，名稱由平台決定）：取 merge-base(base, head)..head 之間、不在任何保護分支上的
#     最早一筆非 merge commit 的 subject 裡第一個 LS-<n>。其餘票號由 branch-ticket-check 要求 Bundles 宣告。
branch_ticket() {
  local branch=$1 base=${2:-} head=${3:-HEAD} base_sha r c exclude=()
  case "$branch" in
    claude/?*) ;;
    *)
      c=$(printf '%s' "$branch" | sed -nE 's#^(feature|fix|hotfix)/(LS-[1-9][0-9]*)-[a-z0-9][a-z0-9-]*$#\2#p')
      [ -n "$c" ] || return 1
      printf '%s\n' "$c"; return 0 ;;
  esac
  [ -n "$base" ] || return 1
  base_sha=$(git merge-base "$base" "$head" 2>/dev/null) || return 1
  exclude=("^${base_sha}")
  for r in origin/main origin/development origin/test; do
    git rev-parse -q --verify "refs/remotes/${r}^{commit}" >/dev/null && exclude+=("^refs/remotes/${r}")
  done
  while IFS= read -r c; do
    c=$(printf '%s' "$c" | grep -oE 'LS-[1-9][0-9]*' | sed -n 1p)
    [ -z "$c" ] || { printf '%s\n' "$c"; return 0; }
  done <<< "$(git log --no-merges --reverse --format=%s "$head" "${exclude[@]}")"
  return 1
}
