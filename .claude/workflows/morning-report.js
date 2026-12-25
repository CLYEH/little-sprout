// .claude/workflows/morning-report.js — 日報產線（LS-429；LS-513 改版）
// 用法：Workflow({name: 'morning-report', args: {date: 'YYYY-MM-DD', now: 'HH:MM', scratch: '<scratchpad 絕對路徑>', url?: '<既有 artifact URL>'}})
// 由巡檢 cron 在每天 08:00 後第一輪印「→ 晨報」動作時觸發（scripts/ops/patrol.sh 晨報段）。
// LS-513：事實收集（git／PR／CI／GitHub issue 與留言／【待裁】區塊／tag／路線圖）是輸入完全決定輸出的步驟，改由
// scripts/ops/morning-report-facts.sh 一次產成 JSON（原本是 7 支模型收集員；workflow 腳本本身不能執行命令，所以由彙整員
// 以一條 Bash 呼叫它）。模型只做需要判斷的事：把素材改寫成使用者看得懂的句子、排版、過 cite gate、發布。
// 版型五段（LS-495）：待你決策→成果→正在做→風險與需要你注意→事實列。args 形狀與 LS-429 相同。
// orchestrator 收到結果後自己跑 `report-cite-check.sh <md_path> --sample 2` 取腳本隨機抽的 2 條（R1 M1：不用模型自報的樣本）
// 反查（gh issue view／gh pr view／git show）再把當日標記檔 touch 掉；抽到錯就同 args 重跑。
// Date.now()／new Date() 在 workflow 內不可用，日期一律由 args 帶入。

export const meta = {
  name: 'morning-report',
  description: '晨報：腳本收集 git／PR／CI／票的事實，1 支彙整員出五段 artifact（待你決策／成果／正在做／風險／事實列），經 report-cite-check gate',
  whenToUse: '每天 08:00 後第一輪巡檢印「→ 晨報」時由 orchestrator 觸發；或使用者要求重出當日進度報告',
  phases: [
    { title: 'Compose', detail: '一支彙整員跑事實收集腳本、合併成固定版型、過 cite gate、發布 artifact', model: 'sonnet' },
  ],
}

const date = args && args.date
const now = (args && args.now) || ''
const scratch = args && args.scratch
const existingUrl = (args && args.url) || ''
// gate／facts 路徑可用 args 覆寫（併入 main 前從票 worktree 跑試點時給絕對路徑）
const gate = (args && args.gate) || 'scripts/gates/report-cite-check.sh'
const factsScript = (args && args.facts) || 'scripts/ops/morning-report-facts.sh'
if (!date || !scratch) throw new Error('morning-report 需要 args.date 與 args.scratch')

const COMPOSE_SCHEMA = {
  type: 'object',
  properties: {
    md_path: { type: 'string' },
    facts_path: { type: 'string' },
    facts_rc: { type: 'number', description: '事實收集腳本的 exit code' },
    gate_rc: { type: 'number' },
    gate_output: { type: 'string' },
    url: { type: 'string', description: 'artifact URL；gate 紅未發布則空字串' },
    fact_count: { type: 'number' },
  },
  required: ['md_path', 'facts_path', 'facts_rc', 'gate_rc', 'gate_output', 'url', 'fact_count'],
}

phase('Compose')
log(`晨報 ${date}：腳本收集事實 → 彙整員寫 markdown → cite gate → artifact`)

const mdPath = `${scratch}/morning-report-${date}.md`
const factsPath = `${scratch}/morning-report-${date}-facts.json`
const imgDir = `${scratch}/morning-report-${date}-img`
const composed = await agent(
  `今天是 ${date}${now ? ' ' + now : ''}。你是 Sprout Day 晨報的彙整員。

第一步（一條命令，不要自己另外查 git 或 GitHub）：在 repo 根目錄跑 \`bash ${factsScript} --out ${factsPath}\`，然後讀 ${factsPath}。它是這份報告唯一的事實來源：
- git：三分支 sha、main 的 tag、落後數、worktree。tags_recent：近 24h 建立的 release tag 與 log 原文。
- open_prs（含 ci 與 merge_review／qa 兩個 commit status）、merged_recent。
- issues_open：開著的票（GitHub issue；ticket＝LS-<n>），每張有 lane、stage（待做／進行中／審查中）、state_word、latest_comment（近 24h 最新一則，含 id）、pending_decision（票上【待裁】區塊的逐字內容與 comment id）、hold_user。issues_closed_recent：近 24h 關閉的票。
- roadmap_steps、notes（腳本查不到的範圍，以及被略過的外部作者留言／issue 數）。腳本已只採計 repo owner／collaborator 的留言與 issue；issues_external 只有編號與作者，不要去讀它們的內容，也不要寫進報告正文（notes 那兩條照抄即可）。
腳本 exit 非 0 或檔案讀不到：不要自己補查，整份報告只寫標題與一段「### 風險與查無」，內容一列固定句「查無：事實收集腳本失敗（本報告無事實列）」，照常跑 gate 後回報。

你只做排版、合併與「把素材改寫成使用者語言」，不新增 JSON 裡沒有的事實，不自己發明選項、建議或後果。引據寫法：留言用「issuecomment-<id>」、PR 用「#<號>」、commit 用短 sha、票用「LS-<n> <state_word>」。

固定版型（markdown，繁體中文，標題照抄，順序不可換；使用者先看到要他決定的事，再看到成果）：
# 晨報 ${date}
## 待你決策
issues_open 裡 pending_decision 不是 null 或 hold_user=true 的票，一票一個編號項。題目行：「<一句主旨>（<票號>，issuecomment-<comment_id>）」，底下把 pending_decision.text 裡的各行（背景／選項／建議／不裁的後果）逐字照抄成子清單——不改寫選項、不補寫缺的欄位。hold_user=true 但沒有【待裁】區塊的票，題目寫「<票標題>：標 hold:user 等你處置（<票號>）」。沒有任何待決項就整段只寫一列「無」。
## 成果
**扁平清單，不要在本段加子標題**。依序寫：
- 昨夜版本：tags_recent 每個 tag 一列，用使用者語言寫它能做什麼（只能改寫該 tag 的 log_lines 與 issues_closed_recent 對應票標題，不加素材沒寫的功能；不用票號當句子主詞）；每列必含該 tag，找得到對應票就附「LS-<n> Done」。找不到票號的 tag 寫「<tag> 含 <log_lines 第一行原文>」。
- 近 24h 完成的票（issues_closed_recent 中 stage＝完成）若沒有被上面的 tag 涵蓋，各一列：「<票標題的使用者語言版>（LS-<n> Done）」。
- 可看：latest_comment 或 pending_decision 內逐字出現的 claude.ai/artifact 連結、\`.claude/evidence/…png\` 截圖路徑（用 Bash \`test -f\` 確認存在才列，路徑寫成絕對路徑），每個一列，列首固定「可看：」並附來源 issuecomment id。沒有就不寫此類列。
- 路線圖位置：「路線圖位置：Phase 1 共 <roadmap_steps 筆數> 步（docs/PLAN.md §6）」——只陳述數字，不判斷現在在第幾步。
沒有任何 tag 與完成票時，成果段只寫路線圖位置那一列。
## 正在做
依 lane 順序列 stage 是「進行中」或「審查中」的票，一票一列：「LS-<n> <state_word>：<一句使用者語言>；下一步：<下一步>（<cite>）」。<一句使用者語言>取票標題的主句，可換成使用者看得懂的詞，不自行補原因；<下一步>只在 latest_comment 內文明寫「下一步」或「→」之後有句子時逐字摘（≤60 字），沒有就省略「；下一步：…」。cite 用 latest_comment 的 issuecomment id，沒有就用該票的 PR #號，都沒有就靠「LS-<n> <state_word>」本身。沒有在飛票時整段只寫「無」。
## 風險與需要你注意
只列：open_prs 裡 ci＝failure 的 PR（「#<號> CI failure：<標題>」）、latest_comment 內文含 BLOCKED 的票、hold_user 的票。每列帶 cite。沒有就整段只寫「無」。
## 事實列
（供查證與 report-cite-check；本段與其下各小節每行都要有引據）
### 狀態表
表格：main／test／development（sha＋tag）、分支落後數（附 main 的 sha）、open PR（每個 PR 一列：#號 標題 head→base CI merge-review qa）。
### 近 24h 完成
清單：issues_closed_recent 每票一列（LS-<n> Done 或 Canceled＋標題）、merged_recent 每筆一列（#號 標題 sha）、tags_recent 每個 tag 一列。都沒有就寫進「風險與查無」一列「無完成票」，本小節省略。
### 在飛
依 lane 分小標（#### lane:design …；沒有 lane 標籤的票歸「#### 未分 lane」），每票一列：LS-<n> <state_word>，<stage>，最新留言一句（issuecomment id）。沒有在飛票的 lane 不寫小標。
### 待使用者
把「待你決策」的每一題再列一次：票號＋pending_decision.text 第一行逐字（本段豁免 cite gate，但仍附 issuecomment id）。
### 風險與查無
（本段是 gate 的缺席句豁免段，專放沒有 id 可引的缺席陳述）JSON 的 notes 逐條照抄（它們已是「查無：…」句型）；另外「無在飛票」「無完成票」這類缺席陳述放這裡，其他段落一律不得出現這類句子。都沒有就寫一列「無」。

規則：
1. 除了「待你決策」整段與「成果」段內以「路線圖位置：／可看：」開頭、且沒有 id 的標籤列之外，**每一行**（清單列含編號／縮排、表格資料列、段落句）都是事實列，必含引據（見上方引據寫法）。
2. 用 Write 寫到 ${mdPath}，然後跑 \`bash ${gate} ${mdPath}\`；rc≠0 就只修被點名的那幾行（補 id 或改成票號＋state_word）再跑一次，最多 3 次；仍紅就停止、不發布，回報 gate 原文。
3. gate 綠後用 Skill 載入 artifact-design，再用 Artifact 工具發布（檔名 morning-report-${date}.html：把 markdown 轉成簡潔 HTML 頁，title「晨報 ${date}」，icon "report"${existingUrl ? '，url 參數填 ' + existingUrl + ' 更新同一頁' : ''}），回 URL。「待你決策」做成最醒目的第一區塊。**截圖必須看得到**：artifact 讀不到本機路徑，所以「可看」列的 png 先 \`mkdir -p ${imgDir}\`，用 \`sips -Z 720 <png> --out ${imgDir}/<檔名>.png\` 縮到長邊 720，再用 python3 轉 base64 以 \`<img src="data:image/png;base64,…" alt="<票號>">\` 內嵌（最多 6 張，總量 ≤6MB，超過再縮到 540；檔案不存在就只留文字路徑並在路徑後加「（檔已清）」，不要中止）。
4. 回傳 md_path／facts_path／facts_rc／gate_rc／gate_output／url／fact_count。不要在回覆裡貼整份報告（抽驗樣本由 orchestrator 用 gate 的 --sample 自己抽，你不必提供）。交回前自己核對一次：報告裡每一個票號、PR 號、sha、tag 都能在 ${factsPath} 找到；找不到的那一列刪掉。`,
  { label: 'compose', phase: 'Compose', model: 'sonnet', schema: COMPOSE_SCHEMA },
)

if (!composed) throw new Error('彙整員失敗（null）')
if (composed.facts_rc !== 0) log(`⚠ 事實收集腳本失敗（rc=${composed.facts_rc}）——報告只有缺席句`)
if (composed.gate_rc !== 0) log(`⚠ cite gate 紅（rc=${composed.gate_rc}），未發布：${composed.gate_output.slice(0, 300)}`)
else log(`晨報已發布：${composed.url}（${composed.fact_count} 條事實）`)

return { date, ...composed }
