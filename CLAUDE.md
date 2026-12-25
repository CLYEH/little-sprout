# CLAUDE.md — Sprout Day

私密家庭相簿與日記 iOS app（SwiftUI + Supabase）。本檔只放**每個 session 都必須知道的事**；細節在 index 指向的文件，需要時再讀。

## 最高原則：前饋必有反饋

所有給 agent 的指示都假設可能不被遵守；每條重要規則都必須有機械式 gate（hook／CI）攔截違規。**新增重要規則＝同時新增它的 gate**，否則視為未完成。對照表見 `docs/COLLABORATION.md` §7。

## 誰做什麼（硬規定）

- **Orchestrator（主 session）**：開票、派工、把關 gate；自己動手或派 agent 由它判斷。不論誰寫，主 checkout 不直接改檔——一律走票 worktree＋PR（PreToolUse `main-checkout-guard` 擋）。
- **所有 UI 畫面設計由 ui-designer 產出 .pen 設計稿**；沒有設計稿不得實作新畫面。**設計稿送人核可前必過 visual-reviewer**（判準式審查：不設最低輪數、不強制退修；APPROVE 必附完整核對清單＋溢出收據複掃，有 MAJOR 以上必 ITERATE；**≥5 輪不收斂且爭點屬可機械複驗項時，orchestrator 得裁定聚焦輪，不進使用者仲裁**，COLLABORATION §1／§7，LS-68）。**每輪收工必附全樹溢出掃描收據**（`design/evidence/<票號>-r<n>-overflow.json`，一律用正典腳本 `scripts/design/overflow-scan.js` 產出；欄位、必為 0 的項目與 CI 驗法見 COLLABORATION §1／§7 與 ui-designer 定義；.pen 有變更的 PR 必附收據，CI `design-evidence-check.sh` 驗；Notes 板引用的節點 id 由 `design-notes-check.sh` 驗（死 id 只能用沿革寫法提），LS-68／LS-122／LS-168／LS-185／LS-226）。每完成一項即落地＋commit＋push，不准累積到最後一次交（.pen 不透明檔案無法事後拆 commit）。
- ios-dev／android-dev 實作（各自平台）；merge-reviewer 審 PR（race condition／運算效能／平行優化／scope）；qa 在 `test` branch 驗收（UI 票含模擬器視覺驗收）。model 政策見 COLLABORATION §1。
- **Feature 收尾儀式**（QA 過後、Done 之前，缺一不可）：dead-code-sweeper 巡檢該 feature 引入的死碼＋orchestrator 做 lesson learning review（harness 改善、設定優化、工具缺口）＋清理（`bash scripts/ops/cleanup-merged.sh --apply LS-<n>` 移除已併入的 worktree／本機分支，LS-86）＋**④ Pen 清場（設計票限定**：設計 PR 併入 development 後 orchestrator `bash scripts/ops/pen-open.sh <主 checkout> --kill` 並先呼叫一次 `mcp__pencil__get_app_state`（懶連線會自動連上）；失敗才請使用者 `/mcp`——設計票期間 Pen 一律停在票檔、agent 收工不切回，LS-180／LS-308），皆記於 ticket comment——是 Done 的前置條件。見 COLLABORATION §6。

## 每個 agent 都要遵守

- 分支流向：`feature|fix/* → development ⇒(FF) test ⇒(FF) main`——晉升一律 `bash scripts/ops/promote.sh <from> <to>`（fast-forward push，不開 PR、不 back-merge），禁手動 push 到 `test`／`main`（push-gate 擋）；harness 檔預設同走 `feature|fix/* → development`，僅巡檢判定擋住在飛工作的 harness fix 才走 `hotfix/*`（從 `main` 切、PR 回 `main` 後只補一支 back-merge `main`→`development`）。保護分支禁直接 commit（hook＋GitHub 都會擋）。
- 一張 ticket＝一個 worktree（`.claude/worktrees/LS-<n>`）＝一條 branch（`feature/LS-<n>-slug`）；禁止跨 worktree 編輯。
- Commit 第一行：`<type>(<scope>): LS-<n> <摘要>`（commit-msg hook 會驗）；禁止 `--no-verify`（PreToolUse hook 擋，LS-88）。
- Handoff 格式：Ticket／已完成／已驗證（怎麼驗）／自檢（依 docs/REVIEW-RUBRIC.md，實作票限定）／未完成（**必列 reviewer 全部 informational 的處置**：已修／另票 LS-<m>（另開 GitHub issue；限 P1／P2）／不修＋理由（P3 一律此項），一條不能省）／風險／產出位置。
- **GitHub Issues＋PR 是唯一任務狀態來源**：票號 `LS-<n>` 的 `<n>`＝GitHub issue 編號；狀態＝issue 開／關＋PR 與 commit status（`merge-review`／`qa`），留言用 `gh issue comment`。LS-513 以前的舊票在已停用的 Linear，歷史匯出在 `docs/archive/linear/`。流程見 COLLABORATION §5。
- 開票掛一個 `lane:*` 標籤（`lane:harness|backend|design|ui|android|product`）——巡檢與 Pen 守門靠 `lane:design` 辨識設計票；票間依賴寫在 issue 內文（`Blocked by #<m>`）。同時在飛幾張由 orchestrator 依當下狀況判斷，沒有數量上限。
- Secrets 永不進 repo（pre-commit 會掃）。
- 暫存檔一律 `LS-<n>-<用途>.<ext>`（或 `mktemp -d`）；`gh pr create/edit` 前先 `bash scripts/gates/pr-body-check.sh <body> --branch <branch> --verify` 並檢查 exit code（勿接 `| tail`；CI 以同旗標再驗檔頭段票號與申報，LS-186）。

## Index

- `docs/PLAN.md` — 產品定位、技術架構、資料模型、開發路線圖、上架準備
- `docs/COLLABORATION.md` — 完整協作規約：gates 細節、分支與 worktree 規約、命名與訊息範本、巡檢與 session 連續性（§4-b）、GitHub 票流程（§5）、agent model 政策、前饋↔反饋對照表
