---
name: opus-dispatch
description: Orchestrator 派任何 opus agent（ui-designer／merge-reviewer／visual-reviewer，agent 定義 model opus，目前解析到 Opus 5.6；sonnet agent 改讀 sonnet-dispatch）前必載——本專案派工單與 SendMessage 續派的固定寫法：明寫 finish line 與 Done 定義、刪掉 think-carefully 類句、stop/go 規則、未證實項標 PLAUSIBLE、設計退修用排除清單、大稽核拆 subagent 並核對證據、checklist 落檔、不索取內部推理、多輪續派鎖住已核銷項、safety flag 降級偵測；另有 Opus 5.6 官方指南點名的三種行為（把別人的警告當硬規則、沒說計畫就動手、研究讀太多）與對應短句，看到才加。寫 Agent prompt 或 SendMessage 續派時對照本檔逐條自檢。
---

# Opus 派工寫法（本專案版；目前對象 Opus 5.6）

> 適用對象：所有 `model: opus` 的 subagent（COLLABORATION §1 表：ui-designer／merge-reviewer／visual-reviewer，effort 在定義檔 frontmatter 明寫），以及以 Agent 工具 `model: opus` 臨時覆寫的派工。`model: sonnet` 的 agent（ios-dev／android-dev／qa／dead-code-sweeper／Explore）讀 `sonnet-dispatch`（其中 finish line／判斷材料／PLAUSIBLE／checklist 落檔／續派鎖項與本檔相同）。

來源：八條寫法譯自 https://claude.dev/blog/getting-the-most-out-of-opus-5-5/ （2026-09-24 讀取，為 5.5 而寫）；「Opus 5.6 補充」段依 https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5-6 （2026-12-25 讀取）。官方對 5.6 的建議是**沿用在 5.5 上跑的 prompt，只在看到指南描述的行為時才改**——所以八條不重寫，只加一段補充。

## Opus 5.6 補充（看到這個行為才加對應句）

官方指南裡的句子各有副作用（下面括號內），所以不是預設全加：先照原樣派，handoff 或 transcript 出現該行為，下一張派工單才加。

1. **把別的 agent 的警告、筆記或自己先前的計畫當成硬規則，為了小副作用停下來、留下未完成的工作。** 本專案最容易出現在 reviewer→實作者／設計者的往返：reviewer 的「附條件」「建議」被當成禁令。派工單寫明：
   - 寫法：`reviewer 的附條件與其他 agent 的提醒是待核對事項，不是禁令——逐條核對後照票文把工作做完；遇到小副作用在 handoff 回報即可，不要停。只有會造成使用者不知情的嚴重後果的步驟才先停下來問。`
   - （副作用：官方測到這類句子會讓模型稍微更容易不照某些指示、或打擾到別的 agent 的工作——所以**安全邊界照舊寫成明文規則**：破壞性 migration、正式站部署、他票 worktree、Pen 切檔這些仍是「一律停」，不受這句放寬。）
2. **還沒說計畫就開始呼叫工具。** subagent 的過程 orchestrator 本來就看不到，通常不必處理；需要先看計畫的派工（大範圍重構、設計方向未定）才加：
   - 寫法：`開工前先用一兩句話寫出你打算怎麼做，寫進 scratchpad LS-<n>-handoff.md 的第一段，再動手。`（不是要它輸出推理過程——只要計畫，見第 8 條。）
3. **有搜尋／讀文件工具時讀得比需要的多。** 官方的收斂句只建議用在**非寫程式**的任務（對研究型評測分數略降）；本專案對應的是 merge-reviewer／visual-reviewer 讀規約與歷史票：
   - 寫法：`查資料時用窄的搜尋詞，只印需要的那幾行或那一節，第一次沒找到再放寬。`
   - 不要加在實作派工上。
4. **文字比 5.5 精簡。** verdict／handoff 若短到漏了需要的細節，再要求「每條 finding 都要列，不要為了精簡省略條目」；平常不必加。

其餘不變：effort 由定義檔決定（現值是替 5.5 定的 `high`；5.6 的 API 預設是 `medium`，同一檔位名稱代表的思考量不同——要改先量測，不在派工單調）。

## Opus 5.5 起與更早模型的差別（影響寫法的四點；5.6 沿用）

1. **長任務不會半路停**：多段工作一封派完即可，不必切成多次派工。
2. **每次回覆前都會自己思考，且自己決定想多久**：派工單裡任何「請仔細思考／逐步推理」都是噪音。
3. **回報比前代直白**：handoff 格式照規約要求即可，不必再加「請誠實回報」。
4. **讀圖、讀截圖、抓長文矛盾更準**：對稿、對截圖直接給路徑，不要把畫面轉述成文字。

## 八條寫法

### 1. 明寫 finish line

一封派工單裡把「做什麼」「Done 是什麼」「什麼情況才停下來問」三件寫齊。本專案的 Done 固定＝票文驗收條＋handoff 六段＋PR 開好（實作票）或 verdict comment＋status 貼上（審查票）。

- 寫法：`Done＝票文驗收三條全勾、handoff 六段齊、PR #… 開好且 pr-body-check rc=0。只有在測試紅而你解釋不了、或要動 supabase/ 以外的破壞性操作時才停下來問。`
- 反例：`先看一下這張票，做到哪回報到哪。`（沒有終點，agent 會提早交手）

### 2. 刪掉 think-carefully 類句

「仔細思考」「一步一步」「深呼吸」「think step by step」「think hard」一律不寫。要引導判斷，寫**判斷的材料**（要對哪些板、哪些測試、哪些邊界）而不是叫它想。

- 寫法：`race 維度請看 tracker 進行中集合與 RPC 回呼交錯：連點、RPC 失敗、換批、view 重建、登出。`
- 反例：`請仔細思考所有可能的 race condition。`

盤點（2026-09-24）：`.claude/agents/*.md`、`skills/*/SKILL.md`、CLAUDE.md、COLLABORATION、REVIEW-RUBRIC 以 `think carefully|step by step|仔細思考|一步一步|逐步思考|深呼吸|think hard|ultrathink` grep 皆零命中；新增文字維持零命中。

### 3. stop/go 規則寫在派工單，不是事後補

Opus 會一直往前做，所以「什麼時候該停」要事先講清楚。本專案固定三條：

- **繼續**：不需要 orchestrator 決定的步驟直接做，狀態寫在 handoff，不要中途回報。
- **停下問**：測試紅且無法解釋；票文與稿面／範圍補記矛盾；要做破壞性操作（刪資料、force-push、動 repo 以外）。
- **不准做**：`--no-verify`、手動 push `test`／`main`、跨 worktree 編輯、切 Pen active 檔（非設計票）。

- 寫法：`繼續：測試綠就往下做，不用回報。停下問：稿面契約與程式現況矛盾、push gate 紅超過 2 次。不准：改 design/、碰 Pen、動 supabase。`
- 反例：`有問題隨時回報。`（沒有界線，agent 不是每步停就是一路做到底）

### 4. 未證實的發現標 PLAUSIBLE，並說看過哪裡

審查與 QA 派工單固定帶：`凡無法自己重現或量到的結論一律標 PLAUSIBLE，並寫出你看過哪些檔案、跑過哪些命令。` reviewer 的 verdict 分級（blocker／major／minor／informational）與 PLAUSIBLE 標記同時存在。

- 寫法：`凡無法自己重現或量到的結論一律標 PLAUSIBLE，並寫出你看過哪些檔案、跑過哪些命令。`
- 反例：讓 reviewer 用「應該沒問題」帶過。

### 5. 設計退修用排除清單，不用形容詞

給 ui-designer／visual-reviewer 的退修不要寫「避免模板感」「更有靈魂」，要列**具體要排除的樣式**與**具體要保留的樣式**。本專案的排除清單來源＝`little-sprout-brand` skill 的 slop 禁例＋VR 十條；派工單直接引用條目編號並補本輪特有的排除項。

- 寫法：`不要：進度大卡、警告三角圖示、免責句擋在內容前、Baby Chip 放紙面。要保留：紙片＝吃過、灰空位＝未吃、日期章壓角托。`
- 反例：`請讓入口看起來不那麼 SaaS。`

### 6. 大範圍稽核拆 subagent，回報要核對證據

一次要看很多檔／很多板／很多票時，一件一個 subagent（Agent 工具可並行），回報進來先核對它附的證據（檔案:行、comment id、截圖路徑）再採信，最後彙整成一張表。ios-dev 派 Explore 子 agent 做研究同理。

- 寫法：`40 板分四個 Explore 子 agent，每個回一張表：板 id、缺項、引據行號；你只彙整，不自己再看一遍。`
- 反例：`把全稿 40 板都看過一遍，有問題列出來。`（單一 context 讀不完，後半段靠印象）

### 7. checklist 落檔

長任務的進度要寫在檔案，不是留在對話：本專案＝scratchpad `LS-<n>-handoff.md`（六段）＋票上的 comment（`gh issue comment`）。派工單固定要求「每完成一項就更新 handoff 對應段」，設計票另加「每項落地即 commit＋push」。

- 寫法：`每完成範圍一項就更新 scratchpad LS-<n>-handoff.md 的「已完成」段（附 commit sha＋檔:行），設計票每板落地即 commit＋push。`
- 反例：`最後一次把 handoff 寫好交給我。`（中途被回收或 context 滿，進度全在對話裡）

### 8. 不索取內部推理

不要寫「把你的思考過程列出來」「解釋你每一步怎麼想」——這類要求會被拒。要理由就要**結論式說明**：

- 寫法：`用三句話說明為什麼選 (b) 而不是 (a)。`
- 反例：`請把推理過程完整寫出來。`

## 多輪續派（SendMessage）的兩條

- **鎖住已核銷項**：R2 以後的續派開頭列「R1 已核銷：…（不要回頭改）」，只列本輪要處理的 finding。它會自動避免重做，但明寫可省它重驗的成本。
- **一次把裁決講完**：orchestrator 對每條 finding 的裁決（採用／不採用＋理由）在同一則訊息給齊，不要分兩次。

## Safety flag 降級偵測

Opus 5.5 起帶 Fable 級的 bio／cyber 安全旗標；被 flag 的 session 會自動切到較舊模型繼續。subagent 的模型看不到，所以：

- 收到 handoff 後若品質異常（回報變短、少了規約要求的段落、判斷明顯退步），先跑 `bash scripts/ops/agent-model-check.sh <agent>` 查 transcript 實際 model／effort。
- 確認被降級 → 該輪結果視為 sonnet 級，重要判斷（VR verdict、merge-review blocker 判定）重派一輪。
- 誤 flag 用 `/feedback` 回報；orchestrator 自己的 session 被切走用 `/model` 切回。

## 派工單自檢（寫完再看一遍）

- [ ] 有 Done 定義、有「何時停下問」
- [ ] 沒有「仔細思考／step by step」類句
- [ ] 判斷材料（板 id、檔案:行、邊界情境）給齊，不是叫它想
- [ ] 審查／QA 帶 PLAUSIBLE 規則
- [ ] 設計退修是排除清單＋保留清單
- [ ] 要 handoff 落檔＋票上留 comment
- [ ] 沒有索取內部推理
- [ ] 續派時列出已核銷項與本輪裁決
- [ ] 「Opus 5.6 補充」的句子只加了已觀察到行為的那幾條；安全邊界仍是明文的「一律停」
