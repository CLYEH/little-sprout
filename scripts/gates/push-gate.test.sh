#!/bin/bash
# push-gate.sh 的自測（LS-100：模擬器用完必關；PR #164 R1 F1／F2／I2 修訂）。CI rules job 每個 PR 都跑。
# 「前饋必有反饋」對這支腳本也適用：若退化——xcodebuild test 跑完（不論成功或失敗）沒有關「本 worktree
# 專屬機」、KEEP_SIMULATOR=1 卻還是關了、EXIT／INT／TERM 三個 trap 被搬到 xcodebuild test 之後才設（訊號
# 在執行中發生時就來不及生效）、共用機／demo-* 常駐機被誤關、或鎖仍在時搶著關——這裡會紅。
#
# 真的跑一次 xcodebuild test（甚至整套 push-gate.sh）太重、也不該綁死本機是否已建好 Phase 0 專案，
# 所以比照 detect-simulator.test.sh／push-ref-check.test.sh 的既有模式：把 push-gate.sh 與它會呼叫的
# 腳本（push-ref-check.sh／simulator-lock.sh）複製進合成 repo，PATH 換上 stub 的 xcrun／xcodebuild
# （不碰本機真正的模擬器）。
#
# PR #164 R1 F1：detect-simulator.sh 自己的「專屬／共用／demo／CI」挑選規則已經由
# detect-simulator.test.sh 專測；本檔案改用一支**可控的假身**取代 detect-simulator.sh——只回傳
# `FAKE_DEST_UDID` 指定的 UDID（預設本 worktree 專屬機），讓下面每個案例能精確控制 push-gate.sh 拿到
#的是「專屬機」「共用機」還是「demo 常駐機」，單獨測 push-gate.sh 自己新增的「只關專屬機、鎖仍在就
# 跳過」判斷（原本用 CI=true 走 detect-simulator.sh 的真實共用機路徑沒辦法測到「專屬機」這個分支——
# CI 模式的 shared_udid 依 detect-simulator.sh 自己的排除規則必然指向一台非專屬式命名的裝置）。
# ⑧ 的併發時序重現例外：那組要驗的正是 detect-simulator.sh／push-gate.sh 兩支腳本串接的真實行為，
# 用真正的 detect-simulator.sh（CI=true 走共用第一台）。
#
# I2（PR #164 R1）：鎖目錄一律用 `SIMULATOR_LOCK_DIR` 覆寫到 `mktemp -d` 底下的路徑，不再用固定的
# `/tmp/simulator-lock-SHARED-UDID`——多份 push-gate.test.sh 併行時才不會互刪對方的鎖目錄。
#
# 合成 repo 沒有 docs/API.md／LittleSprout/Errors/AppError.swift／supabase/migrations，所以 api 契約對帳
# （步驟 3）／migration 分級（步驟 5）等「目錄存在才跑」的步驟自然跳過；但 error-codes-check.sh（步驟 4）
# 無條件跑，合成 repo 沒有這支腳本本身。LS-65 之前，步驟 2（xcodebuild）在步驟 4 之前，trap 早已設好，
# 之後不論第幾步造成整支腳本退出都無所謂，這裡才能放著不管、任由步驟 4 找不到腳本而失敗。LS-65 把
# 步驟 3／3b／4／5／6／7 前移到步驟 2 之前後，這個「放著不管」會變成「步驟 2（本檔案真正要驗的模擬器
# shutdown 行為）根本沒機會執行」——所以 setup 一開始就把 error-codes-check.sh stub 成 `exit 0`（⑦
# 另外換成會 sleep 的假身測「鎖仍在時跳過 shutdown」，跑完會還原回這裡的預設假身；hf_root／hf2_root 兩個
# 獨立合成 repo 同理各自補上）。下面只斷言「xcrun simctl shutdown 有沒有被叫到、UDID 對不對」，不糾結
# push-gate.sh 整體的最終 exit code（②除外——那組刻意驗 xcodebuild test 失敗本身會讓整支腳本非 0；⑨
# 另外驗 shutdown 本身失敗不影響整體 exit code）。
# INT／TERM 訊號傳遞的時機在 bash 裡對「還在等前景指令」的情況沒有跨平台一致保證（同
# scripts/ops/simulator-lock.sh 檔頭理由——它也因此另外顯式接 INT／TERM 成 exit，不只靠裸 EXIT
# trap），所以這裡不模擬真的送訊號中斷，改用靜態接線斷言（同 detect-simulator.test.sh 的 ⑨）釘住
# 「trap 設定的順序在 xcodebuild test 真正執行之前」這件事——這才是訊號中斷也關得掉的機制本身。
#
# LS-267（LS-96 池項 `aa692c5e`）間歇紅的查因紀錄：LS-264 R1 在「無 jq 的 PATH 鏡像」那一輪見過本檔紅
# 一次、同 tip 連兩次重跑皆綠，當次輸出沒留下。本票在同一台機器對同一份 tip 各跑 3 輪（有 jq／無 jq，
# 共 6 輪）全綠、103/103，兩組輸出逐行 diff 只差三處與判定無關的可變值（㉚／㉛ 的耗時秒數 2s↔3s、㊱ 的
# 晚生孫行程 pid），**未能重現、根因未定位**。下次再遇到請把當次完整輸出貼回 LS-96 該則累積樣本；
# 已知的環境相依面（下次查因的起點，本輪都在上限內：括號為本輪六輪實測值 vs 上限）：
#   - 看門狗耗時上限斷言 ㉘／㉙（4s／25s）、㉚／㉛（2–3s／15s）、㊱（6–7s／25s）——讀真實掛鐘，
#     機器被其他 worktree 的 xcodebuild 壓住時可能逼近上限。
#   - ⑧ 兩個 worktree 併發退回共用 UDID：真的跑 `simulator-lock.sh` 與真實排程時序。
#   - ㊲ 別人持有中的鎖：`ps`／`kill -0` 對真實 pid 的存活判定（假身只截 stale-xcodebuild-check 的
#     呼叫形狀，其餘 passthrough 給系統 `ps`／`pgrep`）。
#   - ㊱ 晚生孫行程收集：依賴 fork 時機。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
gate_src="${root}/scripts/gates/push-gate.sh"
fail=0
# LS-301：新寫的自測片段（㊶）改用共用庫的 has()，不自定比對邏輯。
source "${root}/scripts/gates/lib/selftest-helpers.sh"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
# LS-306：①～㊵ 這些既有案例本來就預期「每次呼叫都真的跑到 xcodebuild」（同一份 $R 的 tree 在很多
# 案例之間沒有變；若不關掉快取，第一次呼叫寫入的標記會讓後面所有呼叫都誤判成「同 tree 已通過」而
# 整段跳過，各種 STUB_TEST_RC／看門狗假身都測不到）。整份測試檔預設關閉快取讀取（export 讓
# run_gate／run_gate_keep_lock／⑦ 那類直接呼叫 push-gate.sh 的案例全部繼承到）；只有 ㊶ 自己驗
# 快取行為時在呼叫端明寫 LS_PUSH_GATE_NO_CACHE=0 覆寫（env 對同名變數後者覆寫前者，該次呼叫適用）。
export LS_PUSH_GATE_NO_CACHE=1

# ---- 三顆固定但帶 $$ 的 UDID（I2：避免與另一份併行跑的自測撞名；這三顆本身不是鎖目錄路徑，鎖目錄另外
#      由 SIMULATOR_LOCK_DIR 指到 $work 底下，這裡帶 $$ 純粹是同一原則的延伸、也讓輸出訊息在併行跑時
#      各自可辨識）----
ded_udid="DEDICATED-UDID-$$"
shared_udid_test="SHARED-UDID-$$"
demo_udid_test="DEMO-UDID-$$"

R="$work/repo"
mkdir -p "$R/scripts/gates" "$R/scripts/ops"
g() { git -C "$R" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
g init -q -b main
echo a > "$R/f.txt"; g add -A; g commit -qm 'chore: LS-0 seed'

# ---- 複製 push-gate.sh 會實際呼叫到的腳本；push-gate.sh 內部一律用
#      "$(git rev-parse --show-toplevel)/…" 定路徑，合成 repo 裡就得有這幾份。detect-simulator.sh
#      不複製真的——用下面的可控假身取代（見檔頭說明） ----
cp "$gate_src" "$R/scripts/gates/push-gate.sh"
cp "${root}/scripts/gates/push-ref-check.sh" "$R/scripts/gates/push-ref-check.sh"
cp "${root}/scripts/gates/stale-xcodebuild-check.sh" "$R/scripts/gates/stale-xcodebuild-check.sh"
cp "${root}/scripts/ops/simulator-lock.sh" "$R/scripts/ops/simulator-lock.sh"
cp "$R/scripts/ops/simulator-lock.sh" "$work/simulator-lock.sh.real"
# 觸發 push-gate.sh「Xcode 專案存在」那個分支；ls -d 只認目錄存在，內容不重要
mkdir -p "$R/Fake.xcodeproj"
# R1 I3：新版 1b 對 .xcode-version 缺檔 fail-closed（F5），所以這裡從一開始就要有這個檔——
# 舊版在 ⑪ 才用「還原」的名義第一次建立它，但 $R 從頭到尾沒有這個檔，那句「還原」其實是建立
# （R1 I3 finding）；搬到 setup 這裡建立，後面案例要測不一致/缺檔時才是真的「暫時改掉、跑完還原」。
# 內容與下面 xcodebuild 假身的 STUB_XCODE_VERSION 預設值一致（99.9），讓①～⑨這些不關心 1b 的
# 案例維持「版本一致，略過對齊」路徑，不需要為了 1b 額外調整。
printf '99.9\n' > "$R/.xcode-version"
# LS-205：`.ios-runtime` 是同款 fail-closed 單一來源（比照上面 `.xcode-version` 的 I3 理由）——
# 從一開始就要有這個檔，不然完全跟本檔案模擬器 shutdown 行為無關的案例也會在這裡就先擋下。
printf '26.0\n' > "$R/.ios-runtime"

# ---- detect-simulator.sh 假身：直接回傳 FAKE_DEST_UDID 指定的 UDID（預設本 worktree 專屬機），
#      隔離測試 push-gate.sh 自己的 dedicated／shared／demo 判斷與 shutdown 邏輯 ----
cat > "$R/scripts/gates/detect-simulator.sh" <<EOF
#!/bin/bash
printf 'platform=iOS Simulator,id=%s\n' "\${FAKE_DEST_UDID:-$ded_udid}"
EOF
chmod +x "$R/scripts/gates/detect-simulator.sh"

# ---- stub xcrun／xcodebuild：不碰本機真正的模擬器／Xcode。xcrun 的裝置清單從 $STUB_DB（tab 分隔
#      name\tudid）讀，讓 push-gate.sh 對「這顆 UDID 是誰」的查詢能查到三種身分（專屬／共用／demo）----
mkdir -p "$work/bin"
cat > "$work/bin/xcrun" <<'STUB'
#!/bin/bash
db="${STUB_DB:?}"
if [ "$1" = simctl ] && [ "$2" = list ] && [ "$3" = devices ] && [ "$4" = available ]; then
  echo "== Devices =="
  echo "-- iOS 26.0 --"
  while IFS=$'\t' read -r n u || [ -n "$n" ]; do
    [ -n "$n" ] || continue
    echo "    ${n} (${u}) (Shutdown)"
  done < "$db"
  exit 0
fi
if [ "$1" = simctl ] && [ "$2" = shutdown ]; then
  printf 'shutdown %s\n' "$3" >> "${SHUTDOWN_LOG:?SHUTDOWN_LOG 未設定}"
  exit "${STUB_SHUTDOWN_RC:-0}"
fi
exit 1
STUB
chmod +x "$work/bin/xcrun"
cat > "$work/bin/xcodebuild" <<'STUB'
#!/bin/bash
# R1：$DEVELOPER_DIR_LOG 設定時，每次呼叫都記一行「第一個參數\tDEVELOPER_DIR 當下的值」，供
# ⑬ 斷言 push-gate.sh 的 1b 真的把 DEVELOPER_DIR 接到後面每一次 xcodebuild 呼叫（resolve／test）。
if [ -n "${DEVELOPER_DIR_LOG:-}" ]; then
  printf '%s\t%s\n' "${1:-<none>}" "${DEVELOPER_DIR:-<unset>}" >> "$DEVELOPER_DIR_LOG"
fi
# 1b 步先呼叫 `xcodebuild -version`（固定第一個參數）判斷主次版與 .xcode-version 是否一致。
if [ "$1" = -version ]; then
  printf 'Xcode %s\nBuild version %s\n' "${STUB_XCODE_VERSION:-99.9}" "${STUB_XCODE_BUILD:-ZZ000Z}"
  exit 0
fi
for a in "$@"; do
  case "$a" in
    -resolvePackageDependencies) exit 0 ;;
    test)
      # LS-209：TEST_LOG 設定時記一整行參數，供 ㊴ 斷言「iPad 測試那次呼叫」的 -destination／-only-testing
      # 是否正確（本 repo 一次 push 會有兩次 test 呼叫：主 unit tests＋觸發時的 iPad 回歸，用這行區分兩者）。
      if [ -n "${TEST_LOG:-}" ]; then printf '%s\n' "$*" >> "$TEST_LOG"; fi
      # LS-199：STUB_TEST_SCRIPT 設定時改跑該腳本（看門狗自測：掛住／印 crash 樣式／寫假 session log），其 exit code 即測試結果
      if [ -n "${STUB_TEST_SCRIPT:-}" ]; then bash "$STUB_TEST_SCRIPT"; exit $?; fi
      exit "${STUB_TEST_RC:-0}" ;;
    build) printf '%s\n' "$*" >> "${BUILD_LOG:-/dev/null}"; exit "${STUB_BUILD_RC:-0}" ;;
  esac
done
exit 0
STUB
chmod +x "$work/bin/xcodebuild"
# LS-236：stub `pgrep`／`ps`，供 scripts/gates/stale-xcodebuild-check.sh（合成 repo 內的真檔）跑。空
# `$STUB_STALE_PS_DB`＝「無殘留」，讓既有案例（①～㊴）不受影響；㊵ 系列案例寫入該檔模擬殘留。
# `pgrep` 只在第一個參數是 `-f` 時走假身（stale-xcodebuild-check.sh 的呼叫形狀）——`-P <pid>` 這類呼叫
# 原樣轉給真正的系統 `pgrep`（用先於 PATH 覆寫前解出的絕對路徑），不動 LS-199 看門狗（wd_kill_tree／
# wd_descendants）既有的行程樹管理，那些呼叫在既有案例 ㉙～㊳ 全程都要跑得動。**R2（merge-review R1
# F1 重放時抓到）**：`-f` 形狀的比對從 `$STUB_STALE_PS_DB` 的 `cmd` 欄位derive（同一次 push-gate 呼叫
# 會對 sim_udid／ipad_udid 各查一次，若假身不管 pattern 內容一律回同一份固定清單，兩次查詢會撈到同一批
# pid、測不出「這把呼叫是不是真的因為那顆 UDID 才觸發」）：從呼叫端傳入的 pattern（`xcodebuild .*<UDID>`）
# 剝掉固定前綴取出 `<UDID>`，只回傳 `cmd` 欄位真的含這個 UDID 字面的那些 pid，貼近真 `pgrep -f` 的比對
# 語意。
REAL_PGREP="$(command -v pgrep)"
export STUB_STALE_PS_DB="$work/stale-ps.db"
: > "$STUB_STALE_PS_DB"
cat > "$work/bin/pgrep" <<STUB
#!/bin/bash
if [ "\$1" = "-f" ]; then
  needle="\${2#"xcodebuild .*"}"
  db="\${STUB_STALE_PS_DB:?}"
  if [ -f "\$db" ] && [ -n "\$needle" ]; then
    while IFS=\$'\t' read -r pid etime cmd || [ -n "\$pid" ]; do
      [ -n "\$pid" ] || continue
      case "\$cmd" in *"\$needle"*) printf '%s\n' "\$pid" ;; esac
    done < "\$db"
  fi
  exit 0
fi
exec "$REAL_PGREP" "\$@"
STUB
chmod +x "$work/bin/pgrep"
# `ps` 只在完整命中 stale-xcodebuild-check.sh 的呼叫形狀（`-o pid=,etime=,command= -p <pid>`）時走假身；
# 其餘一律 passthrough 給真正的系統 `ps`——**simulator-lock.sh 自己的 `alive()` 也會呼叫 `ps -p "$1" -o
# pid=` 判斷鎖持有者死活**，若不區分形狀、照樣全部截走，會把既有 ㊲ 案例（驗證「別人持有中的鎖不能被
# 誤判死鎖回收」）的持有者判定打成「假身資料庫裡沒有這個 pid＝死」，讓合法持有中的鎖被誤收（LS-236 自測
# 實際重現：foreign_pid37 在測試腳本自己這層 `kill -0` 判定明明存活，push-gate.sh／simulator-lock.sh 那層
# 用假身 `ps` 判定卻說「已不存在」）。
REAL_PS="$(command -v ps)"
cat > "$work/bin/ps" <<STUB
#!/bin/bash
if [ "\$1" = "-o" ] && [ "\$2" = "pid=,etime=,command=" ] && [ "\$3" = "-p" ]; then
  target=\$4
  db="\${STUB_STALE_PS_DB:?}"
  [ -f "\$db" ] || exit 1
  while IFS=\$'\t' read -r pid etime cmd || [ -n "\$pid" ]; do
    [ -n "\$pid" ] || continue
    if [ "\$pid" = "\$target" ]; then
      printf '%5s %s %s\n' "\$pid" "\$etime" "\$cmd"
      exit 0
    fi
  done < "\$db"
  exit 1
fi
exec "$REAL_PS" "\$@"
STUB
chmod +x "$work/bin/ps"
# ⑯～⑳（LS-76）：真的加了 .swift 檔到 $R 之後 step 1 的 `git ls-files '*.swift'` 不再是空的，會走到
# 「有 Swift 檔」分支——stub 掉 swiftlint（PATH 前置，蓋過本機真的 swiftlint），不依賴 rules job（ubuntu）
# 是否裝了 swiftlint，也不對這個合成的假 repo 真的跑 lint。
cat > "$work/bin/swiftlint" <<'STUB'
#!/bin/bash
exit "${STUB_SWIFTLINT_RC:-0}"
STUB
chmod +x "$work/bin/swiftlint"

# LS-65：步驟 4（error-codes-check.sh）前移到步驟 2 之前無條件執行，合成 repo 沒有這支腳本——理由見
# 檔頭「合成 repo 沒有 docs/API.md…」那段——這裡先給一個永遠成功的假身，①起的案例才走得到步驟 2。
cat > "$R/scripts/gates/error-codes-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$R/scripts/gates/error-codes-check.sh"

# LS-209：list-ipad-tests.sh 假身——合成 repo 沒有真的 LittleSproutUITests 原始碼可掃。預設「找不到任何
# 案例」（exit 1、無輸出，同真腳本清單為空時的行為），讓①～㊳這些不關心 iPad 觸發區塊的既有案例維持
# push-gate.sh 新增的那段完全不生效（`ipad_list` 為空，整段跳過）；㊴ 自己再換成會印出清單的假身。
cat > "$R/scripts/gates/list-ipad-tests.sh" <<'STUB'
#!/bin/bash
exit 1
STUB
chmod +x "$R/scripts/gates/list-ipad-tests.sh"

db="$work/devices.db"
printf '%s\t%s\n%s\t%s\n%s\t%s\n' \
  "main-iPhone17Pro" "$ded_udid" \
  "iPhone 17 Pro" "$shared_udid_test" \
  "demo-iPhone17Pro" "$demo_udid_test" > "$db"
export STUB_DB="$db"

SHUTDOWN_LOG="$work/shutdown.log"; export SHUTDOWN_LOG
: > "$SHUTDOWN_LOG"

# LS-95（merge-review R1 m4）：tap-target-check.sh 假身寫入這個 log，證明 push-gate.sh 新增的
# Features/／DesignSystem/ 觸發區塊「有沒有呼叫它」（見上方 tap-target-check.sh stub）。
TAP_TARGET_LOG="$work/tap-target.log"; export TAP_TARGET_LOG
: > "$TAP_TARGET_LOG"

# I2：鎖目錄固定指到 $work 底下（mktemp -d 出來的路徑），不再用 /tmp/simulator-lock-<固定字面值>。
export SIMULATOR_LOCK_DIR="$work/simulator-lock-sim"

# run_gate <env 指定…>：在合成 repo 內跑 push-gate.sh；stdin 接 /dev/null（非 tty）讓開頭的
# push-ref-check.sh 照跑——空 stdin＝seen=0＝exit 0（既有行為，維持完整 gate）。FAKE_DEST_UDID
# 預設本 worktree 專屬機（$ded_udid），呼叫端可在 "$@" 覆寫成共用機／demo 機的 UDID。
run_gate() {
  rm -rf "$SIMULATOR_LOCK_DIR"
  # R1：XCODE_APPS_DIR 預設指到一個不存在的目錄，讓 1b 的 pin 目錄查找在每個案例裡都是「找不到」
  # 起跳、且不受這台跑測試的機器實際裝了什麼 Xcode 影響（否則本機若剛好有 /Applications/Xcode_99.9.app
  # 這種巧合，測試結果會跟著本機環境漂移）；⑬ 用 "$@" 覆寫成真的有 Xcode_<pin>.app 的 stub 目錄。
  # LS-199：GITHUB_ACTIONS 清空——CI rules job 跑本檔時它是 true，push-gate.sh 會跳過看門狗直接前景執行，
  # ㉘～㉛ 的掛住假身就會真的掛到永遠；本機開發機才是看門狗的生產路徑，自測一律走它（㉞ 另外驗 true 時不啟用）。
  # LS-306：LS_PUSH_GATE_NO_CACHE 預設 1（見檔案開頭 export），這裡不必重複帶——"$@" 需要時可覆寫成 0。
  ( cd "$R" && env FAKE_DEST_UDID="$ded_udid" PATH="$work/bin:$PATH" \
      XCODE_APPS_DIR="$work/no-such-apps" GITHUB_ACTIONS= "$@" \
      bash scripts/gates/push-gate.sh </dev/null 2>&1 )
}

# run_gate_keep_lock：同 run_gate，但不清空 SIMULATOR_LOCK_DIR（㊲ 專用——驗證「別人持有、非本次看門狗
# 殺掉的子孫」那把鎖不會被誤收，呼叫前得先自己把鎖布置好，run_gate 開頭的 rm -rf 會把它清掉）。
run_gate_keep_lock() {
  ( cd "$R" && env FAKE_DEST_UDID="$ded_udid" PATH="$work/bin:$PATH" \
      XCODE_APPS_DIR="$work/no-such-apps" GITHUB_ACTIONS= "$@" \
      bash scripts/gates/push-gate.sh </dev/null 2>&1 )
}

# ---- ① 本 worktree 專屬機、測試成功（STUB_TEST_RC=0）→ 仍要關模擬器 ----
: > "$SHUTDOWN_LOG"
out1=$(run_gate STUB_TEST_RC=0)
if grep -qF "shutdown ${ded_udid}" "$SHUTDOWN_LOG"; then
  echo "✓ ① 專屬機、xcodebuild test 成功 → xcrun simctl shutdown 有被呼叫"
else
  echo "✗ ① 專屬機、xcodebuild test 成功但沒有關模擬器" >&2
  printf '%s\n' "$out1" | sed 's/^/    /' >&2
  fail=1
fi
# LS-205：unit tests 前印出「simulator: <name> <udid> iOS <實際版>（pinned <釘住版>）」可見化那一行
# （合成 repo 的 stub xcrun 只有單一 OS 分節 26.0，`.ios-runtime` 也設 26.0，兩者相符）。
if printf '%s' "$out1" | grep -qE "simulator: main-iPhone17Pro ${ded_udid} iOS 26\.0（pinned 26\.0）"; then
  echo "✓ ① 印出「simulator: <name> <udid> iOS <ver>（pinned <ver>）」（LS-205）"
else
  echo "✗ ① 沒有印出模擬器 runtime 可見化那一行（LS-205）" >&2
  printf '%s\n' "$out1" | sed 's/^/    /' >&2
  fail=1
fi

# ---- ② 本 worktree 專屬機、測試失敗（STUB_TEST_RC=1）→ 仍要關模擬器（成功失敗皆關）----
: > "$SHUTDOWN_LOG"
out2=$(run_gate STUB_TEST_RC=1); rc2=$?
if [ "$rc2" -ne 0 ]; then
  echo "✓ ② xcodebuild test 失敗 → push-gate.sh 整體也非 0（set -e 立即跳出）"
else
  echo "✗ ② xcodebuild test 失敗時 push-gate.sh 應非 0（實得 0）" >&2
  fail=1
fi
if grep -qF "shutdown ${ded_udid}" "$SHUTDOWN_LOG"; then
  echo "✓ ② 專屬機、xcodebuild test 失敗 → 仍有關模擬器（trap 在失敗時一樣觸發）"
else
  echo "✗ ② 專屬機、xcodebuild test 失敗但沒有關模擬器" >&2
  printf '%s\n' "$out2" | sed 's/^/    /' >&2
  fail=1
fi

# ---- ③ 本 worktree 專屬機、KEEP_SIMULATOR=1 → 不關模擬器 ----
: > "$SHUTDOWN_LOG"
out3=$(run_gate STUB_TEST_RC=0 KEEP_SIMULATOR=1)
if [ ! -s "$SHUTDOWN_LOG" ]; then
  echo "✓ ③ KEEP_SIMULATOR=1 → 沒有呼叫 shutdown（保留模擬器）"
else
  echo "✗ ③ KEEP_SIMULATOR=1 卻仍呼叫了 shutdown" >&2
  printf '%s\n' "$out3" | sed 's/^/    /' >&2
  fail=1
fi

# ---- ④ 接線順序：sim_udid 算出來 → KEEP_SIMULATOR 判斷 → 專屬機判斷函式定義（內含真正的
#        shutdown 呼叫）→ EXIT／INT／TERM 三個 trap 都設好，全部在 simulator-lock.sh 包住的
#        xcodebuild test 真正執行「之前」（不是只在旁邊的註解提到；跳過註解行，同
#        detect-simulator.test.sh ⑨ 的模式）。simulator-lock.sh／xcodebuild test 兩個 pattern 只取
#        「第一次」出現（LS-106 1b 在後面又加了一次 simulator-lock.sh 包 xcodebuild build 當替代
#        檢查——若不加 !saw_lock／!saw_test guard，取到的會是那第二次呼叫的行號，把本來就成立的
#        順序誤判成不成立）----
wired=$(awk '
  /^[ \t]*#/ { next }
  /sim_udid=/ && !saw_udid { saw_udid = NR }
  /KEEP_SIMULATOR/ && !saw_keep { saw_keep = NR }
  /shutdown_dedicated_simulator\(\)/ && !saw_func { saw_func = NR }
  /xcrun simctl shutdown "\$sim_udid"/ && !saw_call { saw_call = NR }
  /trap shutdown_dedicated_simulator EXIT/ { saw_exit = NR }
  /trap .*exit 130.*INT/ { saw_int = NR }
  /trap .*exit 143.*TERM/ { saw_term = NR }
  /simulator-lock\.sh/ && !saw_lock { saw_lock = NR }
  /xcodebuild test/ && !saw_test { saw_test = NR }
  END {
    if (saw_udid && saw_keep && saw_func && saw_call && saw_exit && saw_int && saw_term && saw_lock && saw_test \
        && saw_udid < saw_keep && saw_keep < saw_func && saw_func < saw_call && saw_call < saw_exit \
        && saw_exit < saw_lock && saw_lock < saw_test) print "yes"
  }
' "$gate_src")
if [ "$wired" = yes ]; then
  echo "✓ ④ EXIT／INT／TERM 三個 trap（含專屬機判斷函式）都設在 sim_udid／KEEP_SIMULATOR 判斷之後、真正執行 xcodebuild test（simulator-lock.sh 包住那行）之前"
else
  echo "✗ ④ trap 接線順序不對，或缺了 EXIT／INT／TERM 其中之一（中斷可能來不及關模擬器）" >&2
  fail=1
fi

# ---- ⑤ 共用機（名稱「iPhone 17 Pro」不符合專屬式 `^(LS-[0-9]+|main)-`）→ 不呼叫 shutdown
#        （PR #164 R1 F1：R1 之前不分青紅皂白關掉共用機，會在多 worktree 併發退回共用機時
#        把別人正在用的機器關掉，⑧ 另有完整時序重現）----
: > "$SHUTDOWN_LOG"
out5=$(run_gate STUB_TEST_RC=0 FAKE_DEST_UDID="$shared_udid_test")
if [ ! -s "$SHUTDOWN_LOG" ]; then
  echo "✓ ⑤ 共用機（非專屬式名稱）→ 不呼叫 shutdown"
else
  echo "✗ ⑤ 共用機卻仍呼叫了 shutdown" >&2
  printf '%s\n' "$out5" | sed 's/^/    /' >&2
  fail=1
fi
if printf '%s' "$out5" | grep -qF '非本 worktree 專屬機，跳過 shutdown'; then
  echo "✓ ⑤ 印出「非本 worktree 專屬機，跳過 shutdown」訊息"
else
  echo "✗ ⑤ 未印出跳過訊息" >&2
  fail=1
fi

# ---- ⑥ demo-* 常駐機 → 不呼叫 shutdown（PR #164 R1 F2：demo 環境的持久機在 push-gate.sh／
#        patrol.sh／§6 都刻意豁免；這裡直接控制 sim_udid 指到 demo 機，隔離驗 push-gate.sh 自己
#        這一層防線，不糾纏 detect-simulator.sh 是否會選到它——那部分由 detect-simulator.test.sh ⑩ 專測）----
: > "$SHUTDOWN_LOG"
out6=$(run_gate STUB_TEST_RC=0 FAKE_DEST_UDID="$demo_udid_test")
if [ ! -s "$SHUTDOWN_LOG" ]; then
  echo "✓ ⑥ demo-* 常駐機 → 不呼叫 shutdown"
else
  echo "✗ ⑥ demo-* 常駐機卻仍呼叫了 shutdown" >&2
  printf '%s\n' "$out6" | sed 's/^/    /' >&2
  fail=1
fi

# ---- ⑦ 本 worktree 專屬機，但 shutdown 那一刻鎖目錄仍在（第二道防線；PR #164 R1 F1「另加第二道」）：
#        error-codes-check.sh 換成會 sleep 的假身，貼出一段時間窗（LS-65 之後這段 sleep 跑在
#        「執行 xcodebuild test」之前，不是之後——本案例要驗的只是「trap 觸發那一刻鎖是否仍在」，
#        跟 sleep 排在前後無關）：給背景程序 1 秒頭香確保先跑，接著它合法搶到同一把鎖（模擬「另一個
#        worktree 正在用這台專屬機」），握著遠比 error-codes-check 的 sleep 長的時間；push-gate.sh
#        自己那段 xcodebuild test 用的是下面的假鎖（近乎瞬間跑完），trap 因此幾乎緊接在 sleep 結束後
#        觸發，此時背景程序仍握著鎖 → 應跳過 shutdown、印出訊息，且不能在 trap 內重新取鎖（否則會卡到
#        simulator-lock.sh 的 timeout，同該腳本檔頭理由）。simulator-lock.sh 換成不真的加鎖的假身，
#        避免我們自己手動製造的時序被 push-gate.sh 內部「執行 xcodebuild test」那段鎖擋住（那段鎖不是
#        本案例要驗的對象——⑧ 才是驗真鎖排隊的時序）----
: > "$SHUTDOWN_LOG"
lock7="$work/simulator-lock-7"
rm -rf "$lock7"
printf '#!/bin/bash\nsleep 4\nexit 0\n' > "$R/scripts/gates/error-codes-check.sh"
chmod +x "$R/scripts/gates/error-codes-check.sh"
cat > "$R/scripts/ops/simulator-lock.sh" <<'STUB'
#!/bin/bash
# ⑦ 專用假身：略過真的 mkdir 鎖，直接執行命令——這個案例要測的是「鎖目錄仍在時 push-gate 的第二道
# 防線」，不是 simulator-lock.sh 本身的排隊行為（那由 ⑧／detect-simulator.test.sh ⑤ 專測）。
while [ $# -gt 0 ]; do
  case "$1" in --) shift; break ;; *) shift ;; esac
done
"$@"
STUB
chmod +x "$R/scripts/ops/simulator-lock.sh"
out7_file="$work/out7.log"
( cd "$R" && env FAKE_DEST_UDID="$ded_udid" STUB_TEST_RC=0 SIMULATOR_LOCK_DIR="$lock7" \
    PATH="$work/bin:$PATH" bash scripts/gates/push-gate.sh </dev/null >"$out7_file" 2>&1 ) &
a7_pid=$!
sleep 1
bash "$work/simulator-lock.sh.real" --dir "$lock7" -- sleep 6 >/dev/null 2>&1 &
holder7_pid=$!
wait "$a7_pid"
cp "$work/simulator-lock.sh.real" "$R/scripts/ops/simulator-lock.sh"   # 還原給後面案例用（目前 ⑦ 是最後一個用 $R 的案例，保守起見仍還原）
# LS-65：⑦專用的 sleep 4 假身還原回 setup 節的預設「成功」假身——不還原的話，後面重複用 $R 的
# 案例（⑨、⑫～㉖）每個 run_gate 都會平白多等 4 秒（步驟 4 現在跑在步驟 2 之前）。
cat > "$R/scripts/gates/error-codes-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$R/scripts/gates/error-codes-check.sh"
if [ ! -s "$SHUTDOWN_LOG" ]; then
  echo "✓ ⑦ shutdown 當下鎖目錄仍在（另一個持有者）→ 跳過，不呼叫 shutdown"
else
  echo "✗ ⑦ 鎖目錄仍在卻仍呼叫了 shutdown" >&2
  printf '%s\n' "$(cat "$out7_file")" | sed 's/^/    /' >&2
  fail=1
fi
if grep -qF '仍在，跳過 shutdown' "$out7_file"; then
  echo "✓ ⑦ 印出跳過訊息（鎖仍在）"
else
  echo "✗ ⑦ 未印出跳過訊息" >&2
  printf '%s\n' "$(cat "$out7_file")" | sed 's/^/    /' >&2
  fail=1
fi
kill "$holder7_pid" 2>/dev/null; wait "$holder7_pid" 2>/dev/null
rm -rf "$lock7"

# ---- ⑧ Race 重現（PR #164 R1 F1；貼近 reviewer 重現腳本 LS-100-review-race.sh 的時間軸）：兩個
#        worktree（各自獨立的合成 repo）同時退回共用機（用真正的 detect-simulator.sh、CI=true 走
#        最簡路徑，兩邊拿到同一顆 UDID、名稱「iPhone 17 Pro」不符合專屬式）；A（TEST_SECONDS 短）先
#        完成 xcodebuild test、B（TEST_SECONDS 長）還在跑時，A 若照舊呼叫 shutdown 就會把 B 正在
#        用的機器關掉（R1 F1 描述的失敗時序：A TEST_END → B TEST_START → A SHUTDOWN ← B 測試中途）。
#        新版行為是「共用機根本不設 shutdown trap」，驗證整段跑完，共用 UDID 從頭到尾沒有被
#        shutdown 過一次——不只是「沒有關在 B 測試中途」，而是「壓根不會關」----
race_root="$work/race"
mk_race_repo() {
  local d=$1
  mkdir -p "$d/scripts/gates" "$d/scripts/ops"
  git -C "$d" init -q -b main
  echo a > "$d/f.txt"
  git -C "$d" -c user.name=t -c user.email=t@t add -A
  git -C "$d" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -qm 'chore: LS-0 seed'
  cp "$gate_src" "$d/scripts/gates/push-gate.sh"
  cp "${root}/scripts/gates/push-ref-check.sh" "$d/scripts/gates/push-ref-check.sh"
  cp "${root}/scripts/gates/detect-simulator.sh" "$d/scripts/gates/detect-simulator.sh"
  cp "${root}/scripts/gates/stale-xcodebuild-check.sh" "$d/scripts/gates/stale-xcodebuild-check.sh"
  cp "${root}/scripts/ops/simulator-lock.sh" "$d/scripts/ops/simulator-lock.sh"
  # 模擬 push-gate 第 3～7 步耗時（真環境要好幾秒；LS-65 之後這幾步跑在「執行 xcodebuild test」之前，
  # 不是之後——sleep 一樣代表這段耗時，只是現在發生在兩個 worktree 各自搶鎖之前，不影響下面 ⑧ 要驗的
  # 東西：真鎖有沒有讓兩邊的 xcodebuild test 各自序列排隊、共用機全程不設 shutdown trap）
  printf '#!/bin/bash\nsleep 3\nexit 0\n' > "$d/scripts/gates/error-codes-check.sh"
  chmod +x "$d/scripts/gates/error-codes-check.sh"
  mkdir -p "$d/Fake.xcodeproj"
  # LS-106：1b 步要求 .xcode-version 存在；版本與 racebin 的 stub xcodebuild -version 預設值相同，
  # 讓這組時序重現案例的 1b 判定一致、直接略過，不干擾本案例要驗的東西（見下方 racebin/xcodebuild）。
  printf '99.9\n' > "$d/.xcode-version"
  printf '26.0\n' > "$d/.ios-runtime"   # LS-205：同款單一來源，fail-closed
}
mk_race_repo "$race_root/A"
mk_race_repo "$race_root/B"
mkdir -p "$work/racebin"
race_log="$work/race.log"; : > "$race_log"
cat > "$work/racebin/xcrun" <<'STUB'
#!/bin/bash
if [ "$1" = simctl ] && [ "$2" = list ] && [ "$3" = devices ] && [ "$4" = available ]; then
  echo "== Devices =="; echo "-- iOS 26.0 --"; echo "    iPhone 17 Pro (RACE-SHARED-UDID) (Shutdown)"; exit 0
fi
if [ "$1" = simctl ] && [ "$2" = shutdown ]; then
  printf '%s\t%s\tSHUTDOWN %s\n' "$(date +%s.%N)" "${WHO:-?}" "$3" >> "$RACE_LOG"; exit 0
fi
exit 1
STUB
chmod +x "$work/racebin/xcrun"
cat > "$work/racebin/xcodebuild" <<'STUB'
#!/bin/bash
if [ "$1" = -version ]; then
  printf 'Xcode 99.9\nBuild version ZZ000Z\n'
  exit 0
fi
for a in "$@"; do case "$a" in
  -resolvePackageDependencies) exit 0 ;;
  test) printf '%s\t%s\tTEST_START\n' "$(date +%s.%N)" "${WHO:-?}" >> "$RACE_LOG"
        sleep "${RACE_TEST_SECONDS:-2}"
        printf '%s\t%s\tTEST_END\n' "$(date +%s.%N)" "${WHO:-?}" >> "$RACE_LOG"; exit 0 ;;
esac; done
exit 0
STUB
chmod +x "$work/racebin/xcodebuild"
race_lock="$work/race-simulator-lock"
run_race() {   # $1=A/B目錄 basename、$2=RACE_TEST_SECONDS
  ( cd "$race_root/$1" && env WHO="$1" CI=true RACE_TEST_SECONDS="$2" RACE_LOG="$race_log" \
      SIMULATOR_LOCK_POLL=0.2 SIMULATOR_LOCK_DIR="$race_lock" PATH="$work/racebin:$PATH" \
      bash scripts/gates/push-gate.sh </dev/null >/dev/null 2>&1 )
}
rm -rf "$race_lock"
run_race A 1 & race_pid_a=$!
sleep 0.3
run_race B 4 & race_pid_b=$!
wait "$race_pid_a" "$race_pid_b"
if grep -qF 'SHUTDOWN' "$race_log"; then
  echo "✗ ⑧ Race 重現：共用機（非專屬式名稱）不該被 shutdown，但記錄到 shutdown" >&2
  sort "$race_log" | sed 's/^/    /' >&2
  fail=1
else
  echo "✓ ⑧ Race 重現：兩個 worktree 同時退回共用機，全程沒有任何一方呼叫 shutdown（F1 修復——共用機根本不設 trap）"
fi
if grep -qF 'TEST_START' "$race_log" && grep -qF 'TEST_END' "$race_log"; then
  echo "✓ ⑧ 兩邊的 xcodebuild test 確實都有跑（不是被跳過整段）"
else
  echo "✗ ⑧ 沒看到完整的 TEST_START／TEST_END——時序沒有真的重現" >&2
  sort "$race_log" | sed 's/^/    /' >&2
  fail=1
fi
rm -rf "$race_lock"

# ---- ⑨ 本 worktree 專屬機、xcrun simctl shutdown 本身失敗（STUB_SHUTDOWN_RC 非 0；LS-106 順手項——
#        STUB_SHUTDOWN_RC 這個旋鈕原本沒有任何案例真的把它設成非 0）：shutdown_dedicated_simulator()
#        用 `|| true` 接住 xcrun 的失敗，不能讓 shutdown 本身失敗拖垮整支 gate 的 exit code ----
: > "$SHUTDOWN_LOG"
out9a=$(run_gate STUB_TEST_RC=0); rc9a=$?
: > "$SHUTDOWN_LOG"
out9b=$(run_gate STUB_TEST_RC=0 STUB_SHUTDOWN_RC=1); rc9b=$?
if grep -qF "shutdown ${ded_udid}" "$SHUTDOWN_LOG"; then
  echo "✓ ⑨ shutdown 失敗（STUB_SHUTDOWN_RC=1）仍有嘗試呼叫 xcrun simctl shutdown"
else
  echo "✗ ⑨ shutdown 失敗時沒有嘗試呼叫 shutdown" >&2
  printf '%s\n' "$out9b" | sed 's/^/    /' >&2
  fail=1
fi
if [ "$rc9a" -eq "$rc9b" ]; then
  echo "✓ ⑨ shutdown 失敗不影響 push-gate.sh 整體 exit code（成功與失敗時相同：${rc9a}）"
else
  echo "✗ ⑨ shutdown 失敗改變了 push-gate.sh 整體 exit code（成功時 ${rc9a}、失敗時 ${rc9b}）" >&2
  printf '%s\n' "$out9b" | sed 's/^/    /' >&2
  fail=1
fi


# ---- ⑩ XcodeGen 漂移（LS-106；PR #165 head 4a3bfa9 同型）：project.yml 生出的 project.pbxproj 與
#        commit 的不同 → push-gate.sh 在到達 xcodebuild 之前就擋，印出與 CI 相同的錯誤訊息。獨立小型
#        synth repo（不共用 $R）——這組案例的重點是 1a 步本身，不需要 $R 既有的模擬器／shutdown 佈線 ----
xg_root="$work/xg"
mkdir -p "$xg_root/scripts/gates"
git -C "$xg_root" init -q -b main
echo a > "$xg_root/f.txt"
git -C "$xg_root" -c user.name=t -c user.email=t@t add -A
git -C "$xg_root" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -qm 'chore: LS-0 seed'
cp "$gate_src" "$xg_root/scripts/gates/push-gate.sh"
cp "${root}/scripts/gates/push-ref-check.sh" "$xg_root/scripts/gates/push-ref-check.sh"
echo 'name: Fake' > "$xg_root/project.yml"
mkdir -p "$xg_root/LittleSprout.xcodeproj/xcshareddata/xcschemes"
printf 'PBX-COMMITTED\n' > "$xg_root/LittleSprout.xcodeproj/project.pbxproj"
# R1 F1：committed 版本也要有 xcscheme，才能驗「pbxproj 相同、xcscheme 不同」這個舊版漏放的案例（⑪）。
printf 'SCHEME-COMMITTED\n' > "$xg_root/LittleSprout.xcodeproj/xcshareddata/xcschemes/LittleSprout.xcscheme"
printf '99.9\n' > "$xg_root/.xcode-version"
printf '26.0\n' > "$xg_root/.ios-runtime"   # LS-205：同款單一來源，fail-closed
mkdir -p "$work/xgbin"
# 假身 xcodegen：不真的解析 project.yml，`generate` 直接把 $STUB_XCODEGEN_OUTPUT／$STUB_XCODEGEN_SCHEME
# 的內容寫成 project.pbxproj／xcscheme——本組案例要驗的是 push-gate.sh 對 generate 結果與 commit 版本的
# diff 判斷，不是 xcodegen 本身的正確性（那由 ubuntu-latest 的 rules job 環境跑不動真正的 xcodegen／Xcode）。
cat > "$work/xgbin/xcodegen" <<'STUB'
#!/bin/bash
if [ "$1" = --version ]; then
  echo "Version: 9.9.9"
  exit 0
fi
if [ "$1" = generate ]; then
  mkdir -p LittleSprout.xcodeproj/xcshareddata/xcschemes
  printf '%s\n' "${STUB_XCODEGEN_OUTPUT:-PBX-COMMITTED}" > LittleSprout.xcodeproj/project.pbxproj
  printf '%s\n' "${STUB_XCODEGEN_SCHEME:-SCHEME-COMMITTED}" > LittleSprout.xcodeproj/xcshareddata/xcschemes/LittleSprout.xcscheme
  exit 0
fi
exit 1
STUB
chmod +x "$work/xgbin/xcodegen"
out10=$( cd "$xg_root" && env PATH="$work/xgbin:$PATH" STUB_XCODEGEN_OUTPUT="PBX-DIFFERENT" \
  bash scripts/gates/push-gate.sh </dev/null 2>&1 ); rc10=$?
if [ "$rc10" -ne 0 ] && printf '%s' "$out10" | grep -qF '不同步——改 project.yml 後須重跑 xcodegen generate'; then
  echo "✓ ⑩ XcodeGen 漂移（project.pbxproj 與 project.yml 生出的不同）→ push-gate.sh 擋下（exit ${rc10}）並印出與 CI 相同的錯誤訊息"
else
  echo "✗ ⑩ XcodeGen 漂移沒有被擋下（exit ${rc10}）" >&2
  printf '%s\n' "$out10" | sed 's/^/    /' >&2
  fail=1
fi

# ---- ⑪ XcodeGen 漂移：project.pbxproj 相同、只有 xcscheme 不同（R1 F1；PR review 實測重現——改
#        project.yml 的 parallelizable 卻沒重跑 xcodegen 同型）→ 舊版 1a 只 diff project.pbxproj，這個
#        情境會本機綠、CI 紅；新版走訪暫存目錄產生側的整個檔案集合逐檔比對，仍要擋下 ----
out11=$( cd "$xg_root" && env PATH="$work/xgbin:$PATH" STUB_XCODEGEN_SCHEME="SCHEME-DIFFERENT" \
  bash scripts/gates/push-gate.sh </dev/null 2>&1 ); rc11=$?
if [ "$rc11" -ne 0 ] && printf '%s' "$out11" | grep -qF 'xcshareddata/xcschemes/LittleSprout.xcscheme'; then
  echo "✓ ⑪ project.pbxproj 相同、僅 xcscheme 不同 → 仍被擋下（exit ${rc11}），差異檔清單含 xcscheme（R1 F1 負向控制：拿掉 F1 修法這組會轉綠）"
else
  echo "✗ ⑪ project.pbxproj 相同但 xcscheme 不同時沒有被擋下（exit ${rc11}）——舊版「只比 project.pbxproj」的洞還在" >&2
  printf '%s\n' "$out11" | sed 's/^/    /' >&2
  fail=1
fi

# ---- ⑫ .xcode-version 不存在（R1 F5）→ push-gate.sh fail-closed 擋下，與 CI 的 xcode-select 步驟
#        缺檔必紅一致；暫時搬走、跑完搬回，不影響後面案例 ----
mv "$R/.xcode-version" "$work/xcode-version.bak"
out12=$(run_gate); rc12=$?
mv "$work/xcode-version.bak" "$R/.xcode-version"
if [ "$rc12" -ne 0 ] && printf '%s' "$out12" | grep -qF '缺 .xcode-version'; then
  echo "✓ ⑫ .xcode-version 不存在 → push-gate.sh 擋下（exit ${rc12}），fail-closed 與 CI 一致"
else
  echo "✗ ⑫ .xcode-version 缺檔時沒有被擋下（exit ${rc12}）" >&2
  printf '%s\n' "$out12" | sed 's/^/    /' >&2
  fail=1
fi

# ---- ⑬ pin 的 Xcode 本機已安裝（R1 F2 (b)；stub XCODE_APPS_DIR 模擬 /Applications/Xcode_<pin>.app
#        存在）→ 整支 gate 剩下的 xcodebuild 呼叫全部改用該 DEVELOPER_DIR，不論本機預設工具鏈版本
#        是否已經一致 ----
devdir_log13="$work/devdir13.log"; : > "$devdir_log13"
pinned_root13="$work/pinned-apps-13"
mkdir -p "$pinned_root13/Xcode_99.9.app/Contents/Developer"
out13=$(run_gate STUB_TEST_RC=0 DEVELOPER_DIR_LOG="$devdir_log13" XCODE_APPS_DIR="$pinned_root13")
if printf '%s' "$out13" | grep -qF '本次 push gate 剩下的 xcodebuild 全部改用此版本執行'; then
  echo "✓ ⑬ pin 的 Xcode 本機已安裝（stub 目錄）→ 印出對齊訊息"
else
  echo "✗ ⑬ pin 目錄存在卻沒有印出對齊訊息" >&2
  printf '%s\n' "$out13" | sed 's/^/    /' >&2
  fail=1
fi
resolve_line13=$(printf '%s\t%s' '-resolvePackageDependencies' "${pinned_root13}/Xcode_99.9.app/Contents/Developer")
test_line13=$(printf '%s\t%s' 'test' "${pinned_root13}/Xcode_99.9.app/Contents/Developer")
if grep -qF "$resolve_line13" "$devdir_log13" && grep -qF "$test_line13" "$devdir_log13"; then
  echo "✓ ⑬ DEVELOPER_DIR 確實接線到 xcodebuild 的 SPM 解析與 test 呼叫（真的對齊，不是只印訊息）"
else
  echo "✗ ⑬ DEVELOPER_DIR 沒有接線到 xcodebuild 呼叫" >&2
  echo "    devdir_log 內容：$(cat "$devdir_log13" 2>/dev/null)" >&2
  fail=1
fi

# ---- ⑭ pin 的 Xcode 本機未安裝、且與本機預設版本不一致（R1 F2 (a)）→ 只印警告＋安裝建議，不再
#        呼叫任何額外 build（R1 F3 隨之自然解：沒有 build-only 步驟需要顧慮鎖） ----
build_log14="$work/build14.log"; : > "$build_log14"
printf '1.0\n' > "$R/.xcode-version"
out14=$(run_gate STUB_TEST_RC=0 BUILD_LOG="$build_log14")
printf '99.9\n' > "$R/.xcode-version"   # 還原（setup 建立的版本）
if printf '%s' "$out14" | grep -qF '本機未安裝 pin 版本' && printf '%s' "$out14" | grep -qF 'xcodes install 1.0'; then
  echo "✓ ⑭ 版本不一致且 pin 目錄不存在 → 印出警告＋安裝建議"
else
  echo "✗ ⑭ 版本不一致時的警告訊息不完整" >&2
  printf '%s\n' "$out14" | sed 's/^/    /' >&2
  fail=1
fi
if [ ! -s "$build_log14" ]; then
  echo "✓ ⑭ 沒有呼叫任何額外 build（替代 build 已移除）"
else
  echo "✗ ⑭ 版本不一致卻仍呼叫了額外 build：$(cat "$build_log14")" >&2
  fail=1
fi

# ---- ⑮ 版本一致（本機／.xcode-version 皆預設值，pin 目錄不存在）→ 印出略過對齊訊息，不需要
#        DEVELOPER_DIR 介入 ----
out15=$(run_gate STUB_TEST_RC=0)
if printf '%s' "$out15" | grep -qF '主次版號一致，略過對齊'; then
  echo "✓ ⑮ 版本一致 → 印出略過對齊訊息"
else
  echo "✗ ⑮ 版本一致時未印出略過對齊訊息" >&2
  printf '%s\n' "$out15" | sed 's/^/    /' >&2
  fail=1
fi


# ---- ⑯～㉑（LS-76）：本分支相對 target 無 Swift／專案檔變更 → 跳過 SwiftLint／unit tests 兩步；有
#        Swift／`.swiftlint.yml`／`Config/*.xcconfig`／`.xcode-version` 變更 → 兩步照跑；target ref 未
#        fetch → 不跳過（安全預設，退回原行為，不是新的失敗模式）。⑳／㉑（R1 F1／F2）：xcconfig 與
#        .xcode-version 是 R1 review 抓到的 allowlist 缺口——xcconfig 是 project.yml configFiles 指向的
#        live build-config（LS-49：格式錯會啟動崩潰），內容不寫進 pbxproj，改前不會命中任何既有 pattern。
#        沿用 $R（已有 Fake.xcodeproj／.xcode-version／stub bin）——①～⑮ 全程跑在
#        $R 的 main 分支，落在新邏輯的排除清單（main/test/development/DETACHED）內，skip_swift_steps
#        恆為 0，這就是為什麼那十五組案例完全不必為了本票修改就能繼續通過（見 push-gate.sh 0b 節的排除
#        清單）；本節案例切到 feature／hotfix 分支，會第一次讓 push-gate.sh 走到第 6／7 步
#        （branch-ticket-check.sh／merge-conflict-check.sh，非保護分支一律要跑）——這兩支各自有專屬
#        自測（branch-ticket-check.test.sh／merge-conflict-check.test.sh），這裡不重覆驗證它們的行為，
#        比照本檔案對 detect-simulator.sh 的既有作法，換成無條件放行的假身，只隔離驗證本票新增的
#        skip_swift_steps 邏輯。先加一個「基準」Swift 檔到 origin/development，讓 git ls-files 探得到
#        Swift 檔（觸發 SwiftLint 步驟的外層判斷），但這個基準檔本身不在任何一個案例分支「相對
#        origin/development 的 diff」裡（早就在 target 裡了），不影響各案例的跳過判定 ----
cat > "$R/scripts/gates/branch-ticket-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$R/scripts/gates/branch-ticket-check.sh"
cat > "$R/scripts/gates/merge-conflict-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$R/scripts/gates/merge-conflict-check.sh"
mkdir -p "$R/LittleSprout"
echo 'struct Baseline {}' > "$R/LittleSprout/Baseline.swift"
g add LittleSprout/Baseline.swift
g commit -qm 'chore: LS-0 baseline swift for ls-files probe'
# LS-205 R2：`.ios-runtime` 併進這個基準 commit（只加這一個檔，不是 `-A`——`.xcode-version` 仍要
# 維持「origin/development 從未追蹤過」的既有假設，好幾個既有案例故意靠這點測方向矩陣／未 fetch
# 分支）。跟 `.xcode-version` 不同：`.ios-runtime` 沒有任何案例測「它相對 origin/development 的
# diff」，只是單純需要「存在、有個值」讓 push-gate.sh 的 fail-closed 不擋——併進基準後所有從
# origin/development 切出的分支都天生帶著它，不必像 `.xcode-version` 那樣每個案例各自
# `printf > $R/.xcode-version` 重建一次（那個重建模式是為了保留「從未追蹤」這個測試前提，這裡
# 沒有這個前提要保留，直接併進基準最省事）。
g add .ios-runtime
g commit -qm 'chore: LS-205 baseline ios-runtime for fail-closed check'
g update-ref refs/remotes/origin/development HEAD

# LS-95（merge-review R1 m4）：tap-target-check.sh 假身——記一行到 $TAP_TARGET_LOG 證明「真的被
# 呼叫」，不驗 XCUITest 量測本身（那是 tap-target-check.test.sh／LittleSproutUITests 的責任，見
# tap-target-check.sh 檔頭注解），只驗 push-gate.sh 新增的 Features/／DesignSystem/ 觸發區塊
# 有沒有正確決定「這次要不要呼叫它」。
cat > "$R/scripts/gates/tap-target-check.sh" <<'STUB'
#!/bin/bash
printf 'called udid=%s scheme=%s\n' "$1" "$2" >> "${TAP_TARGET_LOG:?TAP_TARGET_LOG 未設定}"
exit "${STUB_TAP_TARGET_RC:-0}"
STUB
chmod +x "$R/scripts/gates/tap-target-check.sh"
# 3b（LS-95 M1）新增的 Features 畫面覆蓋對帳步驟——一旦 $R 出現 LittleSprout/Features/ 目錄
# 就會無條件跑，跟本檔要驗的「tap-target-check.sh 觸發區塊」是不同的關注點，這裡放行即可。
cat > "$R/scripts/gates/tap-target-registry-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$R/scripts/gates/tap-target-registry-check.sh"

# ⑯ feature 分支只改文件（docs/foo.md）→ SwiftLint／unit tests 兩步都印跳過訊息，且完全不呼叫模擬器
#    （驗收：純文件 PR 在 30 秒內完成——不進 xcodebuild 分支就不會被模擬器啟動 flake 拖住）
: > "$SHUTDOWN_LOG"
g checkout -q -b feature/LS-76-docs-only origin/development
mkdir -p "$R/docs"; echo doc > "$R/docs/foo.md"; g add docs/foo.md; g commit -qm 'docs: LS-76 demo'
out16=$(run_gate STUB_TEST_RC=0)
if printf '%s' "$out16" | grep -qF '無 Swift 變更，跳過 SwiftLint' && printf '%s' "$out16" | grep -qF '無 Swift 變更，跳過 unit tests'; then
  echo "✓ ⑯ 只改文件（相對 origin/development）→ SwiftLint／unit tests 兩步都印出跳過訊息"
else
  echo "✗ ⑯ 只改文件時沒有印出兩步的跳過訊息" >&2
  printf '%s\n' "$out16" | sed 's/^/    /' >&2
  fail=1
fi
if [ ! -s "$SHUTDOWN_LOG" ]; then
  echo "✓ ⑯ 只改文件 → 完全沒有模擬器 shutdown 呼叫（沒有進 xcodebuild test 分支）"
else
  echo "✗ ⑯ 只改文件卻仍呼叫了模擬器 shutdown（不該進 xcodebuild 分支）" >&2
  fail=1
fi

# ⑰ 同一分支再改一個 Swift 檔（LittleSprout/Foo.swift）→ 兩步都照跑（不印跳過訊息，真的執行 unit
#    tests、模擬器有 shutdown）——驗「含 Swift 變更的 PR 行為不變」
: > "$SHUTDOWN_LOG"
mkdir -p "$R/LittleSprout"; echo 'struct Foo {}' > "$R/LittleSprout/Foo.swift"; g add LittleSprout/Foo.swift; g commit -qm 'feat: LS-76 demo swift'
out17=$(run_gate STUB_TEST_RC=0)
if printf '%s' "$out17" | grep -qF '無 Swift 變更'; then
  echo "✗ ⑰ 改了 Swift 檔卻仍被判定跳過" >&2
  printf '%s\n' "$out17" | sed 's/^/    /' >&2
  fail=1
else
  echo "✓ ⑰ 改 Swift 檔 → 不印跳過訊息"
fi
if printf '%s' "$out17" | grep -qF '執行 unit tests' && grep -qF "shutdown ${ded_udid}" "$SHUTDOWN_LOG"; then
  echo "✓ ⑰ 改 Swift 檔 → unit tests 正常照跑（真的執行、模擬器有 shutdown，行為與改動前一致）"
else
  echo "✗ ⑰ 改 Swift 檔時 unit tests 沒有正常執行" >&2
  printf '%s\n' "$out17" | sed 's/^/    /' >&2
  fail=1
fi

# ⑱ 只改 .swiftlint.yml（非 .swift 檔本身）→ 仍判定為「有變更」，不跳過（regex 命中 .swiftlint.yml 分支，
#    獨立乾淨分支，不與 ⑰ 的 Foo.swift 糾纏）
g checkout -q -b feature/LS-76-lintcfg origin/development
printf 'disabled_rules: []\n' > "$R/.swiftlint.yml"
g add .swiftlint.yml; g commit -qm 'chore: LS-76 demo swiftlint yml'
out18=$(run_gate STUB_TEST_RC=0)
if printf '%s' "$out18" | grep -qF '無 Swift 變更'; then
  echo "✗ ⑱ 只改 .swiftlint.yml 卻仍被判定跳過" >&2
  printf '%s\n' "$out18" | sed 's/^/    /' >&2
  fail=1
else
  echo "✓ ⑱ 只改 .swiftlint.yml（非 .swift 檔）→ 仍判定為有變更，不跳過"
fi

# ⑲ target ref 未 fetch（origin/development 被刪除，模擬本機還沒 fetch 過）→ 不跳過，退回原行為
#    （安全預設：抓不到 target 就不省這步，不是新的失敗模式）
g checkout -q -b feature/LS-76-noref origin/development
mkdir -p "$R/docs"; echo doc > "$R/docs/bar.md"; g add docs/bar.md; g commit -qm 'docs: LS-76 demo no ref'
g update-ref -d refs/remotes/origin/development
: > "$SHUTDOWN_LOG"
out19=$(run_gate STUB_TEST_RC=0)
if printf '%s' "$out19" | grep -qF '無 Swift 變更'; then
  echo "✗ ⑲ target ref 不存在時不應跳過，卻印出了跳過訊息" >&2
  printf '%s\n' "$out19" | sed 's/^/    /' >&2
  fail=1
else
  echo "✓ ⑲ origin/development 不存在（未 fetch）→ 不跳過，退回原行為（安全預設）"
fi
g update-ref refs/remotes/origin/development HEAD   # 還原，避免影響後面若有更多案例

# ⑳ R1 F1（major）：只改 Config/Base.xcconfig（非 .swift／.xcodeproj／project.yml）→ 仍判定為「有變更」，
#    不跳過——這是 project.yml 的 configFiles 指向的 live build-config（注入 SUPABASE_URL／ANON_KEY，
#    LS-49：格式錯會啟動崩潰），xcconfig 內容不寫進 pbxproj，改前（R1 review 當下）不會命中任何既有
#    pattern，是本票 R1 才補上的 allowlist 缺口
g checkout -q -b feature/LS-76-xcconfig origin/development
: > "$SHUTDOWN_LOG"
mkdir -p "$R/Config"; printf 'SUPABASE_URL = https://example.test\n' > "$R/Config/Base.xcconfig"
g add Config/Base.xcconfig; g commit -qm 'chore: LS-76 demo xcconfig'
out20=$(run_gate STUB_TEST_RC=0)
if printf '%s' "$out20" | grep -qF '無 Swift 變更'; then
  echo "✗ ⑳ 只改 Config/Base.xcconfig 卻仍被判定跳過（R1 F1 的回歸：live build-config 誤跳本機 build/test）" >&2
  printf '%s\n' "$out20" | sed 's/^/    /' >&2
  fail=1
else
  echo "✓ ⑳ 只改 Config/Base.xcconfig（非 .swift／.xcodeproj／project.yml）→ 仍判定為有變更，不跳過（R1 F1）"
fi
if printf '%s' "$out20" | grep -qF '執行 unit tests' && grep -qF "shutdown ${ded_udid}" "$SHUTDOWN_LOG"; then
  echo "✓ ⑳ 只改 xcconfig → unit tests 真的照跑（不是只印訊息，模擬器有 shutdown）"
else
  echo "✗ ⑳ 只改 xcconfig 時 unit tests 沒有正常執行" >&2
  printf '%s\n' "$out20" | sed 's/^/    /' >&2
  fail=1
fi

# ㉑ R1 F2（minor）：只改 .xcode-version（bump Xcode pin）→ 同理仍判定為有變更，不跳過（連帶不會誤跳
#    1b 工具鏈對齊步）
g checkout -q -b feature/LS-76-xcodeversion origin/development
printf '100.0\n' > "$R/.xcode-version"
g add .xcode-version; g commit -qm 'chore: LS-76 demo xcode-version bump'
out21=$(run_gate STUB_TEST_RC=0)
printf '99.9\n' > "$R/.xcode-version"   # 還原（setup 建立的版本；未 commit，run_gate 用的是 working tree 內容）
if printf '%s' "$out21" | grep -qF '無 Swift 變更'; then
  echo "✗ ㉑ 只改 .xcode-version 卻仍被判定跳過（R1 F2 的回歸：連帶誤跳 1b 工具鏈對齊）" >&2
  printf '%s\n' "$out21" | sed 's/^/    /' >&2
  fail=1
else
  echo "✓ ㉑ 只改 .xcode-version（非 .swift／.xcodeproj／project.yml）→ 仍判定為有變更，不跳過（R1 F2）"
fi

# ---- ㉒（LS-76）：hotfix/* 分支的 target 是 origin/main，不是 origin/development（方向矩陣須與第
#        5／7 步一致）。獨立小 repo：origin/main 落後（僅純文件狀態）、origin/development 領先一個
#        Swift 變更（模擬 development 已經合併別票）；hotfix 分支從 origin/development 切出、只再加一個
#        文件變更——若誤用 origin/development 當 target，會判定「無 Swift 變更」而跳過；用正確的
#        origin/main 才會判定「有 Swift 變更」（Bar.swift 相對 main 是新增）而不跳過。用 push-gate.sh 既有
#        「尚未建立 Xcode 專案」訊息（此 repo 沒有 xcodeproj）與 LS-76 的「無 Swift 變更，跳過」訊息互斥，
#        精準區分兩種路徑 ----
hf_root="$work/hotfix-target"
mkdir -p "$hf_root/scripts/gates"
git -C "$hf_root" init -q -b main
gh_() { git -C "$hf_root" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
echo a > "$hf_root/f.txt"; gh_ add -A; gh_ commit -qm 'chore: LS-0 seed'
cp "$gate_src" "$hf_root/scripts/gates/push-gate.sh"
cp "${root}/scripts/gates/push-ref-check.sh" "$hf_root/scripts/gates/push-ref-check.sh"
cat > "$hf_root/scripts/gates/branch-ticket-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$hf_root/scripts/gates/branch-ticket-check.sh"
cat > "$hf_root/scripts/gates/merge-conflict-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$hf_root/scripts/gates/merge-conflict-check.sh"
# LS-65：步驟 4 前移到步驟 2（本案例要驗的「尚未建立 Xcode 專案」訊息就在步驟 2 裡）之前，
# 同 setup 節理由，這個獨立合成 repo 也要補一份會成功的假身。
cat > "$hf_root/scripts/gates/error-codes-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$hf_root/scripts/gates/error-codes-check.sh"
gh_ update-ref refs/remotes/origin/main HEAD
gh_ checkout -q -b development
mkdir -p "$hf_root/LittleSprout"; echo 'struct Bar {}' > "$hf_root/LittleSprout/Bar.swift"
gh_ add LittleSprout/Bar.swift; gh_ commit -qm 'feat: LS-77 demo swift on development'
gh_ update-ref refs/remotes/origin/development HEAD
gh_ checkout -q -b hotfix/LS-76-demo
mkdir -p "$hf_root/docs"; echo doc > "$hf_root/docs/hotfix.md"
gh_ add docs/hotfix.md; gh_ commit -qm 'docs: LS-76 hotfix demo'
out22=$( cd "$hf_root" && env PATH="$work/bin:$PATH" bash scripts/gates/push-gate.sh </dev/null 2>&1 ); rc22=$?
if printf '%s' "$out22" | grep -qF '無 Swift 變更，跳過 unit tests'; then
  echo "✗ ㉒ hotfix 分支被誤判「無 Swift 變更」——方向矩陣可能誤用了 origin/development 當 target" >&2
  printf '%s\n' "$out22" | sed 's/^/    /' >&2
  fail=1
elif printf '%s' "$out22" | grep -qF '尚未建立 Xcode 專案，跳過 unit tests'; then
  echo "✓ ㉒ hotfix/* 分支的 target 正確地是 origin/main（不是 origin/development）：相對 main 判定為有 Swift 變更（Bar.swift 是 development 已領先的內容），不誤判跳過"
else
  echo "✗ ㉒ 預期看到「尚未建立 Xcode 專案」訊息（本 synth repo 沒有 xcodeproj），實際輸出不符（exit ${rc22}）" >&2
  printf '%s\n' "$out22" | sed 's/^/    /' >&2
  fail=1
fi

# ---- ㉓～㉖（LS-95 merge-review R1 m4）：push-gate.sh 新增的 ≥44pt 點擊目標 gate 觸發區塊
#        （Features/／DesignSystem/ diff 比對、方向矩陣、target ref 找不到就跳過）先前一條測試
#        都沒有——既有 ⑯～㉒ 全部只驗 LS-76 那組 skip_swift_steps 判斷，寫反了不會有任何測試
#        紅。這裡用上面新增的 tap-target-check.sh 假身（記錄呼叫到 $TAP_TARGET_LOG）驗證 ----

# ㉑ 最後一步把 .xcode-version 工作目錄內容改回 99.9 但沒 commit（該分支 HEAD 仍是 100.0）——
# 這裡是本檔第一個在 ㉑ 之後於 $R 上再切分支的案例，先 commit 這個還原，工作目錄才乾淨、能切
# 分支（否則 `git checkout -b` 會因為 .xcode-version 有未 commit 的異動而拒絕，且不會是「切換
# 失敗、指令中止」這麼乾脆——後面的 mkdir/commit 會誤植到還沒切走的舊分支上，讓案例之間互相
# 汙染而給出偽陽性）。
g add .xcode-version; g commit -qm 'chore: LS-95 test checkpoint restore xcode-version to 99.9'

# ㉑b（LS-205 R2；merge-review R1 m1）：只改 .ios-runtime（CI runtime 釘住版 bump）→ 同理仍判定為
#    有變更，不跳過——本 PR 自己在 worktree 實跑就重現過這個 bug（改了 .ios-runtime，push-gate.sh
#    印「無 Swift 變更，跳過」）；CI runner 升版時最需要在新 runtime 上跑一次 unit tests，偏偏最容易
#    被本機這條捷徑跳過。$R 在上一行已經 commit 乾淨（同 ㉑ 尾端的既有作法），這裡才能安全
#    `checkout -q -b`，不必 `-f`。
g checkout -q -b feature/LS-205-iosruntime origin/development
printf '99.9\n' > "$R/.xcode-version"   # origin/development 從未含這個檔（同 ⑯～㉑ 的既有作法：未 commit、只在工作目錄）
printf '26.3\n' > "$R/.ios-runtime"
g add .ios-runtime; g commit -qm 'chore: LS-205 demo ios-runtime bump'
out21b=$(run_gate STUB_TEST_RC=0)
if printf '%s' "$out21b" | grep -qF '無 Swift 變更'; then
  echo "✗ ㉑b 只改 .ios-runtime 卻仍被判定跳過（m1 的回歸：CI runtime 升版時本機不會跑一次 unit tests）" >&2
  printf '%s\n' "$out21b" | sed 's/^/    /' >&2
  fail=1
else
  echo "✓ ㉑b 只改 .ios-runtime（非 .swift／.xcodeproj／project.yml）→ 仍判定為有變更，不跳過（merge-review R1 m1）"
fi
# 還原並直接 commit（同 ㉑ 結尾那句的既有模式，不留 dirty）——下一案（㉓）要在 $R 上再切一次
# 分支，得先讓工作目錄乾淨，`checkout -q -b` 才不會被 `.ios-runtime` 的未 commit 異動拒絕。
printf '26.0\n' > "$R/.ios-runtime"
g add .ios-runtime; g commit -qm 'chore: LS-205 revert ios-runtime for test isolation'

# ㉓ feature 分支 diff 含 Features/ → tap-target-check.sh 被呼叫
g checkout -q -b feature/LS-95-features-diff origin/development
printf '99.9\n' > "$R/.xcode-version"   # origin/development 從未含這個檔（同 ⑯～㉑ 的既有作法：未 commit、只在工作目錄）
mkdir -p "$R/LittleSprout/Features"; echo 'struct NewScreen: View {}' > "$R/LittleSprout/Features/NewScreenView.swift"
g add LittleSprout/Features/NewScreenView.swift; g commit -qm 'feat: LS-95 demo features diff'
: > "$TAP_TARGET_LOG"
out23=$(run_gate STUB_TEST_RC=0)
if grep -qF 'called' "$TAP_TARGET_LOG"; then
  echo "✓ ㉓ diff 含 Features/ → tap-target-check.sh 有被呼叫"
else
  echo "✗ ㉓ diff 含 Features/ 卻沒有呼叫 tap-target-check.sh" >&2
  printf '%s\n' "$out23" | sed 's/^/    /' >&2
  fail=1
fi

# ㉔ feature 分支 diff 含 DesignSystem/（merge-review R1 m1）→ tap-target-check.sh 被呼叫
g checkout -q -b feature/LS-95-designsystem-diff origin/development
printf '99.9\n' > "$R/.xcode-version"
mkdir -p "$R/LittleSprout/DesignSystem"; echo 'struct NewToken {}' > "$R/LittleSprout/DesignSystem/NewToken.swift"
g add LittleSprout/DesignSystem/NewToken.swift; g commit -qm 'feat: LS-95 demo designsystem diff'
: > "$TAP_TARGET_LOG"
out24=$(run_gate STUB_TEST_RC=0)
if grep -qF 'called' "$TAP_TARGET_LOG"; then
  echo "✓ ㉔ diff 含 DesignSystem/ → tap-target-check.sh 有被呼叫（R1 m1）"
else
  echo "✗ ㉔ diff 含 DesignSystem/ 卻沒有呼叫 tap-target-check.sh（R1 m1 的回歸）" >&2
  printf '%s\n' "$out24" | sed 's/^/    /' >&2
  fail=1
fi

# ㉕ mutation-style 負控：feature 分支 diff 只有非 UI 的 Swift 變更（Services/）→ 不該呼叫
#    tap-target-check.sh（不是每個 Swift 變更都要付 XCUITest 開 app 的成本）
g checkout -q -b feature/LS-95-services-diff origin/development
printf '99.9\n' > "$R/.xcode-version"
mkdir -p "$R/LittleSprout/Services"; echo 'struct NewService {}' > "$R/LittleSprout/Services/NewService.swift"
g add LittleSprout/Services/NewService.swift; g commit -qm 'feat: LS-95 demo services-only diff'
: > "$TAP_TARGET_LOG"
out25=$(run_gate STUB_TEST_RC=0)
if [ ! -s "$TAP_TARGET_LOG" ]; then
  echo "✓ ㉕ diff 只有 Services/（非 Features／DesignSystem）→ 不呼叫 tap-target-check.sh"
else
  echo "✗ ㉕ diff 只有 Services/ 卻仍呼叫了 tap-target-check.sh（觸發條件過寬）" >&2
  printf '%s\n' "$out25" | sed 's/^/    /' >&2
  fail=1
fi

# ㉖ hotfix/* 分支的方向矩陣須用 origin/main（同 ㉒ 的道理，但這裡驗的是 tap-target 觸發區塊，
#    不是 LS-76 skip_swift_steps）：獨立小 repo，origin/main 落後、origin/development 領先一個
#    Features 變更（模擬 development 已合併別票），hotfix 分支從 origin/development 切出、只再
#    加一個 Features 變更——若誤用 origin/development 當 target，NewOnDev.swift 已經在 target
#    裡、不會出現在「相對 target 的 diff」中，只剩 hotfix 自己那個 Features 檔——兩種 target 這裡
#    都會觸發，所以改用「只加一個非 UI 檔在 hotfix 分支、Features 變更留在 development」來讓兩個
#    target 產生不同結果：用 origin/development 當 target（誤）→ diff 不含 Features/，不觸發；
#    用 origin/main 當 target（對）→ diff 含 development 帶來的 Features/，觸發
hf2_root="$work/hotfix-target-2"
mkdir -p "$hf2_root/scripts/gates" "$hf2_root/scripts/ops" "$hf2_root/Fake.xcodeproj"
git -C "$hf2_root" init -q -b main
gh2_() { git -C "$hf2_root" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
echo a > "$hf2_root/f.txt"; gh2_ add -A; gh2_ commit -qm 'chore: LS-0 seed'
printf '99.9\n' > "$hf2_root/.xcode-version"
printf '26.0\n' > "$hf2_root/.ios-runtime"   # LS-205：同款單一來源，fail-closed
cp "$gate_src" "$hf2_root/scripts/gates/push-gate.sh"
cp "${root}/scripts/gates/push-ref-check.sh" "$hf2_root/scripts/gates/push-ref-check.sh"
cp "${root}/scripts/gates/stale-xcodebuild-check.sh" "$hf2_root/scripts/gates/stale-xcodebuild-check.sh"
cp "${root}/scripts/ops/simulator-lock.sh" "$hf2_root/scripts/ops/simulator-lock.sh"
cat > "$hf2_root/scripts/gates/detect-simulator.sh" <<EOF
#!/bin/bash
printf 'platform=iOS Simulator,id=%s\n' "\${FAKE_DEST_UDID:-$ded_udid}"
EOF
chmod +x "$hf2_root/scripts/gates/detect-simulator.sh"
# LS-65：error-codes-check.sh（步驟 4）併入這裡一起 stub——同 hf_root／setup 節理由，步驟 4 前移到
# 步驟 2（本案例要驗的 tap-target-check.sh 呼叫就在步驟 2 裡）之前，找不到腳本會讓步驟 2 永遠跑不到。
for s in branch-ticket-check.sh merge-conflict-check.sh error-codes-check.sh; do
  cat > "$hf2_root/scripts/gates/$s" <<'STUB'
#!/bin/bash
exit 0
STUB
  chmod +x "$hf2_root/scripts/gates/$s"
done
cat > "$hf2_root/scripts/gates/tap-target-check.sh" <<'STUB'
#!/bin/bash
printf 'called udid=%s scheme=%s\n' "$1" "$2" >> "${TAP_TARGET_LOG:?TAP_TARGET_LOG 未設定}"
exit "${STUB_TAP_TARGET_RC:-0}"
STUB
chmod +x "$hf2_root/scripts/gates/tap-target-check.sh"
cat > "$hf2_root/scripts/gates/tap-target-registry-check.sh" <<'STUB'
#!/bin/bash
exit 0
STUB
chmod +x "$hf2_root/scripts/gates/tap-target-registry-check.sh"
gh2_ update-ref refs/remotes/origin/main HEAD
gh2_ checkout -q -b development
mkdir -p "$hf2_root/LittleSprout/Features"
echo 'struct OnDev: View {}' > "$hf2_root/LittleSprout/Features/OnDevView.swift"
gh2_ add LittleSprout/Features/OnDevView.swift; gh2_ commit -qm 'feat: LS-95 demo features on development'
gh2_ update-ref refs/remotes/origin/development HEAD
gh2_ checkout -q -b hotfix/LS-95-demo
mkdir -p "$hf2_root/LittleSprout/Services"
echo 'struct HotfixOnly {}' > "$hf2_root/LittleSprout/Services/HotfixOnly.swift"
gh2_ add LittleSprout/Services/HotfixOnly.swift; gh2_ commit -qm 'fix: LS-95 hotfix demo non-ui change'
: > "$TAP_TARGET_LOG"
out26=$( cd "$hf2_root" && env FAKE_DEST_UDID="$ded_udid" PATH="$work/bin:$PATH" \
    XCODE_APPS_DIR="$work/no-such-apps" TAP_TARGET_LOG="$TAP_TARGET_LOG" STUB_TEST_RC=0 \
    bash scripts/gates/push-gate.sh </dev/null 2>&1 )
if grep -qF 'called' "$TAP_TARGET_LOG"; then
  echo "✓ ㉖ hotfix/* 分支的 tap-target 觸發方向矩陣正確用 origin/main（development 帶進的 Features/ 變更有被算進 diff）"
else
  echo "✗ ㉖ hotfix/* 分支的 tap-target 觸發區塊可能誤用了 origin/development 當 target（漏算 Features/ 變更）" >&2
  printf '%s\n' "$out26" | sed 's/^/    /' >&2
  fail=1
fi


# ---- ㉗（LS-65 merge-review R1 M1）：本票唯一的 deliverable 是「便宜檢查排在 xcodebuild 之前」
#        這個物理順序，先前沒有任何一個 case 釘住它——把 push-gate.sh 整個換回 base 9803b0d（完整
#        回退 LS-65）拿本檔案跑，37/37 照樣全綠，日後順序被誰不小心搬回去、或新插一個昂貴步驟在
#        便宜檢查之前，自測不會有任何訊號。照 ④（:223-245）同一套 idiom：對 $gate_src 取第一個
#        非註解（跳過 `^[ \t]*#` 開頭的行）的 error-codes-check.sh／merge-conflict-check.sh 呼叫行號，
#        斷言兩者都小於第一個非註解 `xcodebuild test` 行號——回退即紅（reviewer 實測：head 171／230 <
#        352；base 318／377 > 265）----
ordered=$(awk '
  /^[ \t]*#/ { next }
  /error-codes-check\.sh/ && !saw_errcodes { saw_errcodes = NR }
  /merge-conflict-check\.sh/ && !saw_mergeconflict { saw_mergeconflict = NR }
  /xcodebuild test/ && !saw_xcodebuild_test { saw_xcodebuild_test = NR }
  END {
    if (saw_errcodes && saw_mergeconflict && saw_xcodebuild_test \
        && saw_errcodes < saw_xcodebuild_test && saw_mergeconflict < saw_xcodebuild_test) print "yes"
  }
' "$gate_src")
if [ "$ordered" = yes ]; then
  echo "✓ ㉗ error-codes-check.sh／merge-conflict-check.sh 的呼叫行號都在 xcodebuild test 之前（LS-65 順序沒有被回退）"
else
  echo "✗ ㉗ error-codes-check.sh／merge-conflict-check.sh 沒有都排在 xcodebuild test 之前——LS-65 的便宜檢查前移順序被回退了" >&2
  fail=1
fi

# ---- ㉘～㉟（LS-199）：unit tests 看門狗——逾時／宿主 crash 早期偵測／收尾一致（殺整棵行程樹、回收鎖、關專屬機）。
#        來源 LS-197 R2 push：測試宿主 app 啟動即 crash 後 xcodebuild 0% CPU 掛 28 分鐘。stub xcodebuild 的 test
#        分支改跑 $work/wd-test-script.sh（行為由 WD_* 環境變數控制，見該檔檔頭）；HOME 換成 $work/wd-home，
#        裡面放一個 WorkspacePath 指向 $R/Fake.xcodeproj 的假 DerivedData（本 worktree）＋一個指向別處的假
#        DerivedData（別的 worktree，㉝ 驗 scoping）＋一份假 LittleSprout-*.ips（兩行 JSON，形狀照真檔）。
#        逾時用 PUSH_GATE_XCODEBUILD_TIMEOUT_SEC 秒級覆寫、grace 用 PUSH_GATE_CRASH_GRACE_SEC。
#        mutation 鑑別力（PR 記錄）：拿掉 wd_run 迴圈裡的 crash 樣式掃描 → ㉚／㉛ 改走逾時路徑、印「逾時」而非
#        「宿主 crash」→ 紅；拿掉 info.plist 的 WorkspacePath 比對 → ㉝ 把別票的 crash 當自己的中止 → 紅 ----
g checkout -q -b feature/LS-199-watchdog origin/development
printf '99.9\n' > "$R/.xcode-version"
mkdir -p "$R/LittleSprout/Services"; echo 'struct Watchdog {}' > "$R/LittleSprout/Services/Watchdog.swift"
g add LittleSprout/Services/Watchdog.swift; g commit -qm 'feat: LS-199 demo swift for watchdog cases'
wd_home="$work/wd-home"
wd_home_empty="$work/wd-home-empty"
wd_dd="$wd_home/Library/Developer/Xcode/DerivedData"
wd_R_phys="$(cd "$R" && pwd -P)"   # push-gate.sh 用 pwd -P 比對 WorkspacePath；macOS 的 mktemp 路徑經過 /var → /private/var 符號連結
mkdir -p "$wd_dd/LittleSprout-thisworktree" "$wd_dd/LittleSprout-otherworktree" "$wd_dd/LittleSprout-nestedworktree" "$wd_home/Library/Logs/DiagnosticReports" "$wd_home_empty"
printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>WorkspacePath</key><string>%s/Fake.xcodeproj</string></dict></plist>\n' "$wd_R_phys" > "$wd_dd/LittleSprout-thisworktree/info.plist"
printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>WorkspacePath</key><string>%s/LittleSprout.xcodeproj</string></dict></plist>\n' "$work/some-other-worktree" > "$wd_dd/LittleSprout-otherworktree/info.plist"
# LS-205 R2（merge-review R1 i1）：「巢狀」的別票 worktree——真實佈局裡 worktree 慣例放在
# `<主 checkout>/.claude/worktrees/LS-<n>/` 底下，這台的 WorkspacePath 字面上正是
# `${wd_repo_root}/` 開頭（字首相同），但中間隔了 `.claude/worktrees/LS-999/` 這一段、不是
# 直接緊接 `<repo根>/<單一檔名>.xcodeproj`。舊版 `grep -qF "<string>${wd_repo_root}/"`（純字首）
# 會誤判這裡也算「自己的」；新版 `grep -qE` 要求 `${wd_repo_root}/` 後面只能有一段不含 `/` 的
# 名稱就接 `.xcodeproj`／`.xcworkspace`，正確排除。既有 `LittleSprout-otherworktree` 用完全
# 不同的頂層路徑，兩種舊版寫法都排除得掉，測不出這個 bug（i1 指出的「零回歸覆蓋」）。
mkdir -p "$wd_dd/LittleSprout-nestedworktree"
printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>WorkspacePath</key><string>%s/.claude/worktrees/LS-999/LittleSprout.xcodeproj</string></dict></plist>\n' "$wd_R_phys" > "$wd_dd/LittleSprout-nestedworktree/info.plist"
# Staging 底下真實路徑含空白（「Test Scheme Action」），照抄以驗路徑處理
wd_staging_rel="Logs/Test/Test-LittleSprout-2026.09.05_14-38-00-+0800.xcresult/Staging/1_Test/Diagnostics/LittleSproutTests-AAAA-Configuration-Test Scheme Action-Iteration-1/LittleSproutTests-BBBB/Session-LittleSproutTests-2026-09-05_143800-abc123.log"
wd_session_this="$wd_dd/LittleSprout-thisworktree/$wd_staging_rel"
wd_session_other="$wd_dd/LittleSprout-otherworktree/$wd_staging_rel"
wd_session_nested="$wd_dd/LittleSprout-nestedworktree/$wd_staging_rel"
wd_ips="$wd_home/Library/Logs/DiagnosticReports/LittleSprout-2026-09-05-143904.ips"
cat > "$wd_ips" <<'IPS'
{"app_name":"LittleSprout","timestamp":"2026-09-05 14:39:04.00 +0800","app_version":"0.1.0","bug_type":"309","name":"LittleSprout"}
{"exception":{"type":"EXC_BREAKPOINT","signal":"SIGTRAP","codes":"0x0000000000000001, 0x00000001970f7c94"},"termination":{"namespace":"SIGNAL","code":5,"indicator":"Trace/BPT trap: 5"},"faultingThread":0,"threads":[{"frames":[{"symbol":"_assertionFailure(_:_:file:line:flags:)","imageIndex":1},{"symbol":"static SupabaseClientFactory.makeClient()","sourceFile":"SupabaseClientFactory.swift","sourceLine":36,"imageIndex":0},{"symbol":"LittleSproutApp.init()","sourceFile":"LittleSproutApp.swift","sourceLine":32,"imageIndex":0},{"symbol":"FOURTH_FRAME_MUST_NOT_PRINT","imageIndex":0}]}],"usedImages":[{"name":"LittleSprout.debug.dylib"},{"name":"libswiftCore.dylib"}]}
IPS
# 假 session log 內容（printf %b 展開 \n）：健康版沒有 crash 樣式也沒有 test case；crash 版照 LS-197 實際 log
wd_ok_session="15:07:01.000 xcodebuild[1:1] Beginning test session LittleSproutTests-X\\nWD-SESSION-TAIL-MARKER"
wd_crash_session="15:07:01.000 xcodebuild[1:1] Beginning test session LittleSproutTests-X\\n15:07:02.000 xcodebuild[1:1] Handling Crash: LittleSprout at <external symbol>\\n15:07:02.001 xcodebuild[1:1] Dropping test runner session call because the test runner hasn't connected yet\\nWD-SESSION-TAIL-MARKER"
cat > "$work/wd-test-script.sh" <<'STUB'
#!/bin/bash
# LS-199 看門狗自測用的 xcodebuild test 假身行為（由 $work/bin/xcodebuild 的 test 分支呼叫）：
#   WD_SESSION_FILE／WD_SESSION_CONTENT  開跑就寫一份假 Staging Session log（模擬 Xcode 測試進行中寫 log；mtime 自然晚於看門狗啟動）
#   WD_STDOUT                            先印一行（模擬 xcodebuild 自己印的 crash 樣式）
#   WD_TOUCH                             touch 這個檔（讓假 .ips 晚於看門狗啟動）
#   WD_THEN_SLEEP／WD_THEN_STDOUT        隔 N 秒（預設 1）再印一行（模擬 test case 開始／單純耗時）
#   WD_TAIL_SLEEP                        印完再活 N 秒才結束——看門狗每秒輪詢一次，假身若在第一次輪詢前就結束，
#                                        輪詢連一次都不會掃到（㉜ 併行跑三份自測時曾因此假紅）
#   WD_HANG                              掛住：背景 sleep 120、把「自己 pid 與 sleep pid」寫進 WD_PID_FILE 供斷言整棵行程樹被殺；
#                                        沒設就正常結束 exit 0
#   WD_LATE_SPAWN（LS-205，隨 WD_HANG 一起用）  收到 TERM 才 fork 一個新的孫行程（模擬「清理中又起
#                                        helper 行程」）、自己再多活 10 秒（比 wd_kill_tree 的 TERM→KILL
#                                        等待窗最多 3 秒長，確保 KILL 送出時這個晚生的孫行程仍在）——
#                                        新孫行程 pid 寫進這個路徑指到的檔案。
if [ -n "${WD_SESSION_FILE:-}" ]; then
  mkdir -p "$(dirname "$WD_SESSION_FILE")"
  printf '%b\n' "${WD_SESSION_CONTENT:-}" > "$WD_SESSION_FILE"
fi
if [ -n "${WD_TOUCH:-}" ]; then touch "$WD_TOUCH"; fi
if [ -n "${WD_STDOUT:-}" ]; then printf '%s\n' "$WD_STDOUT"; fi
if [ -n "${WD_THEN_STDOUT:-}" ]; then
  sleep "${WD_THEN_SLEEP:-1}"
  printf '%s\n' "$WD_THEN_STDOUT"
fi
if [ -n "${WD_TAIL_SLEEP:-}" ]; then sleep "$WD_TAIL_SLEEP"; fi
if [ -n "${WD_HANG:-}" ]; then
  if [ -n "${WD_LATE_SPAWN:-}" ]; then
    trap 'sleep 120 & echo $! > "$WD_LATE_SPAWN"; sleep 10; exit 143' TERM
  fi
  sleep 120 &
  printf '%s %s\n' "$$" "$!" > "${WD_PID_FILE:?WD_PID_FILE 未設定}"
  wait
fi
exit 0
STUB
chmod +x "$work/wd-test-script.sh"
wd_pids_dead() {   # $1＝WD_PID_FILE；兩個 pid 都不存在才 0
  local a b
  read -r a b < "$1" || return 1
  [ -n "$a" ] && [ -n "$b" ] || return 1
  ! kill -0 "$a" 2>/dev/null && ! kill -0 "$b" 2>/dev/null
}
# 收尾斷言共用：exit 124、專屬機有 shutdown、鎖目錄不在、行程樹全死、elapsed 上限
wd_assert_aborted() {   # $1＝案號 $2＝rc $3＝elapsed $4＝elapsed 上限 $5＝pid file $6＝輸出
  if [ "$2" -eq 124 ]; then echo "✓ ${1} 看門狗中止 → exit 124"; else echo "✗ ${1} 看門狗中止應 exit 124（實得 ${2}）" >&2; printf '%s\n' "$6" | sed 's/^/    /' >&2; fail=1; fi
  if grep -qF "shutdown ${ded_udid}" "$SHUTDOWN_LOG"; then echo "✓ ${1} 中止後專屬機仍被 shutdown（EXIT trap 沿既有收尾）"; else echo "✗ ${1} 中止後沒有 shutdown 專屬機" >&2; printf '%s\n' "$6" | sed 's/^/    /' >&2; fail=1; fi
  if [ ! -d "$SIMULATOR_LOCK_DIR" ]; then echo "✓ ${1} 中止後 simulator-lock 已釋放"; else echo "✗ ${1} 中止後 simulator-lock 目錄仍在：$(cat "$SIMULATOR_LOCK_DIR/holder" 2>/dev/null | tr '\n' ' ')" >&2; fail=1; fi
  if wd_pids_dead "$5"; then echo "✓ ${1} 整棵行程樹已殺（假身 bash 與其 sleep 子行程皆不存在）"; else echo "✗ ${1} 行程樹沒殺乾淨：$(cat "$5" 2>/dev/null)" >&2; fail=1; fi
  if [ "$3" -le "$4" ]; then echo "✓ ${1} 耗時 ${3}s（上限 ${4}s）"; else echo "✗ ${1} 耗時 ${3}s 超過上限 ${4}s——看門狗沒有及時中止" >&2; fail=1; fi
}

# ㉘ 逾時（3 秒）：假身掛住、本 worktree 有 session log、.ips 剛被 touch → 印「逾時」＋session log 尾（含標記行與路徑）
#    ＋crash report 摘要（exception／faultingThread 前三幀，第四幀不印；不帶「早於」註記）＋erase 建議；收尾一致
: > "$SHUTDOWN_LOG"
wd_pidfile28="$work/wd28.pid"; rm -f "$wd_pidfile28"
t28=$(date +%s)
out28=$(run_gate HOME="$wd_home" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=3 \
  WD_HANG=1 WD_PID_FILE="$wd_pidfile28" WD_SESSION_FILE="$wd_session_this" WD_SESSION_CONTENT="$wd_ok_session" WD_TOUCH="$wd_ips"); rc28=$?
el28=$(( $(date +%s) - t28 ))
if printf '%s' "$out28" | grep -qF 'unit tests 逾時'; then echo "✓ ㉘ 印出「逾時」"; else echo "✗ ㉘ 未印出「逾時」" >&2; printf '%s\n' "$out28" | sed 's/^/    /' >&2; fail=1; fi
if printf '%s' "$out28" | grep -qF 'WD-SESSION-TAIL-MARKER' && printf '%s' "$out28" | grep -qF 'Session-LittleSproutTests-2026-09-05_143800-abc123.log'; then
  echo "✓ ㉘ 印出本 worktree 的 xcresult session log 路徑與尾行（含空白路徑）"
else echo "✗ ㉘ 沒有印出 session log 尾／路徑" >&2; printf '%s\n' "$out28" | sed 's/^/    /' >&2; fail=1; fi
if printf '%s' "$out28" | grep -qF 'EXC_BREAKPOINT' && printf '%s' "$out28" | grep -qF 'SupabaseClientFactory.swift:36' && ! printf '%s' "$out28" | grep -qF 'FOURTH_FRAME_MUST_NOT_PRINT'; then
  echo "✓ ㉘ crash report 摘要：exception 型別＋faultingThread 前三幀（第四幀不印）"
else echo "✗ ㉘ crash report 摘要不完整或印了第四幀" >&2; printf '%s\n' "$out28" | sed 's/^/    /' >&2; fail=1; fi
if printf '%s' "$out28" | grep -qF '最新 crash report：' && ! printf '%s' "$out28" | grep -qF '早於本次看門狗啟動'; then
  echo "✓ ㉘ .ips 晚於看門狗啟動 → 不帶「早於」註記"
else echo "✗ ㉘ .ips 剛被 touch 卻帶了「早於」註記（或沒印路徑）" >&2; fail=1; fi
if printf '%s' "$out28" | grep -qF "xcrun simctl erase ${ded_udid}"; then echo "✓ ㉘ 印出環境性 flake 建議（erase 本次 UDID 後重跑）"; else echo "✗ ㉘ 未印出 erase 建議" >&2; fail=1; fi
wd_assert_aborted "㉘" "$rc28" "$el28" 25 "$wd_pidfile28" "$out28"

# ㉙ 逾時、但 HOME 底下沒有 DerivedData 也沒有 .ips → 兩處都明說「找不到」，其餘收尾一致
: > "$SHUTDOWN_LOG"
wd_pidfile29="$work/wd29.pid"; rm -f "$wd_pidfile29"
t29=$(date +%s)
out29=$(run_gate HOME="$wd_home_empty" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=3 \
  WD_HANG=1 WD_PID_FILE="$wd_pidfile29"); rc29=$?
el29=$(( $(date +%s) - t29 ))
if printf '%s' "$out29" | grep -qF '找不到本次的 xcresult session log' && printf '%s' "$out29" | grep -qF '找不到 crash report'; then
  echo "✓ ㉙ 無 session log／無 .ips → 兩處都印「找不到」"
else echo "✗ ㉙ 缺診斷來源時沒有明說找不到" >&2; printf '%s\n' "$out29" | sed 's/^/    /' >&2; fail=1; fi
wd_assert_aborted "㉙" "$rc29" "$el29" 25 "$wd_pidfile29" "$out29"

# ㉚ 宿主 crash 早期偵測——LS-197 形狀：xcodebuild -quiet 什麼都不印、crash 樣式只在 session log；grace 1 秒、
#    逾時 30 秒 → 應在遠早於逾時前以「宿主 crash」中止（mutation：拿掉樣式掃描 → 走逾時、印「逾時」→ 紅）
: > "$SHUTDOWN_LOG"
wd_pidfile30="$work/wd30.pid"; rm -f "$wd_pidfile30"
t30=$(date +%s)
out30=$(run_gate HOME="$wd_home" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=30 PUSH_GATE_CRASH_GRACE_SEC=1 \
  WD_HANG=1 WD_PID_FILE="$wd_pidfile30" WD_SESSION_FILE="$wd_session_this" WD_SESSION_CONTENT="$wd_crash_session"); rc30=$?
el30=$(( $(date +%s) - t30 ))
if printf '%s' "$out30" | grep -qF 'unit tests 宿主 crash' && ! printf '%s' "$out30" | grep -qF 'unit tests 逾時'; then
  echo "✓ ㉚ session log 出現 crash 樣式、grace 內無 test case → 以「宿主 crash」中止（不是等到逾時）"
else echo "✗ ㉚ 沒有走宿主 crash 路徑（走了逾時或沒中止）" >&2; printf '%s\n' "$out30" | sed 's/^/    /' >&2; fail=1; fi
if printf '%s' "$out30" | grep -qF '早於本次看門狗啟動'; then echo "✓ ㉚ .ips 早於本次啟動 → 帶「早於」註記"; else echo "✗ ㉚ 舊 .ips 沒有帶「早於」註記" >&2; fail=1; fi
wd_assert_aborted "㉚" "$rc30" "$el30" 15 "$wd_pidfile30" "$out30"

# ㉛ 宿主 crash 樣式出現在 xcodebuild 自己的輸出（`Early unexpected exit`）、本 worktree 沒有新的 session log
#    （上一案留下的檔早於本次看門狗啟動，須被 -newer 排除 → 印「找不到」）→ 同樣以「宿主 crash」中止
: > "$SHUTDOWN_LOG"
wd_pidfile31="$work/wd31.pid"; rm -f "$wd_pidfile31"
t31=$(date +%s)
out31=$(run_gate HOME="$wd_home" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=30 PUSH_GATE_CRASH_GRACE_SEC=1 \
  WD_HANG=1 WD_PID_FILE="$wd_pidfile31" WD_STDOUT='Early unexpected exit, operation never finished bootstrapping - no restart will be attempted'); rc31=$?
el31=$(( $(date +%s) - t31 ))
if printf '%s' "$out31" | grep -qF 'unit tests 宿主 crash' && ! printf '%s' "$out31" | grep -qF 'unit tests 逾時'; then
  echo "✓ ㉛ xcodebuild 輸出出現 crash 樣式 → 以「宿主 crash」中止"
else echo "✗ ㉛ stdout 的 crash 樣式沒有觸發早期偵測" >&2; printf '%s\n' "$out31" | sed 's/^/    /' >&2; fail=1; fi
if printf '%s' "$out31" | grep -qF '找不到本次的 xcresult session log'; then echo "✓ ㉛ 早於本次啟動的舊 session log 被排除（印「找不到」）"; else echo "✗ ㉛ 拿了早於本次啟動的舊 session log" >&2; printf '%s\n' "$out31" | sed 's/^/    /' >&2; fail=1; fi
wd_assert_aborted "㉛" "$rc31" "$el31" 15 "$wd_pidfile31" "$out31"

# ㉜ 假警報：crash 樣式之後 1 秒就有 `Test Case '-[` 開始（grace 3 秒），再活 3 秒讓輪詢看得到兩個階段 → 取消判定、
#    跑完正常結束（exit 0、正常路徑 shutdown）
: > "$SHUTDOWN_LOG"
out32=$(run_gate HOME="$wd_home" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=30 PUSH_GATE_CRASH_GRACE_SEC=3 \
  WD_STDOUT='Handling Crash: LittleSprout at <external symbol>' WD_THEN_SLEEP=1 WD_THEN_STDOUT="Test Case '-[LittleSproutTests.FooTests testBar]' started." WD_TAIL_SLEEP=3); rc32=$?
if [ "$rc32" -eq 0 ] && printf '%s' "$out32" | grep -qF '取消宿主 crash 判定' && ! printf '%s' "$out32" | grep -qF '已中止'; then
  echo "✓ ㉜ crash 樣式後 grace 內看到 test case 開始 → 取消判定、正常結束（exit 0）"
else echo "✗ ㉜ 假警報沒有被取消（exit ${rc32}）" >&2; printf '%s\n' "$out32" | sed 's/^/    /' >&2; fail=1; fi
if grep -qF "shutdown ${ded_udid}" "$SHUTDOWN_LOG"; then echo "✓ ㉜ 正常路徑仍關專屬機"; else echo "✗ ㉜ 正常路徑沒關專屬機" >&2; fail=1; fi

# ㉝ scoping：crash 樣式只在「別的 worktree」的 DerivedData session log（WorkspacePath 指向別處），本 worktree 的
#    run 還在跑（假身耗時 3 秒 > grace 1 秒）→ 不得被當成自己的 crash 中止（mutation：拿掉 WorkspacePath 比對 → 紅）
: > "$SHUTDOWN_LOG"
out33=$(run_gate HOME="$wd_home" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=30 PUSH_GATE_CRASH_GRACE_SEC=1 \
  WD_SESSION_FILE="$wd_session_other" WD_SESSION_CONTENT="$wd_crash_session" WD_THEN_SLEEP=3 WD_THEN_STDOUT='done'); rc33=$?
if [ "$rc33" -eq 0 ] && ! printf '%s' "$out33" | grep -qF '出現宿主 crash 樣式' && ! printf '%s' "$out33" | grep -qF '已中止'; then
  echo "✓ ㉝ 別的 worktree 的 crash session log 不觸發本 worktree 的看門狗（只認 WorkspacePath 落在本 repo 的 DerivedData）"
else echo "✗ ㉝ 別票的 crash 被當成自己的（exit ${rc33}）——scoping 失效會殺掉健康的 run" >&2; printf '%s\n' "$out33" | sed 's/^/    /' >&2; fail=1; fi

# ㉝b（LS-205 R2；merge-review R1 i1）：同 ㉝，但別票 worktree「巢狀」在 `${wd_repo_root}/` 底下
#    （真實佈局：worktree 放在 `<主 checkout>/.claude/worktrees/LS-999/`）——舊版
#    `grep -qF "<string>${wd_repo_root}/"`（純字首）會把這個巢狀路徑也誤判成「自己的」；㉝ 的
#    fixture 用完全不同頂層路徑，測不出這個 bug（i1：零回歸覆蓋）。mutation 手動驗證：改回舊版
#    `-qF` 字首比對 → 本案紅（見 R2 handoff）。
: > "$SHUTDOWN_LOG"
out33b=$(run_gate HOME="$wd_home" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=30 PUSH_GATE_CRASH_GRACE_SEC=1 \
  WD_SESSION_FILE="$wd_session_nested" WD_SESSION_CONTENT="$wd_crash_session" WD_THEN_SLEEP=3 WD_THEN_STDOUT='done'); rc33b=$?
if [ "$rc33b" -eq 0 ] && ! printf '%s' "$out33b" | grep -qF '出現宿主 crash 樣式' && ! printf '%s' "$out33b" | grep -qF '已中止'; then
  echo "✓ ㉝b 巢狀在本 repo 根之下的別票 worktree 的 crash 不觸發本 worktree 的看門狗（精確比對，不是純字首；LS-205 i1）"
else echo "✗ ㉝b 巢狀別票的 crash 被當成自己的（exit ${rc33b}）——字首比對誤判（i1 指出的回歸）" >&2; printf '%s\n' "$out33b" | sed 's/^/    /' >&2; fail=1; fi

# ㉞ CI（GITHUB_ACTIONS=true）不啟用看門狗；本機（清空）啟用並印一行說明
out34a=$(run_gate STUB_TEST_RC=0 GITHUB_ACTIONS=true)
out34b=$(run_gate STUB_TEST_RC=0)
if ! printf '%s' "$out34a" | grep -qF '看門狗啟用' && printf '%s' "$out34b" | grep -qF '看門狗啟用'; then
  echo "✓ ㉞ GITHUB_ACTIONS=true 不啟用看門狗；本機啟用並印出逾時／grace 設定"
else echo "✗ ㉞ 看門狗啟用條件不對（CI 應不啟用、本機應啟用）" >&2; printf '%s\n' "$out34a" | sed 's/^/    [CI] /' >&2; printf '%s\n' "$out34b" | sed 's/^/    [local] /' >&2; fail=1; fi

# ㉟ 逾時／grace 環境變數不是正整數 → fail loud（不靜默退回預設，也不會算出 0 秒立刻逾時）
out35=$(run_gate STUB_TEST_RC=0 PUSH_GATE_XCODEBUILD_TIMEOUT_MIN=abc); rc35=$?
out35b=$(run_gate STUB_TEST_RC=0 PUSH_GATE_CRASH_GRACE_SEC=0); rc35b=$?
if [ "$rc35" -ne 0 ] && printf '%s' "$out35" | grep -qF '須為正整數' && [ "$rc35b" -ne 0 ] && printf '%s' "$out35b" | grep -qF '須為正整數'; then
  echo "✓ ㉟ 逾時分鐘數非數字／grace 為 0 → 擋下並指出變數"
else echo "✗ ㉟ 非法的看門狗設定沒有被擋（exit ${rc35}／${rc35b}）" >&2; printf '%s\n' "$out35" | sed 's/^/    /' >&2; fail=1; fi


# ㊱（LS-205，LS-96 池項 37a390d0 (3)）：TERM 之後才 fork 的晚生孫行程也要被殺乾淨——wd-test-script.sh
# 在 WD_LATE_SPAWN 時收到 TERM 才 fork 一個新的 `sleep 120`、自己再多活 10 秒（比 wd_kill_tree 的
# TERM→KILL 等待窗最多 3 秒長，逾時後的 alive-check 迴圈會跑滿全部 6 次才進 KILL），這個晚生孫行程若
# 只用「送 TERM 前那份舊清單」去 KILL 就不會被殺到（mutation：拿掉 KILL 前重新收集子孫那行 → 紅）。
: > "$SHUTDOWN_LOG"
wd_pidfile36="$work/wd36.pid"; rm -f "$wd_pidfile36"
wd_late36="$work/wd36.late"; rm -f "$wd_late36"
t36=$(date +%s)
out36=$(run_gate HOME="$wd_home" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=3 \
  WD_HANG=1 WD_LATE_SPAWN="$wd_late36" WD_PID_FILE="$wd_pidfile36"); rc36=$?
el36=$(( $(date +%s) - t36 ))
wd_assert_aborted "㊱" "$rc36" "$el36" 25 "$wd_pidfile36" "$out36"
late_pid36=$(cat "$wd_late36" 2>/dev/null)
if [ -z "$late_pid36" ]; then
  echo "✗ ㊱ 沒讀到晚生孫行程的 pid（${wd_late36} 是空的？自測本身沒運作）" >&2
  printf '%s\n' "$out36" | sed 's/^/    /' >&2
  fail=1
else
  # kill -KILL 是非同步訊號，行程不會瞬間消失——輪詢至多 3 秒
  for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$late_pid36" 2>/dev/null || break; sleep 0.3; done
  if ! kill -0 "$late_pid36" 2>/dev/null; then
    echo "✓ ㊱ TERM 之後才 fork 的晚生孫行程（pid ${late_pid36}）被 KILL 前重新收集抓到、殺乾淨"
  else
    echo "✗ ㊱ 晚生孫行程（pid ${late_pid36}）沒被殺乾淨——KILL 前沒有重新收集子孫" >&2
    kill -KILL "$late_pid36" 2>/dev/null   # 測試自己收尾，不留一顆 sleep 120 在背景
    fail=1
  fi
fi

# ㊲（LS-205，LS-96 池項 37a390d0 (2)）：sim_lock_dir 若是被「非本次看門狗殺掉的行程」持有（例如巧合
#    搶到同一顆 UDID、正在跑 xcodebuild test 的另一支呼叫），逾時中止時這把「別人的」鎖必須原封不動
#    留著，不能因為看門狗自己中止了就順手 rm -rf（mutation：拿掉「holder 必須是被殺子孫」那段判斷、
#    只要 sim_lock_dir/holder 存在就一律回收 → 紅）。背景先用真正的 simulator-lock.sh 抓住
#    $SIMULATOR_LOCK_DIR（非本次 push-gate.sh 行程樹的子孫，是本檔案自己開的獨立行程）、放夠久，
#    讓 push-gate.sh 那次 xcodebuild test 呼叫在鎖外面排隊等到逾時；run_gate_keep_lock 不會在起跑前
#    清空這把鎖。
: > "$SHUTDOWN_LOG"
rm -rf "$SIMULATOR_LOCK_DIR"
bash "$work/simulator-lock.sh.real" --dir "$SIMULATOR_LOCK_DIR" -- sleep 10 &
foreign_pid37=$!
sleep 0.5   # 讓背景鎖先落地（holder 檔寫好）
foreign_holder_before=$(cat "$SIMULATOR_LOCK_DIR/holder" 2>/dev/null)
# STUB_TEST_SCRIPT／WD_HANG 不必帶——鎖被別人占走，push-gate.sh 這次的 xcodebuild test 呼叫從頭到尾
# 卡在等鎖那一步，根本沒機會執行到 xcodebuild（也就沒機會跑到 wd-test-script.sh）。
out37=$(run_gate_keep_lock HOME="$wd_home" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=3); rc37=$?
if [ "$rc37" -eq 124 ]; then echo "✓ ㊲ 看門狗中止 → exit 124（等鎖等到逾時，xcodebuild 從未真的跑起來）"; else echo "✗ ㊲ 應 exit 124（實得 ${rc37}）" >&2; printf '%s\n' "$out37" | sed 's/^/    /' >&2; fail=1; fi
if [ -d "$SIMULATOR_LOCK_DIR" ] && [ "$(cat "$SIMULATOR_LOCK_DIR/holder" 2>/dev/null)" = "$foreign_holder_before" ]; then
  echo "✓ ㊲ 別人持有、非本次看門狗子孫的鎖原封不動留著（holder 未變）"
else
  echo "✗ ㊲ 別人的鎖被誤收了（中止後 ${SIMULATOR_LOCK_DIR} 消失或 holder 變了）" >&2
  printf '%s\n' "$out37" | sed 's/^/    /' >&2
  fail=1
fi
kill "$foreign_pid37" 2>/dev/null; wait "$foreign_pid37" 2>/dev/null
rm -rf "$SIMULATOR_LOCK_DIR"

# ㊳（LS-205 R2；merge-review R1 i2）：㊲ 的外來 holder 是活著的（`sleep 10`），單靠「holder 是否
#    存活」這道防線就已經擋住誤收，測不出「holder 必須是被殺子孫」這個條件本身有沒有被鎖住
#    （reviewer 的 mutation M5：拿掉 `case " $wd_killed_pids "` 那段判斷、只留 `kill -0` 存活檢查，
#    ㊲ 仍全綠）。這裡讓 run_unit_tests 的 simulator-lock.sh 正常拿到鎖（holder＝真正的子孫 pid），
#    等它寫好 holder 檔之後，直接竄改檔案內容成一個**已死、且不是這次看門狗任何子孫**的 pid——
#    不透過 simulator-lock.sh 自己的 `mkdir`／`is_stale` 迴圈操作（那條路徑一旦偵測到死鎖會自己
#    搶先回收，測不到 push-gate.sh 自己的收尾邏輯），模擬「檢查那一刻 holder 檔內容已經不是本次
#    子孫寫的」這個 TOCTOU 情境。正確行為：這把鎖不屬於 wd_killed_pids 任何一員，即使已死也不該
#    被回收（不只看死活，還要看是不是自己殺的）。
: > "$SHUTDOWN_LOG"
( : ) & foreign_dead_pid38=$!
wait "$foreign_dead_pid38" 2>/dev/null   # 確保真的死透、已被 reap
wd_pidfile38="$work/wd38.pid"; rm -f "$wd_pidfile38"
rm -rf "$SIMULATOR_LOCK_DIR"
run_gate HOME="$wd_home" STUB_TEST_SCRIPT="$work/wd-test-script.sh" PUSH_GATE_XCODEBUILD_TIMEOUT_SEC=5 \
  WD_HANG=1 WD_PID_FILE="$wd_pidfile38" > "$work/out38.txt" 2>&1 &
gate_pid38=$!
holder_seen38=0
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  if [ -f "$SIMULATOR_LOCK_DIR/holder" ]; then holder_seen38=1; break; fi
  sleep 0.2
done
if [ "$holder_seen38" -eq 1 ]; then
  printf 'pid=%s\nstarted=%s\n' "$foreign_dead_pid38" "$(date +%s)" > "$SIMULATOR_LOCK_DIR/holder"
else
  echo "✗ ㊳ 沒等到 simulator-lock.sh 寫好 holder 檔，自測本身沒運作" >&2
  fail=1
fi
wait "$gate_pid38"; rc38=$?
out38=$(cat "$work/out38.txt" 2>/dev/null)
if [ "$rc38" -eq 124 ] && [ -d "$SIMULATOR_LOCK_DIR" ] && grep -qF "pid=${foreign_dead_pid38}" "$SIMULATOR_LOCK_DIR/holder" 2>/dev/null; then
  echo "✓ ㊳ holder 檔被竄改成已死、非本次子孫的 pid 後仍不回收（LS-205 i2：holder 必須是被殺子孫，不是只看死活）"
else
  echo "✗ ㊳ 已死但非本次子孫的 holder 被誤收（exit ${rc38}；i2 的 mutation 未被鎖住）" >&2
  printf '%s\n' "$out38" | sed 's/^/    /' >&2
  fail=1
fi
rm -rf "$SIMULATOR_LOCK_DIR"

# ---- ㊴（LS-209）：push-gate.sh 本機 best-effort 補跑一次 iPad 回歸測試——diff 檔名含 IPad／Regular
#        或改到某個 *IPadTests 類別對應的 SUT 才觸發；本機找不到「iPad Air 11-inch (M3)」→ ⚠ fail-open、
#        不擋 push；list-ipad-tests.sh 假身固定回 `LittleSproutUITests/FooIPadTests`（SUT 猜測名＝Foo）。
g checkout -q -b feature/LS-209-ipad-trigger origin/development
printf '99.9\n' > "$R/.xcode-version"
cat > "$R/scripts/gates/list-ipad-tests.sh" <<'STUB'
#!/bin/bash
printf 'LittleSproutUITests/FooIPadTests\n'
exit 0
STUB
chmod +x "$R/scripts/gates/list-ipad-tests.sh"
ipad_udid=$(printf 'ABCDEF01-2345-6789-ABCD-%012d' "$$")   # 真的 UDID 一律是 8-4-4-4-12 十六進位格式；不能用非此形狀的假名（見下方 ㊴(a) 抓到的 bug）
printf '%s\t%s\n' "iPad Air 11-inch (M3)" "$ipad_udid" >> "$db"
test_log34="$work/test-log-34.txt"

# (a) diff 檔名含 IPad → 觸發，xcodebuild 有被叫去跑 iPad destination＋-only-testing:LittleSproutUITests/FooIPadTests
mkdir -p "$R/LittleSproutUITests"
echo 'struct Dummy {}' > "$R/LittleSproutUITests/SomethingIPadTests.swift"
g add LittleSproutUITests/SomethingIPadTests.swift; g commit -qm 'test: LS-209 demo ipad filename diff'
: > "$test_log34"
out34a=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
if grep -qF "id=${ipad_udid}" "$test_log34" && grep -qF 'LittleSproutUITests/FooIPadTests' "$test_log34"; then
  echo "✓ ㊴(a) diff 檔名含 IPad → 本機 iPad 測試被呼叫（正確 destination＋-only-testing）"
else
  echo "✗ ㊴(a) diff 含 IPad 檔名卻沒有正確呼叫本機 iPad 測試" >&2
  printf '%s\n' "$out34a" | sed 's/^/    /' >&2; cat "$test_log34" | sed 's/^/    log: /' >&2
  fail=1
fi

# (b) diff 只碰 SUT（Foo.swift，list-ipad-tests.sh 假身回的 FooIPadTests 去掉字尾；刻意放在 Services/ 而非
#     Features/，避免混進既有的點擊目標 gate 觸發、汙染本案例只想驗的東西）→ 同樣觸發
g checkout -q -b feature/LS-209-ipad-sut origin/development
printf '99.9\n' > "$R/.xcode-version"
mkdir -p "$R/LittleSprout/Services"
echo 'struct Foo {}' > "$R/LittleSprout/Services/Foo.swift"
g add LittleSprout/Services/Foo.swift; g commit -qm 'feat: LS-209 demo ipad sut diff'
: > "$test_log34"
out34b=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
if grep -qF "id=${ipad_udid}" "$test_log34"; then
  echo "✓ ㊴(b) diff 只碰 SUT（Foo.swift，非 IPad／Regular 檔名）→ 仍觸發本機 iPad 測試（SUT 猜測命中）"
else
  echo "✗ ㊴(b) diff 碰 SUT 卻沒有觸發本機 iPad 測試" >&2
  printf '%s\n' "$out34b" | sed 's/^/    /' >&2
  fail=1
fi

# (c) diff 只碰無關檔案（Services/）→ 不觸發
g checkout -q -b feature/LS-209-ipad-unrelated origin/development
printf '99.9\n' > "$R/.xcode-version"
mkdir -p "$R/LittleSprout/Services"
echo 'struct Bar {}' > "$R/LittleSprout/Services/Bar.swift"
g add LittleSprout/Services/Bar.swift; g commit -qm 'feat: LS-209 demo ipad unrelated diff'
: > "$test_log34"
out34c=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
if grep -qF "id=${ipad_udid}" "$test_log34"; then
  echo "✗ ㊴(c) diff 只碰無關檔案卻仍觸發本機 iPad 測試（觸發條件過寬）" >&2
  printf '%s\n' "$out34c" | sed 's/^/    /' >&2; fail=1
else
  echo "✓ ㊴(c) diff 只碰無關檔案（Services/）→ 不觸發本機 iPad 測試"
fi

# (d) 觸發但本機找不到「iPad Air 11-inch (M3)」→ ⚠ fail-open、不擋 push（暫時把它從 $db 移除）
g checkout -q feature/LS-209-ipad-trigger
grep -vF "iPad Air 11-inch (M3)" "$db" > "$db.tmp" && mv "$db.tmp" "$db"
: > "$test_log34"
out34d=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
rc34d=$?
if [ "$rc34d" -eq 0 ] && ! grep -qF 'iPad' "$test_log34" && printf '%s' "$out34d" | grep -qF '⚠ push gate：本機找不到「iPad Air 11-inch (M3)」'; then
  echo "✓ ㊴(d) 本機沒有 iPad 模擬器 → 印 ⚠ fail-open、不呼叫 xcodebuild、整體仍 exit 0（不擋 push）"
else
  echo "✗ ㊴(d) 本機無 iPad 模擬器時應 fail-open（實得 exit ${rc34d}）" >&2
  printf '%s\n' "$out34d" | sed 's/^/    /' >&2
  fail=1
fi
printf '%s\t%s\n' "iPad Air 11-inch (M3)" "$ipad_udid" >> "$db"   # 還原，避免影響本節之後（若有）的案例

# (e)（LS-211 I-a，來源 LS-96 池項 edbc460c；取代 merge-review R1 m3 舊案）：本機共用／demo 常駐機
#     若剛好叫 qa-*-iPadAir11M3／demo-*-iPadAir11M3 這類 slug 名稱，不算本票（或主 checkout）專屬
#     機——不該被這段 best-effort 拉去跑，會跟其他 agent／QA 手上正在用的機器互踩。$db 只有這種
#     共用機命名時應該 fail-open（找不到專屬機），而不是誤判命中。
grep -vF "iPad Air 11-inch (M3)" "$db" > "$db.tmp" && mv "$db.tmp" "$db"
qa_ipad_udid="ABCDEF01-2345-6789-ABCD-999900000000"
printf '%s\t%s\n' "qa-test-iPadAir11M3" "$qa_ipad_udid" >> "$db"
: > "$test_log34"
out34e=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
if grep -qF "id=${qa_ipad_udid}" "$test_log34"; then
  echo "✗ ㊴(e) qa-test-iPadAir11M3 是共用／demo 常駐機命名，不該被命中（實得被呼叫）——I-a 排除失效" >&2
  printf '%s\n' "$out34e" | sed 's/^/    /' >&2; cat "$test_log34" | sed 's/^/    log: /' >&2
  fail=1
elif printf '%s' "$out34e" | grep -qF '本機找不到「iPad Air 11-inch (M3)」'; then
  echo "✓ ㊴(e) LS-211 I-a：本機唯一機是 qa-test-iPadAir11M3（共用機命名）→ 正確排除、fail-open"
else
  echo "✗ ㊴(e) 應該 fail-open 印找不到訊息（實得未呼叫但訊息不對）" >&2
  printf '%s\n' "$out34e" | sed 's/^/    /' >&2; fail=1
fi

# (e2)（LS-211 I-a）：本票（分支 feature/LS-209-ipad-trigger → 票號 LS-209）專屬機命名
# `LS-209-iPadAir11M3`（同 :349 iPhone 專屬機判定的同一套慣例）應該被命中。
ticket_ipad_udid="ABCDEF01-2345-6789-ABCD-999900000001"
printf '%s\t%s\n' "LS-209-iPadAir11M3" "$ticket_ipad_udid" >> "$db"
: > "$test_log34"
out34e2=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
if grep -qF "id=${ticket_ipad_udid}" "$test_log34"; then
  echo "✓ ㊴(e2) LS-211 I-a：本票專屬機叫 LS-209-iPadAir11M3 → 正確命中、呼叫本機 iPad 測試"
else
  echo "✗ ㊴(e2) 應該命中本票專屬機 LS-209-iPadAir11M3（實得未呼叫或呼叫到錯的 UDID）" >&2
  printf '%s\n' "$out34e2" | sed 's/^/    /' >&2; cat "$test_log34" | sed 's/^/    log: /' >&2
  fail=1
fi
# (e3) mutation（LS-211 I-a）：拿掉排除判準（強制 next 恆不觸發）→ qa-test-iPadAir11M3 這台共用機
# 命名的負樣本應該改判「有被呼叫」，證明 (e) 的 fail-open 是這段排除判準造成的。
mut_ia="$work/push-gate.no-ipad-exclude.sh"
sed 's/if (!is_default && !is_ticket && !is_main) next/if (0) next/' "$gate_src" > "$mut_ia"
if grep -q 'if (0) next' "$mut_ia"; then echo "✓ ㊴(e3) mutant 確實已拿掉排除判準"; else echo "✗ ㊴(e3) mutant 改判準失敗（負控本身無效）" >&2; fail=1; fi
grep -vF "iPad Air 11-inch (M3)" "$db" > "$db.tmp" && mv "$db.tmp" "$db"
printf '%s\t%s\n' "qa-test-iPadAir11M3" "$qa_ipad_udid" >> "$db"
cp "$mut_ia" "$R/scripts/gates/push-gate.sh"
: > "$test_log34"
out34e3=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
if grep -qF "id=${qa_ipad_udid}" "$test_log34"; then
  echo "✓ ㊴(e3) mutant（拿掉排除判準）：qa-test-iPadAir11M3 改判有被呼叫——確認排除判準是 (e) fail-open 的原因"
else
  echo "✗ ㊴(e3) mutant 應該呼叫到 qa-test-iPadAir11M3（實得未呼叫）" >&2
  printf '%s\n' "$out34e3" | sed 's/^/    /' >&2; fail=1
fi
cp "$gate_src" "$R/scripts/gates/push-gate.sh"   # 還原成真的 push-gate.sh
grep -vF "qa-test-iPadAir11M3" "$db" > "$db.tmp" && mv "$db.tmp" "$db"
grep -vF "LS-209-iPadAir11M3" "$db" > "$db.tmp" && mv "$db.tmp" "$db"
printf '%s\t%s\n' "iPad Air 11-inch (M3)" "$ipad_udid" >> "$db"   # 還原

# merge-review R1 m2：iPad best-effort 這段本輪起也包進 wd_run 看門狗（同 unit tests 那段）——沒包之前
# UI test 掛住／宿主 crash 會無限卡在 git push。驗法：wd_run 每次被呼叫都會印「unit tests 看門狗啟用」
# 這行（同一支共用函式、訊息文字不分是包 unit tests 還是 iPad best-effort），(a) 觸發時應該看到兩次
# （一次包 run_unit_tests、一次包 run_ipad_best_effort），不是只有一次。
: > "$test_log34"
out34f=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
n_wd=$(printf '%s\n' "$out34f" | grep -c '看門狗啟用')
if [ "$n_wd" -eq 2 ]; then
  echo "✓ ㊴(m2) iPad best-effort 已包進 wd_run 看門狗——「看門狗啟用」印兩次（unit tests＋iPad best-effort 各一次）"
else
  echo "✗ ㊴(m2) 應該看到兩次「看門狗啟用」（unit tests＋iPad best-effort），實得 ${n_wd} 次" >&2
  printf '%s\n' "$out34f" | sed 's/^/    /' >&2
  fail=1
fi

# mutation：拿掉整段 iPad best-effort 區塊（awk 用 list-ipad-tests.sh 呼叫行到下一個 fi 的字面邊界不穩，
# 改用「拿掉 ipad_trigger 判定」這個精準單行 mutation：把觸發條件恆假）→ (a) 的正樣本必須變綠（不再呼叫）
mut_noipad="$work/push-gate.no-ipad-trigger.sh"
sed 's/if \[ "\$ipad_trigger" -eq 1 \]; then/if false; then/' "$gate_src" > "$mut_noipad"
if grep -q 'if false; then' "$mut_noipad"; then echo "✓ ㊴ mutant 確實已改判準（ipad_trigger 恆假）"; else echo "✗ ㊴ mutant 改判準失敗（負控本身無效）" >&2; fail=1; fi
cp "$mut_noipad" "$R/scripts/gates/push-gate.sh"
g checkout -q feature/LS-209-ipad-trigger
: > "$test_log34"
out34m=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log34")
if grep -qF 'iPad' "$test_log34"; then
  echo "✗ ㊴ mutant 應該不再呼叫本機 iPad 測試（實得有呼叫）" >&2; printf '%s\n' "$out34m" | sed 's/^/    /' >&2; fail=1
else
  echo "✓ ㊴ mutant：拿掉 ipad_trigger 判定後，(a) 的正樣本消失（判定確實是原因）"
fi
cp "$gate_src" "$R/scripts/gates/push-gate.sh"   # 還原成真的 push-gate.sh，收工

# ---- ㊵（LS-236 R2，merge-review R1 F1）：push-gate.sh 兩個呼叫 stale-xcodebuild-check.sh 的呼叫點
#      （:354 對 sim_udid、:688 對 ipad_udid）本身要有機械保護——R1 reviewer 重放：刪掉這兩行仍
#      96/96 全綠，票文驗收要的「殘留 xcodebuild 存在時 push-gate 拒跑（原文）」從未在任何自測裡真的
#      印出過。此區塊承接 ㊴ 的既有狀態（`$R` 仍在 `feature/LS-209-ipad-trigger` 分支、diff 已含
#      IPad 檔名觸發、`$ipad_udid` 已知、`list-ipad-tests.sh` 假身固定回 FooIPadTests），不必重建。----

# (a) sim_udid 有殘留 xcodebuild（無鎖）→ push-gate exit 2、印警告、完全沒跑到 xcodebuild test
#     （TEST_LOG 應為空——`run_unit_tests` 從未被呼叫，不是跑了又被別的機制擋下）
test_log35a="$work/test-log-35a.txt"; : > "$test_log35a"
printf '9001\t00:00:10\txcodebuild test -destination platform=iOS Simulator,id=%s\n' "$ded_udid" > "$STUB_STALE_PS_DB"
out35a=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log35a"); rc35a=$?
: > "$STUB_STALE_PS_DB"
if [ "$rc35a" -eq 2 ] && printf '%s' "$out35a" | grep -qF '⚠ 殘留 xcodebuild' && [ ! -s "$test_log35a" ]; then
  echo "✓ ㊵(a) sim_udid 有殘留 xcodebuild → push-gate exit 2、印警告、完全沒跑到 xcodebuild test"
else
  echo "✗ ㊵(a) 應 exit 2、印警告、且 test_log 全空（實得 exit ${rc35a}，test_log：$(cat "$test_log35a" 2>/dev/null || echo 無)）" >&2
  printf '%s\n' "$out35a" | sed 's/^/    /' >&2; fail=1
fi

# (b) mutation：刪掉 :354 那行呼叫 → (a) 的紅樣本必須變綠（xcodebuild test 真的被跑到）
mut35b="$work/push-gate.no-sim-udid-stale-check.sh"
sed '/bash "\$(git rev-parse --show-toplevel)\/scripts\/gates\/stale-xcodebuild-check\.sh" "\$sim_udid" "\$sim_lock_dir"/d' "$gate_src" > "$mut35b"
if grep -qF '"$sim_udid" "$sim_lock_dir"' "$mut35b"; then
  echo "✗ ㊵(b) mutate：刪除呼叫行失敗，負控本身無效" >&2; fail=1
else
  echo "✓ ㊵(b) mutate：確認已刪除 push-gate.sh:354 呼叫 stale-xcodebuild-check.sh 那行"
fi
cp "$mut35b" "$R/scripts/gates/push-gate.sh"
test_log35b="$work/test-log-35b.txt"; : > "$test_log35b"
printf '9001\t00:00:10\txcodebuild test -destination platform=iOS Simulator,id=%s\n' "$ded_udid" > "$STUB_STALE_PS_DB"
outm35b=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log35b"); rcm35b=$?
: > "$STUB_STALE_PS_DB"
cp "$gate_src" "$R/scripts/gates/push-gate.sh"
if [ "$rcm35b" -eq 0 ] && grep -qF "id=${ded_udid}" "$test_log35b"; then
  echo "✓ ㊵(b) mutant（刪掉 :354 呼叫）：(a) 的紅樣本改判成 exit 0、xcodebuild test 真的被跑到——證明該呼叫是這裡在擋"
else
  echo "✗ ㊵(b) mutant 未如預期翻轉（實得 exit ${rcm35b}）" >&2; printf '%s\n' "$outm35b" | sed 's/^/    /' >&2; fail=1
fi

# (c) ipad_udid 有殘留 xcodebuild → 主測試（sim_udid）照跑，但 iPad best-effort 段被擋，整體 exit 2
test_log35c="$work/test-log-35c.txt"; : > "$test_log35c"
printf '9002\t00:00:10\txcodebuild test -destination platform=iOS Simulator,id=%s\n' "$ipad_udid" > "$STUB_STALE_PS_DB"
out35c=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log35c"); rc35c=$?
: > "$STUB_STALE_PS_DB"
if [ "$rc35c" -eq 2 ] && printf '%s' "$out35c" | grep -qF '⚠ 殘留 xcodebuild' \
  && grep -qF "id=${ded_udid}" "$test_log35c" && ! grep -qF "id=${ipad_udid}" "$test_log35c"; then
  echo "✓ ㊵(c) ipad_udid 有殘留 xcodebuild → 主測試照跑，iPad best-effort 測試被擋（整體 exit 2）"
else
  echo "✗ ㊵(c) 應 exit 2、主測試跑了但 iPad 測試沒跑（實得 exit ${rc35c}）" >&2
  printf '%s\n' "$out35c" | sed 's/^/    /' >&2; cat "$test_log35c" | sed 's/^/    log: /' >&2; fail=1
fi

# (d) mutation：刪掉 :688 那行呼叫 → (c) 的紅樣本必須變綠（iPad 測試真的被跑到，即使有殘留）
mut35d="$work/push-gate.no-ipad-udid-stale-check.sh"
sed '/bash "\$(git rev-parse --show-toplevel)\/scripts\/gates\/stale-xcodebuild-check\.sh" "\$ipad_udid" "\$sim_lock_dir"/d' "$gate_src" > "$mut35d"
if grep -qF '"$ipad_udid" "$sim_lock_dir"' "$mut35d"; then
  echo "✗ ㊵(d) mutate：刪除呼叫行失敗，負控本身無效" >&2; fail=1
else
  echo "✓ ㊵(d) mutate：確認已刪除 push-gate.sh:688 呼叫 stale-xcodebuild-check.sh 那行"
fi
cp "$mut35d" "$R/scripts/gates/push-gate.sh"
test_log35d="$work/test-log-35d.txt"; : > "$test_log35d"
printf '9002\t00:00:10\txcodebuild test -destination platform=iOS Simulator,id=%s\n' "$ipad_udid" > "$STUB_STALE_PS_DB"
outm35d=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log35d"); rcm35d=$?
: > "$STUB_STALE_PS_DB"
cp "$gate_src" "$R/scripts/gates/push-gate.sh"
if [ "$rcm35d" -eq 0 ] && grep -qF "id=${ipad_udid}" "$test_log35d"; then
  echo "✓ ㊵(d) mutant（刪掉 :688 呼叫）：(c) 的紅樣本改判成 exit 0、iPad test 真的被跑到——證明該呼叫是這裡在擋"
else
  echo "✗ ㊵(d) mutant 未如預期翻轉（實得 exit ${rcm35d}）" >&2; printf '%s\n' "$outm35d" | sed 's/^/    /' >&2; fail=1
fi

# (e) detect-simulator.sh 回傳 exit 2（自己偵測到殘留）時，push-gate.sh 應原樣轉發，不吞成泛用
#     「模擬器偵測失敗」（:311-318 的 `if dest=$(...); then :; else ds_rc=$?; [ "$ds_rc" = 2 ] && exit 2; ...`）
cat > "$R/scripts/gates/detect-simulator.sh" <<'DSFAKE'
#!/bin/bash
echo "⚠ 殘留 xcodebuild（假身：detect-simulator.sh 自己偵測到的）" >&2
exit 2
DSFAKE
chmod +x "$R/scripts/gates/detect-simulator.sh"
out35e=$(run_gate STUB_TEST_RC=0); rc35e=$?
cat > "$R/scripts/gates/detect-simulator.sh" <<EOF
#!/bin/bash
printf 'platform=iOS Simulator,id=%s\n' "\${FAKE_DEST_UDID:-$ded_udid}"
EOF
chmod +x "$R/scripts/gates/detect-simulator.sh"
if [ "$rc35e" -eq 2 ] && printf '%s' "$out35e" | grep -qF '假身：detect-simulator.sh 自己偵測到的' \
  && ! printf '%s' "$out35e" | grep -qF '模擬器偵測失敗'; then
  echo "✓ ㊵(e) detect-simulator.sh 回傳 exit 2 → push-gate 原樣轉發（exit 2、原始訊息保留、不吞成泛用「模擬器偵測失敗」）"
else
  echo "✗ ㊵(e) 應原樣轉發 exit 2（實得 exit ${rc35e}）" >&2; printf '%s\n' "$out35e" | sed 's/^/    /' >&2; fail=1
fi

# ============================================================
# ㊶ LS-306 A1／A2：同 tree 快取（步驟 2 全綠後寫標記、同 tree 第二次跳過、tree 變不跳、過期不跳、
#    LS_PUSH_GATE_NO_CACHE=1 不跳）＋開始前的進度句。快取標記寫在 $R/.git/ls-push-gate/<tree-sha>
#    （合成 repo 是一般 git repo，--git-common-dir 就是 .git）。用 has()（selftest-helpers.sh）比對
#    子字串，不自定 has()（LS-301）；沿用本檔既有「echo ✓／✗＋fail=1」報告慣例（不用共用庫的
#    ok()／fail()——那兩個函式各自更新自己的 selftest_helpers_n／_fail，不是本檔案檔尾判定用的
#    $fail，混用會讓這裡新增的樣本紅了也不會反映在最終 exit code 上）。
# ============================================================
cache_dir="$R/.git/ls-push-gate"
rm -rf "$cache_dir"   # 先清掉前面 ①～㊵ 各案例在同一份 $R 上可能已經留下的標記，確保下面從乾淨狀態起跑

# (a) 第一次（cache miss）：真的跑 xcodebuild test，印進度句（LS-306 A2），不印「跳過（快取」
test_log36a="$work/test-log-36a.txt"; : > "$test_log36a"
out36a=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log36a" LS_PUSH_GATE_NO_CACHE=0)
if [ -s "$test_log36a" ] && has "$out36a" '→ push gate：unit tests 開始（' \
   && ! has "$out36a" '跳過（快取'; then
  echo "✓ ㊶a 第一次（cache miss）：xcodebuild test 真的被跑到＋印出進度句（LS-306 A2）"
else
  echo "✗ ㊶a 第一次應真的跑測試＋印進度句（實得 TEST_LOG=$(cat "$test_log36a" 2>/dev/null)）" >&2
  printf '%s\n' "$out36a" | sed 's/^/    /' >&2; fail=1
fi

# (b) 同一個 tree 第二次：cache hit——xcodebuild test 完全沒被呼叫（TEST_LOG 仍空）、也沒有新的
#     shutdown 呼叫（整段被跳過，根本沒進到模擬器偵測），輸出印「跳過（快取」
test_log36b="$work/test-log-36b.txt"; : > "$test_log36b"
: > "$SHUTDOWN_LOG"
out36b=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log36b" LS_PUSH_GATE_NO_CACHE=0)
if [ ! -s "$test_log36b" ] && [ ! -s "$SHUTDOWN_LOG" ] && has "$out36b" '跳過（快取'; then
  echo "✓ ㊶b 同一 tree 第二次：cache hit，xcodebuild test／模擬器 shutdown 都沒被呼叫，印「跳過（快取」"
else
  echo "✗ ㊶b 同一 tree 第二次應完全跳過（實得 TEST_LOG=$(cat "$test_log36b" 2>/dev/null)、SHUTDOWN_LOG=$(cat "$SHUTDOWN_LOG" 2>/dev/null)）" >&2
  printf '%s\n' "$out36b" | sed 's/^/    /' >&2; fail=1
fi

# (c) tree 變了（commit 一個新內容）：不跳，真的重跑
echo "ls306-$$" >> "$R/f.txt"; g add f.txt; g commit -qm 'chore: LS-0 change tree for LS-306 ㊶c'
test_log36c="$work/test-log-36c.txt"; : > "$test_log36c"
out36c=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log36c" LS_PUSH_GATE_NO_CACHE=0)
if [ -s "$test_log36c" ] && ! has "$out36c" '跳過（快取'; then
  echo "✓ ㊶c tree 變了（新 commit）：不採信舊 tree 的快取，真的重跑"
else
  echo "✗ ㊶c tree 變了應重跑（實得 TEST_LOG=$(cat "$test_log36c" 2>/dev/null)）" >&2
  printf '%s\n' "$out36c" | sed 's/^/    /' >&2; fail=1
fi

# (d) LS_PUSH_GATE_NO_CACHE=1：即使同一個 tree（㊶c 剛寫入的快取）也強制重跑
test_log36d="$work/test-log-36d.txt"; : > "$test_log36d"
out36d=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log36d" LS_PUSH_GATE_NO_CACHE=1)
if [ -s "$test_log36d" ] && ! has "$out36d" '跳過（快取'; then
  echo "✓ ㊶d LS_PUSH_GATE_NO_CACHE=1：同 tree 也強制重跑，不看快取"
else
  echo "✗ ㊶d NO_CACHE 應強制重跑（實得 TEST_LOG=$(cat "$test_log36d" 2>/dev/null)）" >&2
  printf '%s\n' "$out36d" | sed 's/^/    /' >&2; fail=1
fi

# (e) 標記過期（24h）：把 ㊶c／㊶d 留下的那份同 tree 標記的 mtime 改成很久以前，同一個 tree 也不採信
cache_key36=$(g rev-parse 'HEAD^{tree}')
if [ ! -f "$cache_dir/$cache_key36" ]; then
  echo "✗ ㊶e 前置條件失敗：找不到 tree ${cache_key36} 的快取標記，過期測試無法成立" >&2; fail=1
else
  touch -t 202001010000 "$cache_dir/$cache_key36"
  test_log36e="$work/test-log-36e.txt"; : > "$test_log36e"
  out36e=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log36e" LS_PUSH_GATE_NO_CACHE=0)
  if [ -s "$test_log36e" ] && ! has "$out36e" '跳過（快取'; then
    echo "✓ ㊶e 標記過期（24h）：同一 tree 也不採信，真的重跑"
  else
    echo "✗ ㊶e 過期標記應重跑（實得 TEST_LOG=$(cat "$test_log36e" 2>/dev/null)）" >&2
    printf '%s\n' "$out36e" | sed 's/^/    /' >&2; fail=1
  fi
fi

# ㊶ mutation：把快取讀取判斷條件其中一個子句（LS_PUSH_GATE_NO_CACHE 這個 test）強制改成恆假，讓
# 整個 `&&` 判斷恆假 → 同一個 tree 第二次不再跳過（改回真的重跑），證明 ㊶b 的「跳過」確由這段
# 判斷造成，不是巧合。
mut36=$(mktemp -d)
anchor36='[ "${LS_PUSH_GATE_NO_CACHE:-0}" != 1 ]'
if ! grep -qF "$anchor36" "$gate_src"; then
  echo "✗ ㊶ mutation 錨點（快取判斷條件）不在 push-gate.sh，mutation 測試無法成立：${anchor36}" >&2; fail=1
else
  sed "s/$(printf '%s' "$anchor36" | sed 's/[.[\*^$]/\\&/g')/[ 1 = 0 ]/" "$gate_src" > "$mut36/push-gate.sh"
  if diff -q "$gate_src" "$mut36/push-gate.sh" >/dev/null 2>&1; then
    echo '✗ ㊶ mutant 與原始檔完全相同（sed 未命中，mutation 測試本身無效）' >&2; fail=1
  else
    cp "$mut36/push-gate.sh" "$R/scripts/gates/push-gate.sh"
    rm -rf "$cache_dir"
    test_log36m1="$work/test-log-36m1.txt"; : > "$test_log36m1"
    run_gate STUB_TEST_RC=0 TEST_LOG="$test_log36m1" LS_PUSH_GATE_NO_CACHE=0 >/dev/null   # 建一次快取標記（mutant 底下這步仍會執行、仍會寫入——只有讀取判斷被改壞）
    test_log36m2="$work/test-log-36m2.txt"; : > "$test_log36m2"
    out36m=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log36m2" LS_PUSH_GATE_NO_CACHE=0)
    cp "$gate_src" "$R/scripts/gates/push-gate.sh"
    if [ -s "$test_log36m2" ] && ! has "$out36m" '跳過（快取'; then
      echo "✓ ㊶ mutant：拿掉快取判斷條件後，同一 tree 第二次不再跳過、真的重跑（原本 ㊶b 的跳過確由這段判斷造成）"
    else
      echo "✗ ㊶ mutant 應讓同 tree 第二次也重跑（實得 TEST_LOG=$(cat "$test_log36m2" 2>/dev/null)）" >&2
      printf '%s\n' "$out36m" | sed 's/^/    /' >&2; fail=1
    fi
  fi
fi
rm -rf "$mut36" "$cache_dir"

# ============================================================
# ㊷ LS-358：LS_PUSH_GATE_CACHE_ONLY=1（scripts/ops/push-gate-wait.sh --confirm 專用）——快取未命中不跑
#    unit tests、印「快取未命中」exit 4；命中照常秒過 exit 0。另驗進度句依呼叫路徑分流（merge-review i1）：
#    PUSH_GATE_VIA_PRE_PUSH=1（.githooks/pre-push）印「中止這次 push」，其餘路徑指向 push-gate-wait.sh。
# ============================================================
rm -rf "$cache_dir"
test_log37a="$work/test-log-37a.txt"; : > "$test_log37a"
out37a=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log37a" LS_PUSH_GATE_NO_CACHE=0 LS_PUSH_GATE_CACHE_ONLY=1); rc37a=$?
if [ "$rc37a" -eq 4 ] && [ ! -s "$test_log37a" ] && has "$out37a" '快取未命中' && ! has "$out37a" 'unit tests 開始'; then
  echo "✓ ㊷a CACHE_ONLY＋快取未命中：exit 4、印「快取未命中」、xcodebuild test 沒被呼叫"
else
  echo "✗ ㊷a CACHE_ONLY＋快取未命中應 exit 4 且不跑測試（實得 exit ${rc37a}、TEST_LOG=$(cat "$test_log37a" 2>/dev/null)）" >&2
  printf '%s\n' "$out37a" | sed 's/^/    /' >&2; fail=1
fi
out37c=$(run_gate STUB_TEST_RC=0 LS_PUSH_GATE_NO_CACHE=0 PUSH_GATE_VIA_PRE_PUSH=1)   # 同時建快取
if has "$out37c" 'unit tests 開始（' && has "$out37c" '中止這次 push' && has "$out37c" 'push-gate-wait.sh'; then
  echo "✓ ㊷c pre-push 路徑快取未命中：進度句要求中止這次 push、改跑 push-gate-wait.sh"
else
  echo "✗ ㊷c pre-push 路徑進度句應含「中止這次 push」與 push-gate-wait.sh" >&2
  printf '%s\n' "$out37c" | sed 's/^/    /' >&2; fail=1
fi
test_log37b="$work/test-log-37b.txt"; : > "$test_log37b"
out37b=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log37b" LS_PUSH_GATE_NO_CACHE=0 LS_PUSH_GATE_CACHE_ONLY=1); rc37b=$?
if [ "$rc37b" -eq 0 ] && [ ! -s "$test_log37b" ] && has "$out37b" '跳過（快取'; then
  echo "✓ ㊷b CACHE_ONLY＋快取命中（㊷c 剛寫入）：exit 0、印「跳過（快取」、不跑測試"
else
  echo "✗ ㊷b CACHE_ONLY＋快取命中應 exit 0（實得 exit ${rc37b}）" >&2
  printf '%s\n' "$out37b" | sed 's/^/    /' >&2; fail=1
fi
rm -rf "$cache_dir"
out37d=$(run_gate STUB_TEST_RC=0 LS_PUSH_GATE_NO_CACHE=0)
if has "$out37d" 'unit tests 開始（' && has "$out37d" 'push-gate-wait.sh 分段等待' && ! has "$out37d" '中止這次 push'; then
  echo "✓ ㊷d 非 pre-push 路徑：進度句指向 push-gate-wait.sh 分段等待、不叫人中止"
else
  echo "✗ ㊷d 非 pre-push 路徑進度句應指向 push-gate-wait.sh 分段等待、不含「中止這次 push」" >&2
  printf '%s\n' "$out37d" | sed 's/^/    /' >&2; fail=1
fi
# ㊷ mutation：拿掉 CACHE_ONLY 那段 → ㊷a 的情境改成真的跑 xcodebuild test（證明 exit 4 由那段造成）
mut37=$(mktemp -d)
anchor37='if [ "${LS_PUSH_GATE_CACHE_ONLY:-0}" = 1 ]; then'
if ! grep -qF "$anchor37" "$gate_src"; then
  echo "✗ ㊷ mutation 錨點不在 push-gate.sh：${anchor37}" >&2; fail=1
else
  sed "s/$(printf '%s' "$anchor37" | sed 's/[.[\*^$]/\\&/g')/if false; then/" "$gate_src" > "$mut37/push-gate.sh"
  if diff -q "$gate_src" "$mut37/push-gate.sh" >/dev/null 2>&1; then
    echo '✗ ㊷ mutant 與原始檔完全相同（sed 未命中）' >&2; fail=1
  else
    cp "$mut37/push-gate.sh" "$R/scripts/gates/push-gate.sh"
    rm -rf "$cache_dir"
    test_log37m="$work/test-log-37m.txt"; : > "$test_log37m"
    out37m=$(run_gate STUB_TEST_RC=0 TEST_LOG="$test_log37m" LS_PUSH_GATE_NO_CACHE=0 LS_PUSH_GATE_CACHE_ONLY=1); rc37m=$?
    cp "$gate_src" "$R/scripts/gates/push-gate.sh"
    if [ "$rc37m" -eq 0 ] && [ -s "$test_log37m" ]; then
      echo "✓ ㊷ mutant：拿掉 CACHE_ONLY 判斷後，快取未命中改成真的跑 xcodebuild test（exit ${rc37m}）——㊷a 的 exit 4 確由那段造成"
    else
      echo "✗ ㊷ mutant 應真的跑測試（實得 exit ${rc37m}、TEST_LOG=$(cat "$test_log37m" 2>/dev/null)）" >&2
      printf '%s\n' "$out37m" | sed 's/^/    /' >&2; fail=1
    fi
  fi
fi
rm -rf "$mut37" "$cache_dir"

# ============================================================
# ㊸ LS-477（Android 前置 A3）：三段路徑選擇（iOS／Android／契約）與 Android 段行為
#    - 純 android/**（＋釘住檔）→ Android 段跑、SwiftLint／xcodegen 漂移／xcodebuild 全跳過
#    - 純 iOS → 行為不變、Android 段不進
#    - 含 supabase/** 或 docs/API.md → 段落摘要標契約對帳執行
#    - Android 段：釘住檔缺即紅；env 不齊（android-env-check exit 3）→ 醒目 ⚠⚠⚠ 略過、不擋；齊了 → 跑
#      `./gradlew ktlintCheck detekt :app:testDebugUnitTest :core-supabase:testDebugUnitTest`；Gradle 紅 → push gate 紅；
#      同 tree 快取／CACHE_ONLY 語意同步驟 2
#    環境一律夾具：android-env-check.sh 換成可控假身（它本身另有 android-env-check.test.sh），`android/gradlew` 假身記參數。
#    mutation：把 skip_android_steps=1 的賦值改成 0 → 純 iOS 案例必須轉成「Gradle 被叫到」。
# ============================================================
g checkout -q -b base-android-43 origin/development
mkdir -p "$R/android"
cat > "$R/android/gradlew" <<'STUB'
#!/bin/bash
printf 'cwd=%s args=%s serial=%s\n' "$(basename "$PWD")" "$*" "${ANDROID_SERIAL:-}" >> "${ANDROID_GRADLE_LOG:?ANDROID_GRADLE_LOG 未設定}"
case "$*" in *connectedDebugAndroidTest*) exit "${STUB_CONNECTED_RC:-0}" ;; esac
exit "${STUB_GRADLE_RC:-0}"
STUB
chmod +x "$R/android/gradlew"
printf '17\n' > "$R/.jdk-version"; printf '36\n' > "$R/.android-api"; printf '8.14.5\n' > "$R/.gradle-version"
cat > "$R/scripts/gates/android-env-check.sh" <<'STUB'
#!/bin/bash
echo "${STUB_ANDROID_ENV_MSG:-✓ android-env：假身（齊）}"
exit "${STUB_ANDROID_ENV_RC:-0}"
STUB
# LS-478 R2 M1：Android 段新增三個外部腳本的假身（各自另有專屬自測）——48dp 登記對帳（預設綠）、detect-emulator（預設 exit 3＝本機沒
# emulator，所以 ㊸a～㊸j 既有案例的行為不變）、emulator-lock（記參數後執行 `--` 之後的命令）。
cat > "$R/scripts/gates/android-tap-target-registry-check.sh" <<'STUB'
#!/bin/bash
echo "${STUB_ANDROID_REGISTRY_MSG:-✓ android-tap-target-registry：假身}"
exit "${STUB_ANDROID_REGISTRY_RC:-0}"
STUB
cat > "$R/scripts/gates/detect-emulator.sh" <<'STUB'
#!/bin/bash
if [ "${1:-}" = "--stop" ]; then echo "stop" >> "${DETECT_LOG:-/dev/null}"; exit 0; fi
rc="${STUB_DETECT_RC:-3}"
if [ "$rc" -ne 0 ]; then echo "⚠ 假身 detect-emulator：本機沒有可用 emulator" >&2; exit "$rc"; fi
if [ "${STUB_DETECT_REUSE:-0}" = 1 ]; then echo "→ detect-emulator：選到 LS-477-Pixel8（emulator-5554，已在跑，重用）" >&2; else echo "→ detect-emulator：起機 LS-477-Pixel8" >&2; fi
echo "emulator: LS-477-Pixel8 emulator-5554 API 36（pinned 36）"
STUB
cat > "$R/scripts/ops/emulator-lock.sh" <<'STUB'
#!/bin/bash
echo "emulator-lock $*" >> "${LOCK_LOG:-/dev/null}"
while [ $# -gt 0 ] && [ "$1" != "--" ]; do shift; done
shift
exec "$@"
STUB
chmod +x "$R/scripts/gates/android-tap-target-registry-check.sh" "$R/scripts/gates/detect-emulator.sh" "$R/scripts/ops/emulator-lock.sh"
g add android .jdk-version .android-api .gradle-version scripts/gates/android-env-check.sh scripts/gates/android-tap-target-registry-check.sh scripts/gates/detect-emulator.sh scripts/ops/emulator-lock.sh
g commit -qm 'chore: LS-477 baseline android skeleton for segment tests'
g update-ref refs/remotes/origin/development HEAD

# 43a 純 android/**：Android 段跑（env 齊）、iOS 全跳過（連 xcodegen 漂移檢查——project.yml 以未追蹤檔模擬存在）
g checkout -q -b feature/LS-477-android-only origin/development
mkdir -p "$R/android/app/src"; echo 'class A' > "$R/android/app/src/A.kt"; g add android/app/src/A.kt; g commit -qm 'feat: LS-477 android only'
: > "$R/project.yml"
gl43a="$work/gradle-log-43a.txt"; : > "$gl43a"; tl43a="$work/test-log-43a.txt"; : > "$tl43a"; : > "$SHUTDOWN_LOG"
out43a=$(run_gate STUB_TEST_RC=0 TEST_LOG="$tl43a" ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0); rc43a=$?
rm -f "$R/project.yml"
if [ "$rc43a" -eq 0 ] && has "$out43a" '變更段落：iOS 跳過／Android 執行' && has "$out43a" '無 Swift 變更，跳過 SwiftLint' \
   && has "$out43a" '跳過 XcodeGen 漂移檢查' && has "$out43a" '無 Swift 變更，跳過 unit tests' \
   && [ ! -s "$tl43a" ] && [ ! -s "$SHUTDOWN_LOG" ] \
   && has "$(cat "$gl43a")" 'cwd=android args=--no-daemon ktlintCheck detekt :app:testDebugUnitTest :core-supabase:testDebugUnitTest'; then
  echo "✓ ㊸a 純 android/**：Android 段跑 gradlew（cwd=android、四個任務）、SwiftLint／xcodegen／xcodebuild 全跳過、模擬器沒動"
else
  echo "✗ ㊸a 純 android/** 段落選擇不對（exit ${rc43a}；gradle log=$(cat "$gl43a")；test log=$(cat "$tl43a")）" >&2
  printf '%s\n' "$out43a" | sed 's/^/    /' >&2; fail=1
fi

# 43b env 不齊（android-env-check exit 3）→ 醒目 ⚠⚠⚠ 略過、exit 0、gradlew 不被叫到（本機無 JDK／SDK 的真實狀況）
: > "$gl43a"
out43b=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=3 STUB_ANDROID_ENV_MSG='⚠ android-env：本機 Android 環境不齊：JDK'); rc43b=$?
if [ "$rc43b" -eq 0 ] && has "$out43b" '⚠⚠⚠ push gate：Android 段略過：以 CI 為準' && has "$out43b" 'android-env：本機 Android 環境不齊' && [ ! -s "$gl43a" ] && has "$out43b" '✓ push gate 通過'; then
  echo "✓ ㊸b env 不齊：印 ⚠⚠⚠「Android 段略過：以 CI 為準」＋原因、不擋 push（exit 0）、gradlew 沒被叫到"
else
  echo "✗ ㊸b env 不齊應 ⚠ 略過且不擋（exit ${rc43b}）" >&2; printf '%s\n' "$out43b" | sed 's/^/    /' >&2; fail=1
fi

# 43c android-env-check 自己壞掉（exit 1）→ push gate 紅（不當成「未安裝」）
out43c=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=1 STUB_ANDROID_ENV_MSG='boom'); rc43c=$?
if [ "$rc43c" -ne 0 ] && has "$out43c" 'android-env-check.sh 失敗（exit 1）'; then
  echo "✓ ㊸c android-env-check exit 1（釘住檔壞等）→ push gate 紅，不被當成未安裝"
else
  echo "✗ ㊸c android-env-check exit 1 應擋下（exit ${rc43c}）" >&2; printf '%s\n' "$out43c" | sed 's/^/    /' >&2; fail=1
fi

# 43d Gradle 紅 → push gate 紅
out43d=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0 STUB_GRADLE_RC=1); rc43d=$?
if [ "$rc43d" -ne 0 ] && ! has "$out43d" '✓ push gate 通過'; then
  echo "✓ ㊸d Gradle 失敗（exit 1）→ push gate 紅"
else
  echo "✗ ㊸d Gradle 失敗應讓 push gate 紅（exit ${rc43d}）" >&2; printf '%s\n' "$out43d" | sed 's/^/    /' >&2; fail=1
fi

# 43e 釘住檔缺（.gradle-version）→ exit 1 點名
mv "$R/.gradle-version" "$work/gradle-version.bak"
out43e=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0); rc43e=$?
mv "$work/gradle-version.bak" "$R/.gradle-version"
if [ "$rc43e" -eq 1 ] && has "$out43e" '缺 .gradle-version'; then
  echo "✓ ㊸e 釘住檔 .gradle-version 缺 → exit 1 點名（同 .xcode-version 做法）"
else
  echo "✗ ㊸e 缺釘住檔應 exit 1（實得 ${rc43e}）" >&2; printf '%s\n' "$out43e" | sed 's/^/    /' >&2; fail=1
fi

# 43f 快取：全綠寫 <tree>.android；同 tree 第二次跳過；CACHE_ONLY 未命中 exit 4、命中 exit 0；env 略過不寫快取
rm -rf "$cache_dir"
: > "$gl43a"
out43f1=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=3 LS_PUSH_GATE_NO_CACHE=0)
if ! ls "$cache_dir"/*.android >/dev/null 2>&1; then echo "✓ ㊸f1 env 略過不寫 Android 快取"; else echo "✗ ㊸f1 env 略過不該寫快取" >&2; fail=1; fi
out43f2=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0 LS_PUSH_GATE_CACHE_ONLY=1 LS_PUSH_GATE_NO_CACHE=0); rc43f2=$?
if [ "$rc43f2" -eq 4 ] && has "$out43f2" 'Android 段快取未命中' && [ ! -s "$gl43a" ]; then
  echo "✓ ㊸f2 CACHE_ONLY＋Android 快取未命中：exit 4、Gradle 沒被叫到"
else
  echo "✗ ㊸f2 CACHE_ONLY 未命中應 exit 4（實得 ${rc43f2}）" >&2; printf '%s\n' "$out43f2" | sed 's/^/    /' >&2; fail=1
fi
out43f3=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0 LS_PUSH_GATE_NO_CACHE=0); rc43f3=$?
n43f3=$(wc -l < "$gl43a" | tr -d ' ')
out43f4=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0 LS_PUSH_GATE_NO_CACHE=0 LS_PUSH_GATE_CACHE_ONLY=1); rc43f4=$?
n43f4=$(wc -l < "$gl43a" | tr -d ' ')
if [ "$rc43f3" -eq 0 ] && [ "$n43f3" -eq 1 ] && ls "$cache_dir"/*.android >/dev/null 2>&1 && [ "$rc43f4" -eq 0 ] && [ "$n43f4" -eq 1 ] && has "$out43f4" 'Android 段（ktlint／detekt／unit tests）已於'; then
  echo "✓ ㊸f3 全綠寫 <tree>.android；同 tree 再跑（含 CACHE_ONLY）跳過、Gradle 只被叫過 1 次"
else
  echo "✗ ㊸f3 快取行為不對（rc ${rc43f3}/${rc43f4}、Gradle 次數 ${n43f3}/${n43f4}）" >&2; printf '%s\n' "$out43f4" | sed 's/^/    /' >&2; fail=1
fi
rm -rf "$cache_dir"

# 43g 純 iOS（LittleSprout/Bar.swift）：行為不變、Android 段不進、段落摘要標 Android 跳過
g checkout -q -b feature/LS-477-ios-only origin/development
echo 'struct Bar {}' > "$R/LittleSprout/Bar.swift"; g add LittleSprout/Bar.swift; g commit -qm 'feat: LS-477 ios only'
: > "$gl43a"; tl43g="$work/test-log-43g.txt"; : > "$tl43g"
out43g=$(run_gate STUB_TEST_RC=0 TEST_LOG="$tl43g" ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0); rc43g=$?
if [ "$rc43g" -eq 0 ] && has "$out43g" '變更段落：iOS 執行／Android 跳過' && [ ! -s "$gl43a" ] && [ -s "$tl43g" ] && ! has "$out43g" 'Android 段略過'; then
  echo "✓ ㊸g 純 iOS：xcodebuild 照跑、Android 段不進（Gradle 沒被叫到）"
else
  echo "✗ ㊸g 純 iOS 段落選擇不對（exit ${rc43g}；gradle log=$(cat "$gl43a")）" >&2; printf '%s\n' "$out43g" | sed 's/^/    /' >&2; fail=1
fi

# 43h iOS＋Android 混改：兩段都跑
g checkout -q -b feature/LS-477-mixed origin/development
echo 'struct Baz {}' > "$R/LittleSprout/Baz.swift"; echo 'class B' > "$R/android/B.kt"; g add LittleSprout/Baz.swift android/B.kt; g commit -qm 'feat: LS-477 mixed'
: > "$gl43a"; tl43h="$work/test-log-43h.txt"; : > "$tl43h"
out43h=$(run_gate STUB_TEST_RC=0 TEST_LOG="$tl43h" ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0); rc43h=$?
if [ "$rc43h" -eq 0 ] && has "$out43h" '變更段落：iOS 執行／Android 執行' && [ -s "$gl43a" ] && [ -s "$tl43h" ]; then
  echo "✓ ㊸h iOS＋Android 混改：兩段都跑（Gradle 與 xcodebuild 都被叫到）"
else
  echo "✗ ㊸h 混改應兩段都跑（exit ${rc43h}）" >&2; printf '%s\n' "$out43h" | sed 's/^/    /' >&2; fail=1
fi

# 43i 含 docs/API.md（契約軸）：摘要標契約對帳執行（iOS／Android 皆跳過）
g checkout -q -b feature/LS-477-contract origin/development
mkdir -p "$R/docs"; echo api > "$R/docs/API.md"; g add docs/API.md; g commit -qm 'docs: LS-477 api'
: > "$gl43a"
out43i=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0); rc43i=$?
if [ "$rc43i" -eq 0 ] && has "$out43i" '變更段落：iOS 跳過／Android 跳過／契約對帳 執行' && [ ! -s "$gl43a" ]; then
  echo "✓ ㊸i 含 docs/API.md：摘要標「契約對帳 執行」（兩邊掃描器）、iOS／Android 段皆跳過"
else
  echo "✗ ㊸i 契約軸摘要不對（exit ${rc43i}）" >&2; printf '%s\n' "$out43i" | sed 's/^/    /' >&2; fail=1
fi
g checkout -q -b feature/LS-477-contract2 origin/development
mkdir -p "$R/supabase/functions"; echo x > "$R/supabase/functions/x.ts"; g add supabase/functions/x.ts; g commit -qm 'feat: LS-477 supabase'
out43i2=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0); rc43i2=$?
if [ "$rc43i2" -eq 0 ] && has "$out43i2" '契約對帳 執行'; then
  echo "✓ ㊸i2 含 supabase/**：摘要標「契約對帳 執行」"
else
  echo "✗ ㊸i2 supabase/** 應標契約軸（exit ${rc43i2}）" >&2; printf '%s\n' "$out43i2" | sed 's/^/    /' >&2; fail=1
fi

# 43j 只動釘住檔（.android-api）：Android 軸命中
g checkout -q -b feature/LS-477-pin origin/development
printf '36\n' > "$R/.android-api"; echo "# bump" >> "$R/.android-api"; g add .android-api; g commit -qm 'chore: LS-477 pin'
: > "$gl43a"
out43j=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0); rc43j=$?
if [ "$rc43j" -eq 0 ] && has "$out43j" 'iOS 跳過／Android 執行' && [ -s "$gl43a" ]; then
  echo "✓ ㊸j 只動釘住檔 .android-api：Android 段跑、iOS 跳過"
else
  echo "✗ ㊸j 釘住檔變更應觸發 Android 段（exit ${rc43j}）" >&2; printf '%s\n' "$out43j" | sed 's/^/    /' >&2; fail=1
fi

# ============================================================
# ㊹ LS-478 R2 M1：Android 段補 48dp 登記對帳（無條件）＋ connected test（有 emulator 才跑）
#    現在在 feature/LS-477-pin（diff 只含釘住檔 → Android 軸跑）。假身見上方 baseline。
#    mutation（本段末）：拿掉 ANDROID_SERIAL 傳遞／登記對帳判斷／自己 boot 的 emulator 收工關機 → 對應案例必須轉紅。
# ============================================================
glk="$work/gradle-log-44.txt"; dlk="$work/detect-log-44.txt"; llk="$work/lock-log-44.txt"
reset44() { rm -rf "${cache_dir:?}"; : > "$glk"; : > "$dlk"; : > "$llk"; }

# 44a 登記對帳紅（env 齊）→ push gate 紅、Gradle 沒被叫到
reset44
out44a=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_ANDROID_REGISTRY_RC=1 STUB_ANDROID_REGISTRY_MSG='✗ 假身：畫面 FooScreen 未登記'); rc44a=$?
if [ "$rc44a" -ne 0 ] && has "$out44a" '48dp 登記對帳失敗' && [ ! -s "$glk" ]; then
  echo "✓ ㊹a 48dp 登記對帳紅 → push gate 紅、Gradle 沒被叫到"
else
  echo "✗ ㊹a 登記對帳紅應擋下且不跑 Gradle（exit ${rc44a}、gradle log=$(cat "$glk")）" >&2; printf '%s\n' "$out44a" | sed 's/^/    /' >&2; fail=1
fi
# 44b 登記對帳無條件：env 不齊（無 SDK，exit 3）時仍然紅——純文字檢查不該被「本機沒 SDK」略過
reset44
out44b=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=3 STUB_ANDROID_REGISTRY_RC=1); rc44b=$?
if [ "$rc44b" -ne 0 ] && has "$out44b" '48dp 登記對帳失敗'; then
  echo "✓ ㊹b 本機無 SDK（android-env exit 3）時登記對帳照跑、紅照擋"
else
  echo "✗ ㊹b 無 SDK 時登記對帳仍應擋（exit ${rc44b}）" >&2; printf '%s\n' "$out44b" | sed 's/^/    /' >&2; fail=1
fi
# 44c 有 emulator（自己 boot）：connected 跑、ANDROID_SERIAL 釘死、包在 emulator-lock 內、跑完關自己那台、寫快取
reset44
out44c=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 DETECT_LOG="$dlk" LOCK_LOG="$llk" LS_PUSH_GATE_NO_CACHE=0); rc44c=$?
if [ "$rc44c" -eq 0 ] && has "$(cat "$glk")" 'args=--no-daemon :app:connectedDebugAndroidTest serial=emulator-5554' \
   && has "$(cat "$llk")" 'emulator-lock --serial emulator-5554 -- ./gradlew' && has "$(cat "$dlk")" 'stop' \
   && ls "${cache_dir:?}"/*.android-connected >/dev/null 2>&1 && has "$out44c" '✓ push gate 通過'; then
  echo "✓ ㊹c 有 emulator：connected 在 emulator-lock 內以 ANDROID_SERIAL=emulator-5554 跑、自己 boot 的收工 --stop、寫 .android-connected 快取"
else
  echo "✗ ㊹c 有 emulator 應跑 connected（exit ${rc44c}；gradle=$(cat "$glk")；lock=$(cat "$llk")；detect=$(cat "$dlk")）" >&2; printf '%s\n' "$out44c" | sed 's/^/    /' >&2; fail=1
fi
# 44d 重用既有 emulator：跑 connected、不 --stop
reset44
out44d=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 STUB_DETECT_REUSE=1 DETECT_LOG="$dlk" LOCK_LOG="$llk"); rc44d=$?
if [ "$rc44d" -eq 0 ] && has "$(cat "$glk")" ':app:connectedDebugAndroidTest' && ! has "$(cat "$dlk")" 'stop'; then
  echo "✓ ㊹d 重用既有 emulator：connected 照跑、收工不關（不是我 boot 的）"
else
  echo "✗ ㊹d 重用既有 emulator 不該 --stop（exit ${rc44d}、detect=$(cat "$dlk")）" >&2; printf '%s\n' "$out44d" | sed 's/^/    /' >&2; fail=1
fi
# 44e 沒 emulator（detect exit 3）：⚠⚠⚠ 略過、不擋、connected 沒被叫到
reset44
out44e=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=3); rc44e=$?
if [ "$rc44e" -eq 0 ] && has "$out44e" '⚠⚠⚠ push gate：Android connected 略過：以 CI android-connected 為準' && ! has "$(cat "$glk")" 'connectedDebugAndroidTest' && has "$out44e" '✓ push gate 通過'; then
  echo "✓ ㊹e 本機找不到 emulator：印 ⚠⚠⚠「以 CI android-connected 為準」、不擋 push、connected 沒被叫到"
else
  echo "✗ ㊹e 無 emulator 應略過不擋（exit ${rc44e}）" >&2; printf '%s\n' "$out44e" | sed 's/^/    /' >&2; fail=1
fi
# 44f connected 紅（48dp／測試失敗）→ push gate 紅、仍關自己 boot 的 emulator、不寫快取
reset44
out44f=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 STUB_CONNECTED_RC=1 DETECT_LOG="$dlk" LOCK_LOG="$llk" LS_PUSH_GATE_NO_CACHE=0); rc44f=$?
if [ "$rc44f" -ne 0 ] && has "$out44f" 'Android connected（instrumented 測試／48dp gate）失敗' && has "$(cat "$dlk")" 'stop' \
   && ! ls "${cache_dir:?}"/*.android-connected >/dev/null 2>&1 && ! has "$out44f" '✓ push gate 通過'; then
  echo "✓ ㊹f connected 失敗 → push gate 紅、失敗也 --stop 自己 boot 的 emulator、不寫 .android-connected"
else
  echo "✗ ㊹f connected 失敗應擋下並關機（exit ${rc44f}；detect=$(cat "$dlk")）" >&2; printf '%s\n' "$out44f" | sed 's/^/    /' >&2; fail=1
fi
# 44g 快取：綠後同 tree 再跑 connected 不再叫；CACHE_ONLY 命中放行；無任何標記 → exit 4；只有略過標記時 CACHE_ONLY 放行
reset44
run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 DETECT_LOG="$dlk" LOCK_LOG="$llk" LS_PUSH_GATE_NO_CACHE=0 >/dev/null
n44g1=$(grep -c connectedDebugAndroidTest "$glk" || true)
out44g2=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 DETECT_LOG="$dlk" LOCK_LOG="$llk" LS_PUSH_GATE_NO_CACHE=0 LS_PUSH_GATE_CACHE_ONLY=1); rc44g2=$?
n44g2=$(grep -c connectedDebugAndroidTest "$glk" || true)
tree44=$(git -C "$R" rev-parse 'HEAD^{tree}')
rm -f "${cache_dir:?}/${tree44}.android-connected"
out44g3=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 DETECT_LOG="$dlk" LOCK_LOG="$llk" LS_PUSH_GATE_NO_CACHE=0 LS_PUSH_GATE_CACHE_ONLY=1); rc44g3=$?
: > "${cache_dir:?}/${tree44}.android-connected-skip"
out44g4=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 LS_PUSH_GATE_NO_CACHE=0 LS_PUSH_GATE_CACHE_ONLY=1); rc44g4=$?
if [ "$n44g1" -eq 1 ] && [ "$rc44g2" -eq 0 ] && [ "$n44g2" -eq 1 ] && has "$out44g2" 'Android connected（含 48dp gate）已於' \
   && [ "$rc44g3" -eq 4 ] && has "$out44g3" 'Android connected 快取未命中' \
   && [ "$rc44g4" -eq 0 ] && has "$out44g4" 'CACHE_ONLY 放行'; then
  echo "✓ ㊹g 快取：綠後同 tree 不再起 connected／CACHE_ONLY 命中 exit 0；無任何標記 exit 4；只有略過標記 CACHE_ONLY 放行"
else
  echo "✗ ㊹g 快取行為不對（connected 次數 ${n44g1}/${n44g2}；rc ${rc44g2}/${rc44g3}/${rc44g4}）" >&2; printf '%s\n' "$out44g3" | sed 's/^/    /' >&2; fail=1
fi

# ㊹ mutation：三處各拿掉一次，對應案例必須轉紅（斷言訊息原文＝上面各案的 ✗ 行）
mutate44() {   # $1=sed 表達式 $2=錨點（grep -F）→ 以 mutant 取代 R 的 push-gate.sh，呼叫者跑完要還原
  local mut; mut=$(mktemp -d)
  if ! grep -qF "$2" "$gate_src"; then echo "✗ ㊹ mutation 錨點不在 push-gate.sh：$2" >&2; fail=1; rm -rf "${mut:?}"; return 1; fi
  sed "$1" "$gate_src" > "$mut/push-gate.sh"
  if diff -q "$gate_src" "$mut/push-gate.sh" >/dev/null 2>&1; then echo "✗ ㊹ mutant 與原始檔相同（sed 未命中）：$2" >&2; fail=1; rm -rf "${mut:?}"; return 1; fi
  cp "$mut/push-gate.sh" "$R/scripts/gates/push-gate.sh"; rm -rf "${mut:?}"
}
# m1：拿掉 ANDROID_SERIAL 傳遞 → connected 不再釘 serial（㊹c 的 serial=emulator-5554 斷言由這段造成）
if mutate44 's/(cd "${root}\/android" \&\& ANDROID_SERIAL="$serial" bash/(cd "${root}\/android" \&\& bash/' 'ANDROID_SERIAL="$serial" bash'; then
  reset44
  run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 DETECT_LOG="$dlk" LOCK_LOG="$llk" >/dev/null; cp "$gate_src" "$R/scripts/gates/push-gate.sh"
  if ! has "$(cat "$glk")" 'serial=emulator-5554'; then echo "✓ ㊹ mutant：拿掉 ANDROID_SERIAL 後，connected 沒有釘 serial（㊹c 的 serial=emulator-5554 斷言確由這段造成）"
  else echo "✗ ㊹ mutant（拿掉 ANDROID_SERIAL）應讓 gradle 看不到 serial" >&2; fail=1; fi
fi
# m2：登記對帳的失敗判斷改成恆假 → ㊹a 轉成「Gradle 被叫到、push gate 沒紅」
if mutate44 's/^  if ! bash "$(git rev-parse --show-toplevel)\/scripts\/gates\/android-tap-target-registry-check.sh"; then/  if false; then/' 'android-tap-target-registry-check.sh"; then'; then
  reset44
  run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_ANDROID_REGISTRY_RC=1 >/dev/null; rc44m2=$?; cp "$gate_src" "$R/scripts/gates/push-gate.sh"
  if [ "$rc44m2" -eq 0 ] && [ -s "$glk" ]; then echo "✓ ㊹ mutant：拿掉登記對帳後，登記紅也不擋、Gradle 照跑（㊹a 的「紅且 Gradle 沒被叫到」確由這段造成）"
  else echo "✗ ㊹ mutant（拿掉登記對帳）應放行（exit ${rc44m2}）" >&2; fail=1; fi
fi
# m3：自己 boot 的 emulator 收工不關 → ㊹c 的 stop 斷言轉紅
if mutate44 's/  if \[ "$booted" = 1 \]; then/  if [ "$booted" = 99 ]; then/' '  if [ "$booted" = 1 ]; then'; then
  reset44
  run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$glk" STUB_ANDROID_ENV_RC=0 STUB_DETECT_RC=0 DETECT_LOG="$dlk" LOCK_LOG="$llk" >/dev/null; cp "$gate_src" "$R/scripts/gates/push-gate.sh"
  if ! has "$(cat "$dlk")" 'stop'; then echo "✓ ㊹ mutant：拿掉收工關機後，自己 boot 的 emulator 沒被 --stop（㊹c 的 stop 斷言確由這段造成）"
  else echo "✗ ㊹ mutant（拿掉收工關機）應讓 --stop 不被叫到" >&2; fail=1; fi
fi
rm -rf "${cache_dir:?}"

# ㊸ mutation：skip_android_steps 的賦值改成 0（Android 軸恆跑）→ ㊸g 純 iOS 案例必須轉成「Gradle 被叫到」
mut43=$(mktemp -d)
anchor43='        skip_android_steps=1'
if ! grep -qF "$anchor43" "$gate_src"; then
  echo "✗ ㊸ mutation 錨點不在 push-gate.sh：${anchor43}" >&2; fail=1
else
  sed "s/^        skip_android_steps=1/        skip_android_steps=0/" "$gate_src" > "$mut43/push-gate.sh"
  if diff -q "$gate_src" "$mut43/push-gate.sh" >/dev/null 2>&1; then
    echo '✗ ㊸ mutant 與原始檔完全相同（sed 未命中）' >&2; fail=1
  else
    cp "$mut43/push-gate.sh" "$R/scripts/gates/push-gate.sh"
    g checkout -q feature/LS-477-ios-only
    : > "$gl43a"
    out43m=$(run_gate STUB_TEST_RC=0 ANDROID_GRADLE_LOG="$gl43a" STUB_ANDROID_ENV_RC=0); rc43m=$?
    cp "$gate_src" "$R/scripts/gates/push-gate.sh"
    if [ -s "$gl43a" ]; then
      echo "✓ ㊸ mutant：Android 軸恆跑後，純 iOS 案例 Gradle 被叫到（㊸g 的「Gradle 沒被叫到」確由 skip_android_steps 造成）"
    else
      echo "✗ ㊸ mutant 應讓純 iOS 案例叫到 Gradle（exit ${rc43m}）" >&2; printf '%s\n' "$out43m" | sed 's/^/    /' >&2; fail=1
    fi
  fi
fi
rm -rf "$mut43" "$cache_dir"

# ============================================================
# ㊺ LS-700：非 macOS（雲端 Linux session）沒有 Apple 工具 → 印 ⚠ 以 CI 為準、不擋；macOS 缺 SwiftLint 仍擋。
#    PATH 只留系統目錄；系統目錄裡就有 xcodebuild 的機器（macOS）跑不了這組，略過並印 SKIP。
# ============================================================
if PATH=/usr/bin:/bin command -v xcodebuild >/dev/null 2>&1 || PATH=/usr/bin:/bin command -v swiftlint >/dev/null 2>&1; then
  echo "SKIP ㊺（系統目錄內有 Apple 工具）"
else
  g checkout -q -B feature/LS-700-linux origin/development
  mkdir -p "$R/LittleSprout"; echo 'let x = 1' > "$R/LittleSprout/Linux44.swift"; g add LittleSprout/Linux44.swift; g commit -qm 'feat: LS-700 swift on linux'
  out44=$(run_gate PATH=/usr/bin:/bin LS_HOST_OS=Linux); rc44=$?
  if [ "$rc44" -eq 0 ] && has "$out44" '沒有 SwiftLint，略過' && has "$out44" '沒有 Xcode，略過 unit tests' && has "$out44" '✓ push gate 通過'; then
    echo "✓ ㊺ Linux 缺 SwiftLint／Xcode：印 ⚠ 以 CI 為準、不擋"
  else
    echo "✗ ㊺ Linux 缺工具應略過（exit ${rc44}）" >&2; printf '%s\n' "$out44" | sed 's/^/    /' >&2; fail=1
  fi
  out44=$(run_gate PATH=/usr/bin:/bin LS_HOST_OS=Darwin); rc44=$?
  if [ "$rc44" -ne 0 ] && has "$out44" '未安裝 SwiftLint'; then echo "✓ ㊺ macOS 缺 SwiftLint：仍擋"; else
    echo "✗ ㊺ macOS 缺 SwiftLint 應擋（exit ${rc44}）" >&2; printf '%s\n' "$out44" | sed 's/^/    /' >&2; fail=1
  fi
fi

if [ "$fail" -eq 0 ]; then
  echo "✓ push-gate 模擬器自測通過"
fi
exit "$fail"
