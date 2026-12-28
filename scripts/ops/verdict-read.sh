#!/bin/bash
# 讀某個 SHA 的審查／QA 結論（LS-702）。
#
# 用法：verdict-read.sh <merge-review|qa> <40 位 SHA>
# 來源有兩個，都有時取較新的：
#   1. repo owner 在任一 issue／PR 的留言裡，獨立成行的 `Verdict: <context> <success|failure> <SHA>`。
#      repo 是公開的，誰都能留言，所以只認 author_association＝OWNER。
#   2. 同名的 commit status（在 Mac 上用 post-status.sh 貼的；雲端 session 沒有寫 status 的權限）。
# 輸出一行：<state>\t<說明>\t<連結>
# exit 0＝success；1＝有結論但不是 success；3＝沒有結論；2＝參數錯或 gh 失敗（不猜）。
# 自測：promote.test.sh ⑱ 起。
set -uo pipefail

ctx=${1:-}; sha=${2:-}
case "$ctx" in merge-review|qa) ;; *) echo "用法：verdict-read.sh <merge-review|qa> <40 位 SHA>" >&2; exit 2 ;; esac
case "$sha" in *[!0-9a-f]*|'') echo "✗ verdict-read：SHA「${sha}」不是小寫十六進位" >&2; exit 2 ;; esac
[ "${#sha}" -eq 40 ] || { echo "✗ verdict-read：要完整 40 位 SHA" >&2; exit 2; }
# 結論一定晚於 commit，從 commit 時間往後找就夠
since=$(TZ=UTC git log -1 --date=format-local:%Y-%m-%dT%H:%M:%SZ --format=%cd "$sha" 2>/dev/null) || {
  echo "✗ verdict-read：本機沒有 commit ${sha}" >&2; exit 2; }

found=$(gh api "repos/{owner}/{repo}/commits/${sha}/status" \
  --jq '.statuses[] | select(.context == "'"$ctx"'") | [(.updated_at // ""), .state, (.description // "-"), (.target_url // "-")] | @tsv') || {
  echo "✗ verdict-read：gh api commits/<sha>/status 失敗（未登入？離線？）" >&2; exit 2; }

page=1
while :; do
  out=$(gh api "repos/{owner}/{repo}/issues/comments?since=${since}&sort=created&direction=asc&per_page=100&page=${page}" \
    --jq '"n\t\(length)", (.[] | select(.author_association == "OWNER") | . as $c | (.body // "") | split("\n")[] | sub("\\s+$"; "")
      | capture("^Verdict: '"$ctx"' (?<s>success|failure) '"$sha"'$") | ["v", $c.created_at, .s, "留言 \($c.id)", $c.html_url] | @tsv)') || {
    echo "✗ verdict-read：gh api issues/comments 失敗（未登入？離線？）" >&2; exit 2; }
  hits=$(printf '%s\n' "$out" | awk -F'\t' '$1 == "v"' | cut -f2-)
  [ -n "$hits" ] && found="${found:+${found}
}${hits}"
  n=$(printf '%s\n' "$out" | awk -F'\t' '$1 == "n" { print $2 }')
  case "$n" in ''|*[!0-9]*) echo "✗ verdict-read：讀不懂留言列表的回應" >&2; exit 2 ;; esac
  [ "$n" -gt 0 ] || break   # 讀到空頁才停：不假設每頁都給滿
  page=$((page + 1))
done

[ -n "$found" ] || exit 3
last=$(printf '%s\n' "$found" | LC_ALL=C sort -s -t "$(printf '\t')" -k1,1 | tail -1 | cut -f2-)
printf '%s\n' "$last"
[ "$(printf '%s' "$last" | cut -f1)" = success ]
