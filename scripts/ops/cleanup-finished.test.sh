#!/bin/bash
# cleanup-finished.py 的自測（LS-745）：哪些票會被自動清、哪些一定要留。合成 repo＋真的 cleanup-merged.sh；
# xcrun／lsof／ps／pen／adb／avdmanager 都是 PATH 前置的假身，不碰真機。CI rules job 每個 PR 都跑。
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tool="${root}/scripts/ops/cleanup-finished.py"
fail=0
work="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$work"' EXIT
unset CLAUDE_CODE_REMOTE CLAUDE_PROJECT_DIR ANDROID_HOME ANDROID_SDK_ROOT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 HOME="$work/home"
export LS_DERIVED_DATA_ROOT="$work/dd" ANDROID_AVD_HOME="$work/avd" SIM_DB="$work/sims" CWDS="$work/cwds" PS_OUT="$work/ps" PEN_BIN=no-such-pen
mkdir -p "$HOME" "$work/bin" "$work/dd" "$work/avd"; : > "$PS_OUT"; echo "n/" > "$CWDS"

ok()  { echo "✓ $1"; }
bad() { echo "✗ $1" >&2; [ -z "${2:-}" ] || printf '%s\n' "$2" | sed 's/^/    /' >&2; fail=1; }
has() { if grep -qF -- "$3" <<<"$2"; then ok "$1"; else bad "$1（應含「$3」）" "$2"; fi; }
yes() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }
no()  { local d=$1; shift; if "$@"; then bad "$d"; else ok "$d"; fi; }
sim() { grep -q "^$1	" "$SIM_DB"; }

# 假 xcrun：$SIM_DB 一行一台 name\tudid\tstate\tlastBootedAt；純文字格式給 cleanup-merged.sh，-j 給本工具
cat > "$work/bin/xcrun" <<'EOF'
#!/bin/bash
case "$2 ${*: -1}" in
  "list -j") awk -F'\t' 'BEGIN{printf "{\"devices\":{\"r\":["} {printf "%s{\"name\":\"%s\",\"udid\":\"%s\",\"state\":\"%s\",\"lastBootedAt\":\"%s\"}",(NR>1?",":""),$1,$2,$3,$4} END{print "]}}"}' "$SIM_DB" ;;
  list*) awk -F'\t' '{printf "    %s (%s) (%s) \n",$1,$2,$3}' "$SIM_DB" ;;
  shutdown*) exit 0 ;;
  delete*) [ -z "${SIM_DELETE_FAILS:-}" ] || { echo "stub: delete failed" >&2; exit 1; }
           [ -z "${SIM_DELETE_HOOK:-}" ] || echo "$SIM_DELETE_HOOK" >> "$CWDS"
           awk -F'\t' -v u="$3" '$2!=u' "$SIM_DB" > "$SIM_DB.t" && mv "$SIM_DB.t" "$SIM_DB" ;;
esac
EOF
printf '#!/bin/bash\ncat "$CWDS"; exit 1\n' > "$work/bin/lsof"
printf '#!/bin/bash\ncat "$PS_OUT"\n' > "$work/bin/ps"
printf '#!/bin/bash\nexit 0\n' | tee "$work/bin/adb" > "$work/bin/avdmanager"
chmod +x "$work/bin/"*; export PATH="$work/bin:$PATH"

g() { git -c user.name=t -c user.email=t@t "$@"; }
OLD=2020-01-01T00:00:00Z; NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
git init -q --bare -b main "$work/origin.git"
git clone -q "file://$work/origin.git" "$work/repo" 2>/dev/null; cd "$work/repo"
git checkout -q -b main 2>/dev/null
echo '.ignored' > .gitignore; git add .; GIT_COMMITTER_DATE=$OLD g commit -qm init; git push -q origin main main:development

# ticket <n> <merged|open> [併入時間]：建 worktree＋一個 commit＋一台模擬器，merged 的以 GitHub 的訊息併進 development
ticket() {
  local n=$1 b="fix/LS-$1-x" when=${3:-$OLD}
  git worktree add -q -b "$b" "$work/wt/LS-$n" main
  (cd "$work/wt/LS-$n" && echo "$n" > "f$n" && git add . && GIT_COMMITTER_DATE=$OLD g commit -qm "fix: LS-$n x")
  printf 'LS-%s-iPhone17Pro\tU%s\tShutdown\t%s\n' "$n" "$n" "$NOW" >> "$SIM_DB"
  [ "$2" = merged ] || return 0
  git checkout -q --detach origin/development
  GIT_COMMITTER_DATE=$when g merge -q --no-ff -m "Merge pull request #1$n from CLYEH/$b" "$b"
  git push -q origin HEAD:development; git fetch -q; git checkout -q main
}
ticket 20 merged                       # 全部條件都符合
ticket 200 open                        # 沒併入；票號是 20 的延伸
ticket 21 merged "$NOW"                # 剛併入
ticket 22 merged; echo x > "$work/wt/LS-22/new-file"                 # 有未提交的檔
ticket 23 merged; printf 'n%s/sub\n' "$work/wt/LS-23" >> "$CWDS"     # 有程式在裡面
ticket 24 merged; sed -i.bak "s/U24	Shutdown/U24	Booted/" "$SIM_DB"  # 開機中、剛開
ticket 25 merged; sed -i.bak "s/U25	Shutdown	.*/U25	Booted	$OLD/" "$SIM_DB"  # 開機中、早就忘了關
ticket 26 merged; git branch -q fix/LS-26-more main                  # 併入後又有新分支、未併入
git checkout -q fix/LS-26-more; g commit -q --allow-empty -m 'fix: LS-26 more'; git checkout -q main
ticket 27 merged; git -C "$work/wt/LS-27" checkout -q --detach       # detached，且 commit 沒推
(cd "$work/wt/LS-27" && g commit -q --allow-empty -m wip)
ticket 28 merged; git worktree remove "$work/wt/LS-28"; git branch -qD fix/LS-28-x   # 只剩模擬器與 DerivedData
ticket 29 merged; echo "/sdk/emulator -avd LS-29-Pixel8 -no-window" > "$PS_OUT"; touch "$work/avd/LS-29-Pixel8.ini"
ticket 31 merged; git worktree add -q -b fix/LS-32-inner "$work/wt/LS-31/.ignored/LS-32" main; echo wip > "$work/wt/LS-31/.ignored/LS-32/draft"  # 裡面還有別張票
ticket 33 merged                                       # 剛 pull 下來要做第二輪
ticket 37 merged; echo broken > "$work/wt/LS-37/.git"
ticket 34 merged; git worktree lock "$work/wt/LS-34"
ticket 35 merged; sed -i.bak "s/U35	Shutdown	.*/U35	Booted	$OLD/" "$SIM_DB"  # 開很久，但正在跑測試
echo "/usr/bin/xcodebuild test -destination platform=iOS Simulator,id=U35" >> "$PS_OUT"
ticket 30 merged; git push -q origin "$(g commit-tree -p main -m 'fix: LS-30 again' 'main^{tree}'):refs/heads/fix/LS-30-again"  # 續作只在遠端
for n in qa-test demo main; do printf '%s-iPhone17Pro\tX%s\tShutdown\t%s\n' "$n" "$n" "$OLD" >> "$SIM_DB"; done
for n in 28 200; do mkdir "$work/dd/LittleSprout-$n"; printf '<key>WorkspacePath</key>\n<string>%s/wt/LS-%s/L.xcodeproj</string>\n' "$work" "$n" > "$work/dd/LittleSprout-$n/info.plist"; done
for d in .git/worktrees/*/logs/HEAD; do touch -t 202001010000 "$d"; done
touch .git/worktrees/LS-33/logs/HEAD
before=$(cat "$SIM_DB")

out=$(python3 "$tool" --dry-run --repo "$work/repo" 2>&1)
has '① dry-run 只列該清的' "$out" '會清：LS-20、LS-25、LS-28'
has '① 剛併入 → 留' "$out" '留著 LS-21：併入不到 60 分鐘'
has '① 有程式在 worktree 裡 → 留' "$out" '留著 LS-23：有程式正在'
has '① 有未提交的檔 → 留' "$out" '有未提交的修改'
has '① worktree 剛有動作 → 留' "$out" "留著 LS-33：$work/wt/LS-33 6 小時內還有動作"
has '① 裡面還有別張票 → 留' "$out" "留著 LS-31：$work/wt/LS-31 裡面還有別的 worktree"
has '① worktree 壞掉 → 只留那張票' "$out" '留著 LS-37：讀不到'
has '① worktree 被鎖住 → 留' "$out" '留著 LS-34：worktree'
has '① 正在跑 xcodebuild → 留' "$out" '留著 LS-35：模擬器 LS-35-iPhone17Pro 正在跑'
has '① 模擬器剛開機 → 留' "$out" '留著 LS-24：模擬器'
has '① 有未併入的本機分支 → 留' "$out" '留著 LS-26：還有未併入的分支 fix/LS-26-more'
has '① detached worktree → 留' "$out" '留著 LS-27：worktree'
has '① Android 模擬器執行中 → 留' "$out" '留著 LS-29：Android'
has '① 續作分支只在遠端 → 留' "$out" '留著 LS-30：還有未併入的分支 origin/fix/LS-30-again'
yes '① dry-run 什麼都沒動' [ "$before" = "$(cat "$SIM_DB")" ]

out=$(bash "$root/scripts/ops/cleanup-merged.sh" --apply --local-only LS-31 --repo "$work/repo" 2>&1)
has '② 手動清也不動裡面還有別張票的 worktree' "$out" '裡面還有別的 worktree'
yes '② 裡面那張票未提交的檔還在' [ -f "$work/wt/LS-31/.ignored/LS-32/draft" ]
out=$(CLAUDE_CODE_REMOTE=true python3 "$tool" --repo "$work/repo" 2>&1)
yes '② 雲端不跑' [ "$before" = "$(cat "$SIM_DB")" ]

# hook：立刻返回、背景清；下一次才回報結果
git push -q origin "$(git rev-parse origin/development):refs/heads/fix/LS-20-x"; git fetch -q   # 已併入的遠端分支：背景不准推 GitHub
out=$(CLAUDE_PROJECT_DIR="$work/repo" python3 "$tool" --hook 2>&1)
yes '③ 第一次 hook 沒有要回報的' [ -z "$out" ]
state="$work/repo/.git/cleanup-finished.json"
for _ in $(seq 120); do [ -f "$state" ] && break; sleep 0.5; done
log=$(cat "$work/repo/.git/cleanup-finished.log")
no  '③ 已併入：模擬器刪掉' sim LS-20-iPhone17Pro
no  '③ 已併入：worktree 刪掉' [ -d "$work/wt/LS-20" ]
no  '③ 忘了關的舊模擬器也刪' sim LS-25-iPhone17Pro
no  '③ worktree 早就不在的模擬器也刪' sim LS-28-iPhone17Pro
no  '③ DerivedData 刪掉' [ -d "$work/dd/LittleSprout-28" ]
yes '③ 未併入的票整組留著' [ -d "$work/wt/LS-200" ] ; yes '③ LS-200 模擬器留著' sim LS-200-iPhone17Pro
yes '③ LS-200 DerivedData 留著' [ -d "$work/dd/LittleSprout-200" ]
yes '③ 未提交的檔留著' [ -f "$work/wt/LS-22/new-file" ]; yes '③ 它的模擬器也留著' sim LS-22-iPhone17Pro
yes '③ 裡面那張票未提交的檔還在' [ -f "$work/wt/LS-31/.ignored/LS-32/draft" ]
for n in 21 23 24 26 27 29 30 31 33 34 35 37; do yes "③ LS-$n 整組留著" [ -d "$work/wt/LS-$n" ]; yes "③ LS-$n 模擬器留著" sim "LS-$n-iPhone17Pro"; done
for n in qa-test demo main; do yes "③ $n 共用機留著" sim "$n-iPhone17Pro"; done
yes '③ 不動 GitHub 上的分支' git ls-remote --exit-code -q origin refs/heads/fix/LS-20-x

out=$(CLAUDE_PROJECT_DIR="$work/repo" python3 "$tool" --hook 2>&1)
has '④ 下一個 session 看得到清了什麼' "$out" 'delete 專屬模擬器 LS-20-iPhone17Pro'
yes '④ 輸出是合法的 SessionStart JSON' python3 -c 'import json,sys; assert json.loads(sys.argv[1])["hookSpecificOutput"]["hookEventName"]=="SessionStart"' "$out"
yes '④ 一小時內不再跑（紀錄沒被清空）' [ "$log" = "$(cat "$work/repo/.git/cleanup-finished.log")" ]
yes '④ 同樣的結果只報一次' [ -z "$(CLAUDE_PROJECT_DIR="$work/repo" python3 "$tool" --hook 2>&1)" ]

printf 'LS-20-iPhone17Pro\tU20\tShutdown\t%s\n' "$OLD" >> "$SIM_DB"
out=$(SIM_DELETE_FAILS=1 python3 "$tool" --repo "$work/repo" 2>&1); rc=$?
yes '⑤ 刪除失敗 → exit 1' [ "$rc" -eq 1 ]
has '⑤ 刪除失敗 → 下個 session 看得到' "$(python3 "$tool" --hook --repo "$work/repo")" 'LS-20 沒清完'
: > "$CWDS"
out=$(python3 "$tool" --repo "$work/repo" 2>&1); rc=$?
yes '⑥ 查不到有沒有人在用 → 不清、exit 1' [ "$rc" -eq 1 ]; yes '⑥ 模擬器還在' sim LS-20-iPhone17Pro
has '⑥ 中斷也會告訴下個 session' "$(python3 "$tool" --hook --repo "$work/repo")" '清理中斷：lsof'
echo "n/" > "$CWDS"
# 清 LS-20 途中，LS-36 開始有人用
ticket 36 merged; touch -t 202001010000 "$work/repo/.git/worktrees/LS-36/logs/HEAD"
out=$(SIM_DELETE_HOOK="n$work/wt/LS-36" python3 "$tool" --repo "$work/repo" 2>&1)
no  '⑦ 前一張清掉' sim LS-20-iPhone17Pro; yes '⑦ 途中開始有人用的票留著' [ -d "$work/wt/LS-36" ]; yes '⑦ 它的模擬器也留著' sim LS-36-iPhone17Pro
printf 'LS-20-iPhone17Pro\tU20\tShutdown\t%s\n' "$OLD" >> "$SIM_DB"
git -C "$work/repo" remote set-url origin "file://$work/gone.git"; echo "n/" > "$CWDS"
out=$(python3 "$tool" --repo "$work/repo" 2>&1); yes '⑧ 抓不到 GitHub 最新狀態 → 不清' sim LS-20-iPhone17Pro
yes '⑨ settings.json 掛著這支 hook' grep -q 'cleanup-finished.py.*--hook' "$root/.claude/settings.json"

[ "$fail" -eq 0 ] && echo "✓ cleanup-finished 自測通過"
exit "$fail"
