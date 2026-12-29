# API.md — Sprout Day 後端契約（iOS 呼叫端視角）

> **這份文件是給 ios-dev 寫 client 程式碼時查的，不是給 DBA 看 schema 的。**
> 契約的真身是 `supabase/migrations/*.sql`（PostgREST 自動生成 + SECURITY DEFINER RPC）；
> 這份文件是從 migrations **機械抽出**（RPC 簽章、表清單）後**人工補上語意**（誰能呼叫、
> 副作用、併發語意、錯誤碼意義）的單一可消費版本。
>
> **不是凍結，是契約成品化＋機械對帳**（LS-41）：本專案 UI 尚未實作，硬凍結沒有要保護的
> 消費者；真實風險是 agent 用猜的（RPC 名／參數／錯誤碼語意）實作 UI 而不讀 migrations。
> 對帳規則：**任何 PR 改了 `supabase/migrations/` 或這份文件，`scripts/gates/api-contract-check.sh`
> 會比對本檔最下方「機械對帳清單」與 migrations 抽出的 RPC 簽章／表清單，兩邊沒有完全對上
> 就是紅燈**（改 schema 忘了同步這份文件、或這份文件寫了不存在的 RPC，都會被擋）。細節見
> `docs/COLLABORATION.md` §7。
>
> **這份文件涵蓋的分支狀態**：以 `development` 分支當下的 migrations 為準（含 LS-6／LS-15／
> LS-33／LS-36／LS-37／LS-40／LS-48／LS-52／LS-58／LS-66／LS-121）。

## 目錄

1. [連線基礎](#1-連線基礎)
2. [資料表讀寫路徑總覽](#2-資料表讀寫路徑總覽)
3. [逐表細節](#3-逐表細節)
4. [RPC 逐支文件](#4-rpc-逐支文件)
5. [錯誤碼全表](#5-錯誤碼全表)
6. [Storage：media bucket 與路徑規約](#6-storagemedia-bucket-與路徑規約)
7. [邀請／加入／核准狀態機](#7-邀請加入核准狀態機)
8. [多寶貝約束（children 一對多）](#8-多寶貝約束children-一對多)
9. [機械對帳清單（gate 讀取，勿手動改格式）](#9-機械對帳清單gate-讀取勿手動改格式)
10. [Edge Functions](#10-edge-functions)
11. [營運操作手冊](#11-營運操作手冊)

---

## 1. 連線基礎

- 後端＝Supabase：Postgres（PostgREST 自動生成 REST）＋ Auth ＋ Storage。iOS 端用
  `supabase-swift`，不要手刻 HTTP 呼叫。
- 所有資料表與 RPC 都在 `public` schema（`supabase/config.toml` 的 `api.schemas` 只暴露
  `public`／`graphql_public`）；`private` schema 的函式**不對外**，client 永遠呼叫不到，
  不需要也不應該嘗試。
- 認證：Supabase Auth（Sign in with Apple／Email OTP，LS-17；Google OAuth，LS-39——走
  `signInWithOAuth`＋`ASWebAuthenticationSession`／SwiftUI `WebAuthenticationSession`，
  redirect URL `sproutday://auth/callback`，不裝 Google Sign-In SDK；帳號密碼登入，
  LS-164——`client.auth.signIn(email:password:)`，審核帳號用，方案 B：app 內沒有密碼註冊
  入口，密碼帳號只由 admin API 建立）。所有表與 RPC 的權限判斷
  一律吃 `auth.uid()`（登入後的 JWT `sub`），未登入呼叫任何一支表或 RPC 都會被 RLS／
  RPC 內部檢查擋下（`42501`）。
- 綁定其他登入方式（LS-729，設定 › 帳號 › 登入方式）：Apple＝`linkIdentityWithIdToken`、Google＝
  `getLinkIdentityURL`＋同一個 redirect URL、解除＝`unlinkIdentity`、加上 Email＝`update(user:)`
  ＋`verifyOTP(type: .emailChange)`。綁定後 `auth.uid()` 不變。
  - Apple／Google 已屬於某個帳號時回 `identity_already_exists`（「別的帳號」與「就是目前帳號」同一個碼，
    client 重讀 identities 分辨）：拒絕，不合併帳號。要加的 Email 已屬於別的帳號回 `email_exists`。
  - 只剩一筆 identity 時後端拒絕解除（`single_identity_not_deletable`）。解除可能把帳號的主要 Email 換成
    剩下那筆的 Email，原本的 Email 就不能再收驗證碼登入。
  - Auth 設定要求：`enable_manual_linking = true`、`double_confirm_changes = false`、`email_change` 信件樣板
    顯示 `{{ .Token }}`。本機在 `supabase/config.toml`；**正式站另外設定，三項都到位才能發佈這個畫面**，
    否則綁定會失敗、加上 Email 收不到驗證碼。
- **沒有 `anon` 角色的資料存取**：`anon` 對 16＋1 張表與全部 12 支 RPC 都沒有任何權限
  （逐表逐支 revoke，見 `supabase/migrations/20260822120000_init_schema.sql` 檔尾與
  `supabase/tests/60_default_privileges.sql`）。App 內任何畫面都必須先完成登入才能打
  API，沒有「訪客瀏覽」路徑。
- Base URL／anon key：從 `Secrets.xcconfig`（gitignored）讀，不寫進這份文件，也不寫死在
  程式碼裡。

---

## 2. 資料表讀寫路徑總覽

**判斷一張表「能不能直接 `.from("table").insert(...)`」的原則**：看該表在 migrations 裡
對 `authenticated` 的 **table/column grant** 還在不在，RLS policy 只是第二道門——grant
先被收回的表，就算 policy 看起來允許，PostgREST 也會在到達 policy 之前先被 `42501`
擋下（先 grant 後 policy 是兩層獨立防線，這份文件也按這個順序解讀每一張表）。

| 表 | 讀 | 新增 | 修改 | 刪除 | 備註 |
|---|---|---|---|---|---|
| `profiles` | 同家庭成員互看 | 由 `auth.users` insert trigger 自動建立；`profiles_insert` policy 仍在，INSERT 自 LS-414 起由整表 grant 改為欄位級 grant（見下；LS-107 `ensureProfileExists` 的冪等 upsert 靠它），client 慣例上不直接 insert，若呼叫則是 upsert 冪等（`ON CONFLICT DO NOTHING`）；**INSERT 欄位級 grant 只開 `id`／`display_name`／`avatar_url`（LS-414）**——`deletion_requested_at`／`purged_at`／`suspended_at`／`eula_accepted_version`／`eula_accepted_at` 五個伺服器專屬旗標直接 INSERT 一律 `42501` | 僅自己 | ❌ 無 delete policy | 帳號刪除走 Auth 側 cascade。`eula_accepted_version`／`eula_accepted_at`（LS-197）：**client 讀得到、改不動**——只能透過 `accept_eula()` 寫入，見 §4／§11 |
| `families` | 我所屬的家庭 | 任何登入者（自建家庭），但 (a) 呼叫者已被停權，或 (b) `app_settings.registrations_open = false` 時一律拒絕（`LS052`／`LS054`，LS-179，見 §11） | `name`／`require_approval` 兩欄，owner-only | ❌ 無 delete policy | `storage_quota_bytes`／`storage_used_bytes` 兩個額度欄位永遠唯讀——不論身分，client 都改不動（只有 `media` 表的 trigger 與表擁有者能寫）。`suspended_at`（LS-179）：**client 讀得到**（停權事實本來就會從 `LS052`／`LS053` 揭露），但改不動，只有表擁有者（postgres，Dashboard／`db query --linked`）能寫；停權原因不在這張表上，見 §11 與 `private.suspension_notes` |
| `app_settings`（LS-179／LS-197） | `registrations_open`／`updated_at`／`id` 🔒 完全不可讀（`authenticated` 無 grant、無 policy）；`eula_version`（LS-197）**client 讀得到**（欄位級 `SELECT`＋`app_settings_select` policy，見 §11） | 🔒 唯讀（只有表擁有者能寫，見 §11） | 🔒 唯讀 | 🔒 唯讀 | 全域營運開關（`registrations_open`／`eula_version`）。`registrations_open` 只透過 `private.registrations_open()`（`SECURITY DEFINER`）供其他函式內部讀，client 不會直接碰到；`eula_version` 則刻意開放 client 直接讀（呼叫 `accept_eula()` 前需要知道目前版本），見 §11 |
| `family_members` | 我所屬家庭的成員 | 🔒 **RPC-only**（`request_join`／`approve_join`，直接 INSERT 已被 revoke） | 僅 `role`／`can_upload` 兩欄，owner-only | owner 移除任何人；任何人可自行退出 | LS-33/LS-6 收斂：不存在「owner 直接把任意 user_id 塞進成員名單」的路徑 |
| `invites` | owner 看自家的邀請碼 | 🔒 **RPC-only**（`create_invite`，直接 INSERT 已被 revoke） | 🔒 **無 UPDATE 路徑**（policy 與 grant 兩層都關，LS-37） | owner 撤銷（DELETE，cascade 掉底下的 pending 申請） | 撤銷邀請碼＝DELETE 該列，沒有「軟撤銷」欄位 |
| `children` | 我所屬家庭的孩子；**不分角色、不分軟刪與否**——owner／member／viewer 都讀得到全部列，含已軟刪的（`deleted_at`／`deleted_by` 對所有人都是可見的唯讀旗標，R1 I3/I4） | 🔒 **RPC-only**（`create_child`，owner／member 皆可，直接 INSERT 已被 revoke） | 🔒 **RPC-only**：內容（`name`／`birthday`／`avatar_url`）owner／member 皆可用 `update_child`；軟刪／還原（`deleted_at`／`deleted_by`）僅 owner 用 `set_child_deleted`（直接 UPDATE 已被 revoke） | 🔒 **無 DELETE 路徑**（R1 I5：直接硬刪會繞過 30 天保護，policy 與 grant 兩層都關，連 owner 也沒有） | LS-66 收斂：`family_id` 建立後不可變（trigger 額外把關）；軟刪 30 天內可還原（重複軟刪 no-op，不刷新時鐘，見 §4），超過拿 `LS043`；已軟刪的孩子不能再被指定為新內容的標記（`LS044`，LS-121 起守門搬到 `diary_children`／`album_children` 連結表的 `BEFORE INSERT` trigger）；既有標記不隨軟刪連動，見 §8 |
| `growth_records`（LS-255） | 我所屬家庭**未刪**的成長紀錄（身高／體重／頭圍） | owner／member（`author_id` 必須是自己） | 僅內容欄位（`measured_on`／`height_cm`／`weight_kg`／`head_cm`／`note`），**僅原作者本人**（owner 不在這條路徑——見 §3「為什麼 growth_records 用了真 RLS」） | 🔒 **無直接 DELETE 路徑**；軟刪唯一路徑是 `delete_growth_record` RPC（作者本人，或該家庭 owner——不限作者，見 §4） | 真 RLS 直接開放 INSERT／UPDATE（不是 diaries/albums/comments/children 那種 RPC-only 收斂）：`deleted_at`／`deleted_by` 兩欄對 authenticated 無 UPDATE grant，唯一寫入路徑是 `delete_growth_record`（`SECURITY DEFINER`）；設計理由見 §3。**`updated_at` 自 LS-337 起由 `private.touch_updated_at()` BEFORE UPDATE trigger 強制 `now()`**——欄位級 grant 仍開放（`upsert_growth_record` 的 UPDATE 陳述式需要），直接 `PATCH` 這一欄不會被 `42501` 擋下，但寫入的值一律被覆寫，呼叫端指定的值不會生效 |
| `food_catalog`（LS-325，LS-339 起 274 種） | 任一登入使用者，全表 | 🔒 **唯讀**（只有 migration 以表擁有者身分寫入 seed，`authenticated` 無任何寫入 grant） | 🔒 唯讀 | 🔒 唯讀 | 飲食圖鑑靜態目錄，274 種台灣常見食物（蔬菜 91／水果 46／蛋白質 72／其餘 5 類 65），8 類，v1 不開放自訂（LS-310 F1a）；`id` 同時是插圖資產名（F3a）；`allergens`／`min_age_months` 純資訊，附免責聲明（F2a）。見 §3 |
| `child_food_records`（LS-325） | 我所屬家庭**未刪**的飲食圖鑑記錄（每寶貝每食物一筆「第一次吃到」） | owner／member（`author_id` 必須是自己）；建議走 `upsert_child_food_record` RPC（自然鍵 upsert，見 §4） | 僅內容欄位（`first_tried_on`／`media_id`／`note`／`reaction`），**僅原作者本人**（owner 不在這條路徑，同 `growth_records`） | 🔒 **無直接 DELETE 路徑**；軟刪唯一路徑是 `delete_child_food_record` RPC（作者本人，或該家庭 owner） | 權限模型逐字沿用 `growth_records`（見 §3）；同一寶貝同一食物最多一筆未軟刪紀錄（partial unique index），軟刪後可再新增；時間軸產生 `food_first` 卡片，見 §3「`feed_items`」／§4 `get_family_timeline`。**`updated_at` 自 LS-337 起同 `growth_records`，由共用的 `private.touch_updated_at()` trigger 強制 `now()`** |
| `media` | 我所屬家庭**尚未軟刪**的檔案中繼資料，**上傳者自己的例外**——不論是否已軟刪都看得到自己上傳的列（`deleted_at is null or uploaded_by = auth.uid()`，LS-155 R2 起；與 `children` 全員可見已軟刪列的例外不同，這裡只有上傳者本人是例外，見 §3「`media_select` 過濾」段落的已知殘留缺口） | 有上傳權者（`uploaded_by` 必須是自己） | 僅 `taken_at`／`deleted_at`／`width`／`height` 四欄；owner 任意列，上傳者僅自己上傳的**且當下仍有上傳權** | **文件承諾「owner 任意列」，實際只對 owner 自己上傳的列與尚未軟刪的別人的列成立**（一般刪除走 `deleted_at`）——owner 對「別人上傳、已軟刪」的列直接 `DELETE` 會因為 R2 的 `media_select` 把該列藏起來而**靜默影響 0 列**（LS-155 R2 review m1 實測，見 §3 殘留缺口段落）；真正的 owner moderation 請走 `remove_content_as_owner('media', id)`（`SECURITY DEFINER`，不受這個限制） | `byte_size`／`storage_path`／`family_id`／`uploaded_by`／`thumb_path`／`thumb_width`／`thumb_height`（LS-128）／`duration_seconds`（LS-134）一旦寫入不可改；`can_upload` 被 owner 關掉後，非 owner 的原上傳者連軟刪除自己的照片都會被拒（`42501`），見 §3；寶貝標記唯一路徑是 `set_media_children`／`set_media_children_batch` RPC（見下 `media_children` 列與 §4）；**`created_at` 自 LS-337 起、`deleted_at` 自 LS-414 起欄位級 INSERT grant 已排除**（伺服器專屬，見 §3；軟刪唯一路徑是 UPDATE `deleted_at`） |
| `media_children`（LS-317） | 我所屬家庭，任一角色（含 viewer） | 🔒 **RPC-only**（`set_media_children`／`set_media_children_batch`，直接 INSERT 已被 revoke） | 🔒 **無 UPDATE 語意**——覆蓋是同一交易內先刪後插，不是對既有列 UPDATE | 🔒 **RPC-only**（同上，直接 DELETE 已被 revoke） | 照片／影片 ↔ 孩子多對多標記，沿 `album_children`（LS-121）先例；`media` 本身沒有 hybrid 模式，授權門檻是「上傳者本人且當下仍有上傳權，或該家庭 owner」（同 `media_update` policy，不是建立者分支），見 §8 |
| `albums` | 我所屬家庭的相簿 | owner／member（`created_by` 必須是自己；**`created_at` 自 LS-337 起、`deleted_at`／`deleted_by` 自 LS-414 起欄位級 INSERT grant 已排除**，伺服器專屬，直接 INSERT 帶這些欄一律 `42501`，見 §3） | 🔀 **混合模式（LS-52；LS-57 R2 起範圍限縮；LS-121 起 `child_id` 移出本表）**：內容（title／cover_media_id）僅建立者本人直接 `.update()`（**LS-408：作者離開家庭〔刪帳號／被移除〕後，該家庭 owner 可接手改孤兒相簿；作者仍在時只有作者可改**）；`deleted_at`／`deleted_by`／`family_id` 三欄自 LS-57 R2 起對 `authenticated` 已無 UPDATE 欄位級 grant，唯一路徑是 `set_album_deleted` RPC；寶貝標記唯一路徑是 `set_album_children` RPC（見 §4） | owner-only | Viewer 不可建立相簿；owner 對「作者仍在家庭」的別人相簿內容**沒有**直接 `.update()` 路徑——見 §3「為什麼 albums／comments／diaries 曾經、現在用了不同的寫入模型」；`album_children`（見下）任何一列的 `child_id` 指向一個已軟刪的孩子時 INSERT 皆拿 `LS044`，見 §8。**作者刪帳號後相簿保留（LS-401）**：`delete_my_account()` 不再軟刪呼叫者建立的相簿（家庭相簿是共有物）；`created_by` 之後不再是任何家庭成員（`auth.users` 刪除後因 `on delete set null` 變 `NULL`）＝孤兒相簿：標題／封面自 LS-408 起由該家庭 owner 接手（`albums_update` 孤兒分支），寶貝標記（`set_album_children`）自 LS-409 起同樣由該家庭 owner 接手，owner 另可 `set_album_deleted`，見 §3「albums」與 §4 `delete_my_account()` |
| `album_media` | 同上 | owner／member | owner／member | owner／member | 連結表自帶 `family_id`，policy 不必 join 回 `albums` |
| `album_summaries`（LS-200，view） | 我所屬家庭的相簿，逐列多帶 `visible_media_count`／`latest_media_id`／`latest_thumb_path`／`latest_storage_path`／`cover_thumb_path`／`cover_storage_path` 六個彙總欄——只算呼叫者依 RLS 看得到的 media | ❌ 沒有寫入語意（view，無 INSERT grant） | ❌ 同上 | ❌ 同上 | `security_invoker=true`，`albums_select`／`album_media_select`／`media_select` 三條既有 policy 逐使用者生效，取代 client 端 `album_media(count)` 內嵌 aggregate 的連結列計數口徑（LS-165 R2）；**欄位於 `CREATE VIEW` 當下凍結**，`albums` 加欄需重建 view 才會補上，見 §3「albums / diaries」 |
| `album_children`（LS-121） | 我所屬家庭，任一角色（含 viewer） | 🔒 **RPC-only**（`set_album_children`，直接 INSERT 已被 revoke） | 🔒 **無 UPDATE 語意**——覆蓋是同一交易內先刪後插，不是對既有列 UPDATE | 🔒 **RPC-only**（`set_album_children`，直接 DELETE 已被 revoke） | 相簿 ↔ 孩子多對多標記，取代舊版 `albums.child_id` 單一欄位；見 §8 |
| `diaries` | 我所屬家庭的日記 | 🔒 **RPC-only**（`create_diary_entry`，直接 INSERT 已被 revoke） | 🔒 **RPC-only**：內容（body／entry_date／寶貝標記）僅作者本人用 `update_diary_entry`；軟刪／還原（`deleted_at`）作者自己的或 owner 任何一篇，皆用 `set_diary_deleted`（直接 UPDATE 已被 revoke） | owner-only（硬刪，policy 未變） | LS-48 收斂：owner 不能像 `albums` 那樣直接改寫別人日記的內容，只能移除。**LS-57**：owner 軟刪的日記，作者無法自行還原（`LS027`），見 §4。**LS-121**：`child_id` 移出本表，寶貝標記併入 `update_diary_entry` 的 `p_child_ids` 陣列參數，見 §4／§8 |
| `diary_media` | 同上 | owner／member | owner／member | owner／member | 同 `album_media` |
| `diary_children`（LS-121） | 我所屬家庭，任一角色（含 viewer） | 🔒 **RPC-only**（`create_diary_entry`／`update_diary_entry`，直接 INSERT 已被 revoke） | 🔒 **無 UPDATE 語意**——覆蓋是同一交易內先刪後插，不是對既有列 UPDATE | 🔒 **RPC-only**（`update_diary_entry`，直接 DELETE 已被 revoke） | 日記 ↔ 孩子多對多標記，取代舊版 `diaries.child_id` 單一欄位；見 §8 |
| `comments` | 我所屬家庭 | 🔒 **RPC-only**（`create_comment`，直接 INSERT 已被 revoke） | 🔒 **RPC-only**：內容（`body`）僅作者本人用 `update_comment`；軟刪／還原（`deleted_at`）作者自己的或 owner 任何一則，皆用 `set_comment_deleted`（直接 UPDATE 已被 revoke） | owner-only（硬刪，policy 未變） | LS-58 收斂：取代 LS-52 的 hybrid 模式，理由與 `diaries` 同型（見 §3「為什麼 albums／comments／diaries 曾經、現在用了不同的寫入模型」）；Viewer 仍能呼叫 `create_comment`／`update_comment`，符合 PLAN §3。**LS-57**：owner 軟刪的留言，作者無法自行還原（`LS027`），見 §4 |
| `reactions` | 我所屬家庭 | 🔒 **RPC-only**（`toggle_reaction`，直接 INSERT 已被 revoke） | ❌ 無 update policy（沒有可改的內容欄位） | 🔒 **RPC-only**（`toggle_reaction`，直接 DELETE 已被 revoke） | LS-58：加入／收回都收斂進 `toggle_reaction`，不再需要呼叫端自己處理 `23505`（見 §4） |
| `device_tokens` | 僅自己的裝置 | ⚠️ 見下方 | 僅自己 | 僅自己 | **換裝置／換帳號登入請務必呼叫 `register_device_token` RPC，不要直接 INSERT／UPSERT**（見 §4）。**`updated_at` 自 LS-337 起由 `private.touch_updated_at()` trigger（掛 BEFORE INSERT OR UPDATE，因為本表對 `authenticated` 是整表 grant，INSERT 也碰得到這欄）強制 `now()`**，直接 `.insert()`／`.update()` 自己的裝置列帶自訂 `updated_at` 不會被拒，但寫入值一律被覆寫 |
| `feed_items` | 我所屬家庭的時間軸 | 🔒 唯讀（trigger 維護） | 🔒 唯讀 | 🔒 唯讀 | 沒有任何 client 可寫入的路徑，連 grant 都沒有；混排查詢建議走 `get_family_timeline` RPC（見 §4），不要直接 `.from("feed_items")` 拼 keyset 條件。**LS-121**：`child_id` 欄位已移除（一個項目可以標多個孩子，單一欄位不再成立），單寶貝篩選改走 `feed_item_children`（見下） |
| `feed_item_children`（LS-121） | 我所屬家庭的時間軸，依孩子展開 | 🔒 唯讀（trigger 維護） | 🔒 唯讀 | 🔒 唯讀 | `get_family_timeline` 的 `p_child_id` 篩選查詢引擎，不建議 client 直接查這張表；見 §8 |
| `content_reports` | 自己送出的＋（若是 owner）自家的 | **任何家庭成員**；建議走 `report_content` RPC（去重＋跨家庭檢查，見 §4）；**`created_at` 自 LS-337 起、`status` 自 LS-414 起欄位級 INSERT grant 已排除**（`status` 一律吃 default `pending`，直接 INSERT 帶 `status` 一律 `42501`） | 僅 `status` 欄，owner-only，且只能改成 `resolved`（不能 `dismissed`） | ❌ 無 delete policy | 駁回（`dismissed`）保留給平台方用 `service_role`／Dashboard 處理；owner 也可用 `remove_content_as_owner` RPC 移除內容並連帶標記相關檢舉 resolved |
| `blocked_users` | 僅自己封鎖的名單（`blocker_id = 我`） | 僅自己；建議走 `block_user` RPC（冪等）；**`created_at` 自 LS-337 起欄位級 INSERT grant 已排除**（同上） | ❌ 無 update policy | 僅自己；建議走 `unblock_user` RPC（冪等） | 被封鎖者看不到自己被封鎖；封鎖後對方內容在時間軸／留言／相簿三處查詢一律過濾，見 §3 |
| `join_requests` | 自己送出的申請＋（若是 owner）自家的待審申請 | 🔒 **RPC-only**（`request_join`） | 🔒 **RPC-only**（`approve_join`／`reject_join`／`withdraw_join`） | 🔒 無 delete policy | 沒有任何 client 直接寫入路徑，grant 只有 SELECT |
| `notification_events` | 🔒 **完全不可讀**（成員無 grant 也無 policy） | 🔒 唯讀（trigger 維護） | 🔒 唯讀 | 🔒 唯讀 | LS-58：推播彙總佇列的資料面，只給 `service_role`（LS-22 的 Edge Function）讀寫；見 §3 |

**寫入路徑小結（給 iOS 呼叫端的心智模型）**：`family_members`／`invites`／`join_requests`／
`diaries`／`comments`／`reactions`／`children`／`diary_children`／`album_children`／
`media_children`
十張表**完全不能**用 `.insert()`／`.update()`／`.delete()`（`family_members` 的
`role`／`can_upload` 例外，見上表；`diaries`／`comments` 的硬刪 `.delete()` 仍走
policy 直接允許，見上表；`children` 自 R1 起連硬刪都收回，三種操作對 `children`
**無任何例外**——見上表 `children` 列；`diary_children`／`album_children`
自 LS-121 起、`media_children`（LS-317）自本票起是全新的表，一開始就沒有任何
直接寫入 grant，見 §8），一律呼叫對應
RPC；`feed_items`／`feed_item_children` 兩張表完全唯讀（`authenticated` 有 `SELECT`
grant，但沒有任何寫入 grant，見上表）；
其餘表可用 PostgREST 的 `.from(...)` 直接讀寫，但每張表都有欄位級或列級限制，寫
超出範圍會拿到 `42501`（grant 層）或該欄位的 `CHECK`/`NOT NULL` 違反碼（policy
通過但值不合法）。

**例外（LS-52，僅 `albums` 適用，**LS-57 R2 起限縮到內容欄位，LS-121 起
`child_id` 移出本表、內容欄位只剩兩個**）：owner 越權 `.update()` 內容欄位
（`title`／`cover_media_id`）不會回 `42501`，而是靜默影響 0 列**——`albums_update`
的 USING 子句只有「建立者本人」與「owner 對孤兒相簿」（LS-408）兩個分支，owner 對「作者仍在家庭」的別人相簿下 `.update()` 這兩欄時，那一列根本不在 USING 比對得到的範圍內，
Postgres 對「比對不上 USING 的列」的標準反應是直接排除、不觸發任何錯誤（跟對一個
不存在的 `id` 下 `.update()` 一樣，`PATCH` 回應是 200 但 body 是空陣列，不是 4xx）。
這**不是** grant 層限制（不會有 `42501`），也不是 `CHECK` 違反（不會有 `23514`）——
呼叫端必須自己檢查回傳的受影響列數／`return=representation` 的內容判斷「這次
`.update()` 到底改到了沒有」，不能假設「沒有丟出錯誤＝改到了」。owner 想對別人的
相簿做事，唯一有意義的操作是移除／還原，要呼叫 `set_album_deleted` RPC（見
§4）——這支呼叫失敗時**會**丟出明確的 `42501`／`LS023`，不會有「靜默 0 列」這種
模稜兩可的結果。**`comments` 不再適用這條例外**：LS-58 把 `comments` 的寫入面整個
收斂成 RPC-only（同 `diaries`），直接 `.update()` 對任何人（含作者本人）都會回
`42501`，不會有靜默 0 列的情況；`set_comment_deleted` 對失敗情境的保證與
`set_album_deleted` 相同。

**`deleted_at`／`deleted_by`／`family_id` 不適用這條「靜默 0 列」例外——LS-57 R2
起這三欄對 `authenticated` 已無 UPDATE 欄位級 grant，任何人（不論是不是 owner、
是不是建立者、改的是不是自己的相簿）直接 `.update()` 這三欄一律 `42501`**，在
PostgreSQL 解析 UPDATE 語句時就被擋下，連 RLS 的 USING 子句都不會被評估到，跟
「這一列不在 USING 比對得到的範圍內」是完全不同的機制（R1 版本時 `albums` 對這
三欄還是整表 grant，owner 對別人相簿的 `deleted_at` 直接 `.update()` 當時確實是
落在上一段的「靜默 0 列」；R2 的欄位級收斂把這個行為統一改成明確的 `42501`，
不論呼叫者是誰）。想軟刪／還原相簿，唯一路徑是 `set_album_deleted` RPC（見
§4）——這支呼叫失敗一樣有明確錯誤碼（`42501`／`LS023`／`LS027`），不會有「靜默
0 列」或「猜不到到底改到了沒」的情況。

**過渡期擋寫（LS-151，R2 訂正範圍）**：`profiles.deletion_requested_at` 非
`NULL`（呼叫過 `delete_my_account()`、還沒被 Edge Function `delete-account` 真正
刪除 `auth.users` 的窗口期）時，`families`／`media`／`diaries`／`albums`／
`children`／`comments`／`join_requests`／`growth_records`（LS-255）／
`child_food_records`（LS-325）九張表的
`INSERT` 一律拒絕（`LS051`），
`family_members` 額外擋 `UPDATE OF role, user_id`——不論走的是直接 `.insert()`
還是任何 `SECURITY DEFINER` RPC（`create_child`／`create_diary_entry`／
`create_comment`／`approve_join`／`request_join`／建立新家庭時自動寫入 owner 的
內建 trigger 皆同）——見 §「Edge Functions」。這是**第二道防線**（縱深防禦），
`family_members`／`join_requests` 的 guard 查的是「被寫入的人」而不是操作者的
`auth.uid()`（R2 訂正 merge-review R1 B1）。第一道、真正保證「刪除一定成功」的
是 §「Edge Functions」`finalize_account_deletion()`。這**不是**額外的權限收斂，
是暫時性的帳號狀態拒絕：`deletion_requested_at` 清除（帳號真的被刪、`profiles`
隨 `auth.users` cascade 消失）之後這個限制自然不存在，不會有任何一個仍在使用中
的帳號撞到這個碼。

---

## 3. 逐表細節

以下只列**呼叫端會直接用到**的欄位語意；完整欄位型別以 `supabase/migrations/20260822120000_init_schema.sql`
與 `20260823010000_join_approval.sql` 為準。

### `profiles`
- `id`＝`auth.users.id`。**由 `auth.users` 的 AFTER INSERT trigger
  （`private.handle_new_auth_user()`，LS-110）自動建立**，登入流程不需要、也不應該
  自己 `insert` 一列——`display_name` 由 `private.derive_display_name()` 正規化
  推導：依序取 `raw_user_meta_data->>'full_name'`、`->>'name'`、email 帳號部分，
  每個候選先去頭尾空白再截斷到 50 字，空字串／全空白視同沒有該候選；三者都落空時
  保底 `新成員`（永遠非空、永遠 ≤ 50 字，不會撞 `profiles_display_name_check`）。
  `avatar_url` 取 `raw_user_meta_data->>'avatar_url'`（去空白後為空字串也視為
  `NULL`）。client 只做 `update`（改自己的 `display_name`／`avatar_url`）；`profiles_insert`
  policy 仍在；INSERT 自 LS-414 起由整表 grant 改為欄位級 grant（先整表 revoke 再只開
  `id`／`display_name`／`avatar_url`，LS-107 `ensureProfileExists` 的冪等 upsert 只送
  前兩欄，靠這條路徑）——`deletion_requested_at`／`purged_at`／`suspended_at`／
  `eula_accepted_version`／`eula_accepted_at` 直接 INSERT 一律 `42501`（純縱深防禦：
  與 UPDATE 早已只開兩欄的收斂對齊）。**trigger／回填都只 `insert`、不 `update`**——既有列的
  `display_name` 永遠不會被回填或之後的觸發再覆寫（trigger 已建過的使用者不會二次
  觸發；回填只補「缺列」；兩者都用 `on conflict (id) do nothing`），即使 client 先
  以 `ensureProfileExists` 建了一列、`display_name` 停在 email 帳號部分，也不會被
  之後任何流程改掉，需要使用者自己透過 `update` 改名。
- 只看得到：自己 ＋ 與自己同家庭的人（`private.peer_profile_ids()`）。陌生使用者的
  `display_name`／`avatar_url` 不會外洩。
- `deletion_requested_at`（LS-143）：`delete_my_account()` 成功後寫入，`NULL`＝
  未請求刪除。**client 對這一欄沒有 `UPDATE` 權限**（欄位級 grant 收斂，直接
  `.update()` 一律 `42501`）——`authenticated` 對 `profiles` 原本是整表 `UPDATE`
  grant，本欄新增時已改成「先收回整表、只重開 `display_name`／`avatar_url`」，見
  `20260903084231_delete_account.sql` 檔頭；只能透過 `delete_my_account()` 寫入。
  這一欄只是**資料面的請求標記**，不是刪除本身——`auth.users` 的實際刪除（連帶
  cascade 掉這一列）由另一支以 `service_role` 執行的流程完成（Edge Function
  `delete-account`，LS-151，見 §4 `delete_my_account`與§「Edge Functions」）。
  `service_role` 對這張表只有欄位級 `grant select (id, deletion_requested_at)`
  （LS-151 R2 收斂範圍，merge-review R1 i1，`20260903115014_delete_account_edge_support.sql`）
  ——Edge Function 與 `finalize_account_deletion()` 只需要讀這兩欄判斷是否放行，
  沒有寫入需求，也不需要整表 SELECT。
- `suspended_at`（LS-179，PLAN §10-B）：**client 讀得到、改不動**——`authenticated`
  對 `profiles` 是表級 SELECT grant（見上方），新欄位自動被涵蓋，停權事實本來就
  會從每一次操作失敗的 `LS052` 揭露，這裡讀得到不算額外資訊洩漏；UPDATE 沒有
  這一欄的 grant，只有表擁有者（postgres，Dashboard／`db query --linked`）能寫。
  非 `NULL` 時，這個使用者對「所有」家庭資料的讀寫與既有 RPC 入口一律拒絕
  （`LS052`），但**自己的 `profiles` 列不受影響**——他仍然看得到、改得動自己的
  `display_name`／`avatar_url`（範圍決策，理由見 migration
  `20260904212530_suspension_and_registrations.sql` 第 3 段）。**停權原因**
  （稽核用）**不放在這張表上**——`authenticated` 是表級 SELECT，任何欄位都會
  被自動涵蓋，稽核原因（可能含第三方個資）不能讓被停權者自己讀得到；原因存在
  `private.suspension_notes`（只有表擁有者，postgres；`service_role` 若日後
  需要須另外 grant——目前零 grant，同 `service_role` 對 `app_settings`／
  `profiles`／`families` 的既有慣例，R2，merge-review R1 MAJOR-1，n3 訂正）。
  停權操作方式見
  §11。
- `eula_accepted_version`／`eula_accepted_at`（LS-197，PLAN §6 第 7 項／
  §10-B）：使用者最近一次同意 EULA 的版本與時間，`NULL`＝從未同意過。**client
  讀得到、改不動**——理由同 `suspended_at`／`deletion_requested_at`：
  `authenticated` 對 `profiles` 的 `UPDATE` grant 早就收斂成只開
  `display_name`／`avatar_url` 兩欄（LS-143），這兩個新欄位天生不在允許清單
  內，只能透過 `accept_eula()`（見 §4）寫入。同意紀錄可稽核：兩欄一經寫入即
  保留最近一次同意的版本與時間戳，不會被 client 竄改。

### `families`
- `storage_quota_bytes`／`storage_used_bytes`：**唯讀**，client 完全看不到自己能改的欄位
  以外的東西被寫入——這兩欄只由 `media` 表的 trigger（`private.media_storage_sync`）與
  `service_role` 維護。額度用完時不是查這兩欄比大小，是等 `media` 的 INSERT/UPDATE
  回傳 `LS002`。
- `require_approval`（LS-33）：`true`＝邀請碼申請需 owner 核准（新家庭預設值）；
  `false`＝驗碼通過即直接入家。只有 owner 能改（`update (require_approval)`）。
- **建立家庭**：`insert into families (name, created_by)`，`created_by` 必須是自己
  （`auth.uid()`）。DB trigger 會自動把建立者寫成第一位 owner——不需要，也不能，額外自己
  `insert` 一列 `family_members`。這條路徑對任何登入者開放（PLAN §9-C5：陌生人下載
  app 後必須能自建家庭），但會被下面兩個旗標擋下（LS-179）：呼叫者已被停權
  （`LS052`）或 `app_settings.registrations_open = false`（`LS054`，PLAN §10-A(3)）。
  **只擋這條自建路徑**——憑邀請碼加入既有家庭（`request_join`／`approve_join`）
  完全不碰 `families` 表，不受 `registrations_open` 影響。
- `suspended_at`（LS-179，PLAN §10-B）：client 讀得到、改不動，理由同
  `profiles.suspended_at`。非 `NULL` 時，這個家庭的全部成員（不分角色，**含
  建立者本人**——R2 merge-review m2 訂正：`families_select` 的 `created_by`
  分支原本漏了這個判斷，建立者即使本人未被個別停權，家庭停權後仍能透過那個
  分支看到 1 列）對這個家庭的資料一律拒絕讀寫（`LS053`）；成員對「其他」家庭
  不受影響。停權原因不放在這張表上，同樣存在 `private.suspension_notes`。
  停權操作方式見 §11。

### `family_members`
- 加入家庭的唯一路徑是 `request_join` RPC（見 §4／§7），owner 審核走 `approve_join`；
  **不存在**「owner 直接 `insert` 一列把任意 user_id 塞進來」的路徑（LS-33 收斂）。
- Owner 只能改 `role`（升降）與 `can_upload`（逐人開關上傳），不能改 `user_id`／
  `family_id`（防止「把既有列的歸屬改寫成陌生人」這條側門，LS-33 §6b）。
- `family_members.can_upload`：預設 `true`（member 預設可上傳）。owner 才有的欄位。
- 移除成員／自行退出都走 `DELETE`。**最後一位 owner 無法被移除或降級**——DB trigger
  （`private.enforce_family_has_owner`）會擋下並回傳 `LS001`；要先把另一人升為 owner。
- **唯一 owner、家庭仍有其他成員時退出／被移除 → `LS057`（LS-206）**：新增的
  `private.enforce_ownership_transfer_before_leave`（`BEFORE DELETE` row-level
  trigger）比上面那條既有的 `LS001`（`AFTER STATEMENT` trigger）先觸發，專門攔
  「role='owner'、該家庭無其他 owner、但仍有其他成員」這個情境，給出比 `LS001`
  更明確的訊息與 `DETAIL`（`{"family_id","family_name"}`，供 client 導向轉移
  owner 的畫面）。`LS001` 仍在、範圍仍然更廣（涵蓋 UPDATE 降級、以及本條件以外
  會導致 0 owner 的情況），只是這個特定情境會先被 `LS057` 攔下。**唯一 owner
  兼唯一成員**直接對 `family_members` 下一句 `DELETE`（不經過 `delete_my_
  account()`、不刪 `families` 本身）**仍被既有 `LS001` 擋下**——這是刻意的
  設計，不是遺漏：這個狀態轉換與 `delete_my_account()` 兩位共同 owner 併發
  刪帳號時「後動者必須被 `LS001` 擋下強迫重試」的既有安全網
  （`supabase/tests/concurrency/delete_account_race_*.sql`，LS-143）是同一個
  資料庫狀態轉換，無法在 trigger 層級用呼叫者身份區分，完整推演見
  `supabase/migrations/20260905132350_family_ownership_guard.sql` 檔頭「刻意
  不做的事」。要離開唯一成員的獨居家，正確路徑一律是 `delete_my_account()`
  （見 §4，本來就會正確 cascade 掉整個家庭）。
- **轉移 owner 身份請呼叫 `transfer_ownership` RPC（見 §4，LS-206）**，不要用
  兩次直接 `UPDATE role`（非原子，且無法與同時退出／另一筆轉移排隊）。上面
  「Owner 只能改 role」那條直接 `UPDATE` 路徑本身**沒有被收回**，但只保留給
  **單向升格**（例如再加開一位共同 owner，不涉及自己降級的場景）；任何會把
  自己從 owner 降級、同時把別人升成 owner 的操作，一律走 `transfer_ownership`。

### `invites`
- 產碼只能呼叫 `create_invite` RPC；**沒有 UPDATE 路徑**，撤銷邀請碼＝`DELETE`
  該列（會 cascade 掉底下所有 pending 的 `join_requests`）。
- `code`：**6 碼**（LS-90，LS-89 裁決 A；原為 8 碼，見下方「LS-90 變更說明」）、
  大寫、字元集 `23456789ABCDEFGHJKLMNPQRSTUVWXYZ`（拿掉 `0/O/1/I`）——32 字元＝
  2 的冪，每碼滿的 5 bits，6 碼合計 30 bit 熵。
- `max_uses`／`used_count`：次數在「申請成立」（`request_join` 呼叫成功）時就消耗，
  **不是**核准時才扣；拒絕／撤回不退還次數。

**LS-90 變更說明（2026-08-25，LS-89 使用者裁決 A）**：邀請碼長度 8→6，字元表不變。
LS-46 使用者定案本來就是「邀請碼英數 6 碼」，LS-33 落地時誤植成 8 碼／40 bit
（正式站已部署）；LS-30 PR #136 review 發現這個落差，LS-89 裁決改後端配合定案。
**既有未過期的邀請碼在這支 migration
（`supabase/migrations/20260825070627_invite_code_6.sql`）套用時一律失效**
（`update invites set expires_at = now() where expires_at > now()`）——正式站當時
沒有真實家庭在使用邀請碼，用失效（改 `expires_at`）而不是刪除，稽核紀錄與底下
已核准／拒絕的 `join_requests` 都保留。`request_join` 沒有變動：它本來就不對
輸入碼做長度／格式檢查，直接交給既有的三段檢查分流，這對 8 碼舊格式碼會有兩種
結果（R1 F1 訂正）：**曾經真實存在、被上面那句 UPDATE 標記過期的列**（列還在，
只是 `expires_at` 已是過去）→ 找得到列但已過期 → `LS011`；**從來沒被
`create_invite` 產生過的字串**（單純打錯或亂猜）→ 查無此列 → `LS010`（見 §4）。

### `children`
- `family_id, id` 有複合 UNIQUE，供 `albums`/`diaries` 的複合外鍵綁定同家庭。
- 一個 family 可以有多個 children（1 家庭 : N 孩子），見 §8。
- **寫入面 RPC-only（LS-66）**：新增用 `create_child`（owner／member 皆可）、編輯用
  `update_child`（owner／member 皆可，仍是該家庭成員才行，被降級成 viewer 之後不能
  再編輯）、軟刪／還原用 `set_child_deleted`（**僅 owner**，比 `create_child`／
  `update_child` 窄——刪除是比新增／編輯重的破壞性動作）。直接 `.insert()`／
  `.update()` 一律 `42501`（見 §2）。**硬刪路徑不存在**（R1 I5）：`children_delete`
  policy 已改成一律拒絕、`DELETE` grant 也收回，連 owner 都沒有直接
  `.delete()` 的路徑——原本 owner-only 的直接硬刪會繞過 30 天可還原的保護（把整列
  連 `diary_children`/`album_children` 底下掛著的標記一起清光），LS-47 定案的硬刪流程本該
  走 §10 破壞性流程，不該是這裡順手留下的後門。「30 天後真正怎麼清除或永久保留」
  留給排程票，屆時若要開放硬刪，須是那張票另外設計、走 §10 授權。
- **`family_id` 建立後不可變**：`update_child` 的參數本來就不含 `family_id`，另外
  還有一支 DB trigger（`children_family_immutable`）做二次防護——任何試圖改動
  `family_id` 的 UPDATE 都會被擋下（`42501`；LS-57 R2／I1 對齊，原本的專屬碼
  `LS040` 已撤，改用跟 `diaries`／`albums`／`comments` 一致的裸 `42501`），即使
  未來的 RPC 改版不慎誤寫也擋得住。
- **軟刪＝30 天內可還原**（`deleted_at`／`deleted_by`，LS-66；LS-47 定案第④題）：
  `set_child_deleted(p_deleted = true)` 軟刪；`p_deleted = false` 還原，但
  **`deleted_at` 超過 30 天前會被拒絕（`LS043`）**——30 天後的實際清除／保留策略
  留給排程票，本票只做「30 天內可還原」這個邊界語意，RPC 層面就先擋，不留給 UI
  自己判斷時限。**重複軟刪是 no-op**（R1 I1/I2）：對已經是軟刪狀態的孩子再次呼叫
  `set_child_deleted(true)`，`deleted_at`／`deleted_by` 完全不變，不會刷新時間戳
  （否則 owner 可以無限延後 30 天邊界）也不會把歸屬洗成這次呼叫者（語意對齊 LS-57
  對 `diaries`/`albums`/`comments` 的 `deleted_by` 推導規則）；只有「從 active 到
  已軟刪」這一次真正的轉換才寫入新值，還原後再重新軟刪才會重新計時、重新歸屬。
  **照片／日記掛在這個孩子底下的既有標記不會隨軟刪連動**（LS-121 起標記住在
  `diary_children`／`album_children` 連結表，不是 `albums`/`diaries` 本體的單一
  欄位）——既有標記列完全不受影響，繼續存在、繼續可讀，那些日記／相簿也仍可繼續
  軟刪／還原／編輯自己（見 §8）；但**已軟刪的孩子不能再被指定為新內容的標記**——
  `diary_children`/`album_children` 各有一支 `BEFORE INSERT` trigger，凡是要新增
  一列標記、且指向的孩子已軟刪（新建立內容時指定，或既有內容改標記到別的已軟刪
  孩子），一律拿 `LS044`（R1 I3；LS-121 起守門搬到連結表，函式沿用不變）。
- **軟刪旗標的可見性**：**不分角色、不分軟刪與否**——同家庭的 owner／member／
  viewer 都讀得到全部列，含已軟刪的（`deleted_at`／`deleted_by` 對所有人都是可見的
  唯讀旗標，不論是直接 `.from("children").select()` 還是呼叫 `list_children`）；
  只有「還原」這個**動作**收斂在 `set_child_deleted` 的 owner-only 授權檢查裡，不是
  靠 RLS 擋讀取（R1 I3/I4，merge-reviewer PR #95 review：`get_family_timeline`／
  `feed_items` 對軟刪孩子的行為完全不變，若讀取權限收斂成僅 owner 可見，
  member／viewer 會拿到自己解不開的 `child_id`，見 §8 的呼叫端契約）。
- **輸入驗證碼（R1 I6）**：`create_child`／`update_child` 對 `name`（1–50 字，
  `children_name_check`）與 `birthday`（`NOT NULL`）沿用表本身既有的 `CHECK`／
  `NOT NULL` 約束——不合法的輸入不是拿到自訂 `LSnnn` 碼，是直接從 RPC 內部的
  `INSERT`/`UPDATE` 冒出標準 `23514`/`23502`（見 §5 標準碼表；雖然 `children` 已是
  RPC-only、不是「允許直寫的表」，但 RPC 參數映射進 `INSERT`/`UPDATE` 撞到表上的
  `CHECK`/`NOT NULL` 時，冒出來的仍是同一組標準碼，呼叫端的處理方式不變）。
- **`birthday` 年份範圍 CHECK（LS-336，源自 LS-331 merge-review R1 X1）**：
  `children_birthday_year_range`——`birthday` 必須落在 `1900-01-01`～`2200-01-01`
  之間（含兩端），DB 端擋住裝置曆法換算錯誤把 `0115-…`／`2569-…`／`3937-…`
  這類年份寫進 DB（LS-331 已修 client 端，這裡是不依賴 client 一定寫對的最後
  一道防線）；違反同樣是標準碼 `23514`，不新開 `LSnnn` 碼。

### `growth_records`（LS-255，LS-250 後端先行）
- 身高／體重／頭圍量測記錄，`family_id, child_id` 複合外鍵綁定同家庭的孩子
  （`child_id` **NOT NULL**——一筆量測一定屬於某一個孩子，跟 `diaries`/`albums`
  可以不掛特定孩子不同）。設計稿（LS-252）尚未核可，本表只是資料模型，不受呈現
  裁決（百分位帶／曲線／feed 卡片）影響。
- **為什麼 `growth_records` 用了真 RLS，不是 diaries/albums/comments/children 那種
  RPC-only 收斂**：那四張表最終收斂成 RPC-only，起因是「真 RLS 直接開放寫入」
  在 review 中被抓到兩類具體漏洞——(a) owner 分支的 grant 比 policy 意圖給的權力
  更寬，藉此竄改別人內容；(b) `author_id = 我` 是靜態欄位比對，被降級成 viewer
  或離開家庭之後仍然成立。`growth_records_update` policy 從一開始就避開這兩類：
  owner 完全不在這條 policy 裡（**更新只限作者**，owner 沒有編輯他人紀錄內容的
  路徑），且 `family_id in (select private.contributor_family_ids())` 是即時子
  查詢，每次 UPDATE 都重新求值目前的成員狀態。「owner 可以軟刪別人的紀錄」這件
  無法只靠 author-scoped RLS 表達的行為，改用 `delete_growth_record()`
  （`SECURITY DEFINER`）承接，不需要為了這一件事把整張表的寫入面都收斂成
  RPC-only。完整推導見 `supabase/migrations/20260913065021_growth_records.sql`
  檔頭第 0 段。
- **RLS 三條真的會生效的 `CREATE POLICY`**：讀（家庭成員皆可，僅未刪列）／新增
  （owner／member，`author_id` 必須是自己）／更新內容（僅原作者本人，且仍是該
  家庭 owner/member）。**沒有第四條「軟刪」policy**——開發期間本機實測抓到：
  PostgreSQL 對同一個 UPDATE 命令的多條 permissive policy 是用 **OR** 合併
  USING/WITH CHECK，不是逐欄位判斷；曾經加過一條「owner 或作者皆可觸碰
  deleted_at／deleted_by」的第四條 policy，原意是純防禦性宣告（那兩欄沒有
  UPDATE grant，這條 policy 應該求值不到），但 OR 合併的結果是 owner 分支一旦
  為真，`upsert_growth_record` 的更新分支（只碰內容欄位）也會通過 RLS——等於
  意外讓 owner 能編輯別人的內容，跟本節第一條要避開的漏洞一模一樣。移除這條
  policy 後問題消失；「owner 可以軟刪別人的紀錄」完全交給 `delete_growth_record()`
  （`SECURITY DEFINER`，繞過 RLS）處理，RLS 層不再插手 `deleted_at`。完整說明見
  migration 檔頭第 2 段。
- **GRANT 收斂**：`SELECT` 整表開放（列的可見性交給 RLS）；`INSERT` 只開放
  `family_id`／`child_id`／`author_id`／`measured_on`／`height_cm`／`weight_kg`／
  `head_cm`／`note`；`UPDATE` 開放五個內容欄位＋`updated_at`（`measured_on`／
  `height_cm`／`weight_kg`／`head_cm`／`note`／`updated_at`——`updated_at` 開放
  是因為 `upsert_growth_record` 同一句 UPDATE 要 SET 這欄，Postgres 要求 SET
  子句提到的每一欄都要欄位級 UPDATE 權限）——`deleted_at`／`deleted_by`／
  `family_id`／`child_id`／`author_id` 一律不可直接寫，唯一寫入路徑是
  `delete_growth_record()` RPC。直接 `.update()` 這幾欄以外的欄位一律 `42501`
  （欄位級 grant 未開放）。**`updated_at` 這欄的 grant 只保證「能不能碰」，不保證
  「碰的時候寫的是什麼值」——LS-337 起額外掛了 `private.touch_updated_at()`
  BEFORE UPDATE trigger 強制 `new.updated_at := now()`，直接 `PATCH`
  這一欄（不經過 `upsert_growth_record`）不會被 `42501` 擋下，但寫入的值一律是
  `now()`，呼叫端指定的值（例如 `'1970-01-01'`）不會生效，見
  `20260919045339_server_owned_timestamps.sql`。**這支 trigger 只掛
  `before update of measured_on, height_cm, weight_kg, head_cm, note,
  updated_at`（R2，merge-review R1 m1）——只在 UPDATE 陳述式的 SET 子句碰到
  這幾欄時才觸發，**不是無條件 `before update`**：`author_id`／`deleted_by`
  被 FK `on delete set null`（作者刪除帳號時的 RI 動作）或
  `delete_growth_record()` 的軟刪 UPDATE 改動時，SET 子句不含上面任何一欄，
  這支 trigger 不會觸發，`updated_at` 不會被那些動作意外刷新（R1 版本是無條件
  `before update`，reviewer 實測出「作者刪帳號會把 `updated_at` 刷新成
  `now()`，讓 `GrowthCurve.deduplicatedByDay` 把已刪除作者的舊量測值當成當天
  最新一筆」這個缺陷，見 migration 檔頭該段的完整記載）。
- **軟刪沿用 LS-57**：`deleted_by` 由 `private.enforce_deletion_attribution()`
  共用 trigger（20260825040000_deletion_attribution.sql）推導寫入，規則與
  `diaries`/`albums`/`comments` 相同——作者只能軟刪自己的，owner 對任何一筆的
  觸碰一律把 `deleted_by` 覆寫成自己，作者不能清除 owner 設下的 `deleted_at`。
  目前只有 `delete_growth_record()` 一支 RPC 會觸碰 `deleted_at`（單一方向，
  `NULL → now()`，沒有還原參數），還原鎖是面向未來的防線——見該 RPC 說明。
- **帳號停權／刪除過渡期**：跟其餘「自著內容」表一樣掛了
  `private.enforce_account_not_deletion_requested()`（`BEFORE INSERT`，`LS051`）
  與 `private.enforce_not_suspended()`（`BEFORE INSERT/UPDATE/DELETE`，
  `LS052`／`LS053`），見 §2 與 §5。
- **已軟刪的孩子不能再被指定為新內容（LS-255 R2，merge-review R1 m2 登記）**：
  `BEFORE INSERT/UPDATE` 掛了 LS-121 的共用函式 `private.enforce_child_not_
  deleted()`（沿系統性規則，不新開碼）——`upsert_growth_record` 的新增分支若
  `p_child_id` 指向一個已軟刪的孩子，拋既有碼 `LS044`；更新分支從不改
  `child_id`（欄位級 grant 未開放），這支 trigger 對更新分支恆為 no-op（「既有
  內容不動」，同 `diaries`／`albums`）。
- **CHECK 約束**：三項量測（`height_cm`／`weight_kg`／`head_cm`）至少一項非空
  （`growth_records_measurement_required`）；每一項若有填必須是正值
  （`growth_records_height_positive`／`_weight_positive`／`_head_positive`）；
  `note` 若有填必須是 1–2000 字（`btrim` 後，`growth_records_note_length`，
  LS-255 R2 merge-review R1 m3 登記，沿 `comments.body` 同量級的既有慣例）；
  `measured_on` 必須落在 `1900-01-01`～`2200-01-01` 之間（含兩端，
  `growth_records_measured_on_year_range`，LS-336，源自 LS-331 merge-review R1
  X1，理由與邊界選擇同 `children.birthday`）——違反皆為標準碼 `23514`。
- **同一孩子同一天允許多筆**：`measured_on` 沒有唯一約束，「同一天多筆時 UI 只
  取最後一筆」由呼叫端（LS-252 核可稿的規則）處理，後端不去重；
  `list_growth_records` 的分頁保證回傳每一筆（見 §4，R2 修過 M1 的跨頁邊界
  漏筆問題）。
- **owner 對別人的紀錄直接 `.update()` 內容欄位是靜默 0 列，不是 `42501`
  （R1 informational i5）**：`growth_records_update` 的 `USING` 只有作者本人這
  一個分支，owner 對別人的列下 `.update()` 這幾個內容欄位時，那一列根本不在
  `USING` 比對得到的範圍內，Postgres 對「比對不上 USING 的列」的標準反應是直接
  排除、不觸發任何錯誤——跟 `media`／`albums` 已記載的同一種形狀（見 §2「例外」
  段）。owner 想對別人的紀錄做事，唯一有意義的操作是移除，要呼叫
  `delete_growth_record` RPC——這支失敗時**會**丟出明確的 `42501`，不會有「靜默
  0 列」這種模稜兩可的結果。

### `food_catalog`（LS-325，LS-310 F1a／F2a／F3a；LS-339 起 274 種）
- 飲食圖鑑靜態目錄，274 種台灣常見食物，8 類（`grain_root`／`vegetable`／
  `fruit`／`protein`／`dairy`／`fat_nut`／`tw_home`／`snack_drink`），`sort_order`
  依類別分一段連續區間、類內依引入順序或（`vegetable`／`fruit`／`protein` 三類，
  LS-339 起）依細分主題排序（類內遞增，不保證跨類連續）。`sort_order` **全域
  唯一**，`unique (sort_order) deferrable initially deferred`（LS-342，
  `20260919094213_food_catalog_sort_order_unique.sql`）——deferred 到 COMMIT
  才檢查，允許單一交易內先 INSERT 新列、再用一支 UPDATE 把既有列移到新位置這種
  跨陳述式的暫時重複（同 `20260919073805_food_catalog_expansion.sql` 檔頭「為
  什麼是 deferrable initially deferred」段的推導），COMMIT 時仍重複則 `23505`；
  另有 `117_food_encyclopedia.sql` 的全域無重複量測與 `sort_order/` 目錄兩支
  正反探針（`supabase/tests/run.sh`）。`id` 是英文 slug（例如 `pumpkin`），同時
  是 app 插圖資產名（F3a）；v1 不開放自訂（F1a）。
- **全表唯讀**：`authenticated` 只有 `SELECT`（`using (true)`，不分家庭——這是
  app 內建的全域目錄，不是家庭範圍資料），沒有任何寫入 grant；唯一寫入路徑是本表
  的 migration seed（`postgres`／表擁有者身分，繞過 RLS）。
- `allergens text[]`：10 種過敏原（`egg`／`milk`／`peanut`／`tree_nut`／
  `shellfish`／`fish`／`wheat`／`soy`／`sesame`／`mango`，LS-347 起）的子集，
  `check` 約束（`<@`）——對齊台灣食品過敏原強制標示「食品過敏原標示規定」11 類
  （出處與生效日見 `20260919131439_food_catalog_allergen_sesame_mango.sql` 檔頭）
  中除亞硫酸鹽（添加物殘留量標示，不適用本表原型食物）以外的 10 類；`shellfish`
  沿用既有命名對應「甲殼類」，範圍略寬（LS-325 起也涵蓋蛤／蚵／牡蠣等雙殼貝類）、
  不改名。`min_age_months`：「一歲前不建議」的品項填 `12`，其餘 `null`（票面
  「不確定的醫學標記寧可保守」，完整清單見本票 PR handoff）。**純資訊，附免責
  聲明（文案在 iOS 端呈現），不構成醫療建議**——不要在此基礎上做任何自動化的
  「擋止／警告」邏輯以外的醫療判斷。新增／編輯品項時，名稱含魚／蝦蟹貝／大豆
  製品／蛋／奶／花生／堅果／麵麥／芝麻／芒果字卻沒標對應過敏原會被機械擋下
  （`scripts/ops/food_catalog_rules.py` 單一規則來源，LS-342／LS-347；CSV 端
  `food-catalog-sql.py check-allergens` 在 CI `rules` job 無需 DB 即可擋，DB 端
  `check-allergens-sql` 在 `run.sh` 對現況資料跑同一套規則）——例外白名單逐筆
  列 id＋理由（同檔 `WHITELIST`），不接受萬用字元。
  **`wheat` 的語意是「含麩質穀物代理」**（對齊台灣食品過敏原強制標示「含麩質之
  穀物及其製品」：小麥／大麥／黑麥／燕麥），不是字面「小麥」——`barley_tea`
  （麥仔茶）與 `oatmeal`（燕麥粥）皆標 `wheat`；藜麥（`quinoa`）非含麩質穀物，
  不標（LS-342 R2，merge-review R1 major m1／orchestrator 裁決 (a)）。
  `sesame_oil`（芝麻油）／`tahini`（芝麻醬）標 `sesame`；`mango`（芒果）標
  `mango`（LS-347，補既有漏標——`sesame`／`mango` 兩個列舉值加入前，
  `food_catalog_allergens_valid` 這三列的 allergens 皆為空）。
- 內容來源：`supabase/seed-data/food_catalog.csv`（人類可讀，供使用者過目），
  `scripts/ops/food-catalog-sql.py` 轉成 migration 內的 `INSERT`；兩者一致性由
  `supabase/tests/run.sh` 在跑 `117_food_encyclopedia.sql` 之前、host 端動態產生
  執行機械驗證（標記 §1；該檔本身從 §2 開始，見其檔頭，merge-review R1
  informational i2 訂正）。

### `child_food_records`（LS-325，LS-310 F4a／F5b）
- 每寶貝每食物一筆「第一次吃到」記錄：`first_tried_on`（必填）／`media_id`（選填，
  必須同家庭，複合外鍵 `(family_id, media_id)`）／`note`／`reaction`
  （`liked`／`neutral`／`disliked`）。
- **權限模型逐字沿用 `growth_records`**（見上方「為什麼 `growth_records` 用了真
  RLS」段，本表不重複展開推導）：讀（家庭成員皆可，僅未刪列）／新增（owner／
  member，`author_id` 必須是自己）／更新內容（僅原作者本人，且仍是該家庭
  owner/member，owner 不在這條路徑）。沒有第四條「軟刪」policy，理由與
  `growth_records` 相同。
- **同一寶貝同一食物最多一筆未軟刪紀錄**（partial unique index
  `(child_id, food_id) where deleted_at is null`）——這既是票面規則本身，也是
  `upsert_child_food_record`（見 §4）`ON CONFLICT` 的仲裁目標；**軟刪後可透過
  `upsert_child_food_record` 對同一寶貝同一食物再新增一筆全新記錄**（新紀錄與
  被軟刪的舊紀錄是各自獨立的列，partial index 只保護「未刪」狀態，見 §4）。
- **軟刪沿用 LS-57**：唯一路徑是 `delete_child_food_record`（`SECURITY DEFINER`），
  UI 語意是「這格圖鑑退回未嘗試（灰階）」，不是刪除歷史。
- **已軟刪的孩子不能再被指定為新內容**（`LS044`，`BEFORE INSERT/UPDATE`）——跟
  `growth_records` 不同：這裡的「更新」是 `upsert_child_food_record` 撞
  `ON CONFLICT DO UPDATE`，`BEFORE INSERT` trigger 對提議列求值、衝突與否都會
  觸發，所以編輯既有紀錄時孩子若已軟刪一樣會撞（見 §4）。
- **帳號停權／刪除過渡期**：停權（LS052／LS053）同其餘「自著內容」表，見 §2、§5。
  **已申請刪帳（LS051）跟 `growth_records` 不同**：`child_food_records_deletion_
  guard` 一樣只掛 `BEFORE INSERT`，但 `upsert_child_food_record` 的更新分支是
  `INSERT ... ON CONFLICT DO UPDATE`，trigger 對提議列求值、衝突與否都會觸發
  （理由同上面 LS044 那條）——已申請刪帳的作者呼叫 `upsert_child_food_record`
  編輯既有紀錄一樣會撞 `LS051`，不像 `growth_records` 的更新走純 `UPDATE` 陳述式
  不會重新觸發 `BEFORE INSERT`、過渡期仍可編輯既有紀錄。見 §5 `LS051` 列。
- **時間軸（F5b）**：第一次記錄產生一張 `food_first` feed 卡片（`feed_kind` 新增值，
  LS-325），`child_ids` 恆為單一元素（`[child_id]`）；`comment_count` 恆為 `0`
  （`food_first` 不是 `content_target_type` 的成員，本票不擴充留言／按讚到食物卡片，
  見 §4 `get_family_timeline`）；軟刪／還原（若日後開放）連動 `feed_items`，同
  `diaries`／`albums`／`media` 既有寫法。見 §3「`feed_items`」。
- **`first_tried_on` 年份範圍 CHECK（LS-336，源自 LS-331 merge-review R1 X1）**：
  `child_food_records_first_tried_on_year_range`——`first_tried_on` 必須落在
  `1900-01-01`～`2200-01-01` 之間（含兩端），理由與邊界選擇同 `children.
  birthday`（見上方 `children` 段）；違反同樣是標準碼 `23514`，不新開 `LSnnn`
  碼（沿用本表 `note`／`reaction` 兩支既有 CHECK 的同一組裁量，見 migration
  檔頭）。
- **飲食記錄照片的 `media` 生命週期（LS-430，LS-425 C3a）**：「從手機加入」的照片先以一般
  `media` 列上傳（同日記：Storage 原檔＋縮圖＋`media` INSERT），之後才由
  `upsert_child_food_record(p_media_id)` 綁到記錄；C3a 裁決它**只在該筆記錄內可見**，不進
  相簿、不進時間軸。「屬於飲食記錄」＝存在**未軟刪**的 `child_food_records.media_id = media.id`
  （反查索引 `child_food_records_family_media_idx`；`media` 沒有 purpose／origin 欄位）。
  - **清理（立即）**：`child_food_records` 上的 AFTER UPDATE trigger
    `child_food_records_release_media`（`private.release_food_record_media()`，`SECURITY
    DEFINER`）——舊 `media_id` 因「換成別張／`upsert` 傳 `null`（不用照片）／記錄軟刪」而不再被
    這一列引用時，若該 `media` 沒有任何其他引用（其他未軟刪的飲食記錄、`diary_media`、
    `album_media`）就設 `deleted_at = now()`，走既有 30 天軟刪＋purge 流程，額度由
    `media_storage_sync()` 回落。在相簿／日記裡的照片（含 03d「從家庭相簿挑」選到的）不受影響。
    先對舊 `media` 列取 `FOR UPDATE` 再判斷引用，避免與同時掛上新記錄的交易互踩；反方向（本交易先軟刪、
    另一交易後掛上）殘留一個窄窗——新記錄會指向已軟刪 `media`，畫面為「照片沒有載入」。
  - **清理（兜底）**：`private.soft_delete_unreferenced_media()` 每日 job（§6）的引用判定自 LS-430 起
    也認**未軟刪**的飲食記錄——**修正前**掛在有效記錄上、不在相簿／日記的手機照片，上傳滿 24 小時就被
    誤軟刪。client 取消、upsert 失敗後沒能清、write skew 漏掉的未綁定 `media` 由它在 24 小時後掃掉。
  - **client 放棄路徑**：`FoodRecordEditorStore.abandonUnboundUpload()`（取消／下滑關閉／換一張／不用照片）
    對**本次新上傳、確定未綁定**的 `media` 呼叫既有 `media` 軟刪（非新 RPC）。upsert 失敗若屬網路中斷／
    逾時／5xx（伺服器可能已提交）則不軟刪，交給兜底。
  - **讀取面**：時間軸 `feed_items(kind='media')` 不列「只屬於飲食記錄」的照片
    （`private.media_hidden_as_food_record_only()`：掛在有效飲食記錄、不在任何日記、不在任何相簿；
    `feed_sync_media()` 與 `child_food_records_hide_media_feed` trigger 共用）。相簿查詢一律經
    `album_media`、`food_first` feed 卡只經 `child_food_records.media_id`，不會列出這類照片。
    LS-441（v0.27.40）起 03d「從家庭相簿挑」走 `list_family_photos_for_food` 排除飲食專屬照片
    （見 §4；LS-444 起以子查詢解出 `family_id` 走 `media_family_created_idx`，不再全家庭先判準再排序）。
    **已知殘留**：(1) 上傳到綁定之間（數秒）時間軸短暫有一張未歸屬照片卡；
    (2) `media_notify_insert`（「新增了 N 張照片」家庭通知）在 INSERT 當下發出。
  - 驗證：`supabase/tests/126_food_record_media_orphan.sql`（四段：每日清理認得飲食記錄引用／
    刪除記錄／換照片與不用照片／時間軸不列）。

### `media`
- **索引 `media_family_created_idx (family_id, created_at desc, id desc) where deleted_at is null`**
  （init schema）是「某家庭最新未刪照片」的主查詢路徑。依家庭取照片再逐列判準的 RPC（如
  `list_family_photos_for_food`，LS-444）必須讓 `family_id` 以**單值**（子查詢／參數）出現在 `media`
  的 WHERE，planner 才會走這支索引、免 Sort 並在 `limit` 提早停；把 `family_id` 當 join 欄位會退化成
  Sort 全家庭（10k 張 44ms → 6.7ms）。詳見 §4 該 RPC 的「效能」條。
- `storage_path` 必須符合 `{family_id}/{yyyy}/{mm}/{media_id}.{ext}`（見 §6），且有
  `CHECK` 強制前綴＝`family_id`。
- **`created_at` 自 LS-337 起是伺服器專屬（欄位級 INSERT grant 已排除，一律吃
  `default now()`）**：R1（LS-6）當時是整表 INSERT grant，成員可以直接
  `.insert({..., created_at: 'infinity'})` 把一列偽造成任意時間，`infinity` 會
  卡進 `feed_items.occurred_at`（`coalesce(taken_at, created_at)`）排序第一名，
  永久佔住時間軸頂端且讓 iOS 對 `occurred_at` 的非 optional `Date` 解碼失敗——見
  `20260919045339_server_owned_timestamps.sql` 檔頭。直接 `.insert()` 這一欄一律
  `42501`，不受 `taken_at`／`storage_path` 等其餘欄位的 INSERT 影響（見下）。
- **`deleted_at` 自 LS-414 起同樣是伺服器專屬（欄位級 INSERT grant 已排除）**：
  `media_storage_sync` 的 INSERT 分支只把 `deleted_at is null` 的列計入
  `families.storage_used_bytes`，出生即軟刪的列不計入額度、不進 feed，Storage 物件卻
  已佔空間；直接 `.insert()` 帶這欄一律 `42501`。軟刪的合法路徑仍是 UPDATE
  `deleted_at`（欄位級 UPDATE grant 不變）——見
  `20260930040631_insert_grant_allowlist.sql` 檔頭。
- **`taken_at`（EXIF 原始拍攝時間，nullable，LS-262 補強）**：client 上傳時可選擇
  回填（欄位級 UPDATE grant 早已開放，見上方表格；INSERT 欄位級 grant 涵蓋這欄，
  可與 `storage_path`／`byte_size` 等一起一次寫入——**跟 `created_at` 是兩個不同
  欄位，LS-337 的收斂只排除 `created_at`，不影響這欄**）；無 EXIF 或尚未回填留
  `NULL`。
  **邊界 CHECK（`media_taken_at_range_check`）**：`taken_at is null or (taken_at
  between '1970-01-01' and now() + interval '1 day')`——早於 1970 或晚於「現在
  ＋1 天」一律 `23514`（`+1 天` 是裝置時鐘與伺服器時鐘飄移的容忍緩衝，不是允許
  「排程未來拍攝」）。**跟 `occurred_at` 的語意分工**：`taken_at` 是原始值（給
  `get_family_timeline` 回傳，見 §4，供呼叫端判斷「有沒有 EXIF」）；
  `feed_items.occurred_at`（時間軸排序鍵，既有行為，本票未改）是
  `coalesce(taken_at, created_at)`——沒有 EXIF 時退回上傳時間，見 §3
  「`feed_items` 維護」既有說明。**不存在 `captured_at` 欄位**——LS-262 原票文一度
  誤寫成新增這個欄位，開工前查 schema 發現 `taken_at`已是同語意欄位，訂正為補強
  既有欄位，詳見該票 comment。
- **縮圖三欄（`thumb_path`／`thumb_width`／`thumb_height`，LS-128）**：皆 nullable，
  三欄同為 `NULL` 或同為非 `NULL`（`media_thumb_dimensions_consistency` `CHECK`）——
  沒有縮圖的過渡期列（既有資料、縮圖產生失敗）三欄留空即可，讀取端退回原圖
  `storage_path`（見 §6「簽名 URL 與 egress 防線」）。`thumb_path` 有值時同樣受
  `CHECK` 強制前綴＝`family_id`，且 `UNIQUE`（`media_thumb_path_key`）；
  `thumb_width`／`thumb_height` 有值時必須 `> 0`。**三欄一旦隨 `INSERT` 寫入即不可
  再 `UPDATE`**（無欄位級 grant，同 `storage_path`／`byte_size`）——不存在「先建
  `media` 列、之後才補上縮圖」的合法路徑，見下一點的上傳流程順序。**代價**：以
  `thumb_path` 為 `NULL` 寫入的列（縮圖產生失敗、或既有舊資料）在目前的欄位級 grant
  下，**客戶端沒有合法路徑事後補寫縮圖**——只能永遠退回原圖（見 §6「簽名 URL 與
  egress 防線」）。日後若要支援「事後補縮圖」，需要一支新的非破壞性 migration 開放
  `update (thumb_path, thumb_width, thumb_height)` 欄位級 grant，並用 trigger 限制只
  允許 `NULL → 非 NULL` 的單向轉換（否則會連帶放掉 `storage_path` 等級的不可變保證）。
- **上傳流程順序很重要**：Storage 物件與 `media` 列是兩份獨立資料，DB 不會替你保證兩者
  一致。正確順序：① 先把原始檔案 PUT 進 Storage（`storage.objects`，見 §6）
  ② **同步產生縮圖並 PUT 進 Storage**（長邊 ≤ 512px、JPEG 品質 0.8；影片取首幀轉成同
  規格 JPEG；路徑 `{family_id}/{yyyy}/{mm}/{media_id}_thumb.jpg`，見 §6）——①②互不
  相依（縮圖只需要本機解碼後的圖像資料，不需要等原檔上傳完成），**可以並行 PUT**
  （例如 `async let`／`TaskGroup`，佇列量大時搭配並發上限），不必序列化跑——③ 兩者皆
  成功後才 `insert` 對應的 `media` 列（`storage_path`／`thumb_path`／`thumb_width`／
  `thumb_height` 一次寫入，不分兩次）。若①②任一步失敗就不要 `insert`；若第③步因
  `LS002`（額度爆了）或其他原因失敗，**已經上傳的 Storage 物件（原檔與縮圖）都會變成
  孤兒**——上傳者對自己剛上傳的物件有 Storage `DELETE` 權限（見 §6），失敗時 client
  自己要清掉，DB 不會幫你清。**縮圖產生失敗但原檔上傳成功時**：不阻斷整體上傳——
  `thumb_path`／`thumb_width`／`thumb_height` 三欄留空插入 `media` 列即可（過渡期
  退回原圖，語意與既有無縮圖的舊資料一致），不需要重試整個上傳。
- **上傳中斷時的三種不一致收斂（LS-212，依 LS-96 `d8634a08`／`66770dd0` 原文）**：`docs/PLAN.md`
  §5「離線對帳」定義的單一真相順序是「Storage 物件 → `media` 列 → 本機暫存清除」，client 端
  目前的收斂手段：①**本機暫存無對應佇列項**（App 被殺時編輯器內尚未上傳的影片暫存檔）——
  `DiaryComposerStore` 不跨 App 重啟持久化（每次開編輯器建立新實例），因此下一次啟動時這類
  暫存檔必定是孤兒，`LittleSproutApp.init()` 呼叫 `MediaDraftTempStorage.purgeStaleFiles()`
  整批清掉專屬子目錄（見該檔文件註解）；②**已上傳成功、之後被移出佇列或編輯器被整個取消的
  `media` 列**（不論當下有沒有被 `attachMedia` 掛上，見上方 R4 補充）——
  `DiaryComposerStore.removeSelected()`／`discardDraft()` 呼叫
  `MediaUploadService.softDeleteMedia()` 主動軟刪。**已知限制（LS-212 R3 merge-review R2
  i9；R4 訂正 merge-review R3 `8d1e57bc` M2-R3 指出的後備敘述錯誤）**：失敗時保留待重試的
  批次（`pendingOrphanMediaIDs`）是記憶體內狀態，App 被殺／重啟即遺失；`discardDraft()` 又
  是這個 store 生命週期的最後一次呼叫，若那次呼叫本身失敗（例如離線狀態下直接放棄編輯器），
  存進來的重試資料隨 store 一起消失，沒有下一次呼叫能撿回——「離線→直接放棄編輯器」這條最
  常見的終局路徑，重試機制其實幫不上忙。**殘留物是什麼、目前沒有任何機制回收**：走到這條
  路徑時 Storage PUT 與 `insertMediaRow` 都已成功、只有後面的 `softDeleteMedia` 失敗，殘留
  的是一列 **`deleted_at IS NULL` 的活 `media` 列**——不是③那種「`media` 列從未成功
  `insert`」的孤兒，也不會被下方 `private.soft_delete_unreferenced_media()`（LS-213②，見下方
  「自動清除」）之外的③排程掃到；全 repo 對 `media` 的讀取只有
  `SupabaseTimelineAPIClient.fetchMedia(ids:)`／`SupabaseAlbumsAPIClient.fetchMedia(ids:)`
  兩處、皆帶明確 id（來自 `diary_media`／`album_media`），沒有任何「列出家庭所有 media」的
  查詢——這種列在 UI 上完全看不見、使用者刪不掉，會永久佔用 `families.storage_used_bytes`
  額度。**LS-213 起已補上這個方向**：`private.soft_delete_unreferenced_media(p_grace default
  '24 hours', p_now default now())`（獨立 pg_cron job `ls213-soft-delete-unreferenced-media-daily`，
  19:30 UTC）掃「`media` 列存在、`deleted_at IS NULL`、從未被任何 `diary_media`／
  `album_media` 引用、且 `created_at` 超過寬限期」的列，設 `deleted_at` 走既有軟刪＋30 天
  purge 流程，額度由既有 `media_storage_sync()` trigger 回落——與③（下段）是**兩支不同的
  查詢**，一支查「`media` 列存在但未被引用」，一支查「`media` 列根本不存在」，不能靠同一段
  邏輯順帶解決，來源見 LS-96 comment `c2050d43`（LS-212 merge-review R3 `8d1e57bc` 查實）；
  ③**Storage 有物件、但從未成功 `insert` 對應 `media` 列的孤兒**（例如上傳當下 App 被殺、
  `insertMediaRow` 的 client 端 best-effort 清理沒有機會執行）——本機容器實測重現（PUT 一個
  物件到 `media` bucket、不 insert `media` 列，`private.purge_expired()` 執行後
  `purge_storage_queue` 未收到這筆，物件仍留在 `storage.objects`）確認 LS-153 落地時**沒有
  任何排程掃描這個方向**：`private.purge_expired()`／`purge-storage` Edge Function（LS-153）
  當時只處理「`media` 列被硬刪之後」的 Storage 清理佇列（見下方 `media` 軟刪／硬刪表格
  列），不會反向掃描 `storage.objects` 找不到 `media` 列的物件；全表批次掃描屬 LS-212
  「不做：跨家庭批次工具」明文排除範圍。**LS-213 起已補上、R2 修過掃描本身的兩個問題**：
  `purge-storage` Edge Function 在既有的佇列消化迴圈**之後**（R2：原本在之前，掃描慢會拖延
  既有硬刪路徑的清除工作，見下方「自動清除」小節），逐家庭前綴分頁掃描 `media` bucket
  （`{family_id}/{yyyy}/{mm}/{file}` 三層資料夾，跳過 `avatars/` 子路徑，`storage.list()` 皆
  用 `offset` 續頁涵蓋超過一頁的資料夾）反查 `public.media.storage_path`／`thumb_path`。
  **LS-222（收口 LS-213 R2 merge-review N3）路徑合法性單一來源**：`purge-storage/index.ts`
  過去自帶一份 `MEDIA_OBJECT_PATH_RE`，跟 `private.is_media_object_path()`（唯一權威判準）
  不等價（縮圖分支：TS 允許任何既有副檔名、SQL 只認 `.jpg`）——落差區間的物件（例如
  `{uuid}_thumb.png`）會被每輪掃到又被靜默丟棄、無計數回報。改法：TS 端不再自帶 regex，候選
  只用建立時間（寬限期）篩，形狀合法性交給新 RPC `public.purge_storage_classify_orphan_paths()`
  （內部呼叫 `private.is_media_object_path()`，並組合既有 `purge_storage_unknown_media_paths()`
  判斷是否有對應 `media` 列），一次回傳「真正孤兒」與「形狀不合規」兩個子集合；找不到對應列、
  且物件 `created_at` 超過寬限期（24 小時）的合法形狀路徑透過新 RPC
  `public.purge_storage_queue_enqueue_orphans_v2()`（回傳 `{ enqueued, dropped }`，取代原本
  只回傳單一整數的 `purge_storage_queue_enqueue_orphans()`——Postgres 不允許
  `create or replace function` 改變回傳型別，因此另立新函式名，兩支舊函式維持不動、不刪除，
  見新 migration 檔頭）排入既有 `purge_storage_queue`（`media_id` 為 NULL，且該 RPC 仍保留
  前綴與形狀的防禦性重驗），交給下一次 invocation 的既有消化迴圈刪除——沿用既有的
  attempts／退避／死信與 confirmed-delete 核對，不重新實作刪除路徑，也不影響額度（這批物件
  從未計入 `families.storage_used_bytes`，走佇列刪除不會觸發 `media` 表的 trigger，沒有重複
  扣款的可能）。**現況（LS-227 訂正，2026-09-12）**：上述「兩支舊函式」裡，
  `purge_storage_queue_enqueue_orphans()`（單整數簽名，v1）已由 LS-227 DESTRUCTIVE
  migration 移除——LS-222 起零生產呼叫端（`index.ts` 全面改呼叫 `_v2`），LS-223
  dead-code-sweeper（comment `3cbe31bb`）確認唯一呼叫端是 `supabase/tests/109_…sql`
  §4 自測，該段測試已隨本次移除一併刪除；schema 現在只剩 `_v2` 這一個簽名。另一支
  `purge_storage_unknown_media_paths()` 則**不是**死碼——仍被上面
  `purge_storage_classify_orphan_paths()` 內部呼叫，只是不再由 `index.ts` 直接呼叫，維持
  既有（非 deprecated）狀態。每次 invocation 的候選數（過了寬限期的物件數，不是看過的檔案數）上限見
  `purge-storage/orphan_scan.ts` 的 `batchSize` 參數（由 `index.ts` 的 `ORPHAN_SCAN_BATCH_SIZE`
  傳入）；家庭前綴走 round-robin、續掃進度持久化在 `public.orphan_scan_cursor`（避免排序在前
  的家庭永遠掃完前面就用掉整個預算，讓後面的家庭餓死）——**LS-222（收口 N2）游標分段寫回**：
  游標在**每個家庭前綴掃完後**就 upsert 一次（`scanOrphanStorageObjects()` 迴圈內，不是等整趟
  掃描結束才寫一次），invocation 中途因 wall-clock 被中止時，下一次至少從最後寫回的那個家庭
  續掃，不會歸零進度；並發兩次 invocation 對游標是 **last-writer-wins**——這不會造成漏掃：
  游標的值永遠是「某個寫入者這次真的處理完的家庭」，resume 規則
  （`familyIds.findIndex(f => f > resumeAfter)`）的起點只會落在某個已處理家庭的後繼，被覆寫
  只可能讓游標往回退（下一輪多掃一點、不會跳過沒掃過的家庭），入列端 `on conflict do nothing`
  天生冪等，重複掃到同一個物件不會產生重複列。回應 JSON 的 `orphanEnqueued`／`orphanDropped`
  （LS-222 新增，被前綴或形狀防禦性重驗擋下的候選數，不再靜默消失）／`orphanScanCompleted`／
  `orphanScanCursor` 讓「這次掃完一整輪」「有多少被丟棄」與「這個 bucket 真的沒有孤兒」在觀測
  上可以區分。孤兒掃描本體（round-robin／游標／候選分類／入列）已抽到
  `purge-storage/orphan_scan.ts`，用注入的 fake `OrphanScanDeps` 有 Deno 單元測試覆蓋
  （含 `_thumb.png` 落差樣本計入 dropped、游標分段寫回、候選預算用完仍寫回已處理家庭三類案例，
  `orphan_scan.test.ts`）；`index.ts` 本體（佇列消化、attempts／退避／死信）仍只有本機
  `supabase functions serve` 手動 e2e 驗證，沒有自動化測試（同既有慣例，見下方「自動清除」
  小節）。
- **影片時長（`duration_seconds`，LS-134）**：nullable，`CHECK`（有值時必須 `> 0`，
  `media_duration_seconds_positive`）。`type = 'photo'` 時應留 `NULL`；
  `type = 'video'` 時由上傳端以 `AVAsset.load(.duration)` 量測寫入——**若影片經過
  裁切，以裁切後的長度為準**，不是原始檔案的長度。整數秒，**`max(1, floor(d))`**
  （`d` 為量測到的秒數：不足 1 秒的影片記為 1，不進位、不寫 0）——**與
  `VideoDurationFormat`／`DiaryDurationFormat` 同源**：merge-review R1 i2 裁定
  「`M:SS` 是給人看的粗略時長，不是精確時間戳，捨去比進位更符合『這支影片還有多
  長』的直覺」，這裡沿用同一個取整方向，同一支影片在日記編輯器與時間軸卡片才會
  顯示同一個數字（見 `LittleSprout/Support/VideoDurationFormat.swift`／
  `DiaryDurationFormat.swift` 檔頭）。**量測失敗、或量到的長度 `≤ 0` 秒時，留
  `NULL`，不得寫 `0`**——`0` 會被 `media_duration_seconds_positive` 擋下，而此時
  原檔與縮圖多半已依「上傳流程順序」PUT 進 Storage 完成，`INSERT` 才失敗會留下
  兩個孤兒物件；留 `NULL` 走的是既有的過渡路徑（§6「`NULL` 退回純文字『影片』」），
  不會失敗。DB 只驗「有值時必須 `> 0`」，**不驗與 `type` 的相依關係**——既有
  video 列在本欄位新增當下（LS-134 migration 套用時）皆為 `NULL`，加一條「video
  必填」的 `CHECK` 會讓既有列直接違反約束，因此這條相依關係是**上傳端契約義務**，
  不是機械可驗證的資料庫不變量；日後若要補這條約束，需要先回填既有 video 列。
  **一旦隨 `INSERT` 寫入即不可再 `UPDATE`**（無欄位級 grant，同
  `storage_path`／`thumb_path`）。
- **`width`／`height` 一律填顯示方向像素（LS-212，依 LS-96 `66770dd0` 原文修正）**：跟
  `thumb_width`／`thumb_height` 同一個方向，不是感光元件寫入時的原始（未旋轉）畫素矩陣。
  EXIF 直拍照片（orientation 6／8）若填成儲存方向，會跟顯示方向的縮圖尺寸互為轉置（例如
  `width=4032,height=3024` 但 `thumb_width=384,thumb_height=512`），拿 `width`／`height`
  算版面長寬比的呼叫端會把直拍照片當橫拍算，版面歪掉——`LittleSprout/Services/Diary/
  PickedItemLoader.swift` 的 `orientedPixelSize(of:)` 是這個換算的單一來源（比照
  `kCGImageSourceCreateThumbnailWithTransform: true` 的效果）。現行列表長寬比計算
  （`MediaContent.aspectRatio`，LS-130）已經優先用 `thumb_width`／`thumb_height`，不受這個
  欄位方向影響；`width`／`height` 本身仍是唯一沒有縮圖時的長寬比 fallback 來源，方向錯了
  這個 fallback 就跟著錯。
- `byte_size` 是 `families.storage_used_bytes` 額度計算的唯一依據（`media` 表的
  statement-level trigger 依 `byte_size` 加總），**不是**看 Storage 物件實際大小。
  這代表：如果 client 上傳到 Storage 的檔案大小與 `media.byte_size` 填的值不一致，
  額度計算會跟著算錯——`byte_size` 必須填實際上傳的位元組數。
- soft delete（`deleted_at`）立刻釋放額度；硬刪只有 owner 能做。
- **`media_select` 過濾 `deleted_at`，上傳者例外（LS-155 R2，merge-review R1 M2
  實測補上）**：
  `using (family_id in (select private.family_ids()) and (deleted_at is null or
  uploaded_by = auth.uid()))`——軟刪的 media 對其他家庭成員直接在 RLS 層消失，
  不論是獨立照片卡（本來就靠 `feed_items` 消失）、日記附帶、還是相簿封面（這兩
  條路徑不經過 `feed_items`，R1 版本沒有這條 policy 時仍會繼續顯示，見
  `20260904080921_media_select_hide_deleted.sql` 檔頭的實測情境）。**上傳者例外
  不是可省的細節，是這支 policy 能存在的前提**：`media_update` 對
  `authenticated` 是欄位級 grant（只開 `taken_at`／`deleted_at`／`width`／
  `height`），PostgreSQL 對欄位級 UPDATE 授權的表，要求 UPDATE 之後的新列也必須
  通過該表的 SELECT policy（`ExecWithCheckOptions`，本機小型 repro 表驗證過：
  整表 UPDATE grant 不會觸發、欄位級 grant 會）——若 `media_select` 單純加
  `deleted_at is null`（不含例外），上傳者對自己照片呼叫
  `UPDATE media SET deleted_at = now()`（既有「收回自己的照片」路徑）這句話本身
  就會直接被 RLS 拒絕，本機 `supabase/tests/20_role_permissions.sql` 的正向對照
  段落當場炸掉，逼出這個例外（見 migration 檔頭完整記錄）。**已知殘留缺口
  （LS-155 R2 review i1／m1 訂正過一次措辭）**：`media_update`／`media_delete`
  也允許 owner 分支（處理「任何一張」，見下一點），但 `media_select` 的例外只
  覆蓋 `uploaded_by = auth.uid()`——owner 若直接對**別人**上傳、已軟刪的照片以
  **欄位級 grant 的直接 UPDATE／DELETE**操作（不經過任何 RPC），UPDATE 會撞
  `ExecWithCheckOptions` 而失敗、DELETE 會因為找不到列而**靜默影響 0 列**（R2
  review m1 實測，`P7`）。**訂正（R2 review i1）**：這不需要「另開一支 RPC」
  ——`public.remove_content_as_owner('media', id)`（LS-23，見 §4）早就是 owner
  moderation 的正確路徑，`SECURITY DEFINER`、繞過 RLS，R2 review 實測（`P8`）
  新 policy 生效後仍正常運作；壞掉的只是**次要、legacy** 的欄位級直接
  UPDATE／DELETE 路徑，目前沒有任何測試或 client 程式碼行使（`grep -rn
  deleted_at LittleSprout/` 只命中 `children`）。記入 LS-96 待辦池（`5cd11293`）：
  不急，兩個選項皆可——維持現狀（legacy 路徑靜默失效，無 client UI 不影響任何
  人）或未來把 `media_update`／`media_delete` 的 owner-對-別人分支拿掉、統一走
  `remove_content_as_owner()`。`purge_expired()`／`media_storage_sync()`／
  `delete_my_account()`／`finalize_account_deletion()`／
  `remove_content_as_owner()` 對 `media` 的讀寫皆為 `SECURITY DEFINER`（以表
  擁有者身分執行），RLS 對它們天生不生效，不受這支 policy 影響。
- **`media_update` policy 的上傳者分支判斷「當下」而不是「上傳當時」是否有上傳權**
  （`family_id in uploadable_family_ids()`，跟 §6 storage.objects 的規則同一個判準）：
  owner 把某個 member 的 `can_upload` 關掉之後，那個人（若不是 owner）連軟刪除
  （`update ... set deleted_at = now()`）自己以前上傳的照片都會被拒，拿到 `42501`
  ——不是「刪不到別人的」，是「刪不到自己的」。想清掉自己上傳的內容，要嘛先請 owner
  恢復 `can_upload`，要嘛請 owner 出手處理（owner 分支不受這個限制）。
- **寶貝標記（`media_children`，LS-317）**：`media` 起先沒有直接關聯任何孩子（見
  §8 舊版說明）；本票起透過 `media_children (family_id, media_id, child_id)`
  連結表補上，唯一寫入路徑是 `set_media_children`／`set_media_children_batch`
  RPC（見 §4）。**授權門檻不是「建立者分支」**（`albums`/`diaries` hybrid 模式
  在這裡不適用，`media` 沒有內容欄位可比照）——沿用 `media_update` policy 的既有
  判準：上傳者本人（且當下仍有上傳權，`can_upload` 被關掉即失去這個資格）或該
  家庭 owner，跟「誰能軟刪一張照片」是同一組人。複合外鍵綁同一家庭，跨家庭的
  孩子 id 一律 `23503`；已軟刪的孩子一律 `LS044`（見 §8）。

### `albums` / `diaries`
- **相簿列表請讀 `album_summaries`（LS-200），不要用 client 端內嵌 aggregate 算張數**：
  `album_summaries` 是一支 `security_invoker=true` 的 view，逐本相簿多帶六個彙總欄——
  `visible_media_count`（呼叫者依 RLS 看得到的照片數）、`latest_media_id`／
  `latest_thumb_path`／`latest_storage_path`（依 `created_at` 排序、可見範圍內最新
  一張的 media id／縮圖路徑／原圖路徑）、`cover_thumb_path`／`cover_storage_path`
  （`cover_media_id` 指到的那張縮圖／原圖路徑，若該張已軟刪／跨家庭則皆為
  `NULL`）。`*_storage_path` 兩欄是 `*_thumb_path` 為 `NULL` 時（既有資料、縮圖
  產生失敗的過渡列）的退回來源——沿用上方「簽名 URL 與 egress 防線」段落既有的
  `thumb_path` 為 `NULL` 時退回 `storage_path` 規則，只是把退回會用到的兩個路徑
  一次給齊，不必呼叫端另外反查 `media` 表。`security_invoker=true` 讓 view 內部對
  `albums`／`album_media`／`media` 的存取套用呼叫者本人的 RLS
  （`albums_select`／`album_media_select`／`media_select`），跨家庭隔離、軟刪過濾
  （含 `media_select` 的上傳者例外，見上方 `media` 表）皆沿用既有 policy，不在 view
  裡重複判準。欄位與 `albums` 表其餘部分完全一致（含 `id`／`created_at`，keyset
  分頁條件照舊可用），grant 只開 `authenticated` 的 `SELECT`，`anon` 沒有。
  **LS-203 已落地**：`SupabaseAlbumsAPIClient.fetchAlbums` 改 `from("album_summaries")`，
  不再用 PostgREST 內嵌 aggregate／embed 查詢（`album_summaries` 就是 LS-165 R2
  merge-review m3 當時說「需要後端另開一個 view」的那個物件）——原本跟著內嵌查詢並存的
  三則舊口徑筆記（`db-aggregates-enabled` 依賴、連結列計數口徑、`latest` 內嵌
  `media!inner` null 安全）已隨切換一併移除，不再有兩種口徑並存。
  **view 欄位於建立時凍結（R2 N3）**：`select a.*, ...` 這種寫法的 `a.*` 是在
  `CREATE VIEW` 當下就展開成固定的欄位清單，寫進 view 的定義裡，不是查詢時動態
  解析——之後對 `albums` 下 `ADD COLUMN`，新欄位**不會**自動出現在
  `album_summaries` 裡，也不會有任何錯誤或警告提醒這件事，只會在呼叫端納悶
  「明明 `albums` 有這欄，為什麼 view 讀不到」時才會發現。幫 `albums` 加欄的
  migration 若也想讓 `album_summaries` 一起看到新欄位，必須額外下一次
  `CREATE OR REPLACE VIEW public.album_summaries AS ...`（同一份 SQL 文字，只是
  重新展開 `a.*`），不能假設它自動生效。`supabase/tests/107_album_summaries.sql`
  的 0b 段落把「`albums` 欄位集合 ⊆ `album_summaries`」釘成機械斷言，忘記重建
  view 會直接測出來。
- **寶貝標記自 LS-121 起是多對多**（見 §8 完整說明）：一篇日記／一本相簿可以標
  0～N 個孩子，透過 `diary_children`／`album_children` 連結表表達，不再是
  `albums.child_id`／`diaries.child_id` 這種單一欄位（兩欄已隨 LS-121 移除）。
  複合外鍵綁同一家庭，跨家庭的孩子 id 一律 `23503`；已軟刪的孩子一律 `LS044`
  （見 §8）。
- `albums`（LS-52 起，見 §2 表與下方「三套寫入模型」；LS-57 R2 起，`deleted_at`／
  `deleted_by`／`family_id` 三欄的寫入路徑收斂；LS-121 起 `child_id` 移出本表，
  見下）：
  - 內容（title／cover_media_id）僅建立者本人（仍是該家庭 owner/member）
    直接 `.update()`；**作者離開家庭（刪帳號／被移除，即孤兒相簿，LS-408）後，
    該家庭 owner 可直接 `.update()` 這兩欄；作者仍在家庭時只有作者可改**——owner
    對「作者仍在」的別人相簿**沒有**改寫內容的路徑（回應為「靜默 0 列」，見 §2
    「寫入路徑小結」的例外說明）。這兩欄不受下面的欄位級
    grant 收斂影響，維持 LS-52 定案的 hybrid 模式。寶貝標記（`album_children`）
    是獨立的第三條路徑，唯一入口是 `set_album_children` RPC（見 §4），授權門檻
    跟內容欄位一致：仍是該家庭 owner/member 的建立者本人，**或（LS-409）該家庭 owner
    對孤兒相簿**（孤兒判定與 `albums_update` 同一來源）；不是 owner 對「作者仍在」
    別人相簿的通用權限。
  - **作者刪帳號後的孤兒相簿（LS-401）**：`delete_my_account()` 不再軟刪呼叫者
    建立的相簿（使用者 2026-09-29 裁決：家庭相簿是共有物，作者離開不帶走容器；
    見 §4）。相簿留下之後 `created_by` 不再是該家庭任何成員：離開家庭當下仍指向
    他，`auth.users` 真的被刪除後因 FK `on delete set null`（`created_by` 為
    `NULL`）——兩種狀態下**建立者分支都不會再成立**。**LS-408（使用者 2026-09-30
    裁決「要」）：`albums_update` 新增 owner-on-orphan 分支**——孤兒判定＝
    `created_by IS NULL` 或 `created_by` 不在該家庭的 `family_members`（被降級成
    viewer 的作者仍在 `family_members`，不算孤兒）；該家庭 owner 可直接 `.update()`
    title／cover_media_id（欄位範圍仍是既有欄位級 grant，改不到 `created_by`／
    `deleted_at`），非 owner 成員與他家 owner 仍是靜默 0 列。作者仍在家庭時 owner
    不得改（既有契約不變）。**LS-409：`set_album_children`（寶貝標記）同批放行
    owner-on-orphan**——授權＝建立者本人（仍是 owner/member）**或**該相簿在
    `private.owned_orphan_album_ids()`（呼叫者是 owner 的未停權家庭內的孤兒相簿；
    `albums_update` 的孤兒分支與 RPC 共用這支函式，孤兒判定只有這一處定義），
    owner 因此可在孤兒相簿同一次送出改標題＋改標記皆成功；作者仍在家庭、
    作者被降級成 viewer、非 owner 成員、他家 owner、停權／停用家庭的 owner 仍是
    `LS045`。不做相簿所有權轉移。仍可用的：owner 的
    `set_album_deleted`（軟刪／還原）、
    任一 owner／member 對 `album_media` 的增刪（連結列不動，掛在裡面的其他人的
    照片照常顯示；作者自己上傳的照片已由 `delete_my_account()` 軟刪）。
  - **效能註記（LS-412）**：`albums_update` 的孤兒分支與 `set_album_children` 授權都是
    `id in (select private.owned_orphan_album_ids())`，plan 為 hashed SubPlan、
    每個 statement 一次（`supabase/tests/123_albums_orphan_plan_shape.sql` 常設守
    loops=1）。owner 對非己相簿 update 時 USING 與 WITH CHECK 各建一次孤兒 id
    雜湊表（**建集合兩次**），成本與「該家庭相簿數」成正比、不隨被更新列數放大
    （5000 列相簿實測各約 1 ms）；作者本人 by-id update（目標列是自己的相簿）因 OR 短路不建；批次 update 若涵蓋非己相簿，作者分支為假的列會讓集合建表一次。
  - **軟刪／還原（`deleted_at`）自 LS-57 R2 起是 RPC-only**：`set_album_deleted`
    （見 §4）是唯一路徑，建立者與 owner 皆同——直接 `.update({deleted_at: …})`
    不論改的人是誰、改成什麼值，一律 `42501`（欄位級 grant 收回，見下）。R1 版本
    原本讓建立者能直接 `.update()` 軟刪／還原自己的相簿（`.update()` 與 RPC 兩條
    路徑並存），merge-reviewer PR #98 review R2（N1／N2 blocker）指出這條直接
    UPDATE 路徑讓呼叫端的 UPDATE 語句碰得到 `deleted_by`／`family_id` 這些治理
    欄位，trigger 補不了「同一句 UPDATE 想夾帶什麼」——唯一根治的施力點是欄位級
    grant，代價是建立者也一併失去直接 `.update()` 軟刪／還原自己相簿的路徑，
    改用 `set_album_deleted` RPC（授權範圍已經涵蓋建立者自己的相簿，只要求仍是
    該家庭任一角色的成員，被降級成 viewer 也適用，F5：對齊 `diaries`／`comments`
    的同名 RPC，見 §4）——功能不變，只是唯一路徑從「兩條選一條」收斂成「一條」。
  - 硬刪（真正 `DELETE` 整列）仍是 owner-only 的直接 policy，未被收斂進 RPC，
    不受本次收斂影響。
  - **`deleted_by`／還原鎖**：`deleted_at` 被誰設下，由
    `private.enforce_deletion_attribution()` trigger 記在新欄位 `deleted_by`
    （**無法透過 `UPDATE` 指定**——R2 起這一欄同樣無 UPDATE 欄位級 grant，見下。
    `INSERT` 方向自 LS-414 起同樣收斂：`albums` 對 `authenticated` 是欄位級
    INSERT grant（LS-337 排除 `created_at`，LS-414 再排除 `deleted_at`／
    `deleted_by`，見 `20260919045339_server_owned_timestamps.sql`、
    `20260930040631_insert_grant_allowlist.sql`），直接 `insert into albums
    (…, deleted_by)` 一律 `42501`；`albums` 的新建列一律 `deleted_at`／
    `deleted_by` 皆為 `NULL`，軟刪唯一路徑是 `set_album_deleted` RPC。LS-414 之前
    這裡曾是已知殘留（建立者可自填 `deleted_by`，merge-reviewer PR #98 review R3
    F4），現已堵上。
    建立者只能還原（或重新觸碰）`deleted_by` 是自己的
    `deleted_at`；owner 軟刪的，建立者呼叫 `set_album_deleted` 一律拿 `LS027`。
    **owner 後手移除＝歸屬升級**：owner 對一本已經被建立者自刪的相簿再次移除
    （或還原），`deleted_by` 會改寫成 owner 自己，不會維持建立者不變——owner 的
    動作永遠是最新、最權威的一次，建立者不能靠「先自刪一次」讓歸屬停留在自己
    名下、之後還能自行還原。`deleted_by` 為 `NULL` 有兩種成因：（a）本欄位新增
    之前就已軟刪除的既有資料，或（b）移除者的帳號後來被刪除（`deleted_by` 的 FK
    是 `on delete set null`，帳號刪除的 RI 動作會清成 `NULL`，這支 trigger 特別
    放行這個動作本身，不會讓帳號刪不掉）——兩種情況都視為「移除者不明」，**只有
    owner 能還原**，不是「任何人都能還原」（不再是 LS-57 初版的行為）。
  - **`family_id` 不可變**：R2 起 `authenticated` 對 `family_id` 已無 UPDATE 欄位級
    grant，建立者直接 `.update({family_id: …})` 一律 `42501`（grant 層擋下，
    不會走到 RLS 或 trigger）；`private.enforce_deletion_attribution()` trigger
    仍然保留同一條檢查，作為繞過 grant 的路徑（SECURITY DEFINER RPC、表擁有者
    身分執行的寫入）的第二道防線——`albums_update` policy 本身只檢查「改完之後
    的 `family_id` 是不是自己也是 contributor 的家庭」，沒有檢查「這欄有沒有
    被動過」，這件事不是 policy 能表達的規則，見 migration 說明。
- `diaries`（LS-48 起，見 §2 表與 §4 三支 RPC）：
  - 新增／編輯內容／軟刪都是 **RPC-only**，直接 `.insert()`／`.update()` 一律 `42501`
    （`comments` 自 LS-58 起也是這個模式，見 §3「comments / reactions」段；
    `albums` 的內容欄位仍是唯一保留直接 `.update()` 的例外，見上方，但其
    `deleted_at`／`deleted_by`／`family_id` 三欄自 LS-57 R2 起也已收斂成
    RPC-only／不可變）。
  - Owner 對別人日記**只有軟刪權**（`set_diary_deleted`），**沒有**編輯內容的權限。
  - 硬刪（真正 `DELETE` 整列）仍是 owner-only 的直接 policy，未被收斂進 RPC。
  - **`deleted_by`／還原鎖（LS-57）**：規則同上（albums 段，含 owner 後手移除的
    歸屬升級、`deleted_by` 為 `NULL` 一律 owner-only 還原），差別只在 `diaries`
    唯一寫入路徑是 `set_diary_deleted` RPC——沒有直接 `.update()` 這條路可以踩，
    `family_id` 也因此已經不可能被移動（`update_diary_entry` 簽章本來就不接受
    `family_id` 參數），trigger 對 `diaries` 是額外一層防線，不是解決一個當下真的
    存在的入口，見 migration 說明。
  - **`entry_date` 年份範圍 CHECK（LS-336，源自 LS-331 merge-review R1 X1）**：
    `diaries_entry_date_year_range`——`entry_date` 必須落在
    `1900-01-01`～`2200-01-01` 之間（含兩端），理由與邊界選擇同 `children.
    birthday`（見上方 `children` 段），違反同樣是標準碼 `23514`。

**為什麼 `albums`／`comments`／`diaries` 曾經、現在用了不同的寫入模型**：`comments`
自 LS-58 起已經改用跟 `diaries` 相同的 RPC-only 模式，取代 LS-52 當時採用的 hybrid
模式——這裡完整記錄演進過程與取捨，而不是只留最終狀態，因為「為什麼 albums 現在還是
hybrid、comments 不是」這個問題如果只看 schema 本身看不出來，得知道 comments 曾經也是
hybrid 才看得懂 albums 為什麼沒有跟著一起改：

1. **`media`（單一允許欄位集合，見上方 `media` 段）**：owner 分支與上傳者分支雖然是
   兩條 USING 分支，但兩邊允許改的欄位集合本來就相同（`taken_at`／`deleted_at`／
   `width`／`height`），跟「這一列是不是我建立的」無關，所以純粹用 column-level
   grant（角色層級、不分列）就能表達，不需要 RPC。
2. **`diaries`（RPC-only，LS-48）／`comments`（RPC-only，LS-58）**：`diaries_update`
   policy 原本讓 owner 能改寫別人日記的**任意欄位**（不只 `deleted_at`），超出
   PLAN §10「Owner 移除內容」授權的範圍。LS-48 修法把 `diaries` 的 INSERT／UPDATE
   整個收斂成三支 RPC，直接寫入的 grant 也一併 revoke。LS-52 當時修 `comments`／
   `albums` 同一種洞（見下一點的 hybrid 說明）；LS-58 為了新增
   `create_comment`／`update_comment` 這兩支寫入 RPC（給留言分頁讀取＋推播彙總
   trigger 一個單一、可稽核的寫入入口），順勢把 `comments` 也整個收斂成 RPC-only，
   取代 LS-52 的 hybrid——但**只收斂 comments，不動 albums**（見下一點）：這是本票
   刻意的範圍控制，不是「反正都要動就一起改」，albums 沒有出現任何要求它跟著一起
   收斂的新需求（沒有 list_albums 這類新 RPC 要建），維持 LS-52 當時的裁量。
3. **`albums`（hybrid 模式，LS-52；LS-57 R2 起 hybrid 範圍縮小，見下方追記）**：
   跟 `diaries`／`comments` 是同一種洞
   （owner 分支不限欄位），但 LS-52 修法**沒有**照抄「整表收斂成 RPC-only」：這個洞
   只出在 owner 分支，建立者改自己內容的那個分支本來就沒有問題，收斂範圍只動 owner
   分支，建立者的直接 `.update()` 路徑與 grant 都原封不動——`set_album_deleted` 只
   服務 owner 對別人相簿的軟刪／還原，不像 `diaries`／`comments` 的 RPC 服務了新增
   與編輯。曾經考慮過比照 `families`／`content_reports` 用 column-level grant 收斂
   （欄位級 grant 是角色層級、不分列，只有在「不論走 owner 分支還是作者分支，允許改
   的欄位集合都一樣」時才適用，`media` 正是這種形狀）；但 `albums` 的兩個分支允許的
   欄位集合本來就該不同（作者能動全部內容欄位，owner 只能動 `deleted_at`），
   column-level grant 對同一個角色（`authenticated`）物理上表達不出「依這一列是不是
   我建立的，給不同欄位集合」，這條路走不通，改採 RPC，理由與取捨細節見
   `supabase/migrations/20260825010000_albums_comments_owner_scope.sql` 檔頭（該檔
   也是當時 `comments` 尚未收斂前的 hybrid 實作，供對照演進脈絡）。

   **LS-57 R2 追記（merge-reviewer PR #98 review N1／N2）**：上面「owner 分支不限
   欄位」的洞修好之後（LS-57 R1，trigger 記 `deleted_by`），R2 review 又實測出
   hybrid 模式本身的第二層問題——建立者的直接 `.update()` 路徑一樣能碰到
   `deleted_by`／`family_id` 這兩個治理欄位（`albums_update` policy 的 WITH CHECK
   從來沒檢查過這兩欄），trigger 補不了「同一句 UPDATE 想塞什麼」。這次改用
   column-level grant 收斂：`deleted_at`／`deleted_by`／`family_id` 三欄收回
   UPDATE grant（只留 RPC／trigger 可寫），`title`／`child_id`／`cover_media_id`
   三欄維持 hybrid。當時「column-level grant 表達不出依列而異的欄位集合」這個
   否決 RPC-only 全面收斂的理由**依然成立**——這次不是要在同一個 grant 裡表達
   「作者能動全部、owner 只能動 `deleted_at`」，而是把「內容」與「治理」兩組
   欄位切開、各自套用單一、不分列的規則（內容欄位對建立者開放、治理欄位對
   authenticated 整體關閉），這正是 column-level grant 物理上表達得出來的形狀，
   跟 `media`／`families` 的既有先例同一種道理，不是走 RPC-only 那條路。

**曾經考慮過、後來否決的第四種寫法**：在 RLS 的 WITH CHECK 裡直接對同一張表寫自我
join 子查詢，比對「這一欄的新值是不是跟改之前一樣」——本機用 Supabase CLI 映像
（PostgreSQL 17.6）實測：不包 SECURITY DEFINER 直接自我 join 會被 Postgres 判定
`42P17 infinite recursion detected in policy`（連合法的 `deleted_at`-only 更新也一起
擋下）；包一層 SECURITY DEFINER 函式繞過遞迴之後**確實可行**，owner 竄改內容會被
WITH CHECK 擋下並噴出真正的 `42501`。沒有採用，是因為這種寫法要求 WITH CHECK 逐欄
列舉「除了 `deleted_at` 以外每一欄都要跟舊值一樣」，日後這兩張表加新欄位時容易被
忘記同步更新、悄悄重新打開同一種洞；RPC 版本「函式裡的 UPDATE 只 SET 一欄」是由
程式碼形狀保證，不靠列舉維護，對 schema 演進更安全。

### `album_media` / `diary_media`
- 純連結表，自帶 `family_id`（不必 join 回 `albums`/`diaries` 判斷歸屬）。
- 兩條複合外鍵確保「A 家的相簿掛 B 家的照片」在 DB 層建不起來，不只是 RLS 擋。
- 同一張 `media` 可以同時出現在多個相簿／日記裡（沒有「一張照片只能屬於一個相簿」的
  約束）。

### `diary_children` / `album_children`（LS-121）
- 日記／相簿 ↔ 孩子的多對多標記，取代舊版 `diaries.child_id`／`albums.child_id`
  單一欄位（1:N，一篇內容最多對一個孩子）——見 §8 完整說明。
- 純連結表，自帶 `family_id`（同 `album_media`/`diary_media`，policy 不必 join 回
  `diaries`/`albums`/`children`）；兩條複合外鍵確保「A 家的日記掛 B 家的孩子」在
  DB 層建不起來，跨家庭一律 `23503`。
- **RPC-only**：直接 `.insert()`/`.update()`/`.delete()` 對 `authenticated` 一律
  `42501`（這兩張表從一開始就沒有任何直接寫入 grant，不是像 `diaries` 那樣後來
  才收斂）。`diary_children` 唯一寫入路徑是 `create_diary_entry`／
  `update_diary_entry`；`album_children` 唯一寫入路徑是 `set_album_children`
  （見 §4）。沒有 UPDATE 語意——「改標記」是同一交易內先刪掉多的、再補上少的
  （「刪多補少」），不是對既有列 `UPDATE`。
- 讀取（SELECT）對同家庭任一角色開放，含 viewer——跟 `children` 本身的可見性
  一致（§3 `children` 段：讀取不分角色，只有動作限角色）。
- **LS044 守門**：任何一列的 `child_id` 指向一個已軟刪的孩子，INSERT 一律
  `LS044`（`BEFORE INSERT` trigger，見 §8）。

### `feed_item_children`（LS-121）
- `get_family_timeline` 的 `p_child_id` 篩選查詢引擎（見 §8「時間軸的多寶貝篩選」）
  ——一個時間軸項目標記 N 個孩子就有 N 列，`(kind, ref_id, child_id)` 三欄唯一。
  完全由 trigger 維護（同 `feed_items` 自己的既有慣例），`authenticated` 只有
  `SELECT`，沒有任何寫入 grant。
- 不建議 client 直接查這張表——它是 `get_family_timeline` 內部用來走索引的實作
  細節，不保證欄位形狀不會再變；要看時間軸請一律呼叫 `get_family_timeline`。

### `comments` / `reactions`
- `target_type` ∈ `album|media|diary|comment`，`target_id` 是對應表的 `id`。**這是
  多型關聯，DB 無法對它下外鍵**——傳一個完全不存在的 `target_id`（誰都沒建過）不會被
  DB 擋下（沒有 `23503` 可用），孤兒留言的清理是應用層或定期清理的責任，不是 API 的
  錯誤處理範圍，`create_comment`／`toggle_reaction`（見 §4）對這種情況維持既有裁量、
  照樣放行。**但 `target_id` 若真的存在、卻屬於別的家庭，這兩支 RPC 會擋下（`LS026`，
  LS-58 R1）**——只驗證「查得到的話 family 對不對」，不驗證「查得到查不到」，這是刻意
  縮小的修補範圍（見 §4 兩支 RPC 各自的說明）。
- `comments`（LS-58，取代 LS-52 的 hybrid 模式，見 §2 表與上方「三套寫入模型」）：
  新增／編輯內容／軟刪都是 **RPC-only**，直接 `.insert()`／`.update()` 一律 `42501`
  （這點現在跟 `diaries` 一致；跟收斂前的 LS-52 不同，那時作者仍保留直接 `.update()`
  路徑）。`create_comment`／`update_comment` 的授權範圍**刻意延續 LS-52 定案的判準、
  沒有比照 diaries 收緊**：任何角色（含 viewer）都能呼叫 `create_comment`；
  `update_comment` 的作者分支只要求「當下仍是該家庭**任一角色**的成員」，不要求
  owner/member——因為留言的作者分支從 `comments_update` policy 一開始就沒有排除
  viewer（PLAN §3：Viewer 也能留言），這是延續既有、已被記錄在案的產品決定，不是
  LS-58 的新裁量。`update_comment` 也**刻意不檢查目標是否已軟刪除**（跟
  `update_diary_entry` 不同）——已軟刪除的留言仍可編輯，因為收斂前的 `comments_update`
  policy 從來沒有這條限制，`albums_update` 的作者分支現在也還是沒有，這不是要通用套用
  到每張表的規則，是 `diaries` 自己的產品決定。owner 對別人留言的軟刪／還原要呼叫
  `set_comment_deleted` RPC（見 §4，LS-52 建立），對內容沒有任何直接寫入路徑。
  **`deleted_by`／還原鎖（LS-57）**：規則同 `diaries`（含 owner 後手移除的歸屬
  升級、`deleted_by` 為 `NULL` 一律 owner-only 還原）——唯一寫入路徑是
  `set_comment_deleted` RPC，`deleted_by` 由 `private.enforce_deletion_attribution()`
  trigger 記錄，作者只能還原自己設下的、owner 軟刪的作者無法自行還原（`LS027`，見
  §4）。`family_id` 同樣已經不可能被移動（`update_comment` 簽章不接受 `family_id`
  參數），trigger 的 `family_id` 不可變檢查對 `comments` 同樣是額外一層防線。
- `reactions`（LS-58）：加入／收回都收斂進 `toggle_reaction` RPC（見 §4），直接
  `.insert()`／`.delete()` 一律 `42501`。**封鎖過濾（LS-225）**：`reactions_select`
  RLS policy 疊加了 `blocked_pairs` 述詞，被封鎖者的反應在直接 `SELECT` 這張表時
  看不到，細節見下方「封鎖過濾」小節與 §4 `get_reaction_counts` 的對應說明。呼叫端
  **不再需要**自己處理
  `UNIQUE(target_type, target_id, user_id)` 的 `23505`——`toggle_reaction` 內部用
  advisory lock 序列化「查詢現況→決定加或刪」，永遠回傳布林值（`true`＝加入、
  `false`＝收回），不會噴 `23505`。**唯一鍵不含 `family_id`**（`UNIQUE(target_type,
  target_id, user_id)`，跟表定義一致），但**加入與收回兩條路徑都受 `LS026` 約束**
  （merge-reviewer PR #85 R2 F2 實測澄清，修正 R1 對殘餘範圍的高估）——`LS026`
  的目標歸屬檢查排在 `DELETE`／`INSERT` 之前：對**真的存在**的 target，呼叫端用
  跟先前不同的 `p_family_id` 想收回別的家庭底下的反應，會直接拿到 `LS026`，
  `DELETE` 完全不會執行，那個家庭的反應原封不動。殘餘情況只剩 `target_id`
  **完全查不到**（孤兒，`private.target_family_id` 回 `NULL`）時——這時 `LS026`
  檢查放行，`DELETE` 才會單靠 `user_id` 找到並收回呼叫者對這個孤兒 id 的反應，
  不論那顆反應當初是用哪個 `family_id` 加的；這是孤兒 `target_id` 既有裁量（放行、
  不驗證存在）的自然延伸，不是新的洞，只影響呼叫者自己的反應，不是越權。

### `device_tokens`
- **不要**直接 `.upsert()` 或 `.insert()`／`.delete()` 這張表。同一支裝置換帳號登入時，
  三條直接路徑都走不通（見 §4 `register_device_token` 的說明），會留下跨帳號的推播
  外洩風險。**永遠透過 `register_device_token` RPC**。
- **`updated_at` 自 LS-337 起是伺服器專屬**：這張表對 `authenticated` 是整表
  INSERT／UPDATE grant（不是欄位級），直接 `.insert()`／`.update()` 自己的裝置列
  帶自訂 `updated_at`（例如 `'infinity'`）不會被 grant 擋下（`device_tokens_
  insert`／`_update` policy 只檢查 `user_id = auth.uid()`），但 `private.touch_
  updated_at()` trigger（`BEFORE INSERT OR UPDATE`）一律強制寫成 `now()`，呼叫端
  指定的值不會生效。這欄目前沒有任何讀取端依賴它排序或判斷過期，修法純粹是關掉
  一個能寫入任意值的洞，不是修復已知的資料完整性問題。

### `feed_items`
- 純唯讀，`kind ∈ album|media|diary|food_first`（`food_first` 為 LS-325 起新增的
  `feed_kind` 列舉值），`occurred_at` 依 kind 各自取（album 用
  `created_at`；media 用 `coalesce(taken_at, created_at)`；diary 用 `entry_date`
  轉 UTC 午夜；`food_first` 用 `child_food_records.first_tried_on` 轉 UTC 午夜，
  同 diary 的既有處理）。分頁用 keyset：`WHERE family_id = ? AND (occurred_at, seq) < (?, ?)
  ORDER BY occurred_at DESC, seq DESC LIMIT n`，不要用 `OFFSET`。
- **`seq bigint not null`（LS-415）**：建立順序（單調遞增，`private.feed_seq`），是
  `occurred_at` 相同時的第二排序鍵。diary（`entry_date`）與 `food_first`
  （`first_tried_on`）的 `occurred_at` 都轉 UTC 午夜，同一天的卡片 `occurred_at` 完全相同，
  舊的第二鍵 `ref_id` 是隨機 uuid → 同日順序隨機；現在同日依建立順序倒序（新→舊）。
  回填依來源列 `created_at`（同秒再 `ref_id`）。編輯內容（觸發 trigger 的 delete＋reinsert）
  沿用舊 `seq`，不會讓卡片跳到同日最新；軟刪後還原則視為重新出現、取新號。
  `feed_item_children.seq` 由 BEFORE INSERT trigger 從同 `(kind, ref_id)` 的 `feed_items`
  複製，兩種視角同日順序一致。**不外露**：`get_family_timeline` 回傳欄位與游標形狀不變。
- **`media` 項目隨日記隱藏（LS-378）**：照片至少掛在一篇已軟刪的日記、沒有掛在任何
  未刪的日記、也不在任何相簿時，不出現在 `feed_items`（判準
  `private.media_hidden_by_deleted_diary()`，日記軟刪／還原與 `media` 寫入時求值；之後才
  增刪 `diary_media`／`album_media` 連結不會重算——目前 app 沒有這條路徑）。只在相簿、
  或上傳後尚未連結的照片不受影響。見 §4 `set_diary_deleted`。
- **不要直接 `.from("feed_items")` 拼上面那條查詢**——用 §4 的 `get_family_timeline`
  RPC。它就是這條查詢包成 RPC 的結果，額外做了 `p_limit` 邊界夾定（見 §4），且是唯一
  暴露寶貝篩選能力的入口。
- **LS-121 起沒有 `child_id` 欄位**——LS-48 曾經加過的單一 `child_id` 欄位已移除
  （一個項目可以標多個孩子，單一欄位的資料模型不再成立）。`get_family_timeline`
  回傳的 `child_ids uuid[]` 改由 `diary_children`／`album_children` 動態聚合，
  `p_child_id` 篩選改走 `feed_item_children`（見 §8）。**`media` 類項目自 LS-317
  起不再恆為空陣列**——`media_children` 連結表落地後，`child_ids` 改由
  `media_children` 動態聚合（同 `diary`／`album` 分支的既有寫法），`p_child_id`
  篩選為指定值時，標記過該孩子的 `media` 項目一樣會出現（跟 `diary`／`album`
  同一套語意，不再是舊版「media 一律不出現」的限制）；沒有被 `set_media_children`
  標記過的既有 `media` 列，`child_ids` 仍是空陣列（`media_children` 沒有對應
  列），`p_child_id` 篩選下依然不出現——這不是恆定限制，是「沒標記就沒有」的
  自然結果，見 §8。
- **`food_first`（LS-325）**：`child_ids` 恆為單一元素 `[child_id]`（`child_food_
  records.child_id` 是 NOT NULL 單一欄位，不是連結表，不會像 `diary`／`album`／
  `media` 那樣是 0～N 的多對多）；`p_child_id` 篩選走 `feed_item_children`（同其餘
  三種 kind，見 §8）。`comment_count` 恆為 `0`——`food_first` 不是
  `content_target_type` 的成員（本票不擴充留言／按讚到食物卡片），
  `get_family_timeline` 對這個 kind 的 `comment_count` 子查詢用 CASE 短路整條轉型，
  不會撞 `22P02`，見 §4。

### `notification_events`
- **推播彙總佇列**——資料面（LS-58：來源 trigger、彙總視窗、合併鍵）與發送面（LS-172：
  `sent_at` 由誰、何時、以什麼語意寫入）合記在這裡，**iOS client 完全不會呼叫這張表**
  （沒有任何 grant，見下）。發送邏輯本體（決定通知對象、組文案、呼叫 APNs）是 Edge
  Function `push-dispatch`（見 §10），這裡只記它與這張表的資料面契約。
- 來源：`comments`／`reactions`／`diaries`／`albums`／`media`（LS-175）五張表各自的
  `AFTER INSERT` trigger，只在**新增**時觸發（留言/按讚的收回、日記/相簿/照片的
  編輯或軟刪都不通知）。
- 欄位：`kind`（`comment`/`reaction`/`diary`/`album`/`report`/`media`）＋
  `target_type`／`target_id`（`comment`／`reaction` 指向被留言／被按讚的目標；
  `diary`／`album` 指向內容自己；`media`（LS-175）指向**整個家庭**——
  `target_type='family'`／`target_id=family_id`，理由見下方「`media` 來源
  （LS-175）」）＋`actor_id`（最近一次觸發者）＋`event_count`（彙總筆數）＋
  `occurred_at`（最近一次事件時間）＋`sent_at`（`NULL`＝待送，由 Edge Function／
  `service_role` 標記已送出）。
- **彙總策略**：同一 `family_id`＋`kind`＋`target_type`＋`target_id` 在 **5 分鐘滾動
  視窗**內的多次事件合併成同一筆（`event_count` 累加、`occurred_at` 更新成最新一次、
  `actor_id` 換成最新觸發者）——只要事件間隔小於 5 分鐘就持續延伸同一筆，不是從第一次
  事件起算的固定桶。合併判斷由 `pg_advisory_xact_lock` 序列化，避免兩個幾乎同時發生的
  事件都判斷成「還沒有可合併的視窗」而各自開一筆。**合併鍵含 `family_id`（LS-58 R1）**
  ——`target_type`／`target_id` 是多型關聯、沒有 FK（見上方「已知代價」），不能只靠
  `(kind, target_type, target_id)` 當合併鍵：這會讓兩個不同家庭對同一個 `target_id`
  （例如被踢出的前成員手上還記得的舊 id）的事件合併成一列，通知因此被算進錯的家庭。
  `create_comment`／`toggle_reaction`（§4）已經在寫入前擋掉「target 存在但屬於別家」
  （`LS026`），合併鍵含 `family_id` 是第二道防線。
- **`media` 來源（LS-175，`private.notify_media_created()`，
  `20260904170933_media_notification_events.sql`）——`kind='media'`，
  `target_type='family'`／`target_id=family_id`，不是所屬相簿／日記**：這不是
  簡化，是結構性事實——`media` 表沒有 `album_id`／`diary_id` 欄位（一張照片是否
  掛進相簿／日記，是透過 `album_media`／`diary_media` 這兩張連結表**另一次、
  之後才發生**的寫入，見 `LittleSprout/Services/Diary/MediaUploadService.swift`
  的 `insertMediaRow` 與 `SupabaseDiaryAPIClient.attachMedia`——先 insert
  `media` 列的請求跟後續 attach 進 `diary_media` 的請求是兩個分開的 HTTP round
  trip，不是同一個交易）。`album_media`／`diary_media` 的複合外鍵要求 `media`
  列必須先存在，所以 `media` 表自己的 `AFTER INSERT` trigger 在觸發當下，這批
  照片究竟會不會、會掛進哪個相簿／日記，這個資訊在資料庫裡根本還不存在——對
  這兩張連結表做 JOIN 只會查到 0 列，是恆假的死邏輯，這裡不寫。副作用（刻意
  接受）：`kind='album'`（相簿**建立**本身）與 `kind='media'`（**上傳**照片，
  不論最終有沒有掛進相簿）是兩個獨立、不會互相合併的事件——同一個使用者動作
  若是「建立相簿並同時塞照片進去」，會收到兩則通知，不是一則。`event_count`
  累加**張數**（`private.notify_media_created()` 是 statement-level trigger，
  先用 transition table 按 `family_id` 分組再呼叫
  `private.record_notification_event()`，同其餘四張來源表的既有慣例）；只在
  `deleted_at is null` 時計入（軟刪／還原不通知；INSERT 當下 `deleted_at` 就已
  非 NULL 的防禦性邊界也排除在外，見 migration 檔頭）。
- **權限：成員完全讀不到**——沒有 RLS policy（`enable row level security` 但零 policy），
  也沒有任何 table grant 給 `authenticated`／`anon`；PostgREST 會在到達 RLS 之前就先被
  grant 層擋下（`42501`）。**刻意無 policy，僅 service_role（EF／cron）存取**（LS-224，
  `supabase/tests/110_advisors_hardening.sql` §2 釘住 `anon`／`authenticated` 對這張表
  的 select/insert/update/delete 皆無權限這個前提）。`service_role`（LS-22 的 Edge
  Function 用）明確 grant 了
  `SELECT`／`UPDATE`（讀待送事件、標記 `sent_at`）——**不要假設平台預設會給
  service_role 足夠的權限**：本 repo 實測過 public schema 新表對 `service_role` 的
  預設只有 `TRUNCATE`/`REFERENCES`/`TRIGGER`/`MAINTAIN`，沒有 `SELECT`/`UPDATE`，這張
  表的 migration 自己明確 grant 這兩項（比照
  `20260822120300_harden_default_privileges.sql` §2 對 sequences 的既有作法）。
  `INSERT`／`DELETE` 都沒有給 `service_role`——寫入只走 trigger，刪除留給日後的
  retention 策略決定（目前沒有任何清理路徑，已送出的列會一直留著，見該 migration
  檔尾備註）。**LS-172 起，`service_role` 對這張表的既有 `SELECT`／`UPDATE` grant
  在實務上不再被直接使用**——`push-dispatch` 改透過下面兩支 SECURITY DEFINER RPC
  （`claim_notification_events`／`notification_recipients`，皆以 postgres 身分執行，
  不受這張表的 grant 影響）存取，既有 grant 予以保留（無害，不是本票 scope）。
- **`sent_at`（LS-172）**：`NULL`＝待送；由 `public.claim_notification_events()`
  （service_role-only SECURITY DEFINER RPC，見 §4）標記——語意是**先 claim 再送**：
  這支函式在同一句 SQL 內把符合「`sent_at IS NULL` 且視窗已穩定（`occurred_at <
  now() - interval '5 minutes'`）」的列標記 `sent_at = now()` 並回傳，`push-dispatch`
  Edge Function 之後才真的呼叫 APNs。**`sent_at` 被標記即視為已處理，即使後續呼叫
  APNs 失敗，也不會回滾這個標記**——這是刻意的取捨：寧可某一則通知漏送，也不要因為
  重送而讓同一個人對同一件事收到兩次推播（`comments`/`reactions` 等內容本身的重複
  提交已經有各自的冪等機制，但「推播」這個動作沒有——使用者感知到的是「又被通知了
  一次」，沒有天然的去重依據）。若之後要改成「送出失敗才重試」，需要在
  `notification_events` 或另一張表新增獨立的送出結果欄位，不能只看 `sent_at`
  （否則會需要能表達「已 claim 但送出失敗，可重新 claim」這個第三種狀態，目前的
  二元 `NULL`／非 `NULL` 表達不了）——這是已知的、留給未來的擴充點，不在本票範圍。
  併發安全：`claim_notification_events()` 用 `FOR UPDATE SKIP LOCKED`（不是既有
  `record_notification_event()` 那種 `pg_advisory_xact_lock`）——多個幾乎同時的
  claim 呼叫（例如排程重疊）會各自選到不重疊的列，不會有兩個呼叫都 claim 到同一列。

### `content_reports` / `blocked_users`
- `content_reports`：任何家庭成員都能送出檢舉（`reporter_id` 必須是自己）；owner 只能
  把 `status` 改成 `resolved`（無法 `dismissed`——那是平台方的權限，走 `service_role`／
  Dashboard，不在這份 API 契約範圍內）。**LS-149 起建議走 `report_content` RPC**（見
  §4）而不是直接 `.insert()`——直接 INSERT 仍然可用（grant／policy 大致沒動；
  **例外：`created_at` 自 LS-337 起、`status` 自 LS-414 起欄位級 INSERT grant 已排除**，直接
  `.insert()` 帶這兩欄一律 `42501`（`status` 恆為 default `pending`，檢舉者不能自帶
  `resolved`／`dismissed` 繞過「只有 owner 能結案」），見 §2），但
  `report_content` 多做了同人同內容去重（同一人對同一內容已有一筆 `pending` 報告時，
  直接回傳既有那筆的 id，不重複新增）與跨家庭目標檢查（`LS026`）。
- `blocked_users`：被封鎖者**看不到**自己被封鎖（policy 只讓 `blocker_id = 我` 的人
  讀寫），UI 不要試圖查「誰封鎖了我」。**LS-149 起建議走 `block_user`／`unblock_user`
  RPC**（見 §4）——直接 `.insert()`／`.delete()` 仍然可用（LS-149 刻意沒有收回既有
  grant／policy，理由見 migration 檔頭「設計裁量」第 3 點；**例外同上**：
  `created_at` 自 LS-337 起已排除），RPC 版本的差異只在冪等
  （`ON CONFLICT DO NOTHING`／對不存在的列 `DELETE` 皆是 no-op，不會撞
  `23505`／噴錯）。
- **封鎖過濾（LS-149；reactions 由 LS-225 補上）**：被封鎖者的內容在下列查詢一律
  看不到——`albums_select`／`comments_select`／`reactions_select` 三條 RLS policy、
  `get_family_timeline` RPC（時間軸）、`get_reaction_counts` RPC 都疊加了
  `NOT EXISTS`（blocker 對這個 family 的封鎖名單，見 `private.blocked_pairs()`）。
  這是**封鎖者單向的視角過濾**，不是雙向互相看不到——被封鎖的人看得到封鎖者的內容，
  只是反過來看不到（跟 §9-A1 的「封鎖使用者」語意一致：封鎖是「我不想再看到這個人」，
  不是雙向拉黑）。**範圍刻意排除** `media_select`（單張照片／影片的直接讀取）與
  `diaries_select`——時間軸已經把被封鎖者的相簿／日記／照片項目擋住，這兩張表的
  直接讀取路徑不在 LS-149 票文列的測項內，是刻意縮小的範圍。

  | 查詢／表 | 過濾方式 | 補上版本 |
  | --- | --- | --- |
  | `albums_select` | RLS policy `NOT EXISTS` | LS-149 |
  | `comments_select` | RLS policy `NOT EXISTS` | LS-149 |
  | `reactions_select` | RLS policy `NOT EXISTS` | LS-225 |
  | `get_family_timeline`（時間軸） | RPC 內建 `NOT EXISTS`（`v_has_blocks` 分支） | LS-149 |
  | `get_reaction_counts` | RPC 內建 `NOT EXISTS` | LS-225 |
  | `list_comments` | RPC 內建（`v_blocked_ids` 陣列成員檢查；LS-243 前是 `NOT EXISTS`，見該支 `total_count` 說明的取捨） | LS-149 |

### `join_requests`
- 完全沒有直接寫入路徑（`grant` 只給了 `SELECT`），一律透過 §4 的 RPC 操作。
- Owner 想看自家待審清單、申請人想看自己申請狀態，優先用 §4 的 `list_join_requests`／
  `get_my_join_request` 兩支 RPC（比直接 `select` 這張表多拿得到對方的顯示名稱／家庭
  名稱，因為申請成立當下雙方還沒有成員關係，直接查這張表加 `profiles`/`families` 的
  join 會被 RLS 擋掉）。

### SECURITY DEFINER RPC 白名單（authenticated 可執行，LS-224）

正式站 advisors `authenticated_security_definer_function_executable` WARN 點名的架構
選擇：這些 RPC 都是 `SECURITY DEFINER`（RLS 由函式內部呼叫 `private.*` 集合函式把關，
不是靠呼叫端自己的 RLS 身分），且對 `authenticated` 開放 `EXECUTE`——這是刻意的架構
選擇，不是漏洞。以下 33 支是目前完整清單（單一清單來源：與
`supabase/tests/60_default_privileges.sql` §8 的 `v_definer_rpcs`、
`supabase/tests/110_advisors_hardening.sql` §3 的 `v_whitelist` 三處逐字同步；新增
對 `authenticated` 開放的 SECURITY DEFINER RPC 時，三處都要更新，`110_` 的反向掃描
會在漏改時直接 FAIL）：

| 函式 | 用途 |
| --- | --- |
| `accept_eula(text)` | 接受指定版本的 EULA |
| `approve_join(uuid)` | owner 核准加入申請 |
| `block_user(uuid, uuid)` | 封鎖使用者 |
| `create_child(uuid, text, date, text)` | 建立孩子檔案 |
| `create_comment(uuid, text, uuid, text)` | 建立留言 |
| `create_diary_entry(uuid, uuid[], text, date)` | 建立日記 |
| `create_invite(uuid, text, timestamptz, integer)` | 建立家庭邀請碼 |
| `delete_child_food_record(uuid)` | 軟刪飲食紀錄（作者本人或該家庭 owner） |
| `delete_growth_record(uuid)` | 軟刪成長紀錄（作者本人或該家庭 owner） |
| `delete_my_account()` | 使用者刪除自己的帳號 |
| `get_my_join_request()` | 申請人查自己的加入申請狀態 |
| `list_comments(uuid, text, uuid, timestamptz, uuid, integer)` | 分頁列出留言 |
| `list_family_photos_for_food(uuid, integer)` | 03d 家庭相簿選擇器的照片列表（排除飲食專屬照片，LS-441；LS-444 先解 family_id 走索引，10k 張 44ms→6.7ms） |
| `list_join_requests()` | owner 查看待審加入申請清單 |
| `register_device_token(text, text)` | 註冊推播裝置 token |
| `reject_join(uuid)` | owner 拒絕加入申請 |
| `remove_content_as_owner(text, uuid)` | owner 代為移除內容 |
| `report_content(uuid, text, uuid, text)` | 檢舉內容 |
| `request_join(text)` | 用邀請碼申請加入家庭 |
| `set_album_children(uuid, uuid[])` | 設定相簿的孩子標記 |
| `set_album_deleted(uuid, boolean)` | 軟刪／還原相簿 |
| `set_child_deleted(uuid, boolean)` | 軟刪／還原孩子檔案 |
| `set_comment_deleted(uuid, boolean)` | 軟刪／還原留言 |
| `set_diary_deleted(uuid, boolean)` | 軟刪／還原日記 |
| `set_media_children(uuid, uuid[])` | 設定照片／影片的孩子標記 |
| `set_media_children_batch(jsonb)` | 批次設定多張照片的孩子標記 |
| `toggle_reaction(uuid, text, uuid)` | 切換按讚 |
| `transfer_ownership(uuid, uuid)` | 轉移家庭 owner 身份 |
| `unblock_user(uuid, uuid)` | 解除封鎖 |
| `update_child(uuid, text, date, text)` | 編輯孩子檔案 |
| `update_comment(uuid, text)` | 編輯留言 |
| `update_diary_entry(uuid, text, date, uuid[])` | 編輯日記 |
| `withdraw_join(uuid)` | 申請人撤回加入申請 |

**新增 RPC 必更新此表與測試**：任何新的 public schema SECURITY DEFINER RPC，只要要
對 `authenticated` 開放 `EXECUTE`，落地時必須同時更新這張表、
`60_default_privileges.sql` §8 的 `v_definer_rpcs`、`110_advisors_hardening.sql` §3
的 `v_whitelist`——三處任一漏改，`110_advisors_hardening.sql` 都會在下次
`run.sh` 變紅（正向：新函式不在測試白名單裡會被清單外掃描抓到；或若只忘記更新這裡
的文件，至少 CI 的 advisors 複掃會再次點名，但那是部署後才發現，寧可靠本機測試提早
擋下）。

不在此白名單、但同樣是 `SECURITY DEFINER` 的 public schema RPC，是刻意只給
`service_role`（Edge Function／cron）呼叫、不對 `authenticated` 開放的另一類（見
`60_default_privileges.sql` §8 的 `v_service_role_rpcs`：`claim_notification_events`／
`finalize_account_deletion`／`notification_recipients`／
`purge_storage_classify_orphan_paths`／`purge_storage_queue_enqueue_orphans_v2`
（LS-227 起 v1 已 DROP，只剩這一個簽名）／`purge_storage_queue_mark_failed`／
`purge_storage_unknown_media_paths`），這些不算在
上表的 29 支之內，也不是 advisors WARN 點名的對象（`authenticated` 對它們沒有
`EXECUTE`）。另有 8 支 `SECURITY INVOKER` 的 public RPC（`get_family_timeline`／
`get_reaction_counts`／`list_children`／`get_family_quota`／`list_growth_records`／
`upsert_growth_record`／`list_child_food_records`／`upsert_child_food_record`（LS-325），見
`60_default_privileges.sql` §8 的 `v_invoker_rpcs`）同樣對 `authenticated` 開放
`EXECUTE`，但因為不是 `SECURITY DEFINER`，不在 advisors 這個特定 WARN 的判準內，不
列入上表。

---

## 4. RPC 逐支文件

呼叫方式：`supabase.rpc("函式名", params: [...])`（supabase-swift）。全部 12 支都只對
`authenticated` 開放（`anon`／`public` 已逐支 revoke，見
`supabase/tests/60_default_privileges.sql` 的正向對照）；其中 11 支是
`SECURITY DEFINER`，只有 `get_family_timeline`（LS-48）是 `security invoker`——它不需要
繞過 RLS，完全依賴 `feed_items` 既有的 RLS 做家庭隔離，見該支 RPC 的說明。

### `register_device_token(p_token text, p_platform text) -> void`
- **誰能呼叫**：任何已登入使用者。
- **用途**：註冊／接手推播裝置 token。
- **為什麼不能用直接 UPSERT**：`token` 是 PK。同一支裝置換帳號登入時：INSERT 撞
  `23505`（舊列還在）；UPSERT 的 `ON CONFLICT UPDATE` 要通過舊列的 RLS USING
  （`user_id = 我`），但舊列屬於前一個帳號，被擋 `42501`；DELETE 舊列同理也擋 `42501`。
  三條路都走不通的後果不是「不方便」，是**跨帳號通知外洩**：舊帳號的 token 綁定留在
  DB 裡，新持有者的裝置會繼續收到前一個帳號所屬家庭的推播。這支 RPC 用
  `SECURITY DEFINER` 繞過 RLS，先刪掉「別人的」那一列再插入自己的——這不是提權漏洞，
  push token 本身就是裝置持有者才拿得到的憑據。
- **參數**：`p_platform` 接受 `"ios"`（APNs）與 `"android"`（FCM，LS-473 起；
  `20261011063100_device_platform_android.sql` 為 `device_platform` enum 加值）。
  cast 成 `device_platform` enum，其他值拿 `22P02`。RPC 簽章與本體不變，iOS 既有
  呼叫固定傳 `"ios"` 不受影響；`push-dispatch` 依 `notification_recipients()` 回傳的
  `platform` 分流 provider（見 §10 push-dispatch「FCM（Android）」小節）。
- **錯誤碼**：未登入 → `42501`。
- **併發**：無特殊語意，單一 statement。

### `create_invite(p_family_id uuid, p_role text, p_expires_at timestamptz, p_max_uses integer) -> text`
- **誰能呼叫**：該家庭的 owner。
- **回傳**：新產生的邀請碼字串（**6 碼**大寫；LS-90，原為 8 碼，見 §3 `invites`
  的「LS-90 變更說明」）。字元集 `23456789ABCDEFGHJKLMNPQRSTUVWXYZ`（32 字元，
  拿掉 `0/O/1/I`），6 碼合計 30 bit 熵。
- **參數邊界（RPC 是安全邊界，不是 UI 輔助，直接打 API 的人也會被擋）**：
  - `p_role`：`"owner"|"member"|"viewer"`（cast 失敗 `22P02`）。
  - `p_expires_at`：必須在「現在～現在+30 天」之間，超出 → `LS017`。
  - `p_max_uses`：必須介於 1–20，超出／NULL → `LS017`。
- **錯誤碼**：未登入 `42501`；不是該家 owner `42501`；參數不合法 `LS017`；連續 5 次
  撞碼（機率極低，代表亂數來源異常）`LS016`。
- **併發**：撞碼會自動重抽最多 5 次，對呼叫端透明；重試上限與錯誤碼在 LS-90
  （長度 8→6）時原樣保留，未新增錯誤碼。兩線同時呼叫互不干擾（見
  `supabase/tests/concurrency/invite_create_race_*.sql`）。

### `request_join(p_code text) -> table(status text, request_id uuid, family_id uuid)`
- **誰能呼叫**：任何已登入使用者。
- **用途**：用邀請碼申請加入家庭。輸入會先正規化（去除非英數字元、轉大寫），所以
  `abcd-1234` 與 `ABCD1234` 效果相同。
- **回傳語意**：
  - `status = "pending"`：家庭開啟審核（`require_approval = true`），`request_id`
    是新建申請的 id，UI 顯示「等待核准」。
  - `status = "joined"`：家庭關閉審核，已直接寫入 `family_members`，`request_id`
    為 `NULL`，UI 直接導向 `family_id`。
- **錯誤碼**：未登入 `42501`；碼不存在 `LS010`；已過期 `LS011`；次數用罄 `LS012`；
  已是該家成員 `LS013`；已有一筆待審申請 `LS014`。
- **併發**：對同一支邀請碼的最後一個名額用 `FOR NO KEY UPDATE` 鎖住 `invites` 列
  排隊處理，兩人同搶最後一個名額時，其中一人會確定拿到 `LS012` 而不是裸的 DB 約束
  違反（見 `supabase/tests/concurrency/join_race_*.sql`）。**client 不需要自己重試
  搶名額**——RPC 已經序列化好了，回傳的錯誤就是最終結果。

### `approve_join(p_request_id uuid) -> void`
- **誰能呼叫**：該申請所屬家庭的 owner。
- **副作用**：把申請人寫入 `family_members`（角色取自邀請碼），並把申請標記
  `approved`。若申請人在待審期間已經用別支碼入家，不會重複寫入或覆蓋既有角色。
- **錯誤碼與檢查順序（PR #58 review F9 訂正）**：`SELECT ... FOR UPDATE` 找列 →
  找不到 `request_id` 就是 `LS015`（**這一步排在 owner 檢查之前**）；找到列之後才檢查
  呼叫者是不是該家 owner，不是就 `42501`；是 owner 才檢查狀態，非 pending 一樣是
  `LS015`。實際效果：**非 owner 可以從 `LS015`／`42501` 的差異推知某個 `request_id`
  是否存在**（先前版本這裡寫反了）——但看得到的僅止於「存在與否」，看不到申請的
  狀態（那個檢查排在 owner 檢查之後，非 owner 永遠到不了那一步）；`request_id` 是
  128-bit 隨機 UUID，實務上不可窮舉猜測，這不構成有意義的資訊洩漏。未登入另外先擋
  `42501`。
- **與 migration 檔頭註解的矛盾（LS-54 N6）**：`supabase/migrations/20260823010000_join_approval.sql`
  裡 `approve_join` 上方的註解仍寫「授權檢查排在狀態檢查之前……不會從錯誤碼的差別推敲出
  某個 request id 存不存在」——這個「不洩漏存在性」宣稱**不成立**（如上：找不到列的 `LS015`
  先於 owner 檢查的 `42501`）。依「migration 是歷史紀錄、不回頭改」原則不修舊檔，**以本文為準**。
- **併發**：對同一筆申請用 `FOR UPDATE` 鎖住，與 `reject_join` 互相排隊——同一筆申請
  被同時核准與拒絕時，後到的那邊會讀到已處理狀態，拿到 `LS015`（見
  `supabase/tests/concurrency/approve_reject_race_*.sql`）。

### `reject_join(p_request_id uuid) -> void`
- **誰能呼叫**：該申請所屬家庭的 owner。
- **副作用**：只改申請狀態為 `rejected`，**不寫任何** `family_members`。
- **錯誤碼／併發**：與 `approve_join` 相同模式。

### `withdraw_join(p_request_id uuid) -> void`
- **誰能呼叫**：申請人本人。
- **用途**：撤回自己送出的申請（僅限仍是 `pending` 的）。
- **副作用**：狀態改為 `withdrawn`。**不退還邀請碼的 `used_count`**（撤回／拒絕都不退，
  見 §7 的設計理由）。
- **錯誤碼**：未登入 `42501`；申請不存在 `LS015`；不是申請人本人 `42501`；申請已被
  處理 `LS015`。

### `list_join_requests() -> table(request_id uuid, family_id uuid, applicant_id uuid, display_name text, avatar_url text, role text, created_at timestamptz)`
- **誰能呼叫**：任何已登入使用者，但只會拿回「自己是 owner 的家庭」底下 `pending`
  的申請（授權檢查就是查詢本身的 join 條件，不是額外的權限判斷）。
- **用途**：owner 的審核佇列，**不帶 `family_id` 參數**——一個帳號可能是多個家庭的
  owner，一次拿回全部待審項目，用回傳的 `family_id` 欄位自己分組。
- **排序**：最舊的申請在前（`created_at, id`）。
- **只讀**（`language sql stable`），無寫入副作用。

### `get_my_join_request() -> table(request_id uuid, family_id uuid, family_name text, status text, created_at timestamptz, resolved_at timestamptz)`
- **誰能呼叫**：任何已登入使用者，只看得到自己送出的申請。
- **回傳規則（最多一列，順序固定）**：
  1. 有 `pending` 的申請就一定回傳 pending 那筆（等待畫面永遠優先顯示「我在等什麼」）。
  2. 沒有 pending 才回傳最近一筆已處理的（`approved`/`rejected`/`withdrawn`），讓 UI
     能顯示「你的申請已被拒絕」而不是空白畫面。
  3. 從未申請過 → 0 列（不是錯誤，是空結果）。
- **只讀**，無寫入副作用。

### `create_diary_entry(p_family_id uuid, p_child_ids uuid[], p_body text, p_entry_date date) -> uuid`
- **BREAKING（LS-121）**：舊簽名 `create_diary_entry(p_family_id uuid, p_child_id
  uuid, p_body text, p_entry_date date)` 已 DROP，不留 overload——第二個參數從
  單一 `uuid` 改成 `uuid[]`，語意也從「單一孩子或不指定」改成「多個孩子或不指定」。
- **誰能呼叫**：該家庭的 owner／member（Viewer 不行，同 `albums`）。
- **回傳**：新日記的 `id`。
- **副作用**：`author_id` 恆為呼叫者本人，不接受由參數指定（防冒名，同 `media.uploaded_by`
  的既有慣例）。
- **參數**：`p_child_ids` 可傳 `NULL` 或空陣列（家庭共用，不掛任何孩子）；非空時
  每個元素都必須是同一家庭的孩子，否則 `23503`（`diary_children` 的複合外鍵）；
  陣列裡的 `NULL` 元素與重複值靜默忽略／去重，不是錯誤（見 §8）。`p_entry_date`
  傳 `NULL` 時退回 `current_date`（對齊資料表原本的欄位預設值，不是「必填」）。
- **錯誤碼**：未登入 `42501`；不是該家 owner/member `42501`；`p_child_ids` 任一
  元素跨家庭 `23503`；`body` 為空或超過 20000 字 `23514`（`CHECK` 約束，非本 RPC
  自訂）；`p_child_ids` 任一元素指向一個已軟刪的孩子 `LS044`（`diary_children`
  的 `BEFORE INSERT` trigger，見 §8）。
- **併發**：無特殊語意，`INSERT INTO diaries` 加上一組 `INSERT INTO diary_children`。

### `update_diary_entry(p_diary_id uuid, p_body text, p_entry_date date, p_child_ids uuid[]) -> void`
- **BREAKING（LS-121）**：舊簽名 `update_diary_entry(p_diary_id uuid, p_body text,
  p_entry_date date, p_child_id uuid)` 已 DROP，不留 overload——第四個參數從
  單一 `uuid` 改成 `uuid[]`，語意也從「整組替換成單一孩子或不指定」改成「整組
  替換成一組孩子或不指定」（見下）。
- **誰能呼叫**：**只有原作者本人，且必須現在仍是該家庭的 owner/member**——即使是該
  家庭的 owner，也不能用這支 RPC 改別人日記的內容（見 §3 `diaries` 段的心智模型
  說明）；作者若已被移出家庭、或被降級成 viewer，同樣不能再編輯自己過去寫的日記
  （merge-reviewer PR #60 review F2：`author_id` 是永遠不變的歷史欄位，不能單獨當
  授權依據）。
- **語意**：**整組替換**（PUT，不是逐欄 PATCH）——`body`／`entry_date` 一律用傳入值
  覆蓋，不支援「傳 `NULL` 代表不變」。呼叫端要送出完整的期望狀態（例如只想改
  `body`，`p_entry_date`／`p_child_ids` 也要照抄原值一起傳）。`p_child_ids` 是
  **全覆蓋**（不是逐一新增／移除）：`NULL` 或空陣列＝清空所有標記；非空＝目前
  的標記集合被替換成這個陣列去重、過濾 `NULL` 元素之後的集合——刪多補少，不在
  新集合裡的既有標記會被刪掉，新集合裡原本沒有的會被補上，值沒變的標記不受影響
  （見 §8）。
- **錯誤碼**：未登入 `42501`；日記不存在 `LS020`；不是作者本人、或雖是作者但已不是
  該家庭 owner/member `LS021`（兩種情況共用同一個碼，**排在「是否已軟刪除」之前
  檢查**——未通過授權的人，不管日記是否已被移除，一律拿到 `LS021`，不會從錯誤碼差異
  推敲出一篇不屬於自己的日記目前是否已被軟刪除，同 `approve_join` 的授權檢查排序
  慣例）；已軟刪除（`deleted_at` 非 NULL）`LS020`（要先用 `set_diary_deleted(id,
  false)` 還原才能編輯）；`p_child_ids` 任一元素跨家庭 `23503`；任一元素指向一個
  已軟刪的孩子 `LS044`（`diary_children` 的 `BEFORE INSERT` trigger——只在真的要
  新增一列標記時才會觸發到，值沒變的既有標記不受影響，見 §8 的裁量說明）。
- **併發**：對目標日記列用 `FOR UPDATE` 鎖住，`body`／`entry_date` 的 `UPDATE` 與
  `diary_children` 的「刪多補少」都在同一個交易、同一把鎖之後執行——兩個連線同時對
  同一篇日記呼叫、各自想要不同的孩子集合，後動的那個會被這把鎖擋住直到先動的
  commit，終態是「後 commit 那次呼叫的完整集合」，不會是兩次呼叫的合併（見
  `supabase/tests/concurrency/diary_children_race_*.sql`）。與 `set_diary_deleted`
  互相排隊（見 `supabase/tests/concurrency/diary_edit_vs_delete_*.sql`：軟刪先動，
  編輯會在解除阻塞後拿到 `LS020`；編輯先動，軟刪會在解除阻塞後正常成功，但編輯的
  內容保證先落地）。

### `set_diary_deleted(p_diary_id uuid, p_deleted boolean) -> void`
- **誰能呼叫**：作者本人（**只要求現在仍是該家庭的成員，角色不拘**——被降級成 viewer
  仍可軟刪／還原自己的日記，這點刻意比 `update_diary_entry` 寬，見 migration 對這支
  函式的裁量說明）**或**該家庭的 owner（家庭內任何一篇）。作者若已完全離開家庭
  （`family_members` 裡已經沒有這一列），這支 RPC 對他完全關閉。
- **用途**：軟刪（`p_deleted = true`）／還原（`p_deleted = false`）。**唯一能寫
  `diaries.deleted_at` 的路徑**——這支只碰這一欄，owner 分支不可能被拿來竄改內容
  （物理上不會執行到 `body`／`entry_date` 的 `UPDATE`，也不會碰 `diary_children`）。
- **副作用**：軟刪後該篇立即從 `feed_items`／`get_family_timeline` 消失，還原後立即
  回來（既有 trigger 行為，見 `supabase/tests/40_triggers_feed_and_storage.sql`）。
  **LS-378 起附帶照片一併隱藏**：軟刪時，這篇日記 `diary_media` 裡的照片若**沒有**
  掛在任何未刪的日記、也**不在**任何相簿（`album_media`），其 `media` 項目同時自
  `feed_items`／`get_family_timeline`（含寶貝篩選）消失；照片本身（`media` 列、
  `diary_media` 連結、相簿）完全不動。還原時對稱寫回（照片本身已軟刪的除外）。
  見 §3「`feed_items`」與 `supabase/tests/120_diary_delete_hides_media_feed.sql`。
  **`deleted_by` 記錄與還原鎖（LS-57，PR #98 review B1/B2/B3 修過）**：軟刪時
  `deleted_by` 由 `private.enforce_deletion_attribution()` trigger 自動寫成呼叫者
  本人，呼叫端無法指定；還原或重新軟刪時，**作者只能觸碰 `deleted_by` 是自己的
  那一篇**——若這篇日記是 owner 軟刪的，作者呼叫 `set_diary_deleted`（不論
  `p_deleted` 是 `true` 還是 `false`）都會拿到 `LS027`，即使他通過了上面「仍是該
  家庭成員」的授權檢查也一樣（這是還原方向多一層的檢查，不是取代上面那層）；
  **owner 可以還原任何一篇、也可以對已被作者自刪的日記再次移除——後者會把
  `deleted_by` 升級成 owner 自己（不是維持作者不變），owner 的動作永遠壓過作者
  的自刪**。`deleted_by` 為 `NULL` 有兩種成因：本欄位新增之前就已軟刪除的既有
  資料，或移除者的帳號後來被刪除（`references profiles(id) on delete set null`，
  這支 trigger 會放行帳號刪除觸發的 RI 動作本身，不會讓帳號刪不掉）——兩種情況
  都視為「移除者不明」，**一律只有 owner 能還原，不是任何人都能還原**。
- **錯誤碼**：未登入 `42501`；日記不存在 `LS020`；不是作者也不是該家 owner，或雖是
  作者但已離開家庭 `42501`；作者想還原或重新軟刪 owner 移除的日記（含 `deleted_by`
  為 `NULL` 的情況）`LS027`（LS-57）。
- **併發**：對目標列用 `FOR UPDATE` 鎖住；與 `update_diary_entry` 的互斥關係見上。
  **這把鎖對「owner 軟刪 vs 作者還原」這個 race 不是必要條件**（merge-reviewer
  PR #98 review B4，實測拿掉這把鎖重跑
  `supabase/tests/concurrency/diary_delete_vs_restore_*.sql` 仍然全綠）——這個 race
  真正被擋下靠的是 `diaries` 表本身的 `enforce_deletion_attribution()` BEFORE
  UPDATE trigger：Postgres 對有 BEFORE ROW UPDATE trigger 的表，任何一句 UPDATE
  本身就會在觸發 trigger 前鎖住目標列、解鎖後用 EvalPlanQual 重取最新版本，不需要
  呼叫端額外帶 `FOR UPDATE`。這把鎖真正必要的地方是保護 `update_diary_entry` 自己
  「是否已軟刪除」的檢查不用到過期快照（見上一支 RPC 的併發說明），不是這裡。

### `set_album_deleted(p_album_id uuid, p_deleted boolean) -> void`
- **誰能呼叫**：建立者本人（**只要求仍是該家庭任一角色的成員**，orchestrator PR
  #70 review F5 裁決對齊 `set_diary_deleted`／`set_comment_deleted`——被降級成
  viewer 仍可移除／還原自己建立的相簿）**或**該家庭的 owner（家庭內任何一本
  相簿）。**這個要求比 `albums_update` policy 的建立者分支寬**（那支要求仍是
  owner/member，見 §3）——「改內容」與「移除／還原自己的東西」是不同性質的
  操作，前者是持續的創作權，後者更接近對自己貢獻過的東西最基本的處置權，兩者
  刻意不同高標準，不是本票的不一致，理由見 migration 對這支函式的裁量說明。
- **用途**：軟刪（`p_deleted = true`）／還原（`p_deleted = false`）。**LS-57 R2
  起是唯一能寫 `deleted_at` 的路徑**——建立者與 owner 皆同，直接 `.update()` 這欄
  一律 `42501`（欄位級 grant 收回，見 §2/§3）。這支 RPC 只碰 `deleted_at`／
  `deleted_by` 兩欄，物理上不可能被拿來竄改 `title`／`cover_media_id`（不會執行
  到那些欄位的 `UPDATE`），也不會碰 `album_children`。R1 版本建立者原本還能改用直接 `.update()`
  軟刪／還原自己的相簿（兩條路徑並存），R2 起這條路徑已經不存在（見 §3），這支
  RPC 是建立者與 owner 共同的唯一路徑；被降級成 viewer 的建立者仍可呼叫（只要求
  仍是該家庭任一角色的成員，不要求仍是 contributor，見上）。
- **`deleted_by` 記錄與還原鎖**：`deleted_by` 由
  `private.enforce_deletion_attribution()` trigger 統一推導寫入，**無法透過
  `UPDATE`（不論是這支 RPC 內部還是直接 `.update()`）指定**——R2 起這欄同樣無
  UPDATE 欄位級 grant。**`INSERT` 方向自 LS-414 起同樣受這個保證涵蓋**（原本是
  merge-reviewer PR #98 review R3 F4 記下的殘留缺口）：`albums` 對 `authenticated` 是欄位級 INSERT
  grant，自 LS-414 起 `deleted_at`／`deleted_by` 也已排除（LS-337 只排除 `created_at`），
  建立者 `insert into albums (…, deleted_by) values (…)` 一律 `42501`，新建列這兩欄
  恆為 `NULL`，`INSERT` 方向與 `UPDATE` 方向的保證一致，不再有「INSERT 可自填」的殘留缺口。
  建立者只能觸碰 `deleted_by` 是自己的那一本；owner 軟刪的相簿，建立者呼叫這支 RPC
  一律拿到 `LS027`；**owner 可以還原任何一本，也可以對已被建立者自刪的相簿再次
  移除——後者會把 `deleted_by` 升級成 owner 自己，owner 的動作永遠壓過建立者的
  自刪**。`deleted_by` 為 `NULL`（本欄位新增之前就已軟刪除的既有資料，或移除者
  帳號後來被刪除）一律視為「移除者不明」，只有 owner 能還原。
  **`family_id` 不可變**：R2 起這欄同樣無 UPDATE 欄位級 grant，直接
  `.update({family_id: …})` 一律 `42501`（見 §3「albums / diaries」）；trigger
  仍保留同一條檢查作為繞過 grant 的路徑（SECURITY DEFINER RPC、表擁有者身分）的
  第二道防線，這支 RPC 本身從不寫 `family_id`，不受影響。
- **錯誤碼**：未登入 `42501`；相簿不存在 `LS023`；不是建立者也不是該家 owner，或
  雖是建立者但已完全離開該家庭 `42501`；建立者想還原或重新軟刪 owner 移除的相簿
  （含 `deleted_by` 為 `NULL` 的情況）`LS027`（LS-57）。
- **併發**：對目標列用 `FOR UPDATE` 鎖住。**這把鎖對「owner 軟刪 vs 建立者還原」
  這個 race 不是必要條件**（merge-reviewer PR #98 review B4，實測拿掉這把鎖重跑
  `diary_delete_vs_restore_*.sql` 這組場景仍然全綠——albums／comments 走同一支
  共用 trigger，機制相同，不重複另立一組相簿專屬的併發測試；理由見
  `set_diary_deleted` 的併發說明）：這個 race 真正被擋下靠的是 `albums` 表本身的
  `enforce_deletion_attribution()` BEFORE UPDATE trigger 的內建列鎖，不是這支 RPC
  的 `FOR UPDATE`；這把鎖仍然保留，作為授權讀取（讀 `family_id`／`created_by`
  做授權判斷）的 TOCTOU 防線，見
  `supabase/tests/concurrency/diary_delete_vs_restore_s2_author_restore.sql` 檔頭
  R2 追記。
  **`family_id` 搬家 race 已隨 LS-57 退役（R2 起以欄位級 grant 為根本理由，不只是
  trigger 順序）**：這把鎖原本還額外防著「建立者把相簿直接 `.update()` 搬到別的
  家庭、同時原家庭 owner 呼叫這支 RPC 軟刪」的跨家庭越權 race——`family_id` 現在
  對 `authenticated` 無 UPDATE 欄位級 grant（R2 N1/N2 根治，不只是 R1 那支
  trigger 檢查），建立者的搬家 UPDATE 本身在 grant 層就會被 `42501` 擋下，不論
  單句還是多句、不論是否夾帶其他欄位，這個攻擊面在前提上已經不成立，不需要再靠
  鎖或併發時序去驗（R2 review N3 一度指出 R1 的 trigger 順序漏洞讓這個退役理由
  站不住腳，欄位級 grant 修好之後這個退役理由重新成立，且比 R1 當時更徹底）。
  `album_edit_vs_delete_s1_move_family.sql`／`s2_delete_after_move.sql`／
  `verify_move_blocked.sql` 這組回歸測試因此隨本票一起退役，改用
  `supabase/tests/88_deletion_attribution.sql` §2／§2b／§2c 的欄位級 grant 斷言
  與 reviewer 原始 X0-X3／Y0-Y2 情境作替代覆蓋（比照 LS-58 讓 comments
  版同一場景退役的處理方式，見 `supabase/tests/run.sh` 對應段落）。`FOR UPDATE`
  鎖本身仍是保守保留（不是本票要清理的既有技術債，migration 也是歷史紀錄不回頭
  改），繼續為一般序列化把關，回歸測試見 `album_edit_vs_delete_s1_update.sql`／
  `s1_delete.sql` 兩組（作者改 `title`、owner 軟刪同時發生）。

### `set_album_children(p_album_id uuid, p_child_ids uuid[]) -> void`（LS-121，新增）
- **誰能呼叫**：**建立者本人，且必須現在仍是該家庭的 owner/member**；**作者離開後
  （相簿為孤兒，LS-409）該家庭 owner 也可呼叫**——跟內容欄位（title／cover_media_id）
  的直接 `.update()` 授權門檻一致（見 §3 `albums` 段，孤兒判定與 `albums_update`
  同一來源 `private.owned_orphan_album_ids()`），不是 `set_album_deleted` 那種
  「owner 也能對別人的相簿做」的移除／還原權限：標記孩子屬於「內容」，不是「移除」；
  作者仍在家庭（含被降級成 viewer）時 owner 呼叫仍 `LS045`。
- **用途**：設定一本相簿的寶貝標記，唯一能寫 `album_children` 的路徑（直接
  `.insert()`/`.delete()` 對 `authenticated` 一律 `42501`，見 §3）。
- **語意**：**全覆蓋**（PUT，不是逐一新增／移除）——`p_child_ids` 為 `NULL` 或
  空陣列＝清空所有標記；非空＝目前的標記集合被替換成這個陣列去重、過濾 `NULL`
  元素之後的集合，刪多補少（同 `update_diary_entry` 的 `p_child_ids` 語意，見
  §4 該支與 §8）。**刻意不檢查相簿是否已軟刪除**（跟 `update_diary_entry` 不同，
  那支明確拒絕編輯已軟刪除的日記）——已軟刪除的相簿仍可改標記，理由同
  `update_comment`（見 §3「comments」段）：這是「內容編輯」這一支動作既有的既定
  行為（`albums_update` 的建立者分支現在也還是沒有這條限制），不是通用規則，
  comments／albums 沒有理由被動繼承 diaries 自己的產品決定。
- **`deleted_at`／還原期間的行為（LS-121 R2）**：軟刪期間改標記，`album_children`
  照樣落地，但 `feed_item_children`（`get_family_timeline` 篩 child 用的查詢引擎，
  見 §8）在軟刪期間維持 0 列（該相簿本來就不在 `feed_items` 裡，見 §3
  `albums`/`diaries` 段）；還原後 `feed_item_children` 會依 `album_children` 當下
  （軟刪期間可能已經改過）的集合重新展開，不是還原成軟刪前的舊集合。
- **錯誤碼**：未登入 `42501`；相簿不存在 `LS023`（跟 `set_album_deleted` 共用同一
  個碼，語意一致：「相簿不存在」）；不是建立者本人、或雖是建立者但已不是該家庭
  owner/member，且不是「孤兒相簿的該家庭 owner」（LS-409）`LS045`（LS-121 新碼）；`p_child_ids` 任一元素跨家庭 `23503`；
  任一元素指向一個已軟刪的孩子 `LS044`（`album_children` 的 `BEFORE INSERT`
  trigger，見 §8）。
- **併發**：對目標相簿列用 `FOR UPDATE` 鎖住，`album_children` 的「刪多補少」在
  同一個交易、同一把鎖之後執行——理由與併發保證同 `update_diary_entry`（見上）。

### `set_media_children(p_media_id uuid, p_child_ids uuid[]) -> void`（LS-317，新增）
- **誰能呼叫**：**上傳者本人，且當下仍有上傳權**（`family_id in
  uploadable_family_ids()`，`can_upload` 被關掉即失去資格），**或**該家庭
  owner（處理任何一張）——跟 `media_update` policy 的既有判準完全一致（見 §2
  `media` 列／§3），不是 `set_album_children` 那種「建立者分支」：`media` 沒有
  hybrid 模式，標記孩子跟軟刪一張照片是同一組處置權，不是內容編輯權。
- **用途**：設定一張照片／影片的寶貝標記，唯一能寫 `media_children` 的路徑
  （直接 `.insert()`/`.delete()` 對 `authenticated` 一律 `42501`，見 §2）。
- **語意**：**全覆蓋**（PUT，不是逐一新增／移除）——`p_child_ids` 為 `NULL` 或
  空陣列＝清空所有標記；非空＝目前的標記集合被替換成這個陣列去重、過濾 `NULL`
  元素之後的集合，刪多補少（同 `update_diary_entry`／`set_album_children` 的
  `p_child_ids` 語意，見 §8）。**刻意不檢查照片是否已軟刪除**（同 `set_album_
  children` 的既定行為，見上）——已軟刪除的照片仍可改標記，這是「內容標記」這一
  支動作既有的既定行為，不是通用規則。
- **`deleted_at`／還原期間的行為**（同 `set_album_children` 的 LS-121 R2 行為，
  見上）：軟刪期間改標記，`media_children` 照樣落地，但 `feed_item_children`
  （`get_family_timeline` 篩 child 用的查詢引擎，見 §8）在軟刪期間維持 0 列
  （該照片本來就不在 `feed_items` 裡）；還原後 `feed_item_children` 會依
  `media_children` 當下（軟刪期間可能已經改過）的集合重新展開，不是還原成軟刪前
  的舊集合。
- **錯誤碼**：未登入、照片不存在、或呼叫者既非上傳者（或當下已無上傳權）也非
  該家庭 owner，**皆為裸 `42501`**（票面明訂不另開合併碼，找不到的照片與授權
  不足摺進同一個碼，不洩漏「這個 id 到底存不存在」）；`p_child_ids` 任一元素
  跨家庭 `23503`；任一元素指向一個已軟刪的孩子 `LS044`（`media_children` 的
  `BEFORE INSERT` trigger，見 §8）。
- **併發**：對目標 `media` 列用 `FOR UPDATE` 鎖住，`media_children` 的「刪多
  補少」在同一個交易、同一把鎖之後執行——理由與併發保證同
  `update_diary_entry`／`set_album_children`（見上）。

### `set_media_children_batch(p_items jsonb) -> void`（LS-317，新增）
- **誰能呼叫**：同 `set_media_children`——這支只是迴圈呼叫它，逐筆套用同一套
  授權判斷，不是另一組規則。
- **用途**：批次設定多張照片的寶貝標記，供相機膠卷批次匯入一次多張使用（見
  LS-249／LS-304）。`p_items` 形狀：`[{"media_id": "<uuid>", "child_ids":
  ["<uuid>", ...]}]`，票面效能要求「200 筆 <1s」（實測 200 筆 35ms）；**上限
  500 筆，超過拋 `22023`**（merge-review R1 i1：呼叫端若一次送幾千筆，會是一個
  長交易持有同等數量的 media 列鎖，500 是票面驗收批次量 200 的 2.5 倍，留足匯入
  分批的彈性同時避免無上限）。
- **鎖序**：批次內部依 `media_id` 遞增排序後才逐筆取鎖，不論呼叫端給定的陣列
  順序為何——兩個順序相反的重疊批次因此只會排隊等待，不會構成循環等待
  （merge-review R1 m1：R1 版本依呼叫端陣列順序取鎖，已實測兩個順序相反的重疊
  批次會 `40P01`）。同一 `media_id` 在單一批次內重複出現時仍是「陣列原始序號
  較後者勝」。排序鍵自 LS-320 起轉型為 `::uuid`（原為呼叫端送來的裸字串）——
  純內部實作細節，讓「所有呼叫端對同一組 media 得到同一個全序」這個保證與
  資料庫 collation 無關（merge-review R2 `a63b98e8` i6：裸字串排序在
  `en_US.UTF-8` 下與 uuid 排序恰好一致、`C`／`POSIX` collation 下會分歧）；
  呼叫端行為、簽章、錯誤碼、原子性皆未變。
- **原子性**：**單一交易，全成功或全失敗**——任何一筆的授權不足、目標不存在、
  跨家庭 `23503`、或指向已軟刪孩子的 `LS044`，都會讓整個 RPC 呼叫拋出例外，
  外層交易整批 rollback，包含陣列中排在它**之前**已經成功套用的項目也一併
  撤銷（不是「壞的那一筆跳過，其餘照常」）。呼叫端不需要自己判斷哪幾筆成功、
  哪幾筆失敗再局部重試——失敗就是整批都沒發生，重新組一次完全正確的陣列
  再呼叫即可。
- **錯誤碼**：與 `set_media_children` 相同（見上），差別只在觸發的是陣列中
  的某一筆；筆數超過 500 上限另拋 `22023`（見上）。

### `set_comment_deleted(p_comment_id uuid, p_deleted boolean) -> void`
- **誰能呼叫**：作者本人（**只要求仍是該家庭任一角色的成員**，包含被降級成 viewer
  的情況——跟 `update_comment` 的作者分支判準一致，見下）**或**該家庭的 owner
  （家庭內任何一則留言）。
- **用途**：軟刪（`p_deleted = true`）／還原（`p_deleted = false`）。**owner 對別人
  留言唯一能做的操作**——這支只碰 `deleted_at` 一欄，owner 分支不可能被拿來竄改
  `body`。作者對自己的留言也可以用這支 RPC 軟刪／還原，或改用 `update_comment` 間接
  觸發（見下）。
- **與 LS-58 之前的差異**：`comments` 收斂成 RPC-only 之前，owner 對別人留言直接下
  `.update({deleted_at: ...})` 會靜默影響 0 列；收斂之後**任何人**直接 `.update()`
  comments 都會拿到明確的 `42501`（見 §2「寫入路徑小結」），不再有「靜默 0 列」這種
  模稜兩可的結果——這支 RPC 現在不只是「owner 想確認成功／失敗的正確呼叫方式」，
  是唯一能碰 `deleted_at` 的路徑。
- **`deleted_by` 記錄與還原鎖（LS-57，PR #98 review B1/B2/B3 修過）**：軟刪時
  `deleted_by` 由 `private.enforce_deletion_attribution()` trigger 自動寫成呼叫者
  本人，呼叫端無法指定；作者只能觸碰 `deleted_by` 是自己的那一則——owner 軟刪的
  留言，作者呼叫 `set_comment_deleted`（不論 `p_deleted` 是 `true` 還是 `false`）
  都會拿到 `LS027`；**owner 可以還原任何一則，也可以對已被作者自刪的留言再次
  移除——後者會把 `deleted_by` 升級成 owner 自己，owner 的動作永遠壓過作者的
  自刪**。`deleted_by` 為 `NULL`（本欄位新增之前就已軟刪除的既有資料，或移除者
  帳號後來被刪除）一律視為「移除者不明」，只有 owner 能還原。
- **錯誤碼**：未登入 `42501`；留言不存在 `LS024`；不是作者也不是該家 owner，或
  雖是作者但已離開家庭 `42501`；作者想還原或重新軟刪 owner 移除的留言（含
  `deleted_by` 為 `NULL` 的情況）`LS027`（LS-57）。
- **併發**：對目標列用 `FOR UPDATE` 鎖住。這把鎖原本是為了擋住「作者把留言直接
  `.update()` 搬到另一個家庭、同時 owner 對原家庭那一列軟刪」的跨家庭越權
  race——`comments` 收斂成 RPC-only 之後，`update_comment` 的參數只有 `body`，
  已經沒有任何路徑能搬動 `family_id`，這個特定 race 場景在前提上已經不成立
  （不是靠鎖擋住）。鎖本身仍然保留（migration 是歷史紀錄不回頭改），繼續為
  `update_comment` 與 `set_comment_deleted` 之間的一般序列化把關，回歸測試見
  `supabase/tests/concurrency/comment_edit_vs_delete_setup.sql` 一組（編輯／軟刪
  兩個方向）。

### `create_comment(p_family_id uuid, p_target_type text, p_target_id uuid, p_body text) -> uuid`
- **誰能呼叫**：**任何角色**（含 viewer），比照收斂前 `comments_insert` policy 的
  授權範圍——PLAN §3「Viewer 只能看與留言」是產品定案，不是 LS-58 的裁量。
- **回傳**：新留言的 `id`。
- **副作用**：`author_id` 恆為呼叫者本人，不接受由參數指定（防冒名，同
  `create_diary_entry`／`media.uploaded_by` 的既有慣例）。
- **參數**：`p_target_type` 傳字串（cast 失敗 `22P02`，值域見 §3「target_type ∈
  album|media|diary|comment」）；`p_target_id` 若查得到（不是孤兒 id）就必須屬於
  `p_family_id`，否則 `LS026`（見 §3、LS-58 R1）；查不到維持既有裁量放行。
  `p_body` 為空或超過 2000 字 `23514`（`CHECK` 約束，非本 RPC 自訂）。
- **錯誤碼**：未登入 `42501`；不是該家任一角色的成員 `42501`；`target_id` 存在但屬於
  別的家庭 `LS026`。
- **併發**：無特殊語意，單一 `INSERT`。

### `update_comment(p_comment_id uuid, p_body text) -> void`
- **誰能呼叫**：**只有原作者本人，且必須現在仍是該家庭任一角色的成員**——這裡刻意
  不要求 owner/member（跟 `update_diary_entry` 要求仍是 owner/member 不同），因為
  收斂前的 `comments_update` policy 作者分支從一開始就沒有排除 viewer，LS-58 收斂
  時原樣延續，不是新放寬也不是向 diaries 看齊。
- **語意**：只有 `body` 一個欄位可改，沒有 PUT／PATCH 的分歧問題。**刻意不檢查
  `deleted_at`**——已被軟刪除的留言仍可編輯（跟 `update_diary_entry` 不同，那支明確
  拒絕編輯已軟刪除的日記）：收斂前的 `comments_update` policy 從來沒有這條限制，
  `albums_update` 的作者分支現在也還是沒有，這不是通用規則，是 `diaries` 自己的
  產品決定，comments 沒有理由被動繼承。
- **錯誤碼**：未登入 `42501`；留言不存在 `LS024`；不是作者本人、或雖是作者但已不是
  該家庭任一角色的成員 `LS025`（兩種情況共用同一個碼，排在「留言不存在」的檢查之後
  ——同 `update_diary_entry`／`approve_join` 的既有慣例，未通過授權的人不會從錯誤碼
  差異推敲出更多資訊）。
- **併發**：對目標列用 `FOR UPDATE` 鎖住，與 `set_comment_deleted` 互相排隊（見上）。

### `toggle_reaction(p_family_id uuid, p_target_type text, p_target_id uuid) -> boolean`
- **誰能呼叫**：**任何角色**（含 viewer），比照收斂前 `reactions_insert` policy 的
  授權範圍。
- **回傳**：`true`＝這次呼叫加入了反應；`false`＝這次呼叫收回了反應。同一人對同一
  `(target_type, target_id)` 只能有一顆愛心，這支 RPC 就是「切換」那顆愛心的唯一
  入口——呼叫端**不需要**自己先查有沒有按過，直接呼叫即可，回傳值就是切換後的狀態。
- **為什麼不能用直接 INSERT／DELETE**：`reactions_target_user_key`
  （`UNIQUE(target_type, target_id, user_id)`）在沒有序列化的情況下，兩個幾乎同時
  發出的呼叫都會查到「還沒按過」而各自嘗試 INSERT，第二個會撞 `23505`——這支 RPC
  用 `pg_advisory_xact_lock`（鎖鍵為 `(target_type, target_id, user_id)` 的雜湊）
  序列化查詢與加/刪，讓兩次幾乎同時的呼叫都能正常完成，不會有任何一次噴錯。
- **錯誤碼**：未登入 `42501`；不是該家任一角色的成員 `42501`；`target_id` 存在但
  屬於別的家庭 `LS026`（同 `create_comment`，LS-58 R1，見 §3）。
- **併發**：見上——這是這支 RPC 存在的核心理由，回歸測試見
  `supabase/tests/concurrency/reaction_toggle_race_*.sql`（同一人對同一目標的雙
  `toggle_reaction` 併發呼叫）。
- **`LS026` 在加入與收回兩條路徑之前都會擋**：檢查排在 `pg_advisory_xact_lock`
  與 `DELETE`／`INSERT` 之前，對**真的存在**的 target，用跟先前不同的
  `p_family_id` 想收回別家的反應會直接拿到 `LS026`，`DELETE` 完全不會執行。殘餘
  情況只剩 `target_id` 完全查不到（孤兒）時——細節見 §3「reactions」段。

### `list_comments(p_family_id uuid, p_target_type text, p_target_id uuid, p_cursor_created_at timestamptz default null, p_cursor_id uuid default null, p_limit integer default 20) -> table(id uuid, author_id uuid, author_display_name text, author_avatar_url text, body text, created_at timestamptz, total_count bigint)`
- **BREAKING（LS-243）**：回傳列加 `total_count`——這個 target 底下**全部**符合
  條件（未刪除、排除呼叫者已封鎖的作者）的留言數，跟目前這一頁用哪個游標無關，
  每一列都帶同一個值（呼叫端讀任一列即可，或用 `max(total_count)`）。回傳型別
  改變必須先 `DROP FUNCTION` 才能 `CREATE`（Postgres 限制，見 migration 檔頭），
  參數簽章不變。PostgREST 把結果序列化成 JSON 物件陣列，Swift `Decodable`
  對舊 client 沒宣告的欄位預設略過，舊 build 不會因為多一欄而解碼失敗；但欄位
  新增仍照 gate 規則標記 BREAKING。**完全沒有任何留言的 target**：回傳 0 列
  （不是一列 `total_count=0` 的列）——`RETURNS TABLE` 對「沒有任何列」的既有
  語意，呼叫端要把「0 列」本身當成 `total_count=0`，見 `supabase/tests/
  112_comment_count.sql`。
- **誰能呼叫**：該家庭任一角色的成員；非本家庭成員呼叫會拿到明確的 `42501`
  （`security definer`，函式內部手動檢查成員資格——見下方「為什麼不是 invoker」）。
- **用途**：單一 target 的留言分頁（keyset），含軟刪過濾（`deleted_at is null`）與
  作者顯示名／頭像（join `profiles`，避免呼叫端逐則留言各查一次作者資料的 N+1）。
- **`total_count` 的封鎖過濾與效能取捨**：跟主查詢用同一個 `v_blocked_ids`
  陣列（呼叫者在這個家庭封鎖過的所有人，函式最外層算一次），不是逐列呼叫
  `private.blocked_pairs()`——兩條分頁分支既有的 `NOT EXISTS (... blocked_
  pairs() ...)` 也一併換成同一個陣列成員檢查（語意不變）。`total_count` 本身是
  一句獨立的 `count(*)`聚合查詢，成本是 O(該 target 底下符合條件的留言數)，不是
  O(limit)——這是「精確總數」這個需求本身的代價，**不是** N+1（不是逐列查詢，
  是每次呼叫額外付一次聚合查詢，跟分頁本身查幾頁無關）。效能回歸見
  `supabase/tests/50_rls_plan_no_percall_subquery.sql`（5 萬則留言壓力測試，
  本機實測兩條分支各 928／938 buffers，門檻 1200）。
- **為什麼是 `security definer`，不是像 `get_family_timeline` 那樣選 invoker**：
  本機用 5 萬則留言（單一 target）實測，`security invoker`（仰賴 `comments_select`／
  `profiles_select` 既有 RLS）版本即使 `comments_target_idx` 完整存在，
  `authenticated` 身分下的查詢一律被規劃器改選 Bitmap／Seq Scan＋顯式 Sort
  （829-873 buffers），不是能讓 `LIMIT` 提早結束的 Index Scan Backward——RLS 的
  `family_id in (select private.family_ids())` 這個 hashed SubPlan 條件疊上去後，
  規劃器對它的選擇度估計不準，連帶誤判排序後索引掃描的成本高於整段掃描＋排序。改用
  definer、函式內部手動查一句 `exists (...)` 確認成員資格，繞過那個 hashed
  SubPlan，規劃器就正確選回 Index Scan Backward（buffers 降到個位數）。**副作用**
  （刻意接受）：作者若已離開這個家庭，他過去留言的顯示名稱依然看得到（不像
  `profiles_select` 的 `peer_profile_ids()` 只認「目前」同家庭的人）——這其實是更
  合理的行為，不是資訊洩漏（`display_name` 在這個 app 的信任模型裡只是暱稱）。完整
  的實測數據與取捨見 migration 對這支函式的說明。
- **分頁**：keyset，游標是 `(created_at, id)` 這一對，跟 `get_family_timeline` 同一套
  規則——第一頁兩個游標參數都不傳；**只傳其中一個會拿到 `LS022`**（跟
  `get_family_timeline` 共用同一個碼，語意完全相同：半游標不合法）。
- **`p_limit`**：下界夾到 1、上界夾到 100，預設 20，同 `get_family_timeline`。
- **錯誤碼**：未登入 `42501`；不是該家任一角色的成員 `42501`；半游標 `LS022`。
- **效能**：`language plpgsql`，依游標是否為 `NULL` 拆成兩條**靜態**查詢（同
  `get_family_timeline` 的 LS-48 F1 教訓），且刻意先在子查詢裡完成「篩選＋排序＋
  LIMIT」才 LEFT JOIN `profiles`，避免 `profiles` 的 join 被規劃器選成 Hash Join
  而把已經走對索引的 `comments` 那側整批物化。效能回歸見
  `supabase/tests/50_rls_plan_no_percall_subquery.sql` 的專屬段落。

### `get_reaction_counts(p_family_id uuid, p_target_type text, p_target_ids uuid[]) -> table(target_id uuid, reaction_count bigint, reacted_by_me boolean)`
- **誰能呼叫**：該家庭任一角色的成員；`security invoker`（依賴既有的
  `reactions_select` RLS，跟 `list_comments` 不同裁量——這支是單一靜態聚合查詢，
  沒有「排序＋LIMIT 提早結束」這個會被 RLS 選擇度誤判打斷的路徑，本機同樣灌測過
  沒有出現 `list_comments` 那種 Bitmap／Seq Scan 退化，見 migration 說明）。
- **用途**：批次彙總一頁內容（例如一頁留言、一頁相簿卡片）各自的愛心數與「我是否按過」，
  呼叫端傳一組 `target_id` 一次拿回全部計數，避免對每個 target 各查一次 `COUNT` 的
  N+1。
- **回傳規則**：**沒有任何反應的 `target_id` 不會出現在回傳列裡**（`GROUP BY` 天生
  排除 0 筆的組合）——呼叫端要把缺席的 `target_id` 當成 `reaction_count = 0`，同
  `get_my_join_request()`「0 列＝空結果」的既有慣例，不是遺漏。
- **封鎖過濾（LS-225）**：`reaction_count` 排除呼叫者已封鎖的人（`blocked_pairs`
  述詞，同 `albums_select`／`comments_select`／`get_family_timeline` 既有寫法，見上方
  §3「封鎖過濾」小節），單向——只影響封鎖者自己看到的計數，被封鎖者與其他成員的
  視角不受影響。`reacted_by_me` 不受這個述詞影響（呼叫者不可能封鎖自己）。
- **非本家庭成員不會拿到錯誤**：這支是 `security invoker`，`p_family_id` 傳一個自己
  不屬於的家庭不會 raise，只會依 `reactions_select` RLS 自然回傳空集合——跟
  `get_family_timeline` 是同一種行為（見該支說明），**跟 `create_comment`／
  `toggle_reaction`／`list_comments` 呼叫端會拿到明確 `42501`／`LS026` 不同**，呼叫端
  不要假設這支「傳錯家庭一定會報錯」。
- **`p_target_ids` 沒有長度上限**：不像 `list_comments` 的 `p_limit` 有
  `least(greatest(…,1),100)` 夾定，這支目前刻意不設硬上限（`security invoker` 加上
  `reactions_select` 既有 RLS 已經是隔離防線，過大的陣列只會拉長查詢時間，不是安全
  問題）——呼叫端仍建議依實際使用情境（例如一頁留言、一頁相簿卡片）控制批次大小，
  不要一次傳整個家庭的所有 target_id。
- **錯誤碼**：`p_target_type` cast 失敗 `22P02`；未登入時 `auth.uid()` 為 `NULL`，
  配合 RLS 自然回傳空集合（同 `get_family_timeline` 的未登入行為），不 raise。
- **併發**：無寫入，讀取穩定（`stable`），不會有寫入衝突。

### `get_family_timeline(p_family_id uuid, p_child_id uuid default null, p_cursor_occurred_at timestamptz default null, p_cursor_ref_id uuid default null, p_limit integer default 20) -> table(kind public.feed_kind, ref_id uuid, occurred_at timestamptz, taken_at timestamptz, child_ids uuid[], comment_count bigint)`
- **BREAKING（LS-121）**：回傳欄從 `child_id uuid` 改成 `child_ids uuid[]`——參數
  簽章沒變（還是同一組 5 個參數），但回傳形狀對呼叫端是真實的破壞性變更。舊呼叫端
  若解析 `child_id`（單一 uuid）會直接壞掉，必須改讀 `child_ids`（陣列）。
- **BREAKING（LS-243）**：回傳列再加 `comment_count`——這個項目未刪除、排除呼叫者
  已封鎖的作者的留言數（`media`／`diary`／`album` 三種 kind 皆適用，`media`
  類項目的留言也計入，同 `LikersListSheet`／`CommentsSheetView` 三種卡片皆能開
  留言 sheet 的既有事實）。沒有任何留言時是 `0`，不是 `NULL`。跟 LS-121 那次
  一樣，回傳型別改變必須先 `DROP FUNCTION` 才能 `CREATE`（Postgres 限制，
  `RETURNS TABLE` 的欄位型別是 OUT 參數，`CREATE OR REPLACE` 不允許改變，見
  migration 檔頭），參數簽章不變、PostgREST 序列化成 JSON 物件、Swift
  `Decodable` 對多出來的欄位預設略過不報錯，欄位新增仍照 gate 規則標記
  BREAKING。**效能取捨**：`comment_count` 用 correlated 子查詢（口語「lateral
  count」），不是維護計數欄——命中 `comments_target_idx (family_id, target_type,
  target_id, created_at) where deleted_at is null` 的前三欄，只在已被 `LIMIT`
  收斂到 ≤`p_limit`（上限 100）列的候選集合上逐列跑一次，跟 `child_ids` 的
  `array_agg` 子查詢同一個時機與心智模型，不是對整個 feed 的 N+1。封鎖過濾
  用函式最外層算一次的 `v_blocked_ids` 陣列（呼叫者在這個家庭封鎖過的所有人），
  不是逐列呼叫 `private.blocked_pairs()`——同 `list_comments.total_count` 的
  取捨，見該支說明與 migration 檔頭。效能回歸見
  `supabase/tests/112_comment_count.sql`（200 筆真實 feed＋留言的 EXPLAIN
  (ANALYZE, BUFFERS) 原文，本機實測 buffers=116，門檻 250）。
- **BREAKING（LS-262）**：回傳列再加 `taken_at`——**只有 `kind='media'` 有值**（來源
  `media.taken_at`，見 §3「media」小節），`kind='diary'`／`kind='album'` 恆為
  `NULL`（沒有這個概念，CASE 無 ELSE 分支的既有語意）。跟 `occurred_at` 的差別：
  `occurred_at` 對 `media` 項目是既有的 `coalesce(taken_at, created_at)`（排序鍵，
  本票未改），`taken_at` 是**原始值**（可能是 `NULL`，代表這張照片沒有 EXIF 拍攝
  時間或尚未回填）——呼叫端要判斷「這張照片有沒有 EXIF」必須讀這個獨立欄位，不能
  從 `occurred_at` 反推（`occurred_at` 在沒有 EXIF 時已經退回 `created_at`，看不出
  差異）。同 LS-121／LS-243 的既有先例：回傳型別改變（`RETURNS TABLE` 多一欄）
  必須先 `DROP FUNCTION` 才能 `CREATE OR REPLACE`（Postgres 限制，見 migration
  檔頭），參數簽章不變、PostgREST 序列化成 JSON 物件、Swift `Decodable` 對多出來
  的欄位預設略過不報錯，欄位新增仍照 gate 規則標記 BREAKING。**排序規則本票不動**
  ——是否改依 `taken_at` 排序是 LS-251 設計裁決點，另票處理。測試見
  `supabase/tests/115_media_taken_at.sql`。
- **BREAKING（LS-325）**：`feed_kind` 新增列舉值 `food_first`（見 `20260918205134_
  food_encyclopedia_feed_kind.sql`）——`kind` 現在是四選一，不是三選一（見下方
  「回傳的 `kind`」段落的更新）；`child_ids`／`comment_count`／`taken_at` 三個既有
  欄位皆對 `food_first` 有定義的行為（`child_ids` 恆單元素、`comment_count` 恆
  `0`、`taken_at` 恆 `NULL`，同 `diary`／`album` 的既有語意），不需要呼叫端額外
  處理型別层的變化，**但既有 Swift `FeedKind` enum（`LittleSprout/Services/
  Timeline/TimelineModels.swift`）在 LS-325 落地當下只有三個 case（`diary,
  album, media`），對 `food_first` 沒有對應 case**——這不是這支後端票的範圍（本票
  不動 Swift），但是這支 RPC 落地後的**真實部署風險**：一旦任何一筆
  `child_food_records` 被建立（`upsert_child_food_record` 成功呼叫一次），
  `get_family_timeline` 的結果就會混進 `kind: "food_first"` 的列；還沒更新
  `FeedKind` 的 app 版本對這個值執行 `container.decode(FeedKind.self, ...)`
  （合成的 `Decodable` 對未知 raw value 拋 `DecodingError`）會讓**該頁全部列**
  的解碼失敗（不是只有那一筆），時間軸整頁變成錯誤狀態——這個風險必須在 LS-310
  iOS 實作票（更新 `FeedKind` 加 `case foodFirst = "food_first"`）落地前，避免對
  正式站執行任何會產生 `food_first` feed 項目的呼叫（即 `upsert_child_food_
  record`）；正式站 `db push` 的時機由 orchestrator 與 iOS 票的排程協調決定，
  不是本票能單方保證的事。
- **誰能呼叫**：任何已登入使用者，但只查得到自己所屬家庭的資料——`p_family_id` 傳一個
  自己不屬於的家庭不會報錯，只會回傳 0 列（`security invoker`，完全依賴 `feed_items`
  既有的 `feed_items_select` RLS policy，見 §3）。
- **回傳的 `kind`**：`public.feed_kind` 這個 enum（`album`/`media`/`diary`/
  `food_first`，LS-325 起四選一），不是泛用 `text`——PostgREST 會把 enum 序列化成
  JSON 字串，Swift 端可以直接對映成一個型別（例如 `enum FeedKind: String,
  Decodable { case album, media, diary, foodFirst = "food_first" }`，見上方
  LS-325 BREAKING 段落——這個 case 尚未由本票補上，留給 LS-310 iOS 實作票）。
- **用途**：時間軸混排查詢（日記＋相簿＋照片），取代直接 `.from("feed_items")` 拼
  keyset 條件。回傳的是**指標**（`kind`／`ref_id`），不是完整內容——要看某一頁的完整
  資料（日記內文、相簿標題、照片路徑），**依 `kind` 分組後各發一支批次查詢**，不要對
  每一列各發一次請求。三支查詢彼此獨立（不同表、不同 RLS 判斷），**用
  `withThrowingTaskGroup` 平行發出，不要序列 `await`**——序列寫法雖然一樣只有 3 次
  網路請求（不是 N+1），但頁面延遲會變成三支查詢時間相加，而不是三者當中最慢的那支：
  ```swift
  // 一頁最多 3 支 kind（album/media/diary），所以每頁封頂 3 次查詢，不是每列一次；
  // 三支彼此獨立，平行發出而不是序列 await，頁面延遲取決於最慢的那支，不是總和。
  let byKind = Dictionary(grouping: page, by: \.kind)
  try await withThrowingTaskGroup(of: Void.self) { group in
    for (kind, items) in byKind {
      group.addTask {
        let ids = items.map(\.refId)
        // 例如 diary：await supabase.from("diaries").select().in("id", value: ids)
        // 各支查詢各自寫回對應的本地快取／狀態，不需要彼此的回傳值
      }
    }
    try await group.waitForAll()
  }
  ```
  這是「依 kind 分組、`in.(ref_id,…)` 每頁最多 3 次查詢、且三次平行發出」，不是逐列
  各查一次的 N+1，也不是看似批次、實則序列等待三倍延遲的假平行；皆已有 RLS 保護，
  family 成員本來就查得到，不需要額外授權。
- **`p_child_id`**：`NULL`＝不篩（回傳全部，含沒有任何孩子標記的項目與所有
  `media`），查詢路徑走 `feed_items` 本身；帶值＝只回傳標記含這個孩子的項目，
  查詢路徑改走 `feed_item_children`（見 §8 的設計取捨）。**`media` 類項目自 LS-317
  起與 `diary`／`album` 同一套語意**——被 `set_media_children` 標記過該孩子的照片
  會出現；沒標記過的（含只透過相簿／日記間接關聯的）不出現，見 §3 `feed_items` 段。
- **回傳的 `child_ids`**：該項目標記的**全部**孩子（不只是 `p_child_id` 篩選命中的
  那一個）——一篇日記同時標了 2 個孩子時，不論用哪一個孩子篩選，回傳列的
  `child_ids` 都是那 2 個孩子的完整陣列，呼叫端可以直接拿去畫全部的寶貝徽章，
  不需要另外查一次。沒有任何標記時是空陣列 `{}`，不是 `NULL`（未標記過的 `media`
  即此）。
- **分頁**：keyset，游標是 `(p_cursor_occurred_at, p_cursor_ref_id)` 這一對——傳上一頁
  最後一列的 `occurred_at`／`ref_id`。第一頁兩者都不傳（或都傳 `NULL`）。**只傳其中
  一個（另一個留 `NULL`）會拿到 `LS022`**——半游標不是合法用法，呼叫端要嘛都傳、要嘛
  都不傳；這支 RPC 不會為了容錯半游標而靜默回傳空集合（那會讓呼叫端誤判成「這頁真的
  沒資料了」）。**篩 child 的分頁一樣不會跳項或重複**——`feed_item_children` 對
  每個 `(kind, ref_id)` 依標記的孩子各自有一列，keyset 排序鍵與 `feed_items` 同一套
  `(occurred_at desc, seq desc)`，游標語意完全一致（見
  `supabase/tests/97_multi_child_tags.sql`）。
- **排序鍵與游標語意（LS-415）**：`ORDER BY occurred_at DESC, seq DESC`——`seq` 是建立順序
  （§3 `feed_items`），同一個 `occurred_at`（例如同一天的日記與飲食初嘗卡）依建立順序倒序，
  不再是隨機 uuid 順序。**游標形狀不變**：呼叫端仍傳上一頁最後一列的
  `(occurred_at, ref_id)`，`seq` 不外露；函式內以 `p_cursor_ref_id`（家族版查 `feed_items`、
  篩 child 版查 `feed_item_children`，另帶 `family_id`［`child_id`］與 `p_cursor_occurred_at`
  ±1ms 視窗縮小索引範圍——視窗是因為 iOS 以毫秒精度序列化游標時間，而 `media`／`album`
  的 `occurred_at` 是微秒精度）反查游標列的 `seq` 與列上真實 `occurred_at`，再以
  `(occurred_at, seq) < (游標列真實 occurred_at, 游標 seq)` 翻頁。**游標列已不存在**
  （兩頁之間被刪、軟刪或改期）：**退回舊的 `(occurred_at, ref_id) < (p_cursor_occurred_at,
  p_cursor_ref_id)` 比較**，不報錯、不沿用 `LS022`，app 分頁不中斷；代價是該游標所在同日
  群組的翻頁順序不保證（極少見的競態）。測試見
  `supabase/tests/125_feed_items_seq_order.sql`（同日三筆 diary／food_first／diary 依建立
  順序倒序、limit 2 跨同日邊界不重複不漏、篩 child 同案、編輯不改順序、游標列已刪退回行為）。
- **`p_limit`**：下界會被夾到 1（傳 `0` 或負數不會被誤用成「不限筆數」）、上界夾到
  100；預設 20。兩端都有測試覆蓋（`supabase/tests/85_diaries_timeline.sql`，上界測試
  用了一個 >100 筆的家庭資料集，不是只驗小數字下「反正沒差」的空案例）。
- **錯誤碼**：未登入時 `auth.uid()` 為 `NULL`，配合 RLS 自然回傳 0 列，不 raise；
  游標只傳一半 `LS022`。游標列已刪不是錯誤（見上「排序鍵與游標語意」）。
- **併發**：無寫入，讀取穩定（`stable`），不會有寫入衝突。
- **效能**：`language plpgsql`，依 `p_child_id`／游標是否為 `NULL` 拆成四條各自可以
  走索引的靜態查詢（不是同一句 SQL 裡的 `OR` 分支）——這是刻意的實作選擇，不只是
  風格：`language sql` 搭配 `set search_path` 會讓函式無法被規劃器 inline，`OR` 條件
  就下推不進 index cond。不篩 child 的兩條分支走 `feed_items` 本身既有的索引；篩
  child 的兩條分支改走 `feed_item_children_family_child_occurred_seq_idx`（見 §8；LS-415 起兩張表
  索引為 `(family_id, occurred_at desc, seq desc)`／`(family_id, child_id, occurred_at desc,
  seq desc)`，舊 `ref_id` 索引已 drop）。
  每條分支各自在子查詢裡先完成「篩選＋排序＋LIMIT」，才對這一頁（≤`p_limit`
  列）逐列查一次 `child_ids`（`diary_children`／`album_children` 依 `kind` 分流的
  correlated 子查詢，走各自 PK 的索引）——跟 `list_comments` 「先子查詢篩選排序
  LIMIT，才 LEFT JOIN 拿額外欄位」是同一種時機（見該支 RPC 說明），不會在篩選＋
  排序之前對任一張連結表做 join。細節與 EXPLAIN 證據見 migration 內
  `public.get_family_timeline` 的完整說明與
  `supabase/tests/50_rls_plan_no_percall_subquery.sql` 的專屬效能回歸段落。

### `create_child(p_family_id uuid, p_name text, p_birthday date, p_avatar_url text) -> uuid`
- **誰能呼叫**：該家庭的 owner／member（LS-47 定案第②題：新增／編輯 owner＋member
  皆可）。Viewer 不行。
- **用途**：建立孩子檔案。不接受呼叫端指定 `id`／`deleted_at`，只有這四個欄位。
- **錯誤碼**：未登入 `42501`；不是該家庭 owner/member `42501`；`p_name` 不合法
  （空字串或超過 50 字）`23514`；`p_birthday` 為 `NULL` `23502`（R1 I6：這兩個是
  表本身既有的 `CHECK`/`NOT NULL` 約束，不是本票新開的自訂碼，見 §3／§5 標準碼表）。
- **併發**：純 INSERT，無鎖需求。

### `update_child(p_child_id uuid, p_name text, p_birthday date, p_avatar_url text) -> void`
- **誰能呼叫**：仍是該家庭 owner／member 的成員（動態檢查，不是「建立者」——`children`
  沒有建立者欄位，任何仍是 owner/member 的人都能編任何一個孩子的檔案）。已被降級成
  viewer 就不能再編輯，即使他當初建立了這個孩子檔案。
- **用途**：PUT 語意整組替換 `name`／`birthday`／`avatar_url`（不是逐欄 PATCH）。
  已被軟刪除的孩子檔案不能編輯——要嘛先用 `set_child_deleted` 還原，要嘛就是被移除
  了，兩種情況都不該讓內容在那個狀態下被改動（理由同 `update_diary_entry`）。
- **錯誤碼**：未登入 `42501`；孩子檔案不存在或已被軟刪除須先還原 `LS041`；不是仍是
  該家庭 owner/member 的成員 `LS042`；`p_name`/`p_birthday` 不合法同 `create_child`
  的 `23514`/`23502`（R1 I6）。
- **併發**：對目標列用 `FOR UPDATE` 鎖住，與 `set_child_deleted` 之間序列化（回歸測試
  見 `supabase/tests/concurrency/children_edit_vs_delete_*.sql`）。

### `set_child_deleted(p_child_id uuid, p_deleted boolean) -> void`
- **誰能呼叫**：**僅該家庭 owner**——比 `create_child`／`update_child` 窄，也比
  `set_album_deleted`／`set_comment_deleted`（建立者本人或 owner）窄：`children`
  沒有建立者欄位，且刪除孩子檔案是比刪一篇日記／一本相簿重得多的破壞性動作，門檻
  對齊 §10「Owner 移除內容」，不下放給 member（LS-47 定案第②題：「刪除僅 owner」）。
- **用途**：軟刪（`p_deleted = true`）／還原（`p_deleted = false`），寫
  `deleted_at`／`deleted_by`。**還原有 30 天邊界**：`deleted_at` 已超過 30 天前時，
  `p_deleted = false` 會被拒絕（`LS043`），不執行還原；30 天後的清除／保留策略是
  排程票的範圍，這支 RPC 只負責這個邊界判斷本身。**重複軟刪是 no-op**（R1，
  merge-reviewer PR #95 review I1/I2）：對已經是軟刪狀態的孩子再次呼叫 `true`，
  `deleted_at`／`deleted_by` 完全不變——不會刷新時間戳（否則 owner 可以無限延後
  30 天邊界），也不會把歸屬洗成這次呼叫者（語意對齊 LS-57 對 diaries/albums/comments
  `deleted_by` 的推導規則）。只有「從 active 到已軟刪」這一次真正的狀態轉換才寫入
  新的 `deleted_at`/`deleted_by`；還原之後再重新軟刪，因為那時已經回到 active，
  會被視為全新一次刪除、重新計時、重新歸屬。對本來就是 active 的孩子呼叫 `false`
  仍是 no-op。**照片／日記不連動**：這支 RPC 只碰 `children` 一張表的
  `deleted_at`／`deleted_by` 兩欄，`diary_children`／`album_children` 裡掛在這個
  孩子底下的既有標記完全不受影響，見 §8；但**已軟刪的孩子不能再被指定為新內容的
  標記**——`create_diary_entry`／`update_diary_entry`／`set_album_children` 若把
  `p_child_ids` 任一元素指向一個已軟刪的孩子，一律拿 `LS044`（R1 I3；LS-121 起
  守門搬到連結表的 `BEFORE INSERT` trigger，見 §8）。
- **錯誤碼**：未登入 `42501`；孩子檔案不存在 `LS041`；不是該家庭 owner `42501`；
  還原但已超過 30 天 `LS043`。
- **併發**：對目標列用 `FOR UPDATE` 鎖住——這是讀 `family_id`／`deleted_at` 做授權與
  30 天邊界判斷的 TOCTOU 防線（LS-52 定下的規則：任何 RPC 授權判斷讀到的列都要先
  鎖住），純防禦性作法。**R1 訂正**（merge-reviewer PR #95 review M1）：這裡原本
  宣稱「回歸測試同 `update_child` 條目」，但四種 mutation 實測後發現不成立——拿掉
  這句 `for update`，`supabase/tests/concurrency/children_edit_vs_delete_*.sql` 兩個
  方向的併發測試都還是綠的（`family_id` 有 immutable trigger 擋著搬家，這裡也沒有
  建構出讓這把鎖單獨扮演關鍵角色的情境），沒有任何測試實際覆蓋這句鎖被拿掉的後果；
  `update_child` 開頭那句 `for update` 才是真正有回歸覆蓋的（見該條目），兩者不是
  同一件事。

### `list_children(p_family_id uuid) -> table(id uuid, name text, birthday date, avatar_url text, deleted_at timestamptz, created_at timestamptz)`
- **誰能呼叫**：任何已登入使用者，但只查得到自己所屬家庭的資料——`p_family_id` 傳一個
  自己不屬於的家庭不會報錯，只會回傳 0 列（`security invoker`，完全依賴 `children`
  既有的 `children_select` RLS policy，見 §3）。
- **用途**：列出一個家庭的孩子檔案，依 `birthday` 排序。**回傳全部列，不分角色、不分
  軟刪與否**（R1 I3/I4）——owner／member／viewer 呼叫都會看到 active＋已軟刪的孩子，
  `deleted_at`／`deleted_by` 對所有人都是可見的唯讀旗標；**只有「還原」這個動作**
  （`set_child_deleted(p_deleted=false)`）限 owner，讀取本身不分角色。呼叫端要區分
  「篩選清單只列 active」與「owner 的管理畫面含已軟刪」，用同一支 RPC、依
  `deleted_at` 是否為 NULL 自行分流即可，不需要兩支不同的 RPC——也不需要為了「一般
  成員不該看到已軟刪的孩子」這件事做任何額外過濾：這是刻意的設計，不是漏洞，理由
  是呼叫端本來就可能從 `get_family_timeline` 拿到一個已軟刪孩子的 `child_id`（§8
  的「軟刪不連動」），任何角色都必須能用 `list_children` 把這個 `child_id` 解析回
  名字，否則會出現「時間軸上有一則內容屬於某個孩子，但這個孩子的名字對這個角色來說
  查無此人」的斷裂體驗。
- **錯誤碼**：無自訂碼；未登入時 `auth.uid()` 為 `NULL`，配合 RLS 自然回傳 0 列。
- **併發**：無寫入，讀取穩定（`stable`），不會有寫入衝突。

### `list_growth_records(p_child_id uuid, p_limit integer default 50, p_before date default null, p_before_id uuid default null) -> setof growth_records`（LS-255；R2 加 `p_before_id`，見下）
- **誰能呼叫**：任何已登入使用者，但只查得到自己所屬家庭、未刪的成長紀錄——
  `p_child_id` 傳一個自己不屬於的家庭的孩子不會報錯，只會回傳 0 列
  （`security invoker`，完全依賴 `growth_records_select` RLS，同 `list_children`
  的既有慣例）。
- **用途**：依 `child_id` 列出成長紀錄，`measured_on desc, id desc` 排序（**R2
  訂正**：原本是 `created_at desc`，M1 修正後改用 `id` 當同一天的 tie-break，理由
  見下）。真正的 2 元組 keyset 分頁：`p_before`／`p_before_id` 要嘛同時提供、要嘛
  同時省略（半游標拿 `LS022`，同 `get_family_timeline`／`list_comments` 既有慣例，
  不是新碼）——`NULL`＝取第一頁；帶值時回傳 `(measured_on, id) < (p_before,
  p_before_id)` 的列（呼叫端從上一頁**最後一列**的 `measured_on`／`id` 組游標）。
  `p_limit` 收斂在 1–200 之間（預設 50）。
  **R1 曾經是單值游標 `measured_on < p_before`（merge-review R1 M1，major）**：
  同一 child 同日多筆時，卡在頁尾的同日紀錄會被靜默漏掉（實跑重現：4 筆中同一天
  2 筆，`p_limit=2` 分頁只走訪得到 3 筆）——票面「同日多筆取最後由讀端處理」的
  前提是讀端看得到該日全部列，單值游標無法保證這件事。修法：改用 `id`（結構上
  保證唯一）取代 `created_at` 當第二個游標欄位——沒有選 `created_at` 是因為同一
  交易內連續呼叫 `upsert_growth_record` 會拿到同一個 `now()`（transaction_
  timestamp 語意），`created_at` 在這種情況下不保證唯一，`id` 沒有這個風險。
- **錯誤碼**：`p_before`／`p_before_id` 只給一個 `LS022`；其餘無自訂碼；未登入或
  不屬於的家庭，配合 RLS 自然回傳 0 列。
- **併發**：無寫入，讀取穩定（`stable`），不會有寫入衝突。

### `upsert_growth_record(p_id uuid, p_child_id uuid, p_measured_on date, p_height_cm numeric, p_weight_kg numeric, p_head_cm numeric, p_note text) -> growth_records`（LS-255）
- **誰能呼叫**：`p_id` 為 `NULL`（新增）時，該家庭 owner／member（viewer 不行，
  PLAN §3）；`p_id` 非 `NULL`（更新內容）時，**僅原作者本人**，且仍是該家庭
  owner/member（`growth_records_update` RLS，owner 不在這條路徑——見 §3）。
- **用途**：`security invoker`（未寫 `security definer`，`growth_records_insert`／
  `growth_records_update` 兩條真 RLS 已經是完整的授權面，不需要函式內部再手動
  判斷一次——見 migration 檔頭第 0 段與本函式說明）。新增分支：`p_child_id` 對應
  的 `family_id` 用一句 `SELECT`（依賴 `children_select` RLS）解出；`p_child_id`
  不存在或指向呼叫者不屬於的家庭時，`family_id` 解析為 `NULL`，`INSERT` 撞
  `growth_records_insert` 的 `WITH CHECK`（`NULL in (...)` 求值為非 `TRUE`）得到
  `42501`——**本機實測結果**：PostgreSQL 對 INSERT 先評估 RLS 的 `WITH CHECK`
  才輪到 `NOT NULL` 約束，不會是原本可能猜測的 `23502`。新增分支若 `p_child_id`
  指向一個已軟刪的孩子，`BEFORE INSERT` trigger（`private.enforce_child_not_
  deleted()`，LS-255 R2 merge-review R1 m2 登記）拋既有碼 `LS044`（沿 LS-121 的
  系統性規則，見 §3／§5）。更新分支是整組替換（PUT 語意）五個內容欄位，
  `updated_at` 一併寫入 `now()`——**`p_child_id` 在更新分支完全被忽略**（R1
  informational i4）：`SET` 子句沒有 `child_id`，也不驗證 `p_child_id` 與該列是否
  相符，呼叫端傳錯 `p_child_id` 不會報錯。這是安全的（`child_id` 是不可變欄位、
  沒有直接寫入 grant），但呼叫端不該依賴更新分支的 `p_child_id` 參數有任何效果
  ——它只在新增分支（`p_id is null`）有意義。
- **回傳**：整列（`growth_records` 的所有欄位，含 `id`／`created_at` 等呼叫端
  可能需要的欄位）。
- **錯誤碼**：未登入 `42501`；`p_id` 非 `NULL` 但更新命中 0 列（不存在，或不是
  這筆的作者，或已不是該家庭 owner/member）`42501`；`p_child_id` 不存在或不屬於
  呼叫者任何家庭（新增分支，RLS 違反）`42501`；`p_child_id` 指向已軟刪的孩子
  （新增分支）`LS044`；三項量測全空、任一項非正值、或 `note` 超過 2000 字
  `23514`。**刻意不開自訂 `LSnnn` 碼**——本票是純後端票，不動 `LittleSprout/
  Errors/AppError.swift`，`error-codes-check.sh` 要求新碼須同一 PR 登記
  API.md／Swift 兩處；若日後 iOS 實作票需要對「找不到孩子」與「一般 RLS 拒絕」
  給不同文案，屆時可另開自訂碼並同步補 Swift enum（`LS044` 是既有碼，不受此
  限制，見上）。
- **併發**：新增分支是純 `INSERT`，無鎖需求；更新分支是單一 `UPDATE ... RETURNING`
  陳述式，授權判斷（RLS）與寫入在同一個原子操作內完成，不像 `create_diary_entry`
  那類 `SECURITY DEFINER` RPC 需要先 `SELECT ... FOR UPDATE` 讀出目前狀態再手動
  判斷——這裡沒有那個 TOCTOU 窗口，也就不需要那個防護代價。「同一 child 並發
  upsert」（`p_id` 皆為 `NULL`）：多筆同日紀錄是設計內允許的行為（見 §3），不是
  需要序列化的競態。

### `delete_growth_record(p_id uuid) -> void`（LS-255）
- **誰能呼叫**：作者本人（且仍是該家庭成員，門檻同 `set_diary_deleted`——移除自己
  貢獻過的東西不因被降級而被剝奪，但完全離開家庭之後關閉）或該家庭 owner（不要求
  仍是 contributor，同 `set_diary_deleted`／`set_album_deleted` 的既有慣例）。
- **用途**：軟刪，`deleted_at: NULL → now()`。**必須是 `SECURITY DEFINER`**：
  `deleted_at`／`deleted_by` 對 authenticated 沒有任何 UPDATE grant，且「owner
  可以移除他人紀錄」無法只靠 author-scoped 的 `growth_records_update` policy
  表達（把 owner 加進那條 policy 會連內容欄位一起開放給 owner，違反「更新只限
  作者」——見 §3）。只有單一方向，沒有 `p_deleted` 參數／還原方向——票面範圍只要
  求軟刪，還原功能留給日後的票；即使日後加還原 RPC，只要一樣是 `SECURITY
  DEFINER` 直接 `UPDATE`，LS-57 的 `private.enforce_deletion_attribution()`
  還原鎖已經就位，不需要重新設計（見 migration 檔頭第 4 段）。
- **錯誤碼**：未登入 `42501`；紀錄不存在 `42501`；不是作者本人（或雖是作者但
  已離開家庭）且不是該家庭 owner `42501`；**`LS027`（LS-255 R2，merge-review R1
  m1 登記，既有碼、非新增）**——owner 已軟刪這筆紀錄之後，作者（跨交易，`now()`
  不同）再呼叫這支 RPC，函式本身的授權檢查會放行（仍是作者、仍是家庭成員），但
  底下的 `UPDATE` 觸發共用 trigger `private.enforce_deletion_attribution()` 的
  還原鎖，拋 `LS027`「這筆成長紀錄已被家庭管理者移除，只有管理者能還原」（見
  migration 檔頭第 4 段、§5）。其餘刻意不開自訂碼（理由同 `upsert_growth_record`）。
- **併發**：對目標列用 `FOR UPDATE` 鎖住再讀 `family_id`／`author_id` 做授權判斷
  （LS-52 既定規則：RPC 授權判斷讀到的列都要先鎖住，防 TOCTOU）。

### `list_child_food_records(p_child_id uuid) -> setof child_food_records`（LS-325）
- **誰能呼叫**：任何已登入使用者，但只查得到自己所屬家庭、未刪的飲食紀錄
  （`security invoker`，完全依賴 `child_food_records_select` RLS，同
  `list_growth_records` 既有慣例）；`p_child_id` 傳一個自己不屬於的家庭的孩子不會
  報錯，只會回傳 0 列。
- **用途**：依 `child_id` 列出未刪的飲食紀錄，`first_tried_on desc, id desc`
  排序。**不分頁**——食物目錄 274 種是天花板，單一孩子的「已嘗試」列數遠低於
  需要 keyset 分頁的量級（對比 `growth_records`／`comments` 那種隨時間無上限
  增長的列表）。回傳整列（含 `food_id`／`author_id` 等），排序／依 `food_catalog`
  的 `category`／`sort_order` 分類呈現留給呼叫端。
- **錯誤碼**：無自訂碼；未登入或不屬於的家庭，配合 RLS 自然回傳 0 列。
- **併發**：無寫入，讀取穩定（`stable`），不會有寫入衝突。

### `list_family_photos_for_food(p_child_id uuid, p_limit int default 300) -> table(id, storage_path, thumb_path, taken_at, created_at)`（LS-441）
- **誰能呼叫**：任何已登入使用者，但只查得到 `p_child_id` 所屬、且自己是成員的家庭；`p_child_id`
  不存在或屬於別的家庭**不報錯，回 0 列**（同 `list_child_food_records`）。**`SECURITY DEFINER`**
  （不同於其他飲食 RPC 的 invoker）：判準函式 `private.media_hidden_as_food_record_only` 在 private
  schema，`authenticated` 依 `60_default_privileges.sql` 對 private 函式無 `EXECUTE`（invoker 版本實測
  撞 `permission denied for function media_hidden_as_food_record_only`），所以本函式以 definer
  身分呼叫它，授權條件手動寫進本體：`children.family_id in (select private.family_ids())`
  （等同 `children_select`／`media_select` 的成員條件，`auth.uid()` 取自 JWT）、`deleted_at is null`；
  已列入上方 SECURITY DEFINER 白名單。
- **用途**：飲食記錄 03d「從家庭相簿挑」。該家庭 `type = 'photo'`、未軟刪的 `media`，**排除**
  `private.media_hidden_as_food_record_only(family_id, id)` 為 true 者（LS-430 判準：掛在至少一筆
  有效飲食記錄、且不在任何日記／相簿——C3a「手機新加的照片只在該記錄內可見」）；同時在相簿／日記的
  飲食照片照列。`created_at desc, id desc`，最多 `p_limit` 張（client 傳 `FamilyPhotoQuery.limit`＝300；
  `null` 不限）。欄位同 client `photoColumns`。本記錄已綁的照片回填（03b）走 `media` 直查
  `fetchFamilyPhoto`，不受影響。
- **錯誤碼**：無自訂碼；未登入或不屬於的家庭回 0 列。
- **效能（LS-444）**：先以 uncorrelated 子查詢把 `children.family_id` 解成單值（找不到、他家庭、
  已軟刪寶貝 → NULL → 回 0 列），再以 `media.family_id = <單值>` 過濾，planner 走既有 partial index
  `media_family_created_idx (family_id, created_at desc, id desc) where deleted_at is null`，輸出已依
  `created_at desc, id desc` 排序、`limit` 掃到 `p_limit` 張通過判準的就停，**計畫無 Sort**（舊寫法
  `children join media on family_id` 會 Sort 全家庭、每張先跑判準三個 EXISTS）。本機 10,000 張種子
  （其中最新 1,000 張為飲食專屬）`p_limit = 300`：中位數 44.4ms → 6.7ms，結果逐列相同。**不需新索引**。
  `supabase/tests/127_food_family_photos_rpc.sql` 案 11 對函式本體做 `explain (format json)`，擋
  media Seq Scan／非 `media_family_created_idx`／Sort（改回舊寫法會紅）。
- **併發**：唯讀、`stable`，無寫入衝突；判準與時間軸（`feed_sync_media`）共用同一支函式。

### `upsert_child_food_record(p_child_id uuid, p_food_id text, p_first_tried_on date, p_media_id uuid, p_note text, p_reaction text) -> child_food_records`（LS-325）
- **誰能呼叫**：該家庭 owner／member（viewer 不行，PLAN §3）。同一寶貝同一食物
  已有未刪紀錄時，只有**原作者本人**能更新（且仍是該家庭 owner/member）；其他人
  呼叫會拿到明確的 `42501`（見下）。
- **用途**：自然鍵 upsert（不像 `upsert_growth_record` 用 `p_id` 分辨新增／更新
  ——`child_food_records` 的自然鍵就是 `(child_id, food_id)`，呼叫端不需要、也不
  應該自己先查一次「有沒有既存紀錄的 id」）。實作是單一句
  `INSERT ... ON CONFLICT (child_id, food_id) WHERE deleted_at IS NULL DO UPDATE
  SET ...`：沒有衝突（該寶貝第一次記錄這個食物，或先前的紀錄已被軟刪）→ 新增；
  衝突（已有一筆未刪紀錄）→ 整組替換 `first_tried_on`／`media_id`／`note`／
  `reaction`（PUT 語意）並把 `updated_at` 設成 `now()`。`security invoker`：
  完全依賴 `child_food_records_insert`／`_update` 兩條真 RLS，函式本體不做任何
  手動授權判斷——新增分支受 `_insert` policy 的 `WITH CHECK` 約束，衝突時的更新
  分支受 `_update` policy 的 `USING`／`WITH CHECK` 約束（Postgres 對
  `ON CONFLICT DO UPDATE` 的既有規則：衝突發生時套用 UPDATE policy，不是 INSERT
  policy，見 `20260822120200_rls_policies.sql:336` 對 `register_device_token` 的
  既有記載）。
- **`p_child_id` 不存在或不屬於呼叫者任何家庭**（新增分支）：`family_id` 用一句
  `SELECT`（依賴 `children_select` RLS）解出，解析為 `NULL` 時 `INSERT` 撞
  `child_food_records_insert` 的 `WITH CHECK`——**本機實測結果**（同
  `upsert_growth_record` 的既有記載）：PostgreSQL 對 INSERT 先評估 RLS 的
  `WITH CHECK` 才輪到 `NOT NULL` 約束，得到 `42501`，不是 `23502`。
- **同一寶貝同一食物已有未刪紀錄，但呼叫者不是原作者（或雖是作者但已不是該家庭
  owner/member）**：`ON CONFLICT DO UPDATE` 對既有列套用 `child_food_records_
  update` 的 `USING`，不通過時 Postgres **直接噴 `42501`**——跟一般 `UPDATE ...
  WHERE` 陳述式「USING 不通過就靜默排除該列、0 列受影響」不同（`growth_records`
  §3 記載的那種例外），INSERT 家族的陳述式（含 `ON CONFLICT DO UPDATE`）對 RLS
  違反一律 fail loud，沒有「這一列不在 USING 範圍內就跳過」這個概念。這正是票面
  「並發：...第二筆得到明確錯誤或轉為更新」裡「明確錯誤」的那一支（見下方併發
  段「轉為更新」是另一支）。
- **`p_child_id` 指向已軟刪的孩子**：`LS044`——`ON CONFLICT DO UPDATE` 的
  `BEFORE INSERT` trigger 對提議列求值，新增分支與衝突轉更新分支都會觸發，編輯
  既有紀錄時孩子若已軟刪同樣撞這個碼（見 §3）。**`p_food_id` 不存在於
  `food_catalog`**：`23503`（一般外鍵違反，不
  開自訂碼——`food_catalog` 是固定清單，正常呼叫端的候選值只會來自這張表本身）。
  三項內容欄位違反 `CHECK`（`note` 超過 2000 字、`reaction` 不在三個合法值）：
  `23514`。**刻意不開自訂 `LSnnn` 碼**（理由同 `upsert_growth_record`：本票是
  純後端票，不動 `LittleSprout/Errors/AppError.swift`）。
- **回傳**：整列（`child_food_records` 的所有欄位）。
- **併發（票面「race 測試」要求，見 PR handoff 的 mutation 證據）**：`ON CONFLICT`
  以 `child_food_records_child_food_unique`（partial unique index）為仲裁目標，
  是這支 RPC 唯一需要的序列化機制，不需要額外的 `pg_advisory_xact_lock`——兩個
  連線同時對同一寶貝同一食物呼叫（該食物先前皆未記錄過）：其中一個先取得插入，
  另一個在 Postgres 內部偵測到衝突後等待先動那個交易結束，結束後才判定是否真的
  衝突；**若兩次呼叫是同一位作者**（例如使用者不小心連點兩次），後到的那次通過
  `_update` policy（`author_id` 相符），正確轉為更新，最終狀態是後 commit 那次的
  值、恰好一列（partial unique index 保護，不會有兩列）；**若兩次呼叫是不同的
  人**，後到者若不是原作者會拿到上面「明確錯誤」段落的 `42501`。兩種結果都符合
  票面「結果必為一筆，且第二筆得到明確錯誤或轉為更新」——由 Postgres 原生的
  `ON CONFLICT` 機制與既有 RLS policy 保證，函式本體不需要手寫判斷。

### `delete_child_food_record(p_id uuid) -> void`（LS-325）
- **誰能呼叫**：作者本人（且仍是該家庭成員）或該家庭 owner（門檻邏輯逐字沿用
  `delete_growth_record`）。
- **用途**：軟刪，`deleted_at: NULL → now()`——UI 語意是「這格飲食圖鑑退回未嘗試
  （灰階）」，不是刪除歷史；軟刪後可透過 `upsert_child_food_record` 對同一寶貝
  同一食物再新增一筆全新記錄（見上）。**必須是 `SECURITY DEFINER`**：理由與
  `delete_growth_record` 相同（`deleted_at`／`deleted_by` 無 UPDATE grant，「owner
  可移除他人紀錄」無法只靠 author-scoped RLS 表達）。
- **錯誤碼**：未登入 `42501`；紀錄不存在 `42501`；不是作者本人（或雖是作者但已
  離開家庭）且不是該家庭 owner `42501`；owner 已軟刪這筆紀錄之後作者跨交易再呼叫
  ——`LS027`（既有碼，共用 trigger 統一 raise，同 `delete_growth_record`）。
- **併發**：對目標列用 `FOR UPDATE` 鎖住再讀 `family_id`／`author_id` 做授權判斷
  （同 `delete_growth_record`）。

### `report_content(p_family_id uuid, p_target_type text, p_target_id uuid, p_reason text) -> uuid`
- **LS-149**（PLAN §9-A1 UGC 三件套）。任何家庭成員都能檢舉同家庭的內容
  （`album`／`media`／`diary`／`comment`，同 `content_target_type`）。
- **參數簽章刻意跟 `create_comment`／`toggle_reaction` 同型**（`p_family_id` 由呼叫端
  傳，不是伺服器端從 target 反查）——這是為了沿用既有的 `LS026`（target 存在但屬於
  別的家庭）與 `private.target_family_id()` 既有判斷，不必為了「不接受呼叫端指定
  family」這個更嚴謹但更少見的設計新開一個錯誤碼（本票不能碰 iOS 端的
  `LSErrorCode`，新碼會讓 `scripts/gates/error-codes-check.sh` 三方對帳直接紅）。
  孤兒 `target_id`（查不到）維持既有裁量放行，同 `create_comment`。
- **去重**：同一人對同一內容若已有一筆 `status='pending'` 的報告
  （partial unique index `content_reports_reporter_target_pending_key` on
  `(target_type, target_id, reporter_id) where status = 'pending'`），直接回傳既有那筆
  的 `id`，不重複新增、不報錯。先前的報告若已經 `resolved`，同一人可以再檢舉一次
  （代表內容已被處理過一輪，之後又有新狀況）。
- **錯誤碼**：未登入 `42501`；不是該家庭成員 `42501`；target 存在但屬於別的家庭
  `LS026`。
- **併發**：`INSERT ... ON CONFLICT ... DO NOTHING` 本身是原子操作，不需要額外的鎖。

### `block_user(p_family_id uuid, p_blocked_id uuid) -> void` / `unblock_user(p_family_id uuid, p_blocked_id uuid) -> void`
- **LS-149**。封鎖／解除封鎖僅限同一家庭內——`blocked_users` 主鍵含 `family_id`，
  封鎖是「這個人在這個家庭底下的內容我不想看到」，不是跨家庭的全域拉黑。呼叫者必須
  是 `p_family_id` 的成員；`p_blocked_id` 不驗證是否為該家庭成員（既有的
  `blocked_users_not_self` `CHECK` 約束擋自我封鎖，`23514`）。
- **這兩支是既有直接 `.insert()`／`.delete()` 路徑之外的額外入口，不是收斂**——
  `blocked_users` 的 grant／policy 沒有被收回（見 §2／§3），差異只在冪等：
  `block_user` 用 `ON CONFLICT DO NOTHING`（重複封鎖同一人不會撞 `23505`）；
  `unblock_user` 對不存在的封鎖關係是單純的 0 列 `DELETE`（no-op，不報錯）。
- **錯誤碼**：未登入 `42501`；`block_user` 額外要求呼叫者是該家庭成員 `42501`；
  自我封鎖 `23514`（`blocked_users_not_self`）。
- **併發**：兩支都是單一敘述的原子操作，不需要額外的鎖。
- **封鎖生效範圍**：見 §3 `content_reports` / `blocked_users` 段——時間軸
  （`get_family_timeline`）、留言（`list_comments`／`comments_select`）、相簿
  （`albums_select`）三處查詢立即套用，不需要額外呼叫任何「重新整理」的 RPC。

### `remove_content_as_owner(p_target_type text, p_target_id uuid) -> void`
- **LS-149**（PLAN §10-B）。**純 owner 專用**——跟 `set_album_deleted`／
  `set_diary_deleted`／`set_comment_deleted` 允許「owner 或內容作者本人」不同，這支
  只認 owner（名字就叫 `_as_owner`），內容作者想移除自己的內容仍用那三支既有 RPC。
- **內部直接呼叫既有三支軟刪 RPC**（`album`→`set_album_deleted`、
  `diary`→`set_diary_deleted`、`comment`→`set_comment_deleted`），不重寫軟刪邏輯，
  `deleted_by` 由那三支既有的 `private.enforce_deletion_attribution()` trigger 照舊
  推導（呼叫者已被驗證是 owner，落在那三支既有函式的 owner 分支）。`media` 沒有對應
  的軟刪 RPC（既有的 `media` 軟刪本來就是直接 `UPDATE deleted_at` 的欄位級 grant，見
  §3 `media` 段），這裡直接對 `media` 做同一種 `UPDATE`——**已知不對稱**：`media` 沒有
  `deleted_by` 欄位可以記錄移除者（既有 schema 的既有缺口，不在本票範圍內補）。
- **移除成功後**，這則內容全部 `status='pending'` 的檢舉一併標記 `resolved`。
- **錯誤碼**：未登入 `42501`；找不到內容或不是它所屬家庭的 owner，統一回 `42501`
  （不區分「不存在」與「不是 owner」，同 `LS015`／`LS020` 既有的語意合併慣例，見上方
  §5）；`album`／`diary`／`comment` 三種 dispatch 到既有 RPC 之後，理論上不會再拿到
  那三支各自的「not found」碼（呼叫前已經驗證過 target 存在），除非發生極端的併發
  刪除競態，此時沿用那三支既有的錯誤碼語意（`LS020`／`LS023`／`LS024`）。
- **併發**：依賴內部呼叫的三支既有 RPC 各自的 `FOR UPDATE` 鎖；`media` 分支是單一
  `UPDATE` 敘述，本身原子。

### `get_family_quota(p_family_id uuid) -> table(storage_used_bytes bigint, storage_quota_bytes bigint)`
- **LS-149**（PLAN §10-A）。供 UI 顯示儲存額度用量條。**誰能呼叫**：任何已登入使用者，
  但只查得到自己所屬家庭的資料——`p_family_id` 傳一個自己不屬於的家庭不會報錯，只會
  回傳 0 列（`security invoker`，完全依賴 `families` 既有的 `families_select` RLS
  policy，同 `get_family_timeline`／`list_children` 的既有慣例）。這兩個欄位本來就能
  透過 `.from("families").select("storage_used_bytes,storage_quota_bytes")` 直接讀到
  （SELECT 沒有欄位級限制，只有 UPDATE 有，見 §2），這支 RPC 純粹是給 UI 一個更直接
  的入口，不是新開一條授權路徑。
- **錯誤碼**：無自訂碼；未登入時 `auth.uid()` 為 `NULL`，配合 RLS 自然回傳 0 列。
- **併發**：無寫入，讀取穩定（`stable`），不會有寫入衝突。

### `delete_my_account() -> void`（LS-143；media 軟刪見 LS-155；停權豁免見 LS-179；相簿不隨作者軟刪見 LS-401）
- **誰能呼叫**：**任何已登入使用者，包含被停權的使用者、以及被停權家庭裡的成員**
  （LS-179 R2，App Store Guideline 5.1.1(v)／PLAN §9-A2：app 內帳號刪除是硬規定，
  不能因為帳號或所屬家庭被停權就失效——這正是被停權的人最可能需要的出路）。
  無參數。函式內部第一步呼叫 `private.enforce_deletion_bypass()`，設一個交易級
  （`is_local=true`）GUC 讓下面所有寫入略過停權檢查；`pg_catalog.set_config`
  不在 PostgREST 曝露的 schema（`supabase/config.toml` 的
  `[api] schemas = ["public", "graphql_public"]`）裡，client 沒有任何路徑能自己
  設這個值，且它的作用範圍就是這一次呼叫的交易本身，見
  `private.deletion_bypass_active()` 的函式註解與
  `supabase/tests/105_suspension_and_registrations.sql` 場景 10／11（n1 訂正：
  場景 8 是 `suspension_notes`、場景 9 是 `content_reports`，跟 `delete_my_
  account()` 無關）。
- **用途**：app 內刪除帳號的**資料面**入口（PLAN §9-A2／App Store Guideline
  5.1.1(v)）。逐一檢查呼叫者所屬的每個家庭，依角色分三種結果：
  1. **是某家庭的唯一 owner、且該家庭還有其他成員** → 整個呼叫被拒絕，`LS050`，
     **不執行任何寫入**（不會只處理一部分家庭）。錯誤的 `DETAIL` 欄位帶一個 JSON
     陣列，列出**全部**需要先轉移 owner 身份的家庭：
     `[{"family_id": "...", "family_name": "..."}, ...]`（依 `family_name` 排序）。
     轉移請呼叫 `transfer_ownership`（見 §4，LS-206）；直接 `UPDATE role` 只
     保留給單向升格（例如再加開一位共同 owner，不涉及自己降級），不要拿它做
     轉移用的兩次 `UPDATE`——那條路徑非原子，見 §3 `family_members`／§4
     `transfer_ownership` 的併發說明。使用者轉移完所有列出的家庭之後，重新
     呼叫本 RPC 即可繼續。
  2. **是某家庭的唯一成員**（因此也必然是唯一 owner——不可能同時符合情況 1 的
     條件）→ **整個家庭連同底下資料一併刪除**（`DELETE FROM families`
     cascade：`albums`／`diaries`／`media`／`album_media`／`diary_media`／
     `comments`／`reactions`／`invites`／`join_requests`／`content_reports`／
     `blocked_users`／`feed_items`／`family_members` 全部隨之消失）。**Storage
     清理契約**：本 RPC 只清 DB 端的 `media` 列，`media` bucket 裡對應的實體檔案
     不會被同步刪除——依 §5「離線對帳」既有定義，這些檔案在 `media` 列消失之後
     即成為孤兒物件；批次清除是另一張票（不在本 RPC 範圍），可用
     `storage.objects` 的 `name` 前綴（家庭已刪除，前綴即該 `family_id`）批次
     鎖定要清的物件，不需要重跑一般孤兒物件的全表比對。
  3. **其餘家庭**（可能是有共同 owner 的 owner／member／viewer）→ 自己的
     `diaries`／`comments` 依既有 soft delete 策略處理
     （`deleted_at = now()`、`deleted_by = 自己`，語意等同作者自己呼叫
     `set_diary_deleted`／`set_comment_deleted` 自刪），然後
     離開家庭（`DELETE family_members`）——**家庭本身與其他成員的內容完全不受
     影響**。**`albums` 不軟刪（LS-401，使用者 2026-09-29 裁決，取代 LS-143
     原契約「相簿依既有 soft delete 策略處理」）**：相簿是多人容器（其他成員
     可把自己的照片放進去），不是作者個人內容，作者離開不帶走容器——呼叫者
     建立的相簿 `deleted_at`／`deleted_by` 維持 `NULL`，`album_media` 連結列不動，
     家庭其他成員的相簿分頁與掛在裡面的其他人的照片照常顯示；只有呼叫者自己
     上傳的照片（下方 `media`）被軟刪而消失。**孤兒相簿的編輯**：`created_by`
     之後不再是任何家庭成員（離開家庭後仍指向他；`auth.users` 刪除後
     因 FK `on delete set null` 變 `NULL`，client 解碼需容忍 `NULL`），建立者分支
     不再成立；**自 LS-408 起該家庭 owner 可接手編輯標題／封面**（`albums_update`
     孤兒分支，作者仍在家庭時不適用，見 §3「albums」），寶貝標記
     （`set_album_children`）自 LS-409 起同樣由 owner 接手；owner 另可
     `set_album_deleted` 軟刪／還原，任一 owner／member 仍可增刪 `album_media`。
     本 RPC 本身未改動。情況 2 不受影響（唯一成員的家庭整個 cascade，相簿隨
     家庭硬刪）。**`media`（LS-155，R2 訂正範圍）**：呼叫者上傳的每一張仍存在的
     照片／影片一併 `deleted_at = now()`——**不限定「呼叫者目前是不是這個家庭的
     成員」**，含相簿內與日記附帶的，也含呼叫者已經退出／被移除、但那個家庭裡
     還留著他上傳的 media 這種情況（`family_members_delete` policy 允許自行
     退出／被 owner 移除，退出時 media 不會被清掉，是既有的正常狀態，見 §3
     `family_members`）——使用者裁決是「該使用者上傳的照片全部刪」，不是「仍在
     的家庭才刪」。做法是逐家庭處理（直接從 `media` 表反查涉及的家庭集合，
     `family_id` 遞增序，見下方「併發」段落與 migration 檔頭「R2」的完整推演）；
     `diary_media`／`album_media` 連結列不動，靠 `media.deleted_at` 軟刪隱藏——
     **R2 起這在伺服器端真的生效**：`media_select` RLS policy 加了
     `deleted_at is null`（上傳者自己例外，`20260904080921_media_select_hide_deleted.sql`），
     被軟刪的 media 對**其他**家庭成員立即消失，不只是「連結列還在但沒人會
     看」（R1 版本這句話原本不成立，`media_select` 當時完全沒有過濾
     `deleted_at`，merge-review R1 M2 實測日記附帶／相簿封面仍會顯示，見下方
     §「Storage」／§6，該處也記錄了上傳者例外為什麼是必要的，不是可省的細節）。
     情況 2 的家庭這時已經因為 cascade 被硬刪，這裡對那些
     列自然找不到，不會重複處理。**額度立即釋放**：既有的
     `private.media_storage_sync()` trigger（§3 `media`／§10-A，`LS002` 額度
     硬防線的同一支 trigger）偵測到 `deleted_at` 從 `NULL` 變成非 `NULL` 就會
     自動扣減對應家庭的 `storage_used_bytes`，不需要為此另外寫任何程式碼。滿
     30 天後由§6「自動清除（LS-153）」既有的排程硬刪並入列 Storage 清除，沿用
     既有路徑，不在 `delete_my_account()` 這一層重做。
     `reactions`／`device_tokens` 仍然**刻意不在這支 RPC 觸碰的範圍**
     （`reactions` 沒有 soft delete 概念；`device_tokens` 的 FK 是
     `on delete cascade`，等真正刪除 `auth.users` 時自動清掉），見 migration
     檔頭「規格分歧與取捨」。
  無論走哪條路（情況 2／3），最後都會標記 `profiles.deletion_requested_at = now()`
  （情況 1 被拒絕時不標記）。
- **`auth.users` 的實際刪除不在本 RPC 範圍**：這支 RPC 是 `SECURITY DEFINER`，
  以呼叫者（`auth.uid()`）的身份判斷授權與範圍，但**不會**、也不能代表呼叫者去刪
  `auth.users`（那需要 `service_role`）。`profiles.deletion_requested_at` 是交給
  Edge Function `delete-account`（LS-151，`service_role` 執行，見§「Edge
  Functions」）的唯一契約欄位——那支流程驗證呼叫者 JWT、以 `service_role` 確認
  `deletion_requested_at is not null` 之後，呼叫 GoTrue admin API 刪除對應的
  `auth.users` 列（`profiles` 對 `auth.users` 是 `on delete cascade`，屆時
  `profiles` 列會跟著消失）。**這是 LS-143 當時刻意的取捨**：把「資料面處理」與
  「身份層真的刪除」拆成兩支獨立的部署單元（一支 SQL migration、一支 Edge
  Function），不在同一張票裡同時扛兩種截然不同性質的風險。
- **過渡狀態（merge-review R1 i1，實測確認）**：`delete_my_account()` 回傳成功
  之後、Edge Function 真正刪掉 `auth.users` 之前，這個帳號**仍是完全可用的登入
  身份**——`deletion_requested_at` 目前不被任何 RLS policy 或 grant 讀取，同一個
  `authenticated` 身分可以立即建立新家庭並成為新家庭的 owner、上傳照片等，「刪除
  帳號」對使用者不是一個立即生效的終態。**client 端硬性規定**：RPC 回傳後必須
  **立即**呼叫 Edge Function `delete-account` 完成 `auth.users` 的實際刪除，中間
  **不得允許使用者做任何操作**（不能停在「刪除中」畫面之外的任何互動）——這個窗口
  存在的唯一理由是兩支流程分屬不同部署單元、無法在同一個交易內完成，不是設計上
  允許使用者利用的正常狀態。**這個窗口內「又成為某個家庭的唯一 owner」的風險由
  LS-151 R2 用兩道防線處理**（merge-review R1 B1／M1，`20260903115014_delete_account_edge_support.sql`
  檔頭「R2」段落有完整訂正紀錄）——**R1 版本曾經在這裡宣稱「擋住 `family_members`
  的 INSERT，呼叫者在這個窗口內不可能再取得任何一列 `family_members`」，這句話
  被 reviewer 實測推翻**：`family_members` 的 UPDATE 路徑（既有的 owner 交接路徑）
  完全沒擋，且擋寫本身是快照讀、不取鎖，存在 READ COMMITTED 競態窗口。R2 訂正為：
  1. **第一道、真正的防線**：Edge Function 在呼叫 `service_role` 執行
     `delete from auth.users` 之前，先呼叫 `public.finalize_account_deletion(uid)`
     （同樣只授權 `service_role`）重跑一次資料面清理——不論下面第 2 點的擋寫有沒有
     漏洞，這一步都保證呼叫者在被真正刪除之前一定沒有任何一列 `family_members`
     （見下方「`finalize_account_deletion`」段落）。
  2. **第二道、縱深防禦**：`deletion_requested_at` 非 `NULL` 時，`family_members`
     的 `INSERT` 與 `UPDATE OF role, user_id` 一律拒絕（`LS051`，guard 查的是
     **被寫入的人**而不是操作者），`join_requests` 的 `INSERT` 也一併擋
     （`request_join`）——讓大多數情況下過渡期使用者連 UI 上的「建立新家庭」
     「等待審核」畫面都進不去，但**不是**「刪除一定成功」唯一依靠的機制。
  這兩道防線合起來讓 Edge Function 呼叫 `service_role` 執行
  `delete from auth.users` cascade 到 `family_members` 時不會撞見
  `private.enforce_family_has_owner()` 的 `LS001`（LS-143 merge-review R1 i1
  指出的原始風險）。
- **錯誤碼**：未登入 `42501`；唯一 owner 且家庭還有其他成員 `LS050`（見上方
  `DETAIL` 契約）；**`LS057`（LS-206，merge-review R1 m3 補充文件）**——情況 3
  一般離開路徑的 `DELETE FROM family_members` 若在極端併發窗口下（例如同一
  家庭另一位共同 owner 幾乎同時也在離開／刪帳號）意外讓呼叫者在這句 DELETE
  執行的當下已變成唯一 owner、但家庭仍有其他成員，會被 LS-206 新增的
  `private.enforce_ownership_transfer_before_leave()` 攔下（整個
  `delete_my_account()` 呼叫回滾，不會有部分寫入），回 `LS057` 而不是舊有的
  `LS001`——終態一樣安全，重試時情況 1 的守門查詢會用新快照正確判斷並改回
  `LS050`。`finalize_account_deletion()`（service_role 路徑）同樣可能撞到，
  見 §5 `LS057` 列。
- **併發（LS-155 R3 全面重寫；R1→R2→R3 三輪，每輪都是「證明少算一個入口」被
  merge-review 抓到，這次逐入口列出，不再籠統斷言）**：情況 1 的守門查詢刻意不
  額外加鎖，唯讀，不算入口。**情況 2／3 自 R3 起合併成單一 `family_id` 遞增序
  迴圈**（見下方「情況 2＋3」與 migration 檔頭「修訂歷史」的完整三輪記錄），
  每個家庭先鎖整個 `family_members`（`FOR UPDATE`，該家庭全部成員，不只是
  呼叫者自己）、再鎖 `families`（`FOR UPDATE`，理由見下）——不再有任何獨立於
  這個迴圈之外、會取得 `families`／`family_members` 鎖的邏輯。

  **逐入口列表**（本 repo 唯一會在同一支函式／trigger 內同時取得 `families` 與
  `family_members` 鎖的地方，`grep -n "for update\|for no key update\|for key
  share" supabase/migrations/*.sql` 核對過沒有遺漏；純粹只碰其中一張表、從不在
  同一交易內碰到另一張的呼叫端——例如 `families_update` policy 的 owner 改名
  ——不構成跨表交叉，不列入）：
  1. **本函式**——上述合併迴圈，每個家庭 `family_members` 先、`families` 後、
     `family_id` 全域遞增序。
  2. **`public.finalize_account_deletion()`**（`20260903115014_
     delete_account_edge_support.sql`＋`20260904080802_
     finalize_account_deletion_media.sql`）——自己的逐家庭迴圈，同樣
     `family_members FOR UPDATE` 先、`families FOR UPDATE` 後、`family_id`
     遞增序，家庭來源＝「p_user 現有家庭」∪「p_user 還有未軟刪 media 的家庭」。
  3. **`private.enforce_family_has_owner()`**（owner 不變量 trigger，
     `20260822120100_triggers.sql`，LS-6／LS-15，先於 LS-143／151／155 存在）
     ——掛在 `family_members` 的 AFTER STATEMENT（DELETE／UPDATE），觸發它的
     DML（本函式與 `finalize_account_deletion()` 的 `delete from
     family_members`、或使用者直接離開家庭／owner 轉移角色的 client 端
     UPDATE／DELETE）天生先鎖住自己正在改的 `family_members` 列，trigger 本身
     才對受影響的**每個**家庭（`distinct family_id from removed_members order
     by 1`）鎖 `families FOR NO KEY UPDATE`——這顆 trigger 正是「family_members
     先、families 後、遞增序」這套紀律最早的來源。
  4. **`public.approve_join()`**（`20260823010000_join_approval.sql`）——
     `INSERT INTO family_members` 只在新插入的那一列取鎖（新列，不與任何既有列
     的 `FOR UPDATE` 衝突），FK 參照完整性檢查對 `families` 取的是 `FOR KEY
     SHARE`（弱鎖，只與 `FOR UPDATE`／`FOR NO KEY UPDATE` 衝突，`FOR KEY
     SHARE` 之間互不衝突）——這支函式不會先鎖住任何既有 `family_members` 列、
     也不會反過來被上述「family_members 先」的順序卡住形成循環：它對
     `families` 的（弱）鎖與對 `family_members` 的（新列）鎖之間沒有跨交易的
     相依關係，只會被上述迴圈的 `families FOR UPDATE` 正常阻塞、不構成循環
     等待，見 `supabase/tests/concurrency/delete_account_vs_approve_join_*.sql`
     （LS-143 R2 m2）。

  **為什麼是 `FOR UPDATE`、不是 `FOR NO KEY UPDATE`**：合併迴圈內任何一個家庭
  都可能落入「唯一成員」分支而需要 `DELETE FROM families`——DELETE 終究需要
  `FOR UPDATE` 等級的列鎖，且這把鎖需要跟子表 INSERT（背景上傳、
  `approve_join()`）的 FK 檢查取的 `FOR KEY SHARE` 互斥，才能正確擋住「候選
  判斷用的是取鎖前的舊快照」這個競態窗——`FOR NO KEY UPDATE` 鎖不住 `FOR KEY
  SHARE`。

  **可證明不會死鎖**：兩個交易若都需要碰到同一組家庭集合 S，兩者對 S 的第一個
  動作永遠是 `family_members(min(S))`（單一互斥資源），先搶到的一方會暢通無阻
  跑完 S 的其餘部分（輸家此時手上一無所有，擋不住贏家），不會出現循環等待——
  前提是每一個入口對 S 的處理都遵守同一個遞增序、且不會在跨到下一個家庭之前就
  去摸更後面家庭的 `families`，這正是上面四個入口都遵守的紀律。

  **三輪修訂記錄**（migration 檔頭有完整版，這裡只列結論；每一輪都是被
  merge-review 實測重現 40P01 抓到的真問題，不是理論推演）：
  - R1（merge-review R1 M1）：新增的 media `UPDATE` 對「呼叫者已退出但留有
    media」的家庭是本交易唯一一次觸碰、且是「`families` 先、`family_members`
    後」——與 `finalize_account_deletion()` 鎖序相反，三連線實測 40P01。
  - R2 中間版本（自己的常駐迴歸測試抓到）：把 media 迴圈加在「離開剩餘家庭」
    DELETE **之後**仍不夠——DELETE 只碰「呼叫者仍是成員」的家庭，跟 media 迴圈
    涵蓋的「已退出但留有 media」家庭是兩個各自遞增序、但涵蓋不同子集的迴圈，
    合起來不是全域遞增序（A-X vs X-A 交叉），同一組三連線**仍然**死鎖。
  - R2 送審版本（merge-review R2 R2-M1）：情況 3 已經合併成單一迴圈，但**情況
    2（唯一成員家庭）當時仍在迴圈之外**（先鎖 `families`、迴圈結束後才批次
    `delete from families` cascade 才碰 `family_members`）——跟情況 3 合併
    迴圈、`finalize_account_deletion()` 的「`family_members` 先」相反，且情況
    2／3 又是兩個涵蓋不同子集的遞增序迴圈，合起來不是全域遞增序。reviewer 用
    N1（人工撐窗）／N2（U1 自己的背景上傳佔另一家庭的 `families` 列鎖，真實
    行為不需要人工鎖）兩種方式各重現一次 40P01。
  - **R3（本版）**：情況 2 併進同一個遞增序迴圈——不再有任何獨立於這個迴圈之外
    的入口。**LS-143 R2 m2「候選家庭鎖內用全新查詢重新評估唯一成員」的兩段式
    語意原樣保留**：候選集合仍是取鎖前的快照，只有「快照當時就已經是候選」的
    家庭，鎖到之後才會重新驗證是否仍是唯一成員、通過才 cascade；不是候選的
    家庭（或候選但重新驗證失敗）一律走情況 3 的一般離開路徑——這條界線是
    `supabase/tests/concurrency/delete_account_race_*.sql`（兩位共同 owner
    同時刪帳號、後動者須拿到 `LS001` 重試）成立的前提，若對每個家庭都無條件
    重新判斷唯一成員，這個既有測試的行為會改變（R3 開發過程中先寫過這個更
    簡單的版本，這個既有測試直接炸掉，逼出候選快照保留設計，見 migration
    檔頭）。

  常駐迴歸測試（皆重現對應輪次 reviewer 的實測時序，最終版修後不死鎖）：
  `supabase/tests/concurrency/delete_account_vs_finalize_media_*.sql`（R2-M1，
  三連線）、`delete_account_case2_vs_media_*.sql`（R2-M1 續／R3，N2 真實在飛
  上傳撐窗，三連線，沿用同一支 `race_case3` runner）。R1／中間版本／R2 送審
  版本跑同一組時序皆會 40P01，已於各輪 handoff 一次性驗證，不留在常駐測試裡。

  `finalize_account_deletion()` 本身在 R2 同一輪訂正：`20260904080802_
  finalize_account_deletion_media.sql` 讓它在既有的逐家庭迴圈裡多做一步同樣的
  media 軟刪（家庭列表擴充為「呼叫者現有家庭」∪「呼叫者還有未軟刪 media 的
  家庭」，仍是單一遞增序迴圈，不是另開迴圈），接住 `delete_my_account()` 交易
  提交窗口內在飛上傳留下的孤兒列（merge-review R1 m2，見下方「過渡狀態」段落
  與 §「Edge Functions」）。

### `transfer_ownership(p_family_id uuid, p_to_user_id uuid) -> table(from_user_id uuid, from_role family_role, to_user_id uuid, to_role family_role)`（LS-206）
- **用途**：原子轉移 owner 身份——同一交易內把 `p_to_user_id` 升為 `owner`、
  呼叫者自己降為 `member`，取代「owner 對 `family_members.role` 兩次直接
  `UPDATE`」（升對方、降自己）這種非原子做法。回傳轉移後雙方的新角色對。
- **誰能呼叫**：呼叫者須為 `p_family_id` 這個家庭**目前**的 owner，否則
  `LS058`；`p_to_user_id` 須為該家庭**目前**的成員（`owner`／`member`／
  `viewer` 皆可），否則 `LS059`；`p_to_user_id` 不能等於呼叫者自己，否則
  `LS060`。三個檢查都是「鎖住兩列之後」的新鮮讀取（見下方併發），不是呼叫前
  的過期快照。
- **既有直接 `UPDATE role` 路徑不受影響**：`family_members_update` policy
  （LS-6／LS-33）仍然保留，但只給**單向升格**用（例如再加開一位共同 owner，
  不涉及自己降級）；任何「轉移」語意（自己降級、同時升別人）一律走本 RPC。
- **併發**：內部先用兩句各自的 `perform ... for update`（固定
  `least/greatest(caller, p_to_user_id)` 排出全域一致的 user_id 遞增序，不是
  單一句帶 `order by` 的 `for update`——`ORDER BY` 只保證輸出順序，不保證取鎖
  順序）鎖住呼叫者與對象兩列，鎖定之後才讀 `role` 做上述三項檢查，避免
  「檢查通過、UPDATE 送出前，對方已被移除或呼叫者已被另一筆轉移降級」的
  TOCTOU。兩筆併發呼叫（不論參數如何交錯）依同一個 user_id 遞增序排隊，不會
  互為死鎖；後排的那筆解鎖後用全新查詢重新讀到呼叫者已非 owner，正確拿到
  `LS058`，不會讓兩個人都被錯誤地扶正成 owner（`supabase/tests/108_family_
  ownership_guard.sql` 情境 10 用序列化等價證明覆蓋；migration 檔頭記錄了
  手動跑過的真實兩連線併發驗證結果）。
- **錯誤碼**：未登入 `42501`；呼叫者不是該家庭目前的 owner `LS058`；對方不是
  該家庭目前的成員 `LS059`；對方＝呼叫者自己 `LS060`。

### `accept_eula(p_version text) -> void`（LS-197，PLAN §6 第 7 項／§10-B）
- **誰能呼叫**：任何已登入使用者，**包含被停權的使用者、以及被停權家庭裡的
  成員**——同意條款不是內容寫入，函式寫入的 `profiles` 沒有掛
  `private.enforce_not_suspended()`（見 §3 `profiles` 的 `suspended_at`
  範圍說明），不需要比照 `delete_my_account()` 另外開交易級 GUC 逃生口。
- **用途**：紀錄呼叫者同意 `p_version` 版本的 EULA。`p_version` 必須等於呼叫
  當下的 `app_settings.eula_version`（`authenticated` 對這一欄有欄位級
  `SELECT`，呼叫端應先讀這個值再顯示條款內容、決定要送哪個 `p_version`），
  相符才寫入 `profiles.eula_accepted_version`／`eula_accepted_at`（`now()`）。
  **client 讀 `eula_version` 時不得帶 `where id = true`**（或任何引用到 `id`
  的條件）——Postgres 的欄位級權限檢查涵蓋查詢裡任何位置引用到的欄位，不只是
  投影出來的欄位，`id` 沒有 `SELECT` 權限，WHERE 子句用到它一律 `42501`
  （`permission denied for table app_settings`）；本表只有一列，直接
  `select eula_version from app_settings limit 1`（supabase-swift：
  `.from("app_settings").select("eula_version").limit(1)`）即可，不需要、也
  不能篩 `id`。§11「查目前狀態」那些帶 `where id = true` 的查詢是表擁有者
  （postgres）身分執行，不受這道欄位級 grant 限制，兩者是不同的執行身分，
  不能照抄。
- **冪等**：同版本重複呼叫不報錯，`eula_accepted_at` 覆寫成最新一次呼叫的
  時間——沒有「已同意過就整支跳過」的分支，需求是留下「最近一次確認過條款」
  的時間戳。
- **錯誤碼**：未登入 `42501`；`p_version` 與目前 `eula_version` 不相符
  `LS055`（呼叫端多半是讀到的版本已經過期，該重新抓一次目前版本、重新顯示
  條款）；`auth.uid()` 沒有對應的 `profiles` 列 `LS056`（R2，理論上不該發生
  ——LS-110 保證每個帳號都有一列 `profiles`，出現代表資料不一致，不是使用者
  能自己解決的狀態）。
- **併發**：單一 `SELECT` 讀目前版本＋單一 `UPDATE` 寫自己的 `profiles` 列，
  不取任何額外鎖；`app_settings.eula_version` 在讀取後、寫入前被改動不構成
  資料不一致——這次呼叫本來就是「使用者同意了他讀到的那個版本」，不是
  「使用者同意了資料庫目前這一刻的版本」，跟其他使用者或後續請求互不影響。

---

## 5. 錯誤碼全表

自訂 `SQLSTATE` 一律是 `LS0xx`/`LS1xx` 格式（5 碼英數，符合 Postgres 自訂 errcode 慣例）。
Swift 端 `LSErrorCode`（`LittleSprout/Errors/AppError.swift`）逐碼列舉本表全部自訂碼，不用字串
前綴比對；本表與 `LSErrorCode` 的雙向集合一致由 `scripts/gates/error-codes-check.sh` 機械對帳
（push-gate＋CI rules job，LS-54），見本節末。

| 碼 | 意義 | 由哪支 RPC／哪個路徑觸發 |
|---|---|---|
| `LS001` | 家庭必須至少保留一位 owner | `family_members` 的 DELETE／UPDATE（trigger `private.enforce_family_has_owner`）——不限於 RPC，直接對 `family_members` 做會導致 0 owner 的 UPDATE/DELETE 也會觸發 |
| `LS002` | 家庭已達儲存額度上限，無法再上傳 | `media` 的 INSERT／UPDATE（trigger `private.media_storage_sync`） |
| `LS010` | 邀請碼不存在 | `request_join` |
| `LS011` | 邀請碼已過期 | `request_join` |
| `LS012` | 邀請碼的使用次數已用完 | `request_join` |
| `LS013` | 你已經是這個家庭的成員 | `request_join` |
| `LS014` | 你對這個家庭已經有一筆待審核的申請 | `request_join` |
| `LS015` | 申請不存在或已被處理 | `approve_join`／`reject_join`／`withdraw_join` |
| `LS016` | 邀請碼產生連續撞碼，請重試 | `create_invite`（機率極低，代表亂數來源異常，不是使用者可修正的錯誤，UI 顯示通用重試訊息即可；Swift 端 `AppError`／`LSErrorCode.Tier` 把它歸在 `retryableSystem` 層——跟 LS010/LS011/LS012 那種「換個輸入」的 `validationRetryable` 不同，見 LS-55 N9） |
| `LS017` | 邀請碼參數不合法（到期時間或可用次數超出範圍） | `create_invite` |
| `LS020` | 日記不存在，或（`update_diary_entry` 情境）已被軟刪除須先還原 | `update_diary_entry`／`set_diary_deleted` |
| `LS021` | 不是作者本人，或雖是作者但已不是該家庭 owner/member | `update_diary_entry` |
| `LS022` | keyset 分頁的游標參數只給了一半（兩個游標參數要嘛都給、要嘛都不給） | `get_family_timeline`／`list_comments`／`list_growth_records`（LS-255 R2，merge-review R1 M1 修正——`p_before`／`p_before_id` 同一組游標）（游標都是呼叫端自己組的，不是使用者輸入——使用者沒有東西可換，原地重試不會成功；Swift 端 `AppError`／`LSErrorCode.Tier` 把它歸在 `rejected` 層，不是 `validationRetryable`，見 LS-55 PR #77 R1 裁決） |
| `LS023` | 相簿不存在 | `set_album_deleted` |
| `LS024` | 留言不存在 | `update_comment`／`set_comment_deleted` |
| `LS025` | 不是留言作者本人，或雖是作者但已離開該家庭 | `update_comment` |
| `LS026` | 留言／按讚／檢舉的 target 存在，但屬於別的家庭 | `create_comment`／`toggle_reaction`／`report_content`（LS-149，同一種目標歸屬檢查，見 §4） |
| `LS027` | 這篇日記／這本相簿／這則留言／這筆成長紀錄／這筆飲食紀錄已被家庭管理者移除，只有管理者能還原 | `set_diary_deleted`／`set_album_deleted`／`set_comment_deleted`／`delete_growth_record`（LS-255 R2，merge-review R1 m1 登記——owner 已軟刪的紀錄，作者跨交易再呼叫 `delete_growth_record` 會撞到，由共用 trigger 統一 raise；`v_label` 補了 `growth_records` 分支，訊息主詞正確顯示「這筆成長紀錄」，不是掉到泛稱）／`delete_child_food_record`（LS-325，`v_label` 補了 `child_food_records` 分支，訊息主詞顯示「這筆飲食紀錄」，觸發時機與 `delete_growth_record` 相同）（還原方向或重新軟刪方向皆可能；albums 的建立者直接 `.update()` 路徑也會撞到；由 `private.enforce_deletion_attribution()` trigger 統一 raise，LS-57，PR #98 review 擴大到重新軟刪方向並涵蓋 `deleted_by` 為 `NULL` 的情況） |
| `LS041` | 孩子檔案不存在，或（`update_child` 情境）已被軟刪除須先還原 | `update_child`／`set_child_deleted` |
| `LS042` | 不是仍是該家庭 owner/member 的成員，無法編輯孩子檔案 | `update_child` |
| `LS043` | 孩子檔案已被移除超過 30 天，無法還原 | `set_child_deleted`（`p_deleted = false`） |
| `LS044` | 寶貝已移除，無法歸屬新內容 | `diary_children`／`album_children` 的 `BEFORE INSERT` trigger（LS-121 起搬到連結表；原本掛在 `diaries`／`albums` 本體，見 §8）——`create_diary_entry`／`update_diary_entry`／`set_album_children`（`p_child_ids` 任一元素指向已軟刪的孩子）皆可能撞到，這是這支 trigger 唯一會被觸發的路徑（`diary_children`／`album_children` 對 `authenticated` 沒有任何直接寫入 grant，見 §2／§3，不存在繞過三支 RPC 直接撞到這個碼的呼叫端路徑）；只在真的要新增一列標記時才會觸發，不影響既有標記繼續存在、既有內容繼續軟刪／還原／編輯自己（見 §8）。**`growth_records`（LS-255 R2，merge-review R1 m2 登記）**：`growth_records` 的 `BEFORE INSERT/UPDATE` 也掛了同一支共用函式 `private.enforce_child_not_deleted()`——`upsert_growth_record` 的新增分支若 `p_child_id` 指向已軟刪的孩子會撞到；更新分支從不改 `child_id`（欄位級 grant 未開放），這支 trigger 對更新分支恆為 no-op。**`child_food_records`（LS-325）**：同樣掛了 `private.enforce_child_not_deleted()`（`BEFORE INSERT/UPDATE`）——但跟 `growth_records` 不同，`upsert_child_food_record` 唯一的寫入路徑是 `INSERT ... ON CONFLICT DO UPDATE`，`BEFORE INSERT` trigger 對提議列求值、不論最後落地成新增還是撞衝突轉更新都會觸發：`p_child_id` 指向已軟刪的孩子時，新增分支與編輯既有紀錄的衝突轉更新分支**都**會撞到，不是 no-op（merge-review R1 m1 登記，訂正原先誤寫的「恆為 no-op」） |
| `LS045` | 不是相簿建立者本人，或雖是建立者但已不是該家庭 owner/member，且不是孤兒相簿的該家庭 owner（LS-409），無法設定寶貝標記 | `set_album_children`（LS-121） |
| `LS050` | 你是家庭的唯一 owner，且家庭還有其他成員，須先轉移 owner 身份才能刪除帳號——`DETAIL` 帶 JSON 陣列列出全部需要轉移的家庭（`[{"family_id","family_name"}, ...]`），見 §4 `delete_my_account` | `delete_my_account`（LS-143） |
| `LS051` | 帳號已請求刪除（`deletion_requested_at` 非 `NULL`），過渡期間不能再建立新資料——沒有輸入可換，只能等 Edge Function `delete-account` 完成刪除 | `families`／`family_members`／`media`／`diaries`／`albums`／`children`／`comments` 的 `BEFORE INSERT` trigger（`private.enforce_account_not_deletion_requested()`，LS-151），涵蓋直接 `.insert()` 與 `create_child`／`create_diary_entry`／`create_comment`／`approve_join`／建立新家庭自動寫入 owner 等 RPC 路徑，見 §2「過渡期擋寫」。**`child_food_records`（LS-325，merge-review R2-m1 登記）**：同樣掛了 `private.enforce_account_not_deletion_requested()`（`BEFORE INSERT`），但跟本列其餘表不同——`upsert_child_food_record` 的更新分支是 `INSERT ... ON CONFLICT DO UPDATE`，trigger 對提議列求值、衝突與否都會觸發，已申請刪帳的作者編輯既有紀錄一樣會撞這個碼，不是只擋新增（見 §3） |
| `LS052` | 這個帳號已被暫停使用，請聯絡我們 | `profiles.suspended_at` 非 `NULL`（Dashboard 手動停權，PLAN §10-B，LS-179）時：(a) `private.enforce_not_suspended()`——掛在 `family_members`／`invites`／`children`／`media`／`albums`／`album_media`／`diaries`／`diary_media`／`diary_children`／`album_children`／`comments`／`reactions`／`content_reports`／`blocked_users`／`join_requests`／`growth_records`（LS-255）／`child_food_records`（LS-325）十七張表的 `BEFORE INSERT/UPDATE/DELETE`，涵蓋直接 `.insert()`/`.update()`/`.delete()` 與全部 `SECURITY DEFINER` RPC（trigger 不受 `SECURITY DEFINER` 影響——**`delete_my_account()` 是唯一的例外**，R2 見 §4，永遠豁免這個檢查）；(b) `private.enforce_caller_not_suspended_for_families()`——`families` 的 `BEFORE INSERT`（自建新家庭）；(c) `list_join_requests`／`get_my_join_request`／`list_comments` 三支唯讀 `SECURITY DEFINER` RPC 各自的明確檢查（這三支沒有寫入、又繞過 RLS 讀，前兩種機制都碰不到）。**讀取（SELECT）與 Storage 簽名上傳**：透過 `private.family_ids()`／`owned_family_ids()`／`contributor_family_ids()`／`uploadable_family_ids()` 四支集合函式收斂，停權者這四個集合皆為空，對應的 `_select` policy 與 `storage.objects` 四條 policy 靜默回 0 列／`42501`，不會有 `LS052`（RLS 違反沒有自訂碼這條路）；`content_reports_select`／`join_requests_select`／`families_select` 的「自己那一支」分支（R2 訂正，見 §3）也已補上同一組排除 |
| `LS053` | 這個家庭已被暫停使用，請聯絡我們 | `families.suspended_at` 非 `NULL`（Dashboard 手動停權，PLAN §10-B，LS-179）時，觸發路徑同 `LS052` 的 (a)／(c)（家庭停權只影響該家庭本身的資料，成員對其他家庭不受影響，`delete_my_account()` 同樣豁免，見 §4）；讀取與 Storage 同樣經四支集合函式收斂成 0 列／`42501` |
| `LS054` | 目前暫停開放新註冊，請稍後再試 | `private.enforce_registrations_open()`——`families` 的 `BEFORE INSERT`（自建新家庭），`app_settings.registrations_open = false` 時觸發（PLAN §10-A(3)，LS-179）。**只擋自建新家庭**：憑邀請碼加入既有家庭（`request_join`／`approve_join`）不碰 `families` 表，不受影響 |
| `LS055` | 條款版本已更新，請重新閱讀 | `accept_eula(p_version)`——`p_version` 與呼叫當下的 `app_settings.eula_version` 不相符時觸發（LS-197，PLAN §6 第 7 項／§10-B）。呼叫端多半是讀到的版本已經過期，該重新抓一次目前版本、重新顯示條款內容 |
| `LS056` | 帳號資料異常，請聯絡我們 | `accept_eula(p_version)`（LS-197 R2，merge-review R1 m2）——寫入 `profiles.eula_accepted_version`／`eula_accepted_at` 的 `UPDATE` 命中 0 列時觸發，代表 `auth.uid()` 沒有對應的 `profiles` 列。理論上不該發生（LS-110 的 `auth.users` insert trigger 保證每個帳號都有一列 `profiles`），出現代表資料不一致，fail loud 而不是靜默 no-op |
| `LS057` | 你是這個家庭的唯一 owner，且家庭還有其他成員，須先把 owner 身份轉移給其他成員才能退出或被移除——`DETAIL` 帶 `{"family_id","family_name"}` | `family_members` 的 `BEFORE DELETE`（`private.enforce_ownership_transfer_before_leave`，LS-206）——直接對 `family_members` 的 DELETE（自行退出或被 owner 移除皆同）會觸發；**`delete_my_account()`／`finalize_account_deletion()` 內部的 `DELETE FROM family_members` 在併發窗口下也可能觸發**（例如同一家庭另一位共同 owner 幾乎同時離開，讓呼叫者恰好變成唯一 owner，見 §4 `delete_my_account` 錯誤碼段），此時整個呼叫回滾、重試會改拿 `LS050`；唯一 owner 兼唯一成員的情況不觸發這個碼（仍走既有 `LS001`，見 §3 `family_members` 與 §4 `transfer_ownership`） |
| `LS058` | 你不是這個家庭目前的 owner，無法轉移 owner 身份 | `transfer_ownership`（LS-206） |
| `LS059` | 對方不是這個家庭目前的成員，無法把 owner 身份轉移給他 | `transfer_ownership`（LS-206） |
| `LS060` | 不能把 owner 身份轉移給自己 | `transfer_ownership`（LS-206） |
| `42501` | 未登入，或權限不足（不是該家 owner／不是申請人本人／不是作者本人／作者已離開家庭／不是該家任一角色成員／直接寫入被 grant 擋下／`family_id` 不可變 trigger 擋下） | 所有 RPC 皆可能；也是**任何直接對 RPC-only 表寫入**（如 `family_members` INSERT、`invites` INSERT/UPDATE、`join_requests` 任何寫入、`diaries` INSERT/UPDATE、`comments` INSERT/UPDATE、`reactions` INSERT/DELETE、`children` INSERT/UPDATE/DELETE——`children` 的 `DELETE` 自 R1 I5 起也收斂，連 owner 都拿這個碼）會拿到的標準碼；也是 `diaries`／`albums`／`comments`（`private.enforce_deletion_attribution()`，LS-57）與 `children`（`private.enforce_children_family_immutable()`，LS-66，LS-57 R2／I1 對齊後改用裸 `42501`，不再是原本 LS-66 定案時的專屬碼）的 `family_id` 不可變 trigger 統一 raise 的碼；`albums` 直接 `.update()` 竄改 `deleted_at`／`deleted_by`／`family_id` 三欄自 LS-57 R2 起也在欄位級 grant 被收回，同樣回這個碼（見 §2/§3）——PostgREST 對 grant 被收回的操作回這個碼，訊息只會是通用的 permission denied，不會有自訂文字，trigger 主動 raise 的則帶自訂中文訊息，但 SQLSTATE 一樣是 `42501`。**例外**：owner 對別人的 `albums` 直接 `.update()` 內容欄位**不會**拿到這個碼，是靜默影響 0 列，見 §2「寫入路徑小結」的例外說明（`comments` 自 LS-58 起不再適用這條例外，直接 `.update()` 一律 `42501`） |

**沒有被上面任何一支 RPC 包住、可能直接從 PostgREST 冒出來的標準 Postgres 錯誤碼**
（直接 `.insert()`/`.update()` 到允許直寫的表時可能撞到，client 應該當成一般失敗處理，
不必逐碼分文案，除非產品需求特別要求）：

| 碼 | 常見觸發情境 |
|---|---|
| `23502`（`not_null_violation`） | 必填欄位留空，例如 `children.birthday`、`media.byte_size` |
| `23514`（`check_violation`） | 違反欄位 `CHECK`，例如 `families.name` 長度、`media.width/height > 0`、`diaries.body` 長度、`media.taken_at` 邊界（早於 1970 或晚於 now()+1 天，`media_taken_at_range_check`，LS-262）、`children.birthday`／`diaries.entry_date`／`growth_records.measured_on`／`child_food_records.first_tried_on` 年份範圍（1900-01-01～2200-01-01，`<table>_<col>_year_range`，LS-336） |
| `22P02`（`invalid_text_representation`） | enum 欄位傳了不合法的字串（例如 `role` 不是 `owner/member/viewer`） |
| `23505`（`unique_violation`） | 例如 `blocked_users` 重複封鎖同一人（`reactions` 自 LS-58 起不會了——直接 INSERT 已被 revoke，`toggle_reaction` 用 advisory lock 序列化，不會撞這個碼） |
| `23503`（`foreign_key_violation`） | 例如 `albums.child_id` 指到別家的孩子（複合外鍵擋下） |

**Swift 端覆蓋現況（LS-54 D4 改寫；原「repo 尚未有網路層 Swift 程式碼、留給 LS-17」的段落已被
LS-49 推翻）**：`LSErrorCode` 已逐碼涵蓋上表全部自訂碼——`LS001`／`LS002` 與 `LS010`–`LS017`
（LS-49）、`LS020`–`LS022`（LS-54 補齊，歸層：`LS020`／`LS021`／`LS022` → `rejected`；`LS022`
原本歸 `validationRetryable`，PR #77 R1 review 指出游標是呼叫端自己組的、使用者無輸入可換，
改歸 `rejected`，見上方 `LS022` 列註記）、`LS023`／`LS024`（LS-52 補齊，歸層皆 `rejected`）、
`LS025`（LS-58 補齊，歸層 `rejected`——跟 `LS021`／`LS023`／`LS024` 同一類：不是作者本人、或
雖是作者但已離開家庭，換輸入沒有用，UI 該做的是隱藏編輯入口而不是讓使用者重試）、`LS026`
（LS-58 R1 補齊，歸層 `rejected`——target 存在但屬於別的家庭，這是呼叫端組錯參數／資料
被竄改的訊號，不是「換個輸入再試」能解的，UI 該做的是回上一頁或重新整理而不是原地重試）、
`LS027`（LS-57 補齊，歸層 `rejected`——作者想還原 owner 移除的內容，沒有輸入可換，只有
owner 能還原）、`LS041`–`LS043`（LS-66 補齊，歸層皆 `rejected`——`LS041`／`LS042`
分別對齊 `LS020`／`LS021` 的理由；`LS043`（還原超過 30 天）換輸入或重試同一個呼叫都
不會成功，UI 該做的是不再顯示「還原」這個動作。原本的 `LS040`（孩子檔案 `family_id`
不可變 trigger 防護）已於 LS-57 R2／I1 撤碼，改用跟 `diaries`／`albums`／`comments`
一致的裸 `42501`，不再是 `LSErrorCode` 的一個 case）、`LS044`（R1 補齊，歸層
**`validationRetryable`**——跟上面幾碼不同層：`p_child_id` 是使用者從孩子清單挑出來的
輸入，跟 `inviteCodeNotFound` 那組同一類，挑到的孩子剛好已被軟刪多半是清單快取過期，
換一個沒被軟刪的孩子（或不指定）之後同一個 `create_diary_entry`／`update_diary_entry`
呼叫就會成功，符合「使用者能換輸入」的 `validationRetryable` 準則——R2（merge-reviewer
PR #95 review F1）訂正：這裡原本誤寫成跟 `LS041`–`LS043` 一起歸 `rejected`，與
`LSErrorCode.tier` 的 `case .childDeletedCannotAttachContent` 實際回傳的
`validationRetryable` 矛盾，以程式碼（`AppErrorTests.swift` 的列舉測試釘住）為準）；
`LS016` 另於 LS-55 從 `validationRetryable` 改歸新增的 `retryableSystem` 層（見上方 `LS016`
列註記）。`LS045`（LS-121 補齊，歸層 `rejected`——不是相簿建立者本人、或雖是建立者
但已不是該家庭 owner/member，同 `LS021`／`LS025`／`LS042` 同一類：換輸入沒有用，UI
該做的是隱藏「編輯寶貝標記」入口）。`LS050`（LS-143 補齊，歸層 `rejected`——你是
家庭唯一 owner 且家庭還有其他成員，沒有輸入可換，必須先做別的事（把 owner 身份
轉移給其他成員），跟 `familyMustHaveOwner`（`LS001`）同一組理由，只是觸發路徑
不同：一個是直接對 `family_members` 做會導致 0 owner 的操作，一個是呼叫
`delete_my_account()`）。`LS051`（LS-151 補齊，歸層 `rejected`——帳號已請求刪除，
過渡期間的寫入一律拒絕，沒有輸入可換、也沒有使用者能自己做的「別的事」，只能等
Edge Function 完成刪除）。`LS052`／`LS053`／`LS054`（LS-179 補齊，歸層皆
`rejected`——三者都是狀態層級的拒絕，沒有輸入可換：`LS052`／`LS053`（帳號／家庭
被停權）只能等 Dashboard 解除；`LS054`（暫停開放新註冊）只能等關閉的旗標重新
打開，跟 `LS051`（過渡期擋寫）同一組「純狀態拒絕、沒有使用者能自己做的別的事」
的理由）。`LS055`（LS-197 補齊，歸層 `rejected`——`p_version` 與目前
`eula_version` 不相符，沒有「打錯字重打」這種輸入可換，正確動作是重新抓一次
目前版本、重新顯示條款，不是原地拿同一個 `p_version` 重試，跟 `LS052`–`LS054`
同一組「純狀態拒絕」理由）。`LS056`（LS-197 R2 補齊，歸層 `rejected`——
`auth.uid()` 沒有對應的 `profiles` 列，理論上不該發生，沒有輸入可換、也不是
使用者能自己解決的狀態，只能聯絡我們排查）。`LS057`（LS-206 補齊，歸層
`rejected`——你是唯一 owner 且家庭還有其他成員，沒有輸入可換，必須先做別的事
（轉移 owner 身份），跟 `familyMustHaveOwner`（`LS001`）／
`ownerMustTransferBeforeAccountDeletion`（`LS050`）同一組理由，只是觸發路徑
不同）。`LS058`／`LS059`／`LS060`（LS-206 補齊，歸層皆 `rejected`——
`transfer_ownership` 的三個授權檢查：不是 owner、對方不是成員、對方是自己，
皆沒有「換個輸入重試同一組參數就會成功」這種語意，呼叫端該做的是重新讀取
成員清單／自己的角色，不是原地重試）。三層（`validationRetryable`／`retryableSystem`／
`rejected`）歸類由 `LittleSproutTests/AppErrorTests.swift` 的列舉測試逐碼釘住。
**尚缺碼：無**。之後每新增一個自訂碼，本表與 `LSErrorCode` 必須同 PR 更新，否則
`error-codes-check` 會紅（任一邊多都算；gate 只認本節表格列的 `` `LSnnn` `` 首欄，散文提及不計）。

---

## 6. Storage：media bucket 與路徑規約

實作於 `supabase/migrations/20260823030000_storage_policies.sql`（LS-40）。

### Bucket
- 名稱：`media`，**private**（`public = false`）——PLAN §8「全私有 bucket + 簽名 URL」，
  照片影片不會有公開網址；client 讀取一律用簽名 URL（`createSignedURL`），不要嘗試組
  公開網址。
- `file_size_limit`：50 MiB（52428800 bytes），與 `supabase/config.toml` 的
  `[storage] file_size_limit` 對齊。
- `allowed_mime_types`：`image/jpeg`、`image/png`、`image/heic`、`image/heif`、
  `video/mp4`、`video/quicktime`（`.mov`）。其他型別在 Storage 層就會被拒絕，不會走到
  `media` 表。
- **影片壓縮與長度建議（LS-279，客戶端契約）**：日記編輯器與相簿上傳佇列
  （`UploadQueueStore`，LS-284）的影片**一律**先經 `VideoTrimmer.compressedForUpload`
  （`AVAssetExportPreset1920x1080`，只保留前 60 秒）壓成 1080p 再上傳，不再像 LS-125
  那樣只有「超過 60 秒」才壓——一支 40 秒的 4K 原檔就有 100 MB 上下，必定撞上面那條
  50 MiB 上限。壓完仍超過 50 MiB 時**不上傳**，直接回話請使用者裁到 **N 秒**內；**N 是
  每支影片各自算的**（`VideoTrimmer.suggestedSeconds`：用這支影片壓完的平均位元率
  `byteSize ÷ duration` 回推「多長剛好塞得進 50 MiB」，再乘 0.9 留餘裕，下限 5 秒）。
  刻意不用固定秒數：1080p 匯出的位元率隨畫面內容差一個數量級（LS-279 實測低動態漸層
  2.4 Mbps、純雜訊 47.9 Mbps；且 iOS 的編碼器比 macOS 同內容更耗位元），寫死的值會出現
  「一支 40 秒的影片被要求裁到 40 秒內」這種自相矛盾的回話（本票模擬器實測撞到）。只有
  壓縮輸出的時長讀不到時才退回後備常數 `MediaUploadLimits.suggestedVideoSeconds`
  （20 秒）。兩處呼叫端的失敗呈現不同：日記編輯器走 `DiaryPublishErrorMessage.displayText`
  的 inline 訊息；相簿上傳佇列走 `UploadFailureReason.videoTooLarge(suggestedSeconds:)`，
  該筆在佇列 Failed 群顯示同一句文案、標記不可重試（同一支原始檔案重試不會壓出更小的
  結果），不擋佇列其餘項目。**上傳（非壓縮）失敗的重試語意兩處一致**（LS-283 I2／I3、
  LS-284 merge-review R1 B1）：`compressedVideoCache`（草稿／entry id → 已壓縮好的
  `VideoTrimmer.UploadSource`）讓「壓縮成功但上傳失敗」後的重試直接重用同一份輸出、不
  重新呼叫 `videoPreparer`（不重新 export）；終局狀態（上傳成功，或不可重試失敗如
  LS002／`videoTooLarge`）才清掉快取與本機暫存檔，避免累積孤兒檔。

### 路徑規約
```
{family_id}/{yyyy}/{mm}/{media_id}.{ext}          -- 原始檔案
{family_id}/{yyyy}/{mm}/{media_id}_thumb.jpg       -- 縮圖
```
- `{yyyy}/{mm}` 取**上傳時間**，不取 `taken_at`（PLAN §5：這個前綴的用途是搬移分片，
  用拍攝時間會讓回填舊照片時分片散開）。這條規則是**客戶端契約**，DB 的 policy
  管不到（DB 無從得知「這是不是真的上傳當下的月份」）。
- `{family_id}`／`{media_id}` **必須是小寫正規形 UUID**（`8-4-4-4-12` 格式，全小寫）。
  這不是潔癖：`public.media.storage_path` 的 `CHECK` 約束比對的是
  `family_id::text`，Postgres 的 uuid 輸出恆為小寫正規形；兩邊大小寫不一致，同一張
  照片在 `media` 表與 Storage 會長成兩種路徑，對不起來。
  **Swift 的 `UUID().uuidString` 預設是大寫，上傳路徑必須呼叫 `.lowercased()`**——
  這是本節唯一一條「違反了會直接被 policy 擋下（`42501`／INSERT 失敗）」的客戶端
  硬性要求。
- 副檔名只接受：`jpg`／`jpeg`／`png`／`heic`／`heif`／`mp4`／`mov`，或縮圖固定
  `_thumb.jpg`。
- **縮圖產生規格（LS-128，客戶端契約，DB 不驗內容只驗路徑與尺寸為正）**：長邊
  ≤ 512px、JPEG 品質 0.8；來源是影片（`type = 'video'`）時取**首幀**、依同規格轉成
  JPEG（縮圖副檔名恆為 `.jpg`，不隨原始檔案型別變化）。縮圖與原始檔案同步產生、
  同步 PUT 進 Storage，寫入路徑對應 `public.media.thumb_path`（見上方 `media` 表，
  §3）；`thumb_width`／`thumb_height` 填縮圖實際輸出的像素寬高，不是原圖的等比縮放
  理論值。
- **寶貝大頭照（LS-169）：`{family_id}/avatars/{child_id}.jpg`**——與上面「原始檔案／
  縮圖」是同一個路徑規約判斷式 `private.is_media_object_path()` 並列的第二種合法
  形狀（`supabase/migrations/20260904060700_avatar_object_path.sql`），但**不寫**
  `public.media` 表（不是任何一筆 `media` 列的 `storage_path`／`thumb_path`，不計入
  額度、不會出現在時間軸／相簿），路徑直接寫進 `public.children.avatar_url`（PUT
  語意，見 `update_child`）。`{family_id}`／`{child_id}` 一律小寫正規形 UUID（同上
  ——`children.id` 由 Postgres 產生，`uuid::text` 輸出恆為小寫；Swift 端一樣要
  `.lowercased()`）；副檔名固定 `.jpg`（客戶端裁方成正方形、縮到 512×512、JPEG
  品質 0.8 後上傳，不像原圖／縮圖那樣接受多種格式）。換照片＝對同一個路徑
  `upsert: true` 覆蓋上傳，不是每次都開新路徑；讀取同樣走短效簽名 URL（同
  `thumb_path` 的既有慣例，見下方「簽名 URL 與 egress 防線」）。**第一次上傳（INSERT）**
  沿用既有 policy 的 `uploadable_family_ids()`（owner 恆可；member 看 `can_upload`）；
  **RLS 的 UPDATE／DELETE policy 角色判準改用跟 `update_child` 相同的判準**
  （`private.contributor_family_ids()`：owner／member 皆可、不看 `can_upload`，見下方
  RLS 表——孩子頭像是家庭共有物，不是上傳者個人物件，`storage.objects.owner`
  對這個路徑形狀不再有意義；`supabase/migrations/20260904081435_avatar_family_write_policy.sql`，
  LS-169 R2 M1）。**但這條放寬不等於「can_upload=false 的成員也能換頭像」**（LS-169
  R3 n1）：client 換頭像唯一會走的路徑是 Storage API 的 `upsert: true`，storage-api
  內部等同 `INSERT ... ON CONFLICT DO UPDATE`，一定會先過 INSERT policy 的
  `WITH CHECK`——INSERT 分支本輪刻意沒有放寬（仍是 `uploadable_family_ids()`，member
  看 `can_upload`），理由是「不能上傳照片的成員也不該能上傳頭像」語意要一致。結果是：
  `can_upload=false` 的 member 用真實 app 換頭像會在 INSERT policy 被擋
  （400 `new row violates row-level security policy`，`ChildAvatarUploadService`
  的 `mapUploadError` 會把它映射成 `.rejected` 給出明確文案）；放寬的 UPDATE／DELETE
  判準對 app 的 upsert 覆蓋路徑生效（member 可換 owner 上傳的頭像）；INSERT 仍需
  `can_upload`（LS-169 R3 merge-review `038c3e12` n3 訂正：先前這裡講反了——實跑證明
  `role=member, can_upload=true` 的 B 確實能用真實 upsert 覆蓋 owner A 上傳的頭像，
  放寬前 400、放寬後 200）。
  客戶端固定路徑＋長效快取意味著換照片後簽名 URL 需要 cache-busting 才能讓列表立即
  顯示新圖，見 `ChildrenStore.avatarCacheBust` 文件註解。

### storage.objects 的 RLS（四條 policy，皆 `to authenticated`）

| 操作 | 誰可以 | 額外限制 |
|---|---|---|
| SELECT | 同家庭任何角色（含 viewer） | 只看得到路徑第一段＝自己所屬家庭的物件；不檢查路徑規約，讀取端不因格式問題被擋 |
| INSERT | 有上傳權者（owner 恆可；member 看 `can_upload`；viewer 不行） | 路徑必須符合規約且第一段＝自己**當下**所屬的家庭（防跨家庭寫入）；`owner`/`owner_id` 欄位（storage-api 自動填）必須是自己或留空 |
| UPDATE | 家庭 owner（任意物件）；或上傳者本人（僅限**當下**仍有上傳權時）；**頭像路徑（`avatars/{child_id}.jpg`）另加一個分支：仍是該家庭 owner／member 者，不看 owner／owner_id／can_upload**（LS-169 R2 M1，與 `update_child` 同一判準；**但 client 只會經由 upsert 觸發，upsert 同時要過 INSERT policy——`can_upload=false` 的 member 在真實上傳路徑仍會被擋，見上方「寶貝大頭照」小節，LS-169 R3 n1**） | 新路徑同樣要通過規約與家庭歸屬檢查（防止「改名搬家」繞過 INSERT 邊界） |
| DELETE | 同 UPDATE 的判準（含頭像路徑的家庭角色分支） | 上傳者可以刪自己上傳的孤兒物件（見 §3 `media` 的「上傳流程順序」）；已軟刪除的 `media` 對應物件**不要**跟著硬刪 Storage 檔案（PLAN §5：軟刪除要留救援路徑；30 天後的自動永久清除見下方「自動清除（LS-153）」——那是 service_role／背景排程的路徑，不經這四條 policy） |

- **`can_upload` 被收回後的行為是「當下判斷」不是「上傳當時判斷」**：owner 把某成員的
  `can_upload` 關掉之後，那個人連自己以前上傳的檔案都改／刪不了——這是刻意選的較嚴
  一邊，代價是「被撤權成員留下的孤兒物件改由家庭 owner 清理」，寫進這裡供 UI 文案
  參考（例如撤銷上傳權的確認對話框可以提一句）。
- **簽名 URL 與 egress 防線**（PLAN §7／§8：長輩會反覆滑同一批照片，這項比想像中容易
  吃流量）：時間軸列表（`get_family_timeline` 消費者依 §4 分組批次查 `media` 那一支）、
  日記詳情的照片牆、相簿列表一律用 `media.thumb_path`（有值時）簽名 URL；全尺寸原檔
  （`media.storage_path`）**只在放大檢視／影片播放時**才簽。**`thumb_path` 為 `NULL`
  時**（既有資料、縮圖產生失敗的過渡列，見上方 `media` 表）**退回 `storage_path`
  簽名 URL**——不要因為沒有縮圖就整列不顯示。這是 client 實作責任，DB 只保證
  `thumb_path` 有值時的路徑格式與尺寸合法（LS-128 的 `CHECK`），不保證、也無法保證
  誰在什麼時候簽了哪一個路徑。
- **影片時長徽章讀取策略（`duration_seconds`，LS-134）**：時間軸／相簿列表的影片卡
  「影片 M:SS」徽章一律**直接讀 `media.duration_seconds` 查表值**，不對縮圖或原圖
  做媒體解碼（縮圖是 JPEG 靜態圖，`AVURLAsset.load(.duration)` 對它本來就量不出時
  長——這正是 LS-130 徽章退化成純文字「影片」的成因）。`duration_seconds` 為 `NULL`
  時（既有 video 舊資料、上傳端量測失敗的過渡列）**退回純文字「影片」**（無時長字
  樣），不要為了補這個徽章去簽全尺寸原圖做客戶端解碼——那正是本欄位存在的目的：
  用一次 DB 查詢換掉一次全尺寸 egress。與下方 LS-130 的縮圖優先簽名策略互補：即使
  `duration_seconds` 缺失，也只會讓徽章退化成純文字，不會反過來觸發全尺寸簽名。
  **iOS 消費者現況（LS-130／LS-135）**：時間軸卡片流（`TimelineContentAssembler.
  fetchDiaryContents`／`fetchAlbumContents`／`fetchMediaContents`，經 `PrintPhotoCard.
  remoteURL` 呼叫端 `AlbumCardView`／`PhotoCardView`／`DiaryCardView` 顯示）與日記詳情瀑布流
  （`fetchDiaryPhotos`，`MasonryPhotoWallView` 顯示；比例改用 `thumb_width`／`thumb_height`，
  同一條 NULL 退回規則）已落地，全尺寸原檔改由 `TimelineStore.signFullSizeURL(storagePath:)`
  在播放影片當下現簽（`DiaryDetailView.playVideo`）——影片時長徽章不依賴這裡簽出的 URL，
  改查上方「影片時長徽章讀取策略」的 `media.duration_seconds`。**LS-135 起**：`MediaRow`／
  `MediaContent` 帶 `durationSeconds`（`.select()` 選 `*`，隨既有查詢一起回來，不需要另外的
  RPC 或欄位級 grant），`TimelineStore.displayDuration(for:)` 優先讀這個值，`nil`（LS-135
  之前上傳的舊列、或上傳端量測失敗的過渡列）才退回 `MediaContent.needsVideoDurationLookup`
  （`type == .video && !isThumbnail && durationSeconds == nil`）判斷是否要對 `signedURL`
  現讀 `AVURLAsset.load(.duration)`——`isThumbnail` 為 `true` 的縮圖列一律不查，即使
  `durationSeconds` 也是 `NULL`。**相簿列表畫面尚未實作**（LS-126 票文「不做：相簿畫面」）
  ——本節這條規則在契約層面已對它生效，待該畫面實作時比照 `fetchAlbumContents` 的
  `displayPath` 選路寫法即可，不需要另外裁決簽名策略。

### 自動清除（LS-153）

實作於 `supabase/migrations/20260903110908_purge_expired.sql`。承接上方「軟刪除要留
救援路徑」與 §3 `children` 的「30 天可還原」——這裡是那個窗口關閉之後真正發生的事：
**系統每日自動、永久清除超過 30 天的軟刪／刪除帳號請求資料**，不是人工作業（隱私
政策 LS-132 §8 的承諾字面），也不是即時清除（軟刪的當下不會立刻清，永遠先給 30 天
救援窗）。

**清除規則**：`private.purge_expired(p_now timestamptz default now())`（`private`
schema，`security definer`，只 `service_role`／`pg_cron` 可呼叫，`authenticated`
沒有 `EXECUTE`——不是一支 API，不會出現在 §9 的 RPC 對帳清單）逐一硬刪以下六張表裡
`deleted_at`／`deletion_requested_at` **早於 `p_now - 30 天`**（嚴格早於——剛好 30
天前不算超過，語意對齊 `set_child_deleted` 的 30 天還原邊界判準）的列：

| 表 | 判準欄位 | 備註 |
|---|---|---|
| `diaries`／`albums`／`comments` | `deleted_at` | 一般軟刪／owner 移除都算；硬刪後順帶清掉指向它們的孤兒 `comments`／`reactions`（多型關聯沒有 FK，父列消失不會自動帶走，見下方「孤兒 comments／reactions」） |
| `media` | `deleted_at` | 軟刪來源含使用者自己刪照片／影片，以及（LS-155 起）`delete_my_account()` 對呼叫者上傳、仍存在的每張 media 一併軟刪（不限定呼叫者是否仍是該家庭成員，見 §4「併發」）；`finalize_account_deletion()`（LS-155 R2）在同一個逐家庭迴圈重跑一次同樣的軟刪，接住交易提交窗口內在飛上傳的孤兒列；硬刪由 `private.media_storage_queue_sync()`（media 的 AFTER DELETE 統計級 trigger，R2）收 `storage_path`／`thumb_path`（非 NULL 者）進 `public.purge_storage_queue`，交給下方 Edge Function 實際刪除 Storage 物件——**不論這句硬刪是 `purge_expired()` 自己執行、還是被 `delete_my_account()` 情況 2 的 `families` cascade 觸發，都會入列**（R2 修正：R1 版本只在 `purge_expired()` 自己的 DELETE 裡入列，cascade 硬刪的 media 完全漏收，見下方「情況 2 cascade 與 Storage 佇列」）；`families.storage_used_bytes` **不會**在這裡再扣一次額度——軟刪的當下（`deleted_at` 從 `NULL` 變成非 `NULL` 的那次 UPDATE，含 LS-155 這句）就已經被 `private.media_storage_sync()` 扣過，硬刪時這批列的 `deleted_at` 皆非 `NULL`，同一支 trigger 的 DELETE 分支明確只對 `deleted_at is null` 的列計入扣除金額，重複硬刪不會重複扣 |
| `children` | `deleted_at` | 與 §3「30 天可還原」窗口共用同一個判準；硬刪會 cascade 掉 `diary_children`／`album_children`／`feed_item_children` 裡指向這個孩子的既有標記；`children` 不是 `content_target_type` 合法值，沒有孤兒 `comments`／`reactions` 要清 |
| `profiles` | `deletion_requested_at` | **R2 起是 tombstone，不是硬刪**，見下方「`profiles` tombstone：為什麼不硬刪」 |

`families` 本身**沒有**進這張清單——它沒有 `deleted_at` 欄位（從第一天的 schema 就
是如此），家庭整體刪除（`delete_my_account()`，LS-143，唯一成員情況）是呼叫當下
**立即** cascade 硬刪，不是先軟刪等 30 天；這比本節的 30 天窗口更嚴格，不需要、也
不應該被放寬成「等 30 天」。

**情況 2 cascade 與 Storage 佇列**（R2，merge-review R1 F1）：`delete_my_account()`
情況 2（呼叫者是某家庭唯一成員）在 RPC 呼叫的當下就對 `families` 下一句 `DELETE`，
FK cascade 一路連坐到 `media`——這條路徑完全不經過 `purge_expired()`。Storage 路徑
入列邏輯因此不能只寫在 `purge_expired()` 自己那句 `media` `DELETE` 的 CTE 裡（R1
的做法，會讓單人家庭刪帳號留下的照片 Storage 物件永遠清不到），改成獨立掛在
`media` 本身的 AFTER DELETE 統計級 trigger（`private.media_storage_queue_sync()`，
`referencing old table`）——不論 `media` 是被誰、從哪個上游 DELETE 連坐硬刪的，
Postgres 都會在 `media` 這一層補一次 AFTER DELETE 事件，trigger 都會執行到。這支
trigger 對「任何硬刪的 `media` 列」都入列，不像 `purge_expired()` 自己那句 DELETE
只挑 `deleted_at` 過期的列——情況 2 的 cascade 硬刪對象不限於已軟刪的照片（唯一
成員刪帳號時，家庭底下所有照片不論軟刪與否都會被 cascade 掉），兩者判準本來就該
不同。

**孤兒 comments／reactions／content_reports／notification_events**（R2 minor
finding；R3，merge-review R2 F2／F3，comment 7420f7b9；R4，merge-review R3
minor 1，comment `04987043`）：`comments`／`reactions`／`content_reports`／
`notification_events` 四張表都是多型關聯（`target_type`／`target_id`），刻意
沒有 FK（PLAN §5 已知代價）——`diaries`／`albums`／`media`／`comments` 被硬刪
之後，指向它們的留言／按讚／檢舉／通知事件不會自動消失，`purge_expired()` 在
硬刪這四張表各自的過期列之後，順帶清掉 `target_type`／`target_id` 指向那些剛
消失的 id 的這四張表（含「留言掛在已消失的留言下」這個防禦性分支——今天沒有
留言回覆留言的功能，預期永遠 0 筆，保留是因為多型 target 沒有 FK，寧可多做
一次涵蓋）。`deleted_counts` 裡的 `comments`／`reactions` 兩個鍵是**累加值**：
自己過期的直接刪除數，加上依附在其他表清除時一併清掉的孤兒數（`content_reports`
與 `notification_events` 都沒有進 `deleted_counts`，純粹清除、不觀測筆數，同
「不擴大範圍」的既有原則）。

**第二層孤兒（R3，F2；R4，minor 1）**：`diaries`／`albums`／`media` 的孤兒留言
被清掉之後，指向「那則留言」本身的按讚／檢舉／通知事件會變成第二層孤兒（留言
消失了，但誰對它按過讚／檢舉過／收到過通知的紀錄還在）——`purge_expired()` 用
`delete … returning id` 把孤兒留言自己的 id 收出來，再清一次 `target_type=
'comment'` 的 `reactions`／`content_reports`／`notification_events`。

**`content_reports`／`notification_events` 的處置（R3 F3／R4 minor 1，
orchestrator 裁定）**：R1 review 點名 `content_reports` 是三張孤兒表之一，R2
只修了 `comments`／`reactions`；R3 補上 `content_reports`（票的承諾是「永久
清除」，`reason` 是使用者輸入的自由文字，屬使用者資料，不該是留下的例外）之後，
R3 review 又實測出 `notification_events` 是**第五張**同形狀的多型孤兒表（
`target_type`／`target_id` 欄位與 `content_reports` 完全一樣），R2／R3 都沒
處理到——orchestrator 裁定比照 `content_reports` 一併清除，而不是留成例外。
現況：`comments`／`reactions`／`content_reports`／`notification_events` 四張
表指向已永久清除目標的列，涵蓋四種 `target_type`（`diary`／`album`／`media`／
`comment`，含直接過期與孤兒清除兩種消失方式），**都會**被 `purge_expired()`
一併清除——不再有「唯一例外」這種措辭需要維護，因為現在沒有例外。

**`profiles` tombstone：為什麼不硬刪**（R2，merge-review R1 F2，取代原本「硬刪、
留孤兒 auth.users」的版本；規格分歧仍是採最保守解，見 migration 檔頭完整說明）：
超過 30 天的 `profiles` **不再硬刪**，改成**清空 PII（`display_name`／
`avatar_url`）並標記 `purged_at`**，列本身保留。理由：`delete_my_account()`
（LS-143）回傳後，client 依 §4 契約必須立即呼叫 Edge Function `delete-account`
（LS-151，`service_role`）刪除 `auth.users`（`profiles` 隨 cascade 一併消失）——
正常路徑下 `profiles` 活不到 30 天，這裡的 30 天處理是那條路徑失敗時（client
crash、網路斷線、Edge Function 本身出錯）的最後防線，隱私政策承諾的是「使用者
資料 30 天內清除」，tombstone 已經把可辨識 PII 清空，即使 `auth.users` 因為
LS-151 尚未成功而暫時還在，也不構成資料外洩。**不能硬刪的實測理由**：
`SupabaseFamilyAPIClient.ensureProfileExists`
（`LittleSprout/Services/Family/SupabaseFamilyAPIClient.swift:51-58`）用
`upsert(payload, onConflict: "id", ignoreDuplicates: true)`——PostgREST 端等同
`insert ... on conflict (id) do nothing`。若 `profiles` 列真的被硬刪（id 不存在），
這句 upsert 會走「不存在」分支，對同一個尚未被 LS-151 刪除的 `auth.uid()` 直接
插入一列全新的 `profiles`（`deletion_requested_at` 預設 `NULL`）——帳號看起來
「復活」了，「已請求刪除」這個事實整個消失。Tombstone 讓列繼續存在，這句 upsert
改走「已存在，整句不執行任何寫入」分支，帳號復活的路徑從根本上不成立（
`deletion_requested_at`／`purged_at` 也本來就沒有對 `authenticated` 開放
`UPDATE`，client 這句話連想動都動不了這兩欄）。真正的實體清除交給 LS-151：
`auth.users` 被 `delete-account` Edge Function 刪除時，`profiles.id references
auth.users(id) on delete cascade` 會讓 tombstone 列一起消失。

**依賴 LS-151 的安全性論證（R3，F5-informational i5）**：本票只確保
`deletion_requested_at` 已設定的使用者「重新登入不會讓帳號復活」；但如果
`delete_my_account()`（LS-143）之後、`purge_expired()` 30 天清除之前，這個人又
成為某個家庭的活躍成員（例如又被邀請加入），本票的 tombstone 機制本身**不會**
阻止這件事——真正從源頭排除「已請求刪除的使用者還能繼續正常使用 app」這個狀態
的是 LS-151 的 `LS051` `before insert` guard（讀 `profiles.deletion_requested_at`
擋七張表的寫入）。也就是說，本票 tombstone 的安全性論證有一部分**依賴 LS-151
落地**，不是本票自己完整涵蓋——若 LS-151 尚未部署，這個邊界情境仍然存在（風險
等級與 R1 review 原本點名的「purge 撞 LS001 永久靜默」同一類，已由 F2 的
tombstone 修法結構性排除主要路徑，這裡記錄的是次要、依賴外部票的殘餘依賴）。

Tombstone 時一併硬刪這個人的 `reactions`／`device_tokens`／
`join_requests`（`applicant_id`）／`blocked_users`（雙向）——這四張表原本靠硬刪
`profiles` 的 FK cascade 自動清掉，改成 tombstone 之後 cascade 不會觸發，改用
明確 `DELETE`（`device_tokens` 尤其實質重要：「已刪除」的帳號不該還收得到推播）。
**刻意不動 `family_members`**：`delete_my_account()` 呼叫成功之後，
`family_members` 對這個 uid 本來就該是 0 列（情況 2 隨家庭 cascade 掉、情況 3
在 RPC 呼叫當下同步 `DELETE`），這裡若還手動對它下 `DELETE`，萬一哪天真的因為
非預期 bug 讓某個 uid 仍留著 `family_members` 列且剛好是僅存的 owner，會觸發
既有的 `enforce_family_has_owner()` trigger 噴 `LS001`，把整個 `profiles` 區塊
每天卡住重試、每天失敗——不觸碰它從結構上排除這個風險，`family_members` 的
正確性交給 `delete_my_account()` 自己的既有測試覆蓋。**R2 起 `diaries`／
`albums`／`comments` 的 `author_id`／`created_by`／`uploaded_by`／`deleted_by`、
`content_reports.reporter_id` 等欄位不再被 set null**——`profiles` 列還在（只是
PII 已清空），FK 完整指向那個 tombstone 列，讀取端會看到作者顯示名稱是「已刪除
的帳號」，而不是一個解不開的 `NULL`。

**執行機制**：`pg_cron` 每日一次（`0 19 * * *`，UTC，≈台北時間凌晨 3 點）呼叫
`private.purge_expired()`；Storage 物件的實際刪除由 Edge Function
`supabase/functions/purge-storage`（`service_role`）消化 `public.purge_storage_queue`
——依 `enqueued_at` 排序讀取待刪列（分批＋迴圈直到清空或達安全上限，R2 修正：R1
版本只讀一批 200 筆、沒有排序，佇列超過一批會卡住後段）、呼叫 Storage Admin API
刪除物件、**逐路徑核對回傳的 `data` 陣列，只有真的確認被移除的路徑才 `DELETE`
該筆佇列列**（R2 修正：R1 版本把「呼叫沒有 `error`」直接當「整批都處理完成」，
本機實測對一個不存在的 bucket 呼叫 `remove()` 一樣回傳 `error: null`、`data: []`，
會把完全沒真的刪除任何東西的批次誤判成功而永久遺失佇列紀錄；改法逐路徑比對
`data[].name`，未確認的路徑留在佇列下次重試，純佇列語意不變，沒有處理狀態欄）。

**呼叫方式（LS-196 訂正鑑權機制）**：這支函式只接受 service 憑證，不是給
app client 呼叫的公開端點。原本（LS-153 落地時）用 Supabase 平台層
`verify_jwt`（預設開啟）＋程式內比對 `Authorization: Bearer` 等於
`SUPABASE_SERVICE_ROLE_KEY` 本身——但正式站接排程煙測（LS-153 i4，comment
`0535eab8`）發現這條守門對任何呼叫者都是 `401`：正式站
`supabase secrets list` 回報的 `SUPABASE_SERVICE_ROLE_KEY` sha256 digest
不等於 CLI／Management API 回報的 legacy service_role JWT——專案已建新式
`sb_secret_` default key，Edge Function 執行期注入的 `SUPABASE_SERVICE_ROLE_KEY`
從一開始就不是那把 legacy JWT。LS-196 訂正：`supabase/config.toml` 加
`[functions.purge-storage] verify_jwt = false`（關掉平台層 JWT 驗證），改用
`supabase/functions/_shared/keys.ts` 的 `isAuthorizedServiceCall()` 在程式內
驗——`apikey` header 等於任一 `SUPABASE_SECRET_KEYS` 值（新式 key），或（過渡，
直到所有呼叫端都已改用新式 key 為止）`Authorization: Bearer` 等於
`SUPABASE_SERVICE_ROLE_KEY`（legacy）。admin client 用
`resolveSecretKey()`（優先新式 default、缺則退回 legacy）建立。

`pg_cron`＋`pg_net` 呼叫範本（正式站排程接線時使用，`apikey` 從 `vault` 讀取、
不寫死在 SQL 裡）：`ls153_purge_storage_secret_key` 是**本票新建**的 vault
secret（存新式 `sb_secret_…` default key），與 LS-153 既有的
`ls153_purge_storage_service_role`（存 legacy service_role JWT，LS-153 comment
`0535eab8` 建立）**並存，不是沿用同一個 secret 改內容**——切換 cron job 標頭
前務必先確認 `ls153_purge_storage_secret_key` 已建立（`select 1 from
vault.decrypted_secrets where name = 'ls153_purge_storage_secret_key'`），
否則子查詢回 `NULL`、`jsonb_build_object('apikey', NULL)` 產出
`{"apikey": null}`，症狀與本票要修的 401 一模一樣。**現況（LS-223 訂正）**：舊的
`ls153_purge_storage_service_role`（legacy service_role JWT）已於 2026-09-06 cron
job 切換到新式 `sb_secret_…` 標頭並煙測通過後刪除——正式站 `vault` 目前只剩
`ls153_purge_storage_secret_key` 這一個 secret，下方範例即是切換後實際使用的
標頭：
```sql
select net.http_post(
  url := '<SUPABASE_URL>/functions/v1/purge-storage',
  headers := jsonb_build_object(
    'Content-Type', 'application/json',
    'apikey', (
      select decrypted_secret from vault.decrypted_secrets
      where name = 'ls153_purge_storage_secret_key'
    )
  ),
  body := '{}'::jsonb,
  timeout_milliseconds := 60000
);
```
`timeout_milliseconds := 60000` 不能省：pg_net 預設 5000 ms，一趟最多 4000 物件的
purge 會逾時、cron 拿不到回應 JSON（正式站 cron job LS-153 comment `cac7d8c4`
實際值；LS-196 R2 N1 補文件，切換標頭時要一併保留）。

**毒丸隊頭阻塞與死信／退避（R3，merge-review R2 F1 major，comment 7420f7b9）**：
R2 版本「無法確認已刪的列永遠留在佇列、下次重試」沒有出口——這些列的
`enqueued_at` 不會變，`order by enqueued_at limit BATCH_SIZE` 每次都只讀得到
它們，佇列滿一批（200 筆）無法確認的列之後，後面任何列都再也讀不到，且原本的
迴圈中止條件（「整批確認完成才繼續」）在有這種列時會讓迴圈退化回單批（e2e 實測
重現：200 筆「物件已不存在」的舊列擋住 2 筆真實物件，`processed` 永遠是 0，見票
handoff 附的 e2e 輸出）。R3 採 reviewer 建議的兩個修法並用：
1. `purge_storage_queue` 新增 `attempts`／`last_error`／`next_attempt_at` 三欄；
   remove() 呼叫本身出錯，或呼叫 `getBucket()` 確認不到 bucket 存在時，透過
   `public.purge_storage_queue_mark_failed()`（`service_role`-only、`security
   definer`）記一次失敗：`attempts` 遞增、依指數退避（`2^attempts` 分鐘）設定
   `next_attempt_at`；達 5 次視為死信，`select` 端的 `where attempts < 5` 之後
   不會再選到它（停放，仍保留列供稽核，不再佔住隊頭）。**退避上限（R4，
   merge-review R3 minor 3，文字修正、不動行為）**：公式裡 `least(attempts + 1,
   10)` 把指數壓在 10，理論上限是 `2^10 = 1024` 分鐘（約 17.07 小時），不是
   之前文件誤寫的 24 小時；而且因為 `MAX_ATTEMPTS=5` 就會被死信條件排除，
   **實際能觀察到的最大退避是 32 分鐘**（`2^5`），1024 分鐘那個理論上限永遠
   用不到。
2. remove() 呼叫沒有出錯、但某些路徑沒有出現在回傳的 `data[]` 裡時，額外呼叫
   一次 `getBucket()` 確認 bucket 本身存在——如果 bucket 存在，「路徑沒出現在
   `data[]` 裡」語意上就是「物件已經不存在」（不論是這次呼叫就發現、還是上一次
   已經真的刪除但 `.delete().in("id", doneIds)` 失敗留下的殘影，兩者的目的都已
   達成），可以立刻安全 dequeue，不需要等到 `attempts` 用盡；如果 bucket 不存在
   （R1 F5 的洞），才落入 1. 的 `attempts`／退避／死信路徑。**這代表「物件真的
   已經不存在」會立刻自我修復（同一次 invocation 內就 dequeue，e2e 實測：200 筆
   毒丸＋2 筆真實物件混合，修後單次呼叫 `processed=202`），只有「環境本身有問題」
   （bucket 打不到／remove() 呼叫出錯）才會真的累積 `attempts`、最終死信停放**
   （e2e 實測：對一個不存在的 bucket 連續呼叫 5 次，`attempts` 依序遞增為
   1／2／3／4／5，`next_attempt_at` 退避間隔依序是 2／4／8／16 分鐘（`2^attempts`
   分鐘），第 6 次呼叫起被死信條件（`attempts < 5`）排除、`processed=0`
   `failed=0`——見票 handoff）。迴圈不再因為單一批次有任何一筆未確認就中止：
   只要還沒到達安全上限、且這一輪的 `select` 仍讀得到列，就繼續下一輪；`select`
   端的 `attempts`／`next_attempt_at` 篩選條件本身就會讓「這一輪已標記失敗、進入
   退避」的列在同一次 invocation 內不會被重複讀到。

**死信的觀測出口（R4，merge-review R3 minor 2）**：死信停放本身是 F1 修法要的
效果，但 R3 review 指出停放之後**沒有任何地方看得到**——EF 回應永遠是
`{"processed":0,"failed":0}` HTTP 200，跟「佇列本來就空」看起來一樣。R4 最小
改動：EF 回應 JSON 加一個 `parked` 欄位（這次 invocation 結束時，`attempts >=
5` 的停放列總數），並 `console.log` 一行同樣的數字（Edge Function 的 log 由
Supabase 平台保留，供之後真的接上排程與 log 監看時使用）。**巡檢 SQL**（orchestrator
接 i4 的排程時一併接進巡檢，見下段「執行機制」）：
```sql
select count(*) from public.purge_storage_queue where attempts >= 5;
```
非零代表有 Storage 物件正卡在死信、需要人工介入（查 `last_error` 判斷是 bucket
設定錯誤還是其他環境問題）。刻意不擴充 `private.purge_runs`（那張表記的是
`purge_expired()` 的 DB 端結果，EF 是完全獨立的 invocation，混進同一張表的
schema 會讓兩件事的觀測耦合在一起，不是這裡要解的問題）。

**整次 invocation 共用的重試等待預算（LS-242，來源 LS-96 池項 `cc85f81b`，
收口 LS-235 merge-review R2 留下的唯一未收口項）**：上面「讀取 purge_storage_queue
這一步」的重試／退避（1s→2s→4s，最壞單一批次約 7 秒）原本是**每一批各自獨立**
套用——但迴圈最多跑 `MAX_BATCHES=20` 批，最壞情況（20 批全部連續遇到暫時性錯誤、
但每批最終都成功，佇列本身完全正常）總等待可以逼近 20×7s≈140 秒，超過上面
`timeout_milliseconds := 60000` 這個呼叫端逾時；pg_net 判定逾時之後
`net._http_response` 記一筆錯誤，但 EF 本身可能仍在跑、稍後才真的完成，
`prod-purge-health.sh` 的健康度巡檢因此可能看到假陰性——這正是本票要消滅的
情境（跟 LS-235 起因的 09-11 事故同一類，只是觸發條件從「一次錯誤」變成
「連續多次錯誤但每次都恢復」）。修法：`supabase/functions/purge-storage/queue_retry.ts`
新增 `RetryBudget`（`createRetryBudget()`，預設 `QUEUE_READ_TOTAL_BUDGET_MS=20000`，
20 秒）——由 `index.ts` 在批次迴圈開始前建立一次，逐批傳入同一個
`readQueueWithRetry()` 呼叫，靠物件參照讓已消耗的退避時間跨批次累計；某一批
要退避之前，若剩餘預算不夠這一次的退避時長，就不等待、直接放棄這次讀取
（`budgetExhausted: true`），`index.ts` 停止處理後續批次（已處理完成的批次——
已 dequeue、已標記失敗——不回滾，下次 invocation 的 SELECT 排序保證接著處理
剩下的列）。**這不是把單一批次的重試上限改小**，是在既有的「單一批次上限」之外
再疊一層「整次 invocation 的總退避時間上限」，兩者各自獨立生效。回應 JSON 新增
`partial`／`budgetExhausted` 兩個布林欄位（目前恆相等：`partial` 是「這次
invocation 有沒有完整處理完」的一般性訊號、`budgetExhausted` 是具體原因），
預算用盡時 HTTP 狀態固定回 **200**（不是既有的 500——這是這次 invocation 自己
設的節流上限被碰到，不是服務端錯誤；也不是 207——不是 Storage 物件層級的部分
失敗）。

**最壞總時長推算**（不含孤兒掃描，理由見下方）：能同時最大化「批次數」與
「預算耗用」兩個成本的組合是——`MAX_BATCHES=20` 批、每批都剛好只需要 1 次
1000ms 的退避就成功（20×1000ms=20,000ms，恰好耗盡整個共用預算，但因為是
「剛好用完、不是不夠用」所以 20 批仍全部處理完成，不會提早因預算用盡而中止）。
這個組合下：重試等待固定 20,000ms（`QUEUE_READ_TOTAL_BUDGET_MS`，硬上限，
不因批次數增加而變大）＋每批非重試 I/O（2 次 SELECT×~100ms、`storage.remove()`
1 次×~400ms、dequeue `DELETE`×最多 4 段（`DELETE_CHUNK_SIZE=50`，200 筆／批）
×~100ms，合計約 1,000ms／批×20 批=20,000ms）＝約 40,000ms（40 秒），距離
呼叫端 60 秒逾時尚有約 20 秒（33%）餘裕（推導過程與其他候選組合的比較見票
handoff）。**I/O 估算是推理值，不是正式站實測遙測**——這個 repo 目前沒有
purge-storage 在正式站的計時資料（同既有「已知限制」：只有本機
`supabase functions serve` 手動 e2e 驗證，沒有自動化的計時基準）。**已知限制**：
上面 40 秒的推算刻意不含孤兒掃描（`scanOrphanStorageObjects()`，排在佇列消化
迴圈之後）——孤兒掃描不走這裡的重試機制，其自身的 worst-case 時長是既有、
獨立於這次「重試預算」修法的風險，不在本票範圍（票文「不做」：不改 purge
演算法），這次修法只保證「佇列消化這一段」不再因重試相乘而失控，不是保證整次
invocation（含孤兒掃描）恆小於 60 秒。

`public.purge_storage_queue` 啟用 RLS、無 policy、只 `grant select, delete` 給
`service_role`（`authenticated`／`anon` 兩層皆擋，同 `notification_events` 既有
模式）——**刻意無 policy，僅 service_role（EF／cron）存取**（LS-224，
`supabase/tests/110_advisors_hardening.sql` §2 同時釘住這張表與 `notification_events`／
`private.purge_runs`）；`attempts`／`last_error`／`next_attempt_at` 的寫入不直接開 `UPDATE` 給
`service_role`，只能透過 `purge_storage_queue_mark_failed()` 這支 definer 函式
（見 migration 第 2b 段）。**已驗證（R2＋R3）**：這支 Edge Function 已用本機
`supabase functions serve --no-verify-jwt`（經 `scripts/ops/supabase-lock.sh`）
做過端對端手動驗證，含 R3 的毒丸隊頭阻塞回歸（修前／修後對照）與死信／退避 6 次
連續呼叫的完整驗證（見上段、票 handoff 附完整輸出）；但**沒有**寫成
`supabase/tests/` 底下可重複執行的自動化測試（這個 repo 目前沒有任何
Deno/Edge Function 的測試治具，e2e 驗證腳本留在票的 handoff／scratchpad 供之後
建置治具參考）。`private.purge_expired()` 本身、`purge_storage_queue` 佇列內容
（含 `purge_storage_queue_mark_failed()` 的 SQL 面：`attempts`／`last_error`／
`next_attempt_at`、死信條件）、`profiles` tombstone、孤兒／第二層孤兒
`comments`／`reactions`／`content_reports` 清除則完全由
`supabase/tests/101_purge_expired.sql` 覆蓋（29／30／31 天邊界——含 `profiles`
自己的邊界，R3 F4 補上——跨家庭隔離、額度對帳、冪等重跑、與 `set_child_deleted`
還原的併發正確性），另有 `supabase/tests/concurrency/purge_vs_restore_child_*`
覆蓋 purge 硬刪孩子檔案與 owner 還原同一個孩子的併發正確性。`pg_cron` 排程本身是
**fail-soft**：本機開發映像若沒有 `shared_preload_libraries` 載入 `pg_cron`，
`CREATE EXTENSION` 會直接失敗，migration 把這個情況吞掉只留 NOTICE，不擋
migration chain（本機開發映像實測 pg_cron 1.6.4 可用）；正式站部署（`db push`＋
Edge Function 部署＋排程確認）依 LS-78 授權狀態由 orchestrator 處理，不在本票
範圍。**現況（LS-223 訂正）**：正式站 cron job 2 `ls153-purge-storage-daily`
已於 2026-09-06 接上（`pg_cron`＋`pg_net`，`apikey` 讀取
`ls153_purge_storage_secret_key`，同上方範例），煙測回應 HTTP 200——這支 Edge
Function 現在會被每日排程觸發（排程本身不在 migration 裡，是 orchestrator 依
LS-78 授權狀態直接在正式站 `vault`／`cron.schedule()` 建立，見上方「pg_cron＋
pg_net 呼叫範本」小節）。

**索引建立方式（R3，F5-informational (b)）**：本 migration 六張 partial index
（見「0. 效能索引」）用 `create index`（非 `concurrently`）——migration 在單一
交易內執行，Postgres 的 `create index concurrently` 不能在交易區塊裡跑，兩者
互斥，這支 migration 沒有拆成多支交易的必要（**不修＋理由**：這些表目前資料量
極小或全新建立，短暫的寫入鎖對 TestFlight 前的正式站沒有實質影響；若未來要在
已有大量資料的正式站補類似索引，屆時應該另開一支不在交易內執行的 migration，
不是回頭改本票）。

**觀測**：每次執行在 `private.purge_runs`（`private` schema，不經 PostgREST）留一列
（執行時間、六張表各自清除筆數——`comments`／`reactions` 是累加值——Storage 佇列
筆數、失敗表數與原因）；每張表的清除各自獨立錯誤處理，一張表失敗不影響其他表照常
清除，WHERE 條件冪等，失敗的表下次排程自然重試，不需要額外的重試佇列。
`private.purge_runs` 啟用 RLS、刻意無 policy，僅 service_role／orchestrator 管理端連線
讀寫（LS-224，`supabase/tests/110_advisors_hardening.sql` §2）。

**LS-213 補完的兩個孤兒方向**（見上方 §3「`media`」的完整說明，這裡只記排程與驗證
現況）：
- `private.soft_delete_unreferenced_media(p_grace default '24 hours', p_now
  default now())`——獨立 pg_cron job `ls213-soft-delete-unreferenced-media-daily`
  （19:30 UTC，`purge_expired` 之後 30 分鐘），與 `purge_expired()` 各自獨立、互不
  依賴。`supabase/tests/109_soft_delete_unreferenced_media.sql` 覆蓋三案矩陣（未
  引用超期／未引用未超期／已引用）＋24 小時邊界＋額度回落＋冪等重跑＋預設寬限期
  迴歸。**LS-430 起「已引用」也包含未軟刪的飲食記錄
  （`child_food_records.media_id`），見 §3「`child_food_records`」末段，測試在
  `supabase/tests/126_food_record_media_orphan.sql`。**
- `purge-storage` Edge Function 的 `scanOrphanStorageObjects()`（LS-222 起抽到
  `purge-storage/orphan_scan.ts`）——沿用上一段「目前沒有任何東西會觸發這支
  Edge Function」的既有部署缺口（正式站排程接線由 orchestrator 依 LS-78 狀態
  決定，不在本票落地範圍）；`index.ts` 佇列消化本體仍只有本機
  `supabase functions serve --no-verify-jwt` 手動 e2e 驗證，沒有自動化測試；
  `orphan_scan.ts` 的孤兒掃描邏輯（round-robin／游標／候選分類／入列）**LS-222
  起有 Deno 單元測試覆蓋**（`orphan_scan.test.ts`，注入 fake `OrphanScanDeps`，
  不連線任何真正的服務）。**R2（merge-review R1 80d7242c）**：掃描改為逐家庭前綴
  round-robin，續掃進度持久化在 `public.orphan_scan_cursor`（家庭數多、單一家庭
  候選數大時，保證每次 invocation 都往前推進，不會被排序在前的家庭永遠佔住候選
  預算）；反查改用 `public.purge_storage_unknown_media_paths()` RPC（避免候選路徑
  一多撞 HTTP 414）；掃描呼叫點移到既有佇列消化迴圈之後（避免拖延既有硬刪路徑的
  清除工作）；`public.purge_storage_queue_enqueue_orphans()` 補上路徑前綴與形狀
  驗證。`supabase/tests/109_soft_delete_unreferenced_media.sql` 新增第 3／4 段
  對這兩支反查／入列 RPC 的 DB 測試（含 30 天救援窗內已軟刪 media 不誤判為孤兒
  的正向不變量）。**LS-222（收口 merge-review R2 0e4c0eed 的 N2／N3）**：
  N3——TS 端不再自帶路徑 regex（過去跟 `private.is_media_object_path()` 不等價，
  縮圖分支落差區間的物件會被靜默丟棄），改呼叫新 RPC
  `public.purge_storage_classify_orphan_paths()` 判定形狀合法性並回傳
  `invalid_paths`；入列改呼叫新 RPC `public.purge_storage_queue_enqueue_orphans_v2()`
  （回傳 `{ enqueued, dropped }`，兩支舊 RPC 維持不動、不刪除，見新 migration
  檔頭「為什麼是新函式名」）；EF 回應新增 `orphanDropped` 欄位。N2——游標改成
  每個家庭前綴掃完就寫回一次（不是整趟掃描結束才寫一次），且並發語意明確為
  last-writer-wins（不會漏掃，只會多繞）。`supabase/tests/109_…sql` 新增第 5／6
  段驗證兩支新 RPC（含 `{uuid}_thumb.png` 落差樣本進 `invalid_paths` 的案例）；
  `orphan_scan.test.ts` 新增游標分段寫回、候選預算用完仍寫回已處理家庭、
  `_thumb.png` 落差樣本計入 dropped 三類 Deno 單元測試案例。

---

## 7. 邀請／加入／核准狀態機

實作於 `supabase/migrations/20260823010000_join_approval.sql`（LS-33）與
`20260823040000_invites_write_path.sql`（LS-37）。

```
owner: create_invite(family_id, role, expires_at, max_uses) -> code
                          │
申請人: request_join(code)
                          │
              驗證：碼存在？未過期？次數未用完？不是已成員？沒有其他 pending 申請？
                          │
              ┌───────────┴───────────┐
    families.require_approval=true    families.require_approval=false
              │                                   │
    建 join_requests(pending)              直接 insert family_members
    used_count +1                          used_count +1
    回傳 status="pending"                   回傳 status="joined"
              │
    owner: approve_join(request_id)  或  reject_join(request_id)
              │                              │
    insert family_members                  status="rejected"
    status="approved"                      （不寫 family_members）
              │
    （申請人也可在 pending 期間自行 withdraw_join(request_id) → status="withdrawn"）
```

**設計上的硬決定（client 要知道、不要假設反直覺的行為）**：

1. **`used_count` 在「申請成立」時就消耗，不是核准時**——即使家庭開了審核、申請人還在
   排隊等待，那個名額已經算用掉了。拒絕／撤回**都不退還**次數。UI 若要顯示「剩餘
   名額」，語意是「還能送出幾次申請」，不是「還能核准幾個人」。
2. **拒絕與撤回是兩種不同狀態**（`rejected` vs `withdrawn`），不要合併成同一個文案——
   對申請人是完全不同的敘述（「對方拒絕了你」vs「你自己撤回了」）。
3. **邀請碼沒有軟撤銷**：owner 想讓一支碼失效，唯一路徑是 `DELETE` 該列（會連帶
   cascade 掉底下所有 pending 申請，那些申請人的 `get_my_join_request()` 之後會查
   不到那筆申請——UI 要能處理「原本在等待，突然查不到了」這種情況，不是錯誤）。
4. **`request_join` 的碼比對已內建正規化**（去除非英數、轉大寫），輸入框不需要自己
   先清理格式，但也不會因為多打了空格或連字號而報「格式錯誤」——直接把使用者輸入
   原封不動傳給 RPC 即可。
5. **併發已經在 DB 層處理好**（見 §4 `request_join`/`approve_join`/`reject_join` 的
   併發段落）：兩人同搶最後一個名額、或核准與拒絕同時發生，DB 會序列化並給出確定
   的錯誤碼，client 不需要自己做樂觀鎖或重試邏輯。

---

## 8. 多寶貝標記（children 多對多，LS-121）

- `children.family_id` → `families.id`：**一個 family 可以有多個 children**（1:N），
  PLAN §1「同時看自己家和妹妹家的小孩」是跨 family 的情境，這裡講的是同一個 family
  內可以登記多個孩子（例如雙胞胎、或大寶二寶）。
- **一篇日記／一本相簿可以標 0～N 個孩子**（多對多，LS-121 起，取代 LS-47 之前
  「發佈單選歸屬、可不指定」的定案第⑤題——LS-119 核可頁回饋第 8 點推翻：「不指定」
  仍保留、「指定」可多個）。透過 `diary_children (family_id, diary_id, child_id)` /
  `album_children (family_id, album_id, child_id)` 兩張連結表表達，取代舊版
  `diaries.child_id` / `albums.child_id` 單一欄位（已移除）。複合外鍵綁定同一家庭
  （`(family_id, child_id) → children(family_id, id)`），確保不會掛到別家的孩子；
  跨家庭一律 `23503`。沒有標記＝家庭共用內容，跟舊版 `child_id IS NULL` 同義。
- 沒有任何約束限制「同一個孩子只能有一個相簿／一篇日記」，或「一篇內容只能標一個
  孩子」——兩張連結表都沒有額外的 UNIQUE，`(diary_id, child_id)` / `(album_id,
  child_id)` 本身是複合主鍵，一個孩子可以出現在任意多篇內容裡，一篇內容也可以標
  任意多個孩子。
- **`media` 自 LS-317 起可直接關聯孩子**：透過 `media_children (family_id,
  media_id, child_id)` 連結表表達，唯一寫入路徑是 `set_media_children`／
  `set_media_children_batch` RPC（見 §3「media」段／§4）——授權門檻是「上傳者
  本人＋當下仍有上傳權，或該家庭 owner」，不是 `diaries`/`albums` 的建立者分支
  （`media` 沒有 hybrid 模式）。**LS-121 之前的舊限制已解除**：以前要查「某個
  孩子的所有照片」只能繞道先查 `album_children`/`diary_children` where
  `child_id = ?` 拿到 `album_id`/`diary_id`，再 join `album_media`/`diary_media`
  取 `media`——這條間接路徑仍然有效（相簿／日記層級的標記不會因為本票而消失），
  但現在也可以直接查 `media_children` where `child_id = ?` 拿到 `media_id`，
  兩條路徑並存、互不取代（一張照片可能只透過相簿標記孩子、從未呼叫過
  `set_media_children`，這種照片只能靠間接路徑查到）。
- **建立與標記是兩個步驟**：`create_diary_entry` 的 `p_child_ids` 參數讓「建立」與
  「標記」在同一次 RPC 呼叫內完成；`albums` 本體仍是建立者直接 `.insert()`（未變，
  見 §3），標記孩子是緊接著的第二步，呼叫 `set_album_children`（見 §4）。
- **寫入語意（`create_diary_entry`／`update_diary_entry`／`set_album_children`
  三支 RPC 共用）**：`p_child_ids` 為 `NULL` 或空陣列＝不指定／清空；非空時全覆蓋
  （`update_diary_entry`／`set_album_children` 是刪多補少，不是逐一新增／移除；
  `create_diary_entry` 是全新建立，沒有「舊集合」可比較）；陣列裡的 `NULL` 元素與
  重複值靜默過濾／去重；任一元素跨家庭 `23503`；任一元素指向已軟刪的孩子 `LS044`
  （見下）。
- **時間軸的多寶貝篩選**（`get_family_timeline` 的 `p_child_id` 參數，見 §4）——
  LS-48 當時是「全部／單寶貝」兩種篩選，LS-121 起維持同一個參數形狀（仍是單一
  `p_child_id`，不是陣列；一次篩一個孩子），但底層資料模型已經是多對多：
  - `p_child_id = NULL`：回傳全部（不篩），一篇同時標了 2 個孩子的日記／相簿**只
    出現一次**——這條查詢走 `feed_items` 本身，一個項目一列，天然不重複。
  - `p_child_id = <某個孩子>`：只回傳標記含這個孩子的項目；同一篇同時標了 2 個
    孩子的內容，用其中任一個孩子篩選都會**各自出現一次**（分別是兩次不同的查詢，
    不是同一次查詢回傳兩列）。**`media` 類項目自 LS-317 起不再一律不出現**——
    透過 `set_media_children` 標記過這個孩子的照片一樣會出現；沒被
    `set_media_children` 標記過的照片（不論是否透過相簿／日記間接關聯到這個
    孩子，見上一條）仍不出現，`media_children` 是唯一的比對來源，不會回頭查
    `album_children`/`diary_children` 展開判斷。
  - 兩種情況下，回傳列的 `child_ids` 都是該項目標記的**全部**孩子（不只是篩選
    命中的那一個），見 §4 `get_family_timeline` 的回傳說明。
  - **設計取捨（EXPLAIN 證據見 PR handoff）**：`p_child_id` 篩選走一張獨立、由
    trigger 維護的扁平表 `feed_item_children (family_id, kind, ref_id, child_id,
    occurred_at)`，而不是查詢時 join `diary_children`/`album_children`——理由是
    LS-48 F1 的教訓（join 之後再依 keyset 排序分頁，規劃器很難把排序下推成走
    複合索引；「全部」若不小心 join 進連結表還會產生重複列，需要額外 DISTINCT，
    在 keyset 分頁下容易跳項或重複）。細節見
    `supabase/migrations/20260902011514_diary_album_multi_child_tags.sql` 第 0 段。
  - **keyset 分頁不跳項**：`feed_item_children` 對每個 `(kind, ref_id)` 依標記的
    孩子各自有一列，索引 `feed_item_children_family_child_occurred_seq_idx (family_id,
    child_id, occurred_at desc, seq desc)`（LS-415 起第二鍵由 `ref_id` 改 `seq`）與
    `feed_items` 本身的排序鍵完全一致，游標語意相同，見 `supabase/tests/97_multi_child_tags.sql` 的灌量測試。
- **軟刪孩子與時間軸／照片日記的關係（LS-66；LS-47 定案第④題；LS-121 延伸到連結表）**：
  軟刪一個孩子（`set_child_deleted`）對**既有**標記完全不連動——`diary_children`／
  `album_children`／`media_children`（LS-317）／`feed_item_children` 裡既有的列
  不會被這支 RPC 動到（它只改
  `children` 這一張表的 `deleted_at`／`deleted_by` 兩欄）。因此：
  - `get_family_timeline` 對一個已軟刪孩子的行為**完全不變**——`p_child_id` 傳這個
    孩子的 id 一樣正常回傳他標記過的日記／相簿項目；`p_child_id` 為 `NULL`（查全部）
    時，這些項目原本就會出現，軟刪前後沒有差異。
  - **呼叫端契約：時間軸上的 `child_ids` 一律可解析**——`get_family_timeline`
    回傳的任何 `child_ids` 元素，呼叫端都保證可以用 `list_children` 或直接
    `.from("children").select()` 查到對應的孩子（含名字／`deleted_at` 旗標），不論
    呼叫者是哪個角色、也不論那個孩子是否已被軟刪——`list_children` 與 `children_select`
    對所有角色回傳全部列（見 §3「軟刪旗標的可見性」），不會出現「時間軸上有一則
    內容標了某個孩子，但這個角色查這個 id 查無此人」的斷裂。
  - **已軟刪的孩子不能再被指定為新內容的標記**（`LS044`，見 §3／§5）——這條規則
    管的是「未來要不要允許新標記」，跟上面「過去已經標記的內容繼續保留、繼續可查」
    是互補而非矛盾：舊帳不翻、新帳不開。守門搬到連結表的 `BEFORE INSERT` trigger
    （`private.enforce_child_not_deleted()`，函式本身沿用 LS-66 定義，未改寫，只是
    改掛到新表上）——只在真的要 INSERT 一列新標記時才檢查，既有標記（不論指向的
    孩子後來是否被軟刪）完全不受影響，掛在已軟刪孩子底下的既有日記／相簿依然能
    正常編輯內容、軟刪／還原自己。**已知限制（沿用 LS-66 R2 I7 的既有裁量，不重複
    展開）**：這支 trigger 讀 `children` 時不取鎖，存在毫秒級 TOCTOU 窗口，見
    migration 對 `private.enforce_child_not_deleted()` 的裁量說明。
  - 30 天還原邊界只作用在 `children` 這張表本身（`set_child_deleted` 的 `LS043`），
    不影響任何時間軸／照片／日記的可讀性——即使一個孩子已軟刪超過 30 天、事實上
    再也無法還原，他名下標記過的日記與相簿依然完整保留、依然可查（本票不含刪除
    策略，只有 `deleted_at` 語意，見 §3）。
- **刪除孩子時連結表的級聯**：`diary_children`／`album_children`／
  `media_children`（LS-317）／`feed_item_children` 對 `(family_id, child_id)`
  的複合外鍵是 `on delete cascade`
  （不是舊版 `feed_items.child_id` 用過的 `on delete set null`——那個欄位已隨本票
  移除）。本票仍然沒有任何應用層的孩子硬刪路徑（`children_delete` policy 依舊全擋，
  見 §3 `children` 段），這條 CASCADE 目前只在假設性的「未來若開放硬刪」情境下才會
  真的觸發，回歸測試見 `supabase/tests/85_diaries_timeline.sql` §7。
- **`food_first`（LS-325）是單一孩子，不是連結表**：`child_food_records.child_id`
  是這張表自己的 `NOT NULL` 單一欄位（複合外鍵 `(family_id, child_id)` 同樣
  `on delete cascade`，跟上面幾張連結表一致），沒有 `child_food_records_children`
  這種多對多連結表——一筆飲食紀錄恆對應一個孩子，不需要。`get_family_timeline` 的
  `child_ids` 對 `food_first` 恆為單元素陣列（見 §3「`feed_items`」）；`p_child_id`
  篩選仍然走 `feed_item_children`（同 `diary`／`album`／`media` 三種 kind 共用
  同一張表、同一套 keyset 分頁機制，只是 `food_first` 每個項目在這張表裡恆為
  一列，不會有多列），維持 §0 選擇「trigger 維護的扁平表」而不是查詢時 join 的
  一致性，不是為 `food_first` 另開一條路徑。

---

## 9. 機械對帳清單（gate 讀取，勿手動改格式）

以下兩個區塊由 `scripts/gates/api-contract-check.sh` 解析：每行一個項目，`<!-- API-CONTRACT:RPC`
與 `<!-- API-CONTRACT:TABLES` 開頭、`-->` 結尾之間的內容必須恰好等於從
`supabase/migrations/*.sql` 抽出的 `public` schema RPC 簽章與表名清單（順序不拘，多一項
少一項都會讓 gate 變紅）。**改 schema 時，先跑一次 `bash scripts/gates/api-contract-check.sh`
確認紅燈的差異訊息，再回來同步這兩個區塊**——不要手動猜測格式。

**權威性（LS-54 N4）**：CI `db` job 以 `--catalog`（`supabase db reset` 後查活資料庫 `pg_catalog`）
為權威來源；本機 push-gate 的文字解析模式是 best-effort（已知限制見
`scripts/gates/api_contract_check.py` 檔頭）。兩者不一致時一律以 CI 為準——本機綠、CI 紅就是
schema 或本文要修，不是 gate 要調。

**移除紀錄（LS-227，2026-09-12）**：`purge_storage_queue_enqueue_orphans(text, uuid,
text[])`（單整數回傳的舊簽名，v1）曾在此清單標記 deprecated（LS-223 訂正）——LS-222 起
零生產呼叫端（由 `purge_storage_queue_enqueue_orphans_v2` 取代），LS-223 sweeper（comment
`3cbe31bb`）確認唯一呼叫端是 `supabase/tests/109_…sql` §4 自測；使用者
DESTRUCTIVE-APPROVED 核可後，LS-227 已 `drop function` 移除，該自測段一併刪除，下面
機械清單也已移除這一行——schema 現在只剩 `_v2` 這一個簽名，見 §3「media」小節與
`60_default_privileges.sql` 對應註解。

<!-- API-CONTRACT:RPC
accept_eula(text)
approve_join(uuid)
block_user(uuid, uuid)
claim_notification_events(integer)
create_child(uuid, text, date, text)
create_comment(uuid, text, uuid, text)
create_diary_entry(uuid, uuid[], text, date)
create_invite(uuid, text, timestamptz, integer)
delete_child_food_record(uuid)
delete_growth_record(uuid)
delete_my_account()
finalize_account_deletion(uuid)
get_family_quota(uuid)
get_family_timeline(uuid, uuid, timestamptz, uuid, integer)
get_my_join_request()
get_reaction_counts(uuid, text, uuid[])
list_child_food_records(uuid)
list_children(uuid)
list_comments(uuid, text, uuid, timestamptz, uuid, integer)
list_family_photos_for_food(uuid, integer)
list_growth_records(uuid, integer, date, uuid)
list_join_requests()
notification_recipients(uuid[])
purge_storage_classify_orphan_paths(text[])
purge_storage_queue_enqueue_orphans_v2(text, uuid, text[])
purge_storage_queue_mark_failed(uuid[], text)
purge_storage_unknown_media_paths(text[])
register_device_token(text, text)
reject_join(uuid)
remove_content_as_owner(text, uuid)
report_content(uuid, text, uuid, text)
request_join(text)
set_album_children(uuid, uuid[])
set_album_deleted(uuid, boolean)
set_child_deleted(uuid, boolean)
set_comment_deleted(uuid, boolean)
set_diary_deleted(uuid, boolean)
set_media_children(uuid, uuid[])
set_media_children_batch(jsonb)
toggle_reaction(uuid, text, uuid)
transfer_ownership(uuid, uuid)
unblock_user(uuid, uuid)
update_child(uuid, text, date, text)
update_comment(uuid, text)
update_diary_entry(uuid, text, date, uuid[])
upsert_child_food_record(uuid, text, date, uuid, text, text)
upsert_growth_record(uuid, uuid, date, numeric, numeric, numeric, text)
withdraw_join(uuid)
-->

<!-- API-CONTRACT:TABLES
album_children
album_media
album_summaries
albums
app_settings
blocked_users
child_food_records
children
comments
content_reports
device_tokens
diaries
diary_children
diary_media
families
family_members
feed_item_children
feed_items
food_catalog
growth_records
invites
join_requests
media
media_children
notification_events
orphan_scan_cursor
profiles
purge_storage_queue
reactions
-->

---

## 10. Edge Functions

`supabase/functions/*` 不是 PostgREST 契約（不在上面 §9 的機械對帳範圍內——那份清單
只認 `public` schema 的 RPC／表），是獨立部署的 Deno 服務，用 `Deno.serve` 監聽單一
HTTP 端點。這裡记錄呼叫端（iOS）需要知道的契約；函式本體的實作細節見各自的
`index.ts` 檔頭註解。

### `delete-account`（LS-151）

- **路徑**：`POST {SUPABASE_URL}/functions/v1/delete-account`。其他 HTTP method
  一律 `405`（R2 minor-1；GET 具破壞性，且與這裡寫的「路徑」不符，不該一視同仁地
  執行刪除）。
- **鑑權**：Supabase 平台層 `verify_jwt`（`supabase/config.toml` 沒有針對本函式覆寫，
  預設開啟）先擋掉沒有合法簽章 JWT 的請求；函式內部再用該 JWT（`Authorization: Bearer
  <使用者的 access token>`——**不是** anon key、**不是** service_role key）呼叫
  `auth.getUser()` 換回呼叫者的 `uid`。這一步同時是「確認呼叫者這個帳號現在還真的
  存在」的檢查——見下方「冪等語意」。
- **呼叫順序（client 端硬性規定，docs 已在 §4 `delete_my_account` 重申）**：`
  delete_my_account()` RPC 回傳成功後**立即**呼叫本端點，中間不得允許使用者做任何
  操作。RPC 只標記 `profiles.deletion_requested_at`，本端點才是真正刪除
  `auth.users` 的那一步；沒有呼叫本端點，帳號不會被刪除（也不會有排程自動補做——
  30 天後的 `private.purge_expired()`，LS-153，是資料面 30 天沒清乾淨時的最後防線，
  不是這支 Edge Function 的替代品，見該 migration §「自動清除」）。
- **處理流程**（R3 訂正順序，merge-review R2 N5）：
  1. 非 `POST` → `405`。
  2. 驗證 `Authorization` header 存在且 `auth.getUser()` 能換回合法使用者，否則
     `401`。
  3. 以 `service_role` 讀 `public.profiles.deletion_requested_at`（見 §3
     `profiles`）：`NULL` 或找不到這個 `profiles` 列一律 `400`——**這是刻意的守門，
     不是遺漏**：沒有走過 `delete_my_account()` RPC 的人不能直接打這支端點刪掉
     自己的帳號（繞過 RPC 的唯一 owner 守門、`LS050` 轉移檢查等資料面安全檢查）。
  4.（**第一道防線**，merge-review R1 B1／M1）以 `service_role` 呼叫
     `public.finalize_account_deletion(p_user)`（只授權 `service_role` 執行的
     SECURITY DEFINER RPC，見下方「`finalize_account_deletion`」段落）——刪除
     `auth.users` 前重跑一次資料面清理。**排在撤銷之前**（R3 N5）：撤銷是不可逆
     的第三方動作，finalize 卻可能因暫時性競態失敗（見下方「N1：40P01 重試
     契約」），不該讓不可逆動作搶在可能失敗的步驟之前執行。失敗 → `500`（一般
     失敗）或 `503`（已知的暫時性競態，見下方契約）；兩種情況都 fail loud，
     **不**繼續往下走撤銷／刪除。原始錯誤只進 `console.error`（R3 N2），回應
     body 一律固定文案 `{"error": "deletion_failed", "stage": "finalize"}`
     （或 503 時 `{"error": "deletion_temporarily_unavailable", "stage":
     "finalize"}`）——不外洩資料庫內部訊息（可能含其他家庭的 UUID）。
  5. 撤銷步驟（見下方「Apple／Google token 撤銷」）：best-effort、平行送出
     （`Promise.all`，R2 minor-2），任何失敗或 env／token 缺失都只記錄，**不會**
     讓整個請求失敗——帳號刪除是強制性的產品／法遵要求，第三方撤銷是盡力而為的
     附加動作，優先序不對等。每次呼叫記一行 `console.log`（user id ＋結果碼，
     不含 token／key／email，R2 minor-4——LS-132 隱私政策 §8 的撤銷承諾要能舉證）。
  6. 呼叫 GoTrue admin API `deleteUser(uid)`（同樣記一行 `console.log`，R2
     minor-4）。成功 → `200`（`profiles` 隨 `on delete cascade` 一併消失，見 §3
     `profiles`）。GoTrue 回報「使用者不存在」→ 視為已達成目的，`200`（見下方
     「冪等語意」）。其他失敗 → `500`（body 同上固定文案，`stage: "auth_delete"`，
     原始錯誤只進 `console.error`，R3 N2）。
- **`finalize_account_deletion(p_user uuid)`**（R2，`20260903115014_delete_account_edge_support.sql`）：
  只授權 `service_role` 執行的 SECURITY DEFINER RPC（`authenticated`／`anon`／
  `PUBLIC` 皆無 `EXECUTE`，見 `supabase/tests/60_default_privileges.sql` 白名單）。
  只在 `p_user` 的 `deletion_requested_at` 非 `NULL` 時才會執行，否則 `raise`
  （防誤呼叫刪除健康帳號的家庭關係）。語意：刪除 `p_user` 尚未處理的 pending
  `join_requests`；逐一處理 `p_user` 所屬的每個家庭——非唯一 owner 直接刪其
  `family_members` 列；唯一 owner 且家庭還有其他成員，把最早加入（`created_at`
  升冪）的其他成員升為 owner 後再刪自己那一列；唯一 owner 且沒有其他成員，整個
  家庭連同底下資料一併刪除（cascade）。全程對相關 `family_members`／`families`
  列 `FOR UPDATE` 鎖住（刻意不是 `FOR NO KEY UPDATE`——要與子表 INSERT 的 FK 檢查
  取的 `FOR KEY SHARE` 互斥，關閉 M1 指出的「標記與並行 INSERT」競態窗口）。這是
  「刪除一定成功」唯一不依賴「過渡期擋寫沒有漏洞」的防線——見下方「過渡期擋寫」
  與 migration 檔頭「R2」段落的完整訂正紀錄。
  - **N1：40P01 重試契約**（merge-review R2，R3 訂正）：取鎖順序**先
    `family_members` 後 `families`**，對齊既有 `private.enforce_family_has_owner()`
    的鎖序（DML 先自然鎖住它正在改的 `family_members` 列，AFTER STATEMENT trigger
    才對 `families` 取 `FOR NO KEY UPDATE`）——R2 版本鎖序相反，reviewer 雙連線
    實測到 `40P01 deadlock detected`（同家庭有另一位成員的角色／`can_upload`
    異動同時發生時）。R3 訂正後仍有一般性的鎖等待窗口（不是死鎖，Postgres 不需要
    自動偵測介入），且極端情況下仍可能與其他路徑撞出新的死鎖形狀——**EF 對
    `40P01` 自動重試一次**（`index.ts` 的 `finalizeAccountDeletion`）：Postgres
    偵測死鎖後自動回滾其中一邊、無資料損毀，重試幾乎必定收斂（`finalize_account_deletion`
    本身冪等、守門仍成立）。若重試後仍是 `40P01`，Edge Function 回 `503`
    （`deletion_temporarily_unavailable`）而不是泛用的 `500`——呼叫端收到 `503`
    可安全地整個重新呼叫本端點一次（不需要退避等待，Postgres 的死鎖偵測是
    毫秒級的，衝突視窗極窄）。
- **過渡期擋寫（第二道防線，縱深防禦）**：`deletion_requested_at` 非 `NULL` 時，
  `families`／`media`／`diaries`／`albums`／`children`／`comments`／
  `join_requests` 的 `INSERT` 與 `family_members` 的 `INSERT`／
  `UPDATE OF role, user_id` 一律拒絕（`LS051`）。`family_members`／
  `join_requests` 的 guard 查的是**被寫入的人**（`NEW.user_id`／
  `NEW.applicant_id`），不是操作者的 `auth.uid()`——這是 R2 對 merge-review R1
  B1 的訂正：R1 版本查 `auth.uid()`，擋不住「健康的 owner 核准一個過渡期申請人」
  或「健康的 owner 把過渡期成員升成 owner」這兩條路（見 migration 檔頭）。
- **冪等語意**：正常情況下呼叫端只會呼叫一次；若因網路重試等原因重複呼叫：
  - 第一次呼叫已成功刪除 `auth.users` 之後的重複呼叫，帶的是同一把 JWT——這把 JWT
    在簽章／效期上可能仍然合法，但第 1 步的 `auth.getUser()` 會因為對應的使用者
    在 GoTrue 裡已經不存在而失敗，回應 `401`（明確的 4xx，不是 `500`；呼叫端不需要
    也不應該把這個 `401` 當成「刪除失敗」重試，帳號其實已經刪除完成）。
  - 若因為某種原因 `auth.getUser()` 仍能換回使用者（例如刪除卡在 GoTrue admin API
    呼叫失敗、`profiles` 已標記但 `auth.users` 還在），第 4 步的 `deleteUser` 再次
    呼叫是安全的——GoTrue 的刪除本身是冪等操作，回應 `200`。
  - 兩種情況都不會是「靜默什麼都沒發生的 2xx」或未分類的例外，呼叫端可以直接用
    狀態碼判斷是否需要提示使用者重試。
- **錯誤回應格式**（R3 訂正，merge-review R2 N2）：`400`／`401`／`405` 三種前置
  條件失敗回 `{"error": "<簡短訊息>"}`（不含使用者資料，本來就安全）；`500`／
  `503`（finalize 或 deleteAuthUser 的實際失敗）一律回固定文案
  `{"error": "deletion_failed" | "deletion_temporarily_unavailable", "stage":
  "finalize" | "auth_delete"}`——**不含原始錯誤訊息**：GoTrue／Postgres 的原始
  錯誤可能夾帶其他家庭的 UUID 或內部 SQL 片段（merge-review R2 N1 死鎖情境下的
  實測例子），這是隱私優先產品，HTTP 回應不該外洩資料庫內部細節；原始錯誤只進
  `console.error`（伺服器端稽核用）。沒有使用 `LSnnn` 自訂碼（這支端點不經
  PostgREST，`LSnnn` 是 Postgres `SQLSTATE`，不適用於 Deno 端直接回傳的 HTTP
  錯誤）——呼叫端依 HTTP 狀態碼＋`stage` 分流：`400`＝前置條件不滿足、`401`＝
  JWT 無效或使用者已不存在、`405`＝method 錯誤、`500`＝伺服器端失敗（一般不建議
  自動重試）、`503`＝已知的暫時性競態（可安全立即重試整個請求一次，見上方
  「N1：40P01 重試契約」）。
- **Apple／Google token 撤銷**（LS-132 隱私政策 §8 承諾；LS-151 範圍）：
  - Apple：`POST https://appleid.apple.com/auth/revoke`，帶 `signal:
    AbortSignal.timeout(5000)`（R2 M2——Deno 的 `fetch` 預設沒有逾時上限，黑洞
    連線會讓 `deleteAuthUser()` 永遠不被呼叫，違反下面「不會因此擋下帳號刪除」
    的承諾；逾時後落進既有的 catch，跟其他 fetch 失敗一視同仁地當成
    best-effort 失敗）。需要 env `APPLE_CLIENT_ID`／`APPLE_CLIENT_SECRET`
    （兩者皆缺其一即跳過，**不會**因此擋下帳號刪除）與該使用者 Apple identity
    已存的 provider token（`auth.getUser`／`admin.getUserById` 回傳的
    `identities` 陣列裡找 `provider === 'apple'`）——**已知限制（如實揭露）**：
    本專案目前沒有在登入時保存 Apple 的 provider refresh token（Supabase 預設
    不落地存這個值，需要另外設計登入流程才能取得可撤銷的 token），因此這個
    分支在**目前**的資料下幾乎必定落在「找不到 token，跳過」——程式碼路徑與
    env 判斷都已到位、可單元測試（見
    `supabase/functions/delete-account/handler.test.ts`），但要讓這支撤銷真正
    發生效果，需要另開票在登入流程保存 Apple provider token，且真正打這支端點
    需要 LS-8（Apple Developer Program 付費帳號）到位後才能在真機驗證——本票
    未做真機驗證，見 handoff。撤銷結果（成功／失敗／略過）記一行
    `console.log`（R2 minor-4，user id ＋結果碼，不含 token／key／email）。
  - Google：`POST https://oauth2.googleapis.com/revoke`，同樣帶
    `signal: AbortSignal.timeout(5000)`（R2 M2），不需要 client secret
    （Google 的 token revoke 端點只吃 `token` 參數），一樣要求該使用者
    `auth.identities` 有 `provider === 'google'` 且找得到 provider token 才會
    真的呼叫；同樣**已知限制**：目前沒有保存 Google provider token，多半落在
    「找不到 token，跳過」，程式碼路徑可單元測試但未經真實 Google 帳號驗證。
  - Apple／Google 兩支撤銷平行送出（`Promise.all`，R2 minor-2），不互相等待。
- **本機測試**：`supabase/functions/delete-account/handler.test.ts`（Deno 內建
  `Deno.test`，注入 fake `fetch`／fake deps，不需要跑 `supabase functions serve`）
  ——`deno test`。若要跑完整整合測試（真的打本機 Supabase Auth／Storage），需要
  `bash scripts/ops/supabase-lock.sh -- supabase functions serve`（經 lock，容器
  共用），本票未建置這套治具（同 LS-153 `purge-storage` 的既有先例：本機開發環境
  沒有 Deno Edge Runtime 的整合測試環境），只有 Deno 單元測試＋人工 code review。
- **已知限制**：`index.ts` 的 `buildProdDeps()`——`auth.getUser()`／
  `admin.getUserById()`／`admin.deleteUser()`／`rpc("finalize_account_deletion")`
  的實際接線，以及 `deleteAuthUser` 冪等判斷式（`error.status === 404 ||
  /not.?found/i.test(...)`）——沒有單元測試覆蓋（R2 minor-9）。`handler.test.ts`
  的測試測的是「收到已算好的 `notFound`／`ok` 之後 `handleRequest` 怎麼做」，
  不是「怎麼算出這些值」；這段接線只能靠人工 code review 與（將來若建置）
  `supabase functions serve` 整合測試補上。
- **部署**（正式站，orchestrator 依 LS-78 授權狀態執行，不在本票落地範圍）：
  ```
  supabase functions deploy delete-account --project-ref mzkkkzbiejgvhwjyiokf
  ```
  另需在 Dashboard／CLI 設定 `APPLE_CLIENT_ID`／`APPLE_CLIENT_SECRET`（若要讓
  Apple 撤銷真的生效，且需搭配上述「保存 provider token」的後續票）；
  `SUPABASE_URL`／`SUPABASE_ANON_KEY`／`SUPABASE_SECRET_KEYS`／
  `SUPABASE_SERVICE_ROLE_KEY` 由 Supabase 平台在每個 Edge Function 執行環境
  自動注入，不需要另外設定（LS-196：admin client 改用 `resolveSecretKey()`
  解析出的金鑰；這支端點的使用者 JWT 驗證路徑與 `verify_jwt` 現狀不動）。

### `push-dispatch`（LS-172，LS-22 後端子票）

推播發送——消化 `notification_events` 待送佇列（§3；LS-58 資料面），彙總成一則則
長輩可讀的中文文案，呼叫 APNs。**只做後端**：不含 iOS 端 APNs 授權／
`register_device_token` 呼叫／通知設定 UI（LS-22 UI 子票）、不含 APNs 正式金鑰與
正式站部署（待 LS-8）、不含重試佇列／死信、不含 Email 摘要。

- **路徑**：`POST {SUPABASE_URL}/functions/v1/push-dispatch`。其他 HTTP method 一律
  `405`（同 `delete-account`／`purge-storage` 既有慣例）。
- **鑑權**：比照 `purge-storage`（不是 `delete-account` 的使用者 JWT 模式），
  這支端點設計給排程呼叫，不是給 app client 用的公開端點。**LS-196 訂正**：
  原本直接比對 `Authorization: Bearer <token>` 是否等於 `SUPABASE_SERVICE_ROLE_KEY`
  本身這條守門，與 `purge-storage` 同型地在正式站無法通過（`SUPABASE_SERVICE_ROLE_KEY`
  執行期注入值已非 legacy service_role JWT，見上方「呼叫方式」段與 §6
  `purge-storage` 的完整背景）——改用 `supabase/functions/_shared/keys.ts` 的
  `isAuthorizedServiceCall()`：`apikey` header 等於任一 `SUPABASE_SECRET_KEYS`
  值（新式 key），或（過渡）`Authorization: Bearer` 等於
  `SUPABASE_SERVICE_ROLE_KEY`（legacy）；`supabase/config.toml` 加
  `[functions.push-dispatch] verify_jwt = false`。**常數時間比對**：
  `_shared/keys.ts` 的 `timingSafeEqual()`（原本在 `handler.ts` 本機定義，
  LS-196 搬到共用 helper，purge-storage 同型）不論兩個字串是否等長、哪個位置
  先出現差異，都逐位元組跑完整輪比較才判斷，耗時只跟兩個字串的最大長度有關
  ——原本的 `!==` 是逐字元短路比較，理論上可被拿來做 timing attack 猜出正確的
  金鑰。
- **呼叫時機**：設計給排程（`pg_cron`＋`pg_net`，或 Supabase 原生 Scheduled Edge
  Function）定期呼叫。**排程由 migration `20261010185810_push_dispatch_cron.sql`
  建立（LS-395）；正式站部署步驟見下方「排程」段與 LS-395**——LS-172 當時只記載清單、
  不建立排程，那段「沒有任何東西會觸發」的狀態到 LS-395 部署完成為止。
- **處理流程**（R2 依 merge-reviewer m1 改成批次＋有上限併發＋時間預算，見下方
  「批次取件、併發送出與時間預算」段的完整取捨）：
  1. 非 `POST` → `405`。
  2. `SUPABASE_SECRET_KEYS`／`SUPABASE_SERVICE_ROLE_KEY` 皆未設定（部署設定
     缺失，`resolveSecretKey()` 解不出任何金鑰）→ `500`（fail loud，同既有 EF
     慣例；這兩個變數由 Supabase 平台自動注入，缺失代表部署本身有問題）。
  3. `apikey` 不等於任一 `SUPABASE_SECRET_KEYS` 值、且 `Authorization: Bearer`
     也不等於 `SUPABASE_SERVICE_ROLE_KEY`（`isAuthorizedServiceCall()` 判否）
     → `401`。
  4. 迴圈：**開始每一批之前**先檢查時間預算（見下方段落），預算將盡就停止（不再
     claim 新批次，`stopped_early: true`）；否則呼叫 `claim_notification_events()`
     （每輪 `p_limit=50`）取待送事件，直到回傳空批次或達安全上限
     `MAX_BATCHES=20`（20 × 50 = 1000 筆／次 invocation，比照 `purge-storage`
     的分段 dequeue 寫法）。
  5. 一次呼叫 `notification_recipients(p_event_ids)`（批次版，傳整批剛 claim 到的
     event id 陣列）取得這整批事件的對象＋其 device token 展開列，依 `event_id`
     分組，逐事件用下方「文案彙總矩陣」組出**一則**訊息（批次上傳只發一則彙總，
     不展開成多則——呼應 `docs/PLAN.md` 推播段「批次上傳 50 張照片要合併成一則」的
     取捨），展開成一份 token×文案的送出工作清單，用有上限的併發（預設 8）送出。
  6. APNs 回報 `410 Unregistered` 或 `400 BadDeviceToken` → 刪除該筆
     `device_tokens`（見下方「失效 token 處理」）。APNs 回報 `403
     ExpiredProviderToken` → 重簽 JWT 後重試一次（見下方 ApnsProvider 段）。其他
     錯誤只記 `console.log`，不重試、不刪 token。
  7. 回應（`200`，或部分失敗時仍 `200`——沒有部分成功／失敗的 HTTP 狀態碼區分，
     呼叫端看 body 裡的計數）：
     ```json
     {"claimed": 12, "recipients": 18, "sent": 16, "failed": 1, "tokens_removed": 1, "stopped_early": false}
     ```
     未預期例外 → `500`，body 固定文案 `{"error": "push_dispatch_failed"}`，原始
     錯誤只進 `console.error`（同 `delete-account` 既有慣例，不外洩資料庫內部訊息）。

- **`public.claim_notification_events(p_limit integer default 50) -> table(id uuid,
  family_id uuid, kind notification_kind, target_type content_target_type,
  target_id uuid, actor_id uuid, actor_display_name text, event_count integer,
  occurred_at timestamptz)`**（`20260904095205_push_dispatch.sql`）：
  service_role-only、`SECURITY DEFINER`。**票文字面寫的是 `private.
  claim_notification_events`，落地時改放 `public` schema**——這不是隨意偏離：
  `supabase/config.toml` 的 `[api] schemas = ["public", "graphql_public"]` 只把
  這兩個 schema 掛上 `/rest/v1/` 端點，`private` schema 完全不可見，Edge Function
  用 `supabase-js` 的 `.rpc()` 呼叫 `private.` 函式會直接拿到「函式不存在」；既有的
  `private.purge_expired()`／`private.record_notification_event()` 能留在
  `private`，是因為呼叫方分別是 `pg_cron`（直接 SQL）與同一交易內的 trigger，都不
  經過 PostgREST。授權邊界不靠 schema 名字，靠 GRANT／REVOKE（同
  `finalize_account_deletion`／`purge_storage_queue_mark_failed` 的既有形狀：
  `public` schema、但 `authenticated`／`anon` 皆無 `EXECUTE`，只有 `service_role`
  可執行，見 `supabase/tests/60_default_privileges.sql` §8 白名單）。
  - **語意（先 claim 再送，冪等鎖）**：`sent_at IS NULL AND occurred_at < now() -
    interval '5 minutes'`（5 分鐘滾動視窗已穩定，見 §3）才會被選中；同一句 SQL
    內用 `UPDATE ... FROM (SELECT ... FOR UPDATE SKIP LOCKED) ... RETURNING`
    標記 `sent_at = now()` 並回傳——`FOR UPDATE SKIP LOCKED` 保證多個並發呼叫互不
    重疊。**「漏送不重送」的取捨完整說明見 §3 `notification_events` 的
    `sent_at` 段**：這裡標記之後即使 `push-dispatch` 之後送出失敗，也不會回滾，
    寧可漏送不重送。
  - `actor_display_name` 已在 SQL 端 `COALESCE(display_name, '家人')` 算好——
    `actor_id` 為 `NULL`（觸發者帳號之後被硬刪，`notification_events.actor_id`
    的 FK 是 `on delete set null`）時 fallback「家人」；`profiles.display_name`
    依既有 schema 保證非空（見 §3 `profiles`），這個 fallback 只在 `actor_id`
    本身是 `NULL` 時才會用到。
  - `p_limit` 夾在 `[1, 500]`（`least(greatest(coalesce(p_limit, 50), 1), 500)`，
    同 `list_comments` 既有夾定慣例）。

- **`public.notification_recipients(p_event_ids uuid[]) -> table(event_id uuid,
  user_id uuid, token text, platform device_platform)`**（同一支 migration；
  **批次簽章（merge-reviewer LS-172 R2 m1）**——`push-dispatch` 一次要處理一整批
  claimed 事件，這支函式直接吃一批 `p_event_ids`、回傳列多帶 `event_id` 供呼叫端
  把收件人分回各自所屬的事件，不是逐事件各打一次（不必要的 round trip）。這支
  migration 檔在本 PR 落地前從未併入任何分支、也從未部署到任何環境，函式因此從
  一開始就直接定義成這個最終的批次形狀，不透過「先建單一事件版本、後續再
  `DROP FUNCTION` 改簽章」的兩階段寫法——那樣會被 `migration-breaking-check.sh`
  判成 DESTRUCTIVE（需要人工核可），但這支函式的簽章根本沒有任何外部依賴需要
  相容，兩階段寫法只是徒增一次不必要的核可步驟）：
  service_role-only、`SECURITY DEFINER`，同上理由放 `public` schema。回傳每個
  event_id 所屬家庭成員 × 其 `device_tokens` 的展開列（一人多裝置會有多列，
  `push-dispatch` 逐列即逐 token 發送），扣除：
  - **actor 本人**——自己觸發的事件不通知自己。
  - **封鎖了 actor 的成員**——`blocked_users` 是單向、限同家庭
    （`(family_id, blocker_id, blocked_id)`，見 §3「`content_reports` /
    `blocked_users`」）：`blocker_id = 該成員, blocked_id = actor_id, family_id =
    該事件的家庭` 存在即排除。
  - **沒有任何 `device_tokens` 的成員**——用 `JOIN`（非 `LEFT JOIN`）天生排除。
  - **已被停權的成員**（LS-179，`20260904212530_suspension_and_registrations.sql`
    重建本函式時加的 `pr.suspended_at is null`）——只排除成員本人被停權，不另判
    所屬家庭停權：家庭停權後該家庭的寫入已被 `enforce_not_suspended` trigger 擋下
    （§5 `LS053`），不會再產生新的 `notification_events`，這裡沒有需要重複判斷的
    路徑。
  - **`kind='report'` 時，只留 `family_members.role = 'owner'`**（LS-195，使用者
    2026-09-05 裁決「檢舉事件的推播通知只有 Owner」，銷 LS-96 池項
    `12e20e0c`）：其餘五種 kind（`comment`／`reaction`／`diary`／`album`／
    `media`）不受影響，仍廣播給全家庭成員（扣上述幾條既有排除條件）。這條規則
    跟 §10-B「檢舉內容本身只有 owner 讀得到」（`content_reports_select`
    policy）對齊——`notification_events` 這張表本身對 `authenticated` 沒有任何
    RLS policy 也沒有任何 table grant（見上方「`notification_events`」段），
    `claim_notification_events`／`notification_recipients` 兩支 RPC 也都只對
    `service_role` 開放 `EXECUTE`（無 `authenticated` grant），所以檢舉事件的
    列本來就不會透過任何既有讀取面外洩給非 owner 成員，本票不需要另外收緊
    RLS／grant。
  `actor_id` 為 `NULL` 時，「排除 actor 本人」與「排除封鎖 actor 的成員」這兩條
  規則天生都不會誤傷任何人（`NULL` 既不等於任何 `user_id`，也不會被任何
  `blocked_id` 條件命中）。`p_event_ids` 為 `NULL` 或空陣列、或某個 event_id
  不存在、或某個事件的 family_id 沒有任何符合條件的成員時，該 event_id 對應的
  列數就是 0（`= any('{}')`／`= any(NULL)` 天生不成立），不報錯（同
  `get_my_join_request()` 既有的「0 列＝空結果」慣例）。

- **批次取件、併發送出與時間預算（LS-172 R2，merge-reviewer m1）**：
  `handler.ts` 的 `runDispatch()` 迴圈——每一輪：批次 claim（`batchLimit=50`）
  → 一次批次呼叫 `notification_recipients()` 取整批對象 → 依 `deps.concurrency`
  （預設 8）有上限併發送出。
  - **時間預算與「不能已 claim 但沒送」這條不變量**：時間預算（`deps.
    timeBudgetMs`，`index.ts` 設 60 秒——**這是刻意保守的猜測值，不是任何
    Supabase／Deno Deploy 官方文件證實過的執行時間上限**，本票沒有查證到權威
    數字，選一個明顯遠低於典型 serverless 逾時的值當安全邊際）只在**開始下一批
    之前**檢查；一旦一批事件被 claim（`sent_at` 已標記），這批**一定會完整跑
    完**，不會半途中止——這是結構性保證，不是估算。時間預算耗盡時停止 claim
    新批次，回應帶 `stopped_early: true`。
  - **為什麼選這個設計、不是動態依剩餘時間縮小 claim 批次大小**：reviewer 原本的
    描述是「把 claim 的批次大小縮到時間預算內確定送得完」，字面上更接近「依剩餘
    時間動態估算下一批能 claim 幾筆」（自適應調整）。這裡選了更簡單的版本
    ——固定的保守批次大小＋批次間檢查——因為它已經用結構性保證（不是機率估算）
    滿足了 reviewer 真正在意的不變量，而自適應版本需要額外的校準邏輯（冷啟動沒有
    歷史數據可用）、複雜度明顯更高，換來的好處只是「單一批次的耗時更貼近預算」，
    對這個不變量本身沒有增益。
  - **殘餘風險與其在這個產品規模下可接受的理由**：固定批次大小沒有消除「單一批次
    本身耗時異常久」的風險（例如某個家庭成員數特別多，扇出的收件人特別多，讓
    這一批的併發送出耗時遠超預期）——`docs/PLAN.md` 的產品定位是**私密家庭相簿**，
    網域模型天生是小規模（一個家庭，不是企業級大量收件人的廣播系統），這個殘餘
    風險在現階段的實際邊界下可以忽略。**若日後產品假設改變**（例如支援多家庭
    批次廣播、或家庭規模上限大幅提高），這裡的設計前提需要重新評估，屆時應考慮
    改用批次大小依剩餘時間動態估算的版本。

- **文案彙總矩陣**（繁中、長輩可讀；`supabase/functions/push-dispatch/handler.ts`
  的 `buildMessageBody()`，依 `kind × event_count × target_type` 生成，目標標籤
  `diary→日記／album→相簿／media→照片／comment→留言`；`family` 標籤存在只是讓
  `Record<ContentTargetType, string>` 保持窮舉，`kind='media'` 的訊息不透過
  標籤組字，見下）：

  | kind | event_count = 1 | event_count > 1 |
  |---|---|---|
  | `comment`（LS-219 依 LS-177 矩陣定案） | 「{actor}在你的{標籤}留言了」（例：「阿嬤在你的日記留言了」） | 「你的{標籤}收到了 {N} 則新留言」（LS-219 R2 M1：不指名、不宣稱人數，只引用 event_count） |
  | `reaction`（LS-219 依 LS-177 矩陣定案） | 「{actor}按了愛心」（不含目標標籤） | 「你的{標籤}收到了 {N} 個愛心」（LS-219 R2 M1，同上） |
  | `diary`（LS-219 依 LS-177 矩陣定案） | 「{actor}新增了一則日記」 | 「家人新增了 {N} 則日記」（防禦性分支，見下；LS-219 R2 M1：無法確認多筆事件是否同一人，改用固定文字「家人」，不沿用 actor） |
  | `album`（LS-219 依 LS-177 矩陣定案，量詞補「一本」） | 「{actor}新增了一本相簿」 | 「家人新增了 {N} 本相簿」（防禦性分支，見下；LS-219 R2 M1，同上） |
  | `media`（LS-175） | 「{actor}新增了一張照片」 | 「{actor}新增了 {N} 張照片」（例：「爸爸新增了 50 張照片」，票文原始範例；未受 LS-219 R2 M1 影響——`media` 的 `event_count` 本來就只用來組數字，從未宣稱人數） |
  | `report`（LS-175 R2 落地，LS-219 依 LS-189 0905 補註／LS-195 R1 N1 改為定案文案） | 「家庭裡有一{量詞}{標籤}被檢舉，請前往處理」（量詞依 target_type：張／本／則，LS-219 R2 m1） | 「家庭裡有 {N} {量詞}{標籤}被檢舉，請前往處理」 |

  **LS-219 R2（merge-review R1 M1）多則文案的鐵律**：`event_count` 是合併後的
  事件筆數，不是去重後的人數——`claim_notification_events()`／
  `notification_recipients()` 都沒有「這批事件實際上有幾個不同的人觸發」這個
  訊號（`actor_display_name` 只是 COALESCE 過的「最新一次觸發者」單一姓名）。
  R1 初版 `comment`／`reaction` 的多則文案曾寫成「{actor}等 {N} 人…」，把
  `event_count` 誤當成人數，是「文案宣稱資料給不出來的東西」；R2 改回不宣稱
  人數的句型，`diary`／`album` 的防禦性多則分支也一併改用固定文字「家人」（不
  沿用 actor，因為無法確認合併的多筆事件是否同一人觸發）。distinct actor 計數
  已記入 LS-96 池，另票評估——本票不動 SQL、不加欄位。**與 LS-177 稿 Notes
  矩陣的多則例句不同：稿面例句假設有人數計數，實作以事件數為準（LS-219 R1
  M1）**。

  `actor` 取 `claim_notification_events()` 已 `COALESCE` 過的
  `actor_display_name`（`NULL` fallback「家人」）——`report` 完全不用到
  `actor`（連 event_count=1 也不用）；`diary`／`album` 的防禦性多則分支
  （event_count>1，見上）也不使用 actor，改用固定文字「家人」，但兩者
  event_count=1 的單則形式仍使用 actor。`report_content()`（LS-149）寫入的
  `actor_id` 是檢舉人，不是被檢舉內容的作者，沿用 `comment`／`reaction` 那種
  「{actor} 對你的 xxx 做了什麼」句型會讓收件人誤以為檢舉人在跟自己互動；
  `target_type` 用被檢舉內容原本的類型（`album`／`media`／`diary`／
  `comment`），量詞依類型不同（張／本／則，`REPORT_TARGET_LABEL`，LS-219 R2
  m1），不能沿用 `TARGET_LABEL` 配單一固定量詞。
  這段文案**原是 LS-175 落地時的中性 fallback**——`report` 事件從 LS-149 落地起
  就會寫進 `notification_events`，但 `push-dispatch`（LS-172）當時的型別守門
  （`isNotificationKind`／`isContentTargetType`）沒有涵蓋它，若被 claim 到會讓
  **整批**（不只 report 那幾筆）被判定失敗、SQL 面卻已標記 `sent_at`＝永久漏送
  （LS-96 池項 `841d97da`，merge-review R1 於 PR #284 覆核成立並裁定本票直接
  補）；當時只補到「不再整批漏送」，文案是否要重寫留給後續票。**LS-219 依
  LS-189 0905 補註（LS-195 R1 N1：「只推給 owner」之後原文語意錯）改為產品
  定案文案**，收件人只給 owner 已由 LS-195 定案，見上方
  `notification_recipients` 段的 `kind='report'` 收件人規則。

  **已知、刻意的規格分歧（票文字面 vs. 實際可用資料，`album`／`diary` 兩個既有
  kind，LS-172 落地時的記錄）**：票文給的範例把 `album` kind 對應到「爸爸新增了
  50 張照片」，但 `album` kind 只在**建立相簿本身**時觸發
  （`private.notify_album_created()`，見
  `20260825020000_comments_reactions_notifications.sql` §3），`target_id` 是每本
  相簿自己的 id——不同相簿天生無法合併（合併鍵含 `target_id`），`event_count`
  對這個 kind 在目前的 trigger 設計下**恆為 1**。這裡不虛構一個資料庫給不出來的
  數字，`album` 訊息改成不帶張數；`event_count > 1` 是防禦性分支（今天的 trigger
  設計下不會發生，日後若 schema 演進出「批次建立多本相簿合併通知」的需求，這個
  分支已經存在）。`diary` kind 同理。

  **LS-175 起，「批次上傳 50 張照片合併成一則」這個票文原始範例已經有真正的
  `kind='media'` 事件可用**（`media` 表自己的 `AFTER INSERT` trigger，見 §3
  「`media` 來源（LS-175）」）——`target_type` 恆為 `'family'`，不是所屬相簿／
  日記（結構性理由同上：`media` 表沒有 album_id／diary_id，trigger 觸發當下
  這批照片會不會、會掛進哪個相簿／日記這個資訊還不存在），所以
  `buildMessageBody()` 的 `media` 分支不使用 `TARGET_LABEL` 組出「在你的 xxx」
  這種子句，訊息本身就是完整句子。

- **失效 token 處理**（APNs 回 `410 Unregistered` 或 `400 BadDeviceToken`）：
  `push-dispatch` 直接 `DELETE FROM device_tokens WHERE token = $1`（`service_role`
  的欄位級 `SELECT (token)` ＋整表 `DELETE` grant，見
  `20260904095205_push_dispatch.sql` 檔頭第 4 段——**本機實測踩出的洞**：純
  `GRANT DELETE` 不夠，PostgreSQL 對帶 `WHERE` 條件的 `DELETE` 要求呼叫者對
  `WHERE` 子句引用到的欄位也要有 `SELECT` 權限，否則撞
  `permission denied for table device_tokens`）。其他錯誤（`BadTopic`／
  `TopicDisallowed` 等，`403 ExpiredProviderToken` 除外——見下方 ApnsProvider
  段的重簽重試）只記 log，不刪 token、不重試——那些是設定或憑證問題，不是
  「這支裝置不會再收到通知」。
  - **DELETE 真的刪到東西 vs. 該列本來就不存在（LS-172 R2，merge-reviewer
    i2）**：`index.ts` 的 `removeDeviceToken()` 在 `.delete()` 後接
    `.select("token")`——要求 PostgREST 用 `Prefer: return=representation`
    回傳實際被刪掉的列，藉此分辨「真的刪到東西」（回傳陣列長度 > 0）跟「該列
    本來就不存在」（DELETE 本身仍然成功，只是沒有列被刪，不是錯誤）。只請求
    `token` 這一欄，對齊上面欄位級 `select (token)` 的 grant——`.select()`
    預設的 `*` 會要求整表 SELECT 權限，撞 permission denied。
  - **`tokensRemoved` 計數只在真的刪到列時才累加、同一 token 同批次去重
    （LS-172 R2，merge-reviewer m2）**：`handler.ts` 的 `runDispatch` 用一個
    `Set<string>` 記錄本次 invocation 內已經處理過的 token——同一個 token 若是
    兩個不同事件的共同收件人（同一支裝置對兩篇日記都是收件人，剛好都判定失效），
    只會被 `DELETE` 一次、只計數一次。去重的「先佔位再 await」寫法（`Set.add()`
    緊接在 `Set.has()` 檢查之後、中間沒有任何 `await`）是有上限併發下避免同一個
    token 被兩個並發中的 job 都判定成「還沒刪過」而重複計數的關鍵——check-then-set
    在 JS 單執行緒下是原子的。

- **`ApnsProvider` 介面與五個 secrets**
  （`supabase/functions/push-dispatch/apns.ts`）：token-based auth（ES256 JWT，
  Web Crypto `crypto.subtle` 簽章，不需要額外套件）＋ HTTP/2（Deno 的 `fetch` 對
  HTTPS 端點自動協商 h2；APNs 的 HTTP/1.1 端點已於 2021 年除役，只接受
  HTTP/2）。需要以 `supabase secrets set` 設定五個 EF secrets：
  `APNS_TEAM_ID`／`APNS_KEY_ID`／`APNS_P8`（`.p8` 私鑰全文，PEM 格式，含
  `BEGIN`/`END` 行）／`APNS_BUNDLE_ID`／`APNS_ENV`（`"production"`；其他值皆視為
  sandbox，`https://api.sandbox.push.apple.com`——sandbox 是安全預設，不會因為
  忘記設定而誤打正式站）。**缺任一個立即在建構時丟出例外（fail loud，不送）**——
  在模組層級（`index.ts`）呼叫，isolate 冷啟動就會直接失敗，不會等到收到請求才
  發現、更不會悄悄降級成「不送」。
  - **JWT 過期處理（LS-172 R2，merge-reviewer M1）**：JWT 在同一個 provider
    實例內重複使用，不是每次 `send()` 都重簽（Apple 建議同一把 token 在效期內
    ——最長 1 小時——重複使用）。`index.ts` 把 `apnsProvider` 建在**模組層級**，
    同一個 isolate 存活期間的所有請求共用同一個實例，isolate 保持溫熱可以遠遠
    超過 1 小時——原本的實作誤以為「下一次 invocation 是全新的 provider 實例，
    天然過期」，這個假設與 index.ts 的實際建構方式矛盾，過期後每次 `send()` 都
    會收到 APNs `403 ExpiredProviderToken`，而 `push-dispatch` 是「先 claim 再
    送、送失敗不回滾」的語意（見上），代表過期後會是**永久漏送、無告警**。
    修法兩層：(a) 記錄簽發時間，超過 45 分鐘（保守值，留在 Apple 1 小時上限之前）
    就重簽；(b) 保底：即使 45 分鐘的估計不準，收到 `403 ExpiredProviderToken`
    時當場重簽一次並重試一次（不是無限重試，其他錯誤不觸發這個重試）。
- **FCM（Android）provider（LS-473，Android 前置 A5）**
  （`supabase/functions/push-dispatch/fcm.ts`）：`buildRealFcmProvider({serviceAccountJson, fetch})`
  實作與 `ApnsProvider` 同一個 `PushProvider` 介面（`handler.ts`；`ApnsProvider` 為其別名）。
  - **平台分流**：`handler.ts` 依 `notification_recipients()` 回傳的 `platform` 選
    provider——`ios` → `apnsProvider`，`android` → `fcmProvider`；`device_tokens.platform`
    欄自初始 schema 就存在（`device_platform` enum），LS-473 只為 enum 加 `android` 值，
    **不新增欄位、不改 RPC**（票文原假設的 `apns|fcm` 字串未採用：值域是「裝置平台」而非
    「推播服務」，provider 由 handler 決定）。既有列與 iOS 既有呼叫全是 `ios`，APNs 路徑行為不變。
    兩 provider 共用同一組併發 worker（`concurrency`）與時間預算；其他 platform 值（理論上不會
    出現）計 `failed` 並記 log，不誤送 APNs。
  - **secret**：`FCM_SERVICE_ACCOUNT`＝Firebase service account JSON 的**整份字串**
    （含 `client_email`／`private_key`／`project_id`）。流程：RS256 JWT（scope
    `firebase.messaging`）→ `https://oauth2.googleapis.com/token` 換 access token
    （快取 50 分鐘；併發 `send()` 共用同一次交換；交換失敗不快取；`401` 時強制重換並重試一次）
    → `POST https://fcm.googleapis.com/v1/projects/<project_id>/messages:send`。每次 fetch 帶
    10 秒 `AbortSignal.timeout`。
  - **缺值行為**：`FCM_SERVICE_ACCOUNT` 缺或格式不對時，`index.ts` 冷啟動只 `console.error`
    一次、**不讓 isolate 失敗**（否則連 iOS 的 APNs 推播一起拖垮）；之後每個 `android`
    收件者計入 `failed` 並 log「FCM 未設定」，**不刪 token**、不影響 `ios` 批次。
    `PUSH_DISPATCH_PROVIDER=stub` 時兩平台共用同一個 `StubApnsProvider`。
  - **失效 token 判定（比 APNs 窄，刻意）**：只有 `404` 且 `error.details[].errorCode ==
    "UNREGISTERED"`，或 `400 INVALID_ARGUMENT` 且訊息指明 registration token，才回
    `invalidToken` → 走同一條 `removeDeviceToken` 路徑。單看 `404` 不夠：`project_id` 設錯時
    所有送出都是 `404`，會把全部 token 刪光；其餘 4xx/5xx 一律 `failed`、只記 log。
  - **部署（需使用者當日 token `PROD-PUSH-APPROVED-BY-USER`，LS-78；本票不執行任何正式站命令）**：
    ```
    supabase db push --linked   # 1. migration 20261011063100（enum 加 android）
    supabase secrets set FCM_SERVICE_ACCOUNT="$(cat ~/.secrets/<service-account>.json)" --project-ref mzkkkzbiejgvhwjyiokf
    supabase functions deploy push-dispatch --project-ref mzkkkzbiejgvhwjyiokf
    ```
    順序：先 `db push`（enum 值要先存在，Android 才註冊得了 `android`）；secrets 與 functions
    deploy 順序可互換，但兩者都完成後 Android token 才會真的送出。未做後兩步時行為同「缺值」。
  - **未端到端驗證**：沒有對真正的 Google 伺服器送過（需要 Firebase 專案與 Android client 註冊，A7
    之後）；JWT 簽章（RS256）與錯誤分類已用測試金鑰＋fake fetch 驗證（`fcm.test.ts`）。
- **`StubApnsProvider`**（`handler.ts`）：本機／CI 用，只記錄呼叫的
  `token`/`title`/`body`，不打真正的 APNs；可注入 `responder` callback 依 token
  回傳任意結果（含模擬 410，供測試驗證失效 token 清除路徑）。由環境變數
  `PUSH_DISPATCH_PROVIDER`（**非 secret**，純環境開關）選擇：明確設成 `"stub"`
  才用它；未設定或設成 `"apns"` 一律走真正的 APNs——「本機／CI 用 stub」必須是
  明確選擇，不是缺 APNs secrets 時的自動降級（那樣會讓「忘記設定正式 secrets」的
  部署錯誤被靜默吞掉）。
  - **`PUSH_DISPATCH_STUB_RESPONSE`（LS-96 池項 `531a0975`，非 secret，本機／CI
    測試開關，只在 `PUSH_DISPATCH_PROVIDER=stub` 時有意義）**：原本
    `StubApnsProvider()` 的 responder 只能在 deno 單元測試裡直接 construct
    `new StubApnsProvider(responder)` 才能注入 410／BadDeviceToken，`supabase
    functions serve` 起的真實 HTTP 端點沒有任何機制能讓 Stub E2E 驗到
    `tokens_removed`／`device_tokens` 刪列這條路徑（原本只能改用「打真正
    PostgREST DELETE」的等價驗證繞過去）。設成 `"410"` 時，`StubApnsProvider`
    對每一次 `send()` 呼叫都回傳失效 token（`invalidToken:true`），
    `runDispatch` 因此會真的呼叫 `removeDeviceToken()`。解析在
    `handler.ts` 的 `parseStubResponse`——**fail loud**：設了但不是 `"410"`
    就丟例外，不悄悄退回預設的 `ok:true`。未設定＝維持原本一律 `ok:true` 的
    行為。正式站部署不設定這個變數（只在 `PUSH_DISPATCH_PROVIDER=stub` 才有
    意義，正式站本來就不會設 `PUSH_DISPATCH_PROVIDER`）。
- **排程（LS-395 起由 migration 建立；部署步驟見 LS-395）**：
  `20261010185810_push_dispatch_cron.sql` 建立 pg_cron job
  `ls395-push-dispatch-every-minute`（`* * * * *`），指令是
  `select private.invoke_push_dispatch();`。該函式（security definer，`private`
  schema，不對外 grant）讀兩個 `vault` secret——`ls172_push_dispatch_url`（EF 完整
  URL，不寫死在 migration，否則本機／CI 的 cron 會打正式站）與
  `ls172_push_dispatch_secret_key`（新式 `sb_secret_…` default key，作 `apikey`
  header，見上方「鑑權」段與 §6 `purge-storage`）——再 `net.http_post(...,
  body := '{}', timeout_milliseconds := 60000)`（pg_net 預設 5000 ms，EF 時間預算
  60 秒；LS-196 R2 N1）。**任一 secret 缺就 `raise exception`**，該分鐘
  `cron.job_run_details` 記 failed、不發出請求（避免 `{"apikey": null}` 造成看似
  金鑰錯的 401）；本機／CI 不建 vault secret，cron 每分鐘記一筆 failed 屬預期。
  `pg_cron` 缺時 migration fail-soft（只留 NOTICE，同 `ls153-purge-expired-daily`）。
  非 BREAKING（只新增函式與 job）。

  **正式站部署清單（orchestrator 依 LS-78 授權執行；順序有意義，在已 `supabase link`
  的主 checkout 跑）**。排程一上線就開始 claim 事件，而 claim 後送失敗不回滾（寧可漏送不重送），
  所以 EF 與 secrets 必須先就緒，**最後才 `db push`**：
  ```bash
  # 1. vault secrets（金鑰值不離開 DB：複製既有 purge-storage 用的同一把 default key）
  supabase db query --linked "select vault.create_secret('https://mzkkkzbiejgvhwjyiokf.supabase.co/functions/v1/push-dispatch', 'ls172_push_dispatch_url', 'LS-395 push-dispatch cron URL');"
  supabase db query --linked "select vault.create_secret((select decrypted_secret from vault.decrypted_secrets where name = 'ls153_purge_storage_secret_key'), 'ls172_push_dispatch_secret_key', 'LS-395 push-dispatch cron apikey');"
  # 確認兩個都在、且 key 非 NULL（只印名稱與長度，不印值）
  supabase db query --linked "select name, length(decrypted_secret) as len from vault.decrypted_secrets where name in ('ls172_push_dispatch_url','ls172_push_dispatch_secret_key');"

  # 2. 部署 Edge Function（config.toml 已有 [functions.push-dispatch] verify_jwt = false）
  supabase functions deploy push-dispatch

  # 3. 五個 APNS_* secrets。APNS_ENV 不給預設值，必須依「範圍 4 實機驗收用的 build」二選一填入：
  #    - Xcode 直接灌版（現行 LittleSprout.entitlements aps-environment=development）→ sandbox
  #    - TestFlight／App Store 簽署的 build → production
  #    兩種 build 不能同時驗。填錯的後果無法自行復原：APNs 對每個 token 回 400 BadDeviceToken，
  #    push-dispatch 把它當失效 token 刪掉 device_tokens 那一列（apns.ts invalidToken → handler.ts
  #    removeDeviceToken）；改回正確值後仍收不到，因為 App 端 LS-217 的 UserDefaults 去重
  #    （PushDeviceTokenSubmissionRecord）認為「同 user＋同 token 已送過」不會重送，登出再登入也一樣，
  #    只能刪 App 重裝。EF 在全部送失敗時仍回 HTTP 200，prod-push-health.sh 只看 status_code，
  #    所以這種錯誤健康檢查會是綠的——務必做第 6 步的 content 檢查。
  supabase secrets set APNS_TEAM_ID=VWBQ67Y2L6 APNS_KEY_ID=LCL8V6H7U5 \
    APNS_BUNDLE_ID=com.clyeh.sproutday APNS_ENV=<sandbox|production>
  supabase secrets set "APNS_P8=$(cat /path/to/AuthKey_LCL8V6H7U5.p8)"
  supabase secrets list   # 只列名稱與 digest，確認五個 APNS_* 都在

  # 4. 歷史事件處理（緊接在第 5 步 db push 之前執行）。排程一上線第一分鐘就會 claim 所有
  #    sent_at is null 且 occurred_at 早於 5 分鐘的事件並推給成員（LS-172 起累積的歷史事件）。
  #    先看數量：
  supabase db query --linked "select count(*) as pending from public.notification_events where sent_at is null;"
  #    不想推舊事件就先標記已送（<部署當下 UTC> 填執行當下的 UTC 時間，例如 2026-10-11T04:00:00Z；
  #    晚於此時間才產生的事件不受影響）。是否標記由 orchestrator 決定：
  supabase db query --linked "update public.notification_events set sent_at = now() where sent_at is null and created_at < '<部署當下 UTC>';"

  # 5. 最後才上排程 migration（排程一上線即開始 claim）
  supabase db push

  # 6. 驗證（等 2–3 分鐘讓 cron 跑過）
  bash scripts/ops/prod-push-health.sh
  #    prod-push-health 看不到 APNs 層失敗（EF 回 200）。第一次真的送出後，查 EF 回應內容的
  #    sent／failed／tokens_removed：failed>0 且 sent=0、或 tokens_removed 異常增加＝APNS_ENV／APNS_P8
  #    設錯（立刻 unschedule 回滾，見下）。
  supabase db query --linked "select created, status_code, content from net._http_response order by created desc limit 5;"
  ```
  回滾：`supabase db query --linked "select cron.unschedule('ls395-push-dispatch-every-minute');"`
  （停排程，不刪函式；事件會繼續累積在 `notification_events`，待重新排程後依 claim 條件處理）。
  健康度巡檢：`bash scripts/ops/prod-push-health.sh`（docs/COLLABORATION.md §4-b）。
- **本機測試**：
  - `supabase/functions/push-dispatch/{handler,apns}.test.ts`（Deno 內建
    `Deno.test`，注入 fake deps／fake `fetch`／`StubApnsProvider`，不需要跑
    `supabase functions serve`，不連線任何真正的服務）——`deno test`，共 48 案
    （R2 新增：時間預算 stoppedEarly、有上限併發、tokensRemoved 去重與
    deleted-flag、批次 getRecipients、bearer 長度不同分支、45 分鐘齡期重簽、
    403 ExpiredProviderToken 重簽重試一次）。`apns.test.ts` 用
    `crypto.subtle.generateKey` 產生一把測試用 P-256 金鑰對（不是任何真實 Apple
    憑證），驗證 `buildRealApnsProvider` 簽出的 JWT 能被對應公鑰
    `crypto.subtle.verify` 驗證通過——不是只檢查字串形狀。
  - `supabase/tests/103_push_dispatch.sql`：`claim_notification_events()`／
    `notification_recipients()` 的 SQL 面驗收（claim 兩次不重疊、封鎖對象排除、
    無 token 成員略過、跨家庭隔離、`actor_id` 為 `NULL` 時不誤傷任何人、批次呼叫
    的 `event_id` 分組正確、`device_tokens` 授權邊界）。
  - **`supabase/tests/concurrency/push_dispatch_claim_race_*.sql`／
    `push_dispatch_claim_vs_record_*.sql`（LS-172 R2，merge-reviewer i5）**：
    比照既有 `race_case` 機制（`supabase/tests/run.sh`）的常駐、可重跑併發
    regression test，不是手動驗一次就結案：
    1. 兩個真正並行的 `claim_notification_events()` 呼叫（各 `p_limit=5`、10 筆
       待送事件）——claim 到的事件集合交集必須是空集合（`FOR UPDATE SKIP
       LOCKED` 保證不重疊）。
    2. `claim_notification_events()` 跟既有 LS-58 trigger
       `record_notification_event()`（5 分鐘視窗彙總）幾乎同時碰同一個目標——
       S1 claim 走一筆已穩定的舊事件並壓住交易，S2 用真正的 `create_comment()`
       RPC（跟 production 呼叫路徑一致）對同一目標建立新留言；驗證 claim 標記
       `sent_at` 之後，新留言不會誤合併進已 claim 的舊列，而是正確開新列。
       **本機實測修正**：原本預期這裡是靠「`SELECT ... FOR UPDATE` 被鎖卡住、
       解鎖後 EvalPlanQual 重新檢查 WHERE 子句」保護，實測發現不成立——
       `claim_notification_events()` 的候選條件（`occurred_at < now()-5min`）
       跟 `record_notification_event()` 的合併條件（`occurred_at >= now()-5min`）
       對同一個 `now()` 求值是嚴格互補、零重疊的，`record` 的 SELECT 在掃描階段
       就已經被 occurred_at 排除掉這一列，從未嘗試對它取鎖，因此不會被 claim
       卡住。真正保護這個不變量的是 occurred_at 過濾本身，`sent_at is null`
       只在 5 分鐘視窗內才有意義（詳細分析見
       `push_dispatch_claim_vs_record_s2_comment.sql` 檔頭）。測試本身仍然用
       真正並行的兩個 session 驗證最終狀態正確，不是改回序列測試。
  - **本機 Stub 端到端**（票驗收條件要求的手動驗證，見票 handoff）：灌 3 個家庭
    成員（其中 1 人封鎖 actor）＋一筆已穩定的批次事件，用
    `PUSH_DISPATCH_PROVIDER=stub` 呼叫本函式（`supabase functions serve`）——
    只對 1 位非封鎖成員發 1 則彙總；claim 後重跑同一批呼叫 0 則。**LS-182**：
    另外加 `PUSH_DISPATCH_STUB_RESPONSE=410` 可以在同一個 Stub E2E 流程注入
    410，觀察 `tokens_removed` 與 `device_tokens` 實際刪列（見上方
    `PUSH_DISPATCH_STUB_RESPONSE` 說明）。
- **已知限制**：真正的 APNs 呼叫（`buildRealApnsProvider` 的 HTTP 送出本身）沒有
  對真正的 Apple 伺服器做過端到端驗證——需要 LS-8（Apple Developer Program 付費
  帳號）到位、拿到真正的 `.p8` 金鑰後才能在真機驗證，同 `delete-account`
  Apple／Google 撤銷的既有先例。JWT 的簽章正確性（ES256、header/payload 形狀）
  已用測試金鑰對驗證過（見上方 `apns.test.ts`），未驗證的只是「Apple 伺服器
  真的接受這把 JWT」這一步。
- **部署**（正式站，orchestrator 依 LS-78 授權狀態執行，含 vault secrets 與 `db push` 的完整順序清單見上方「排程」段，LS-395）：
  ```
  supabase functions deploy push-dispatch --project-ref mzkkkzbiejgvhwjyiokf
  supabase secrets set APNS_TEAM_ID=... APNS_KEY_ID=... APNS_BUNDLE_ID=... APNS_ENV=<sandbox|production>
  supabase secrets set APNS_P8="$(cat AuthKey_XXXXXXXXXX.p8)"
  ```
  `APNS_ENV` 不可寫死 `production`：Xcode 直接灌版（`aps-environment=development`）＝`sandbox`，
  TestFlight／App Store 簽署 build＝`production`，填錯會導致 token 被刪且 App 不會重送（完整後果與復原
  方式見上方「排程」段部署清單第 3 步）。
  `SUPABASE_URL`／`SUPABASE_SECRET_KEYS`／`SUPABASE_SERVICE_ROLE_KEY` 由
  Supabase 平台自動注入，不需要另外設定（LS-196：admin client 與鑑權判定改用
  `resolveSecretKey()`／`isAuthorizedServiceCall()`，見上方「鑑權」段）；
  `PUSH_DISPATCH_PROVIDER` 正式站不設定（預設值 `"apns"` 即為正確行為）。

### 正式站 Auth providers 現況（LS-488，2026-10-12）

| provider | 狀態 | client id 來源 | secret |
| --- | --- | --- | --- |
| apple | enabled | bundle id `com.clyeh.sproutday`（iOS 原生 `signInWithIdToken`） | 無（原生流程不需；Android web OAuth 需 Service ID＋secret，另票） |
| google | enabled | GCP OAuth web client（本機 config.toml 讀 env `GOOGLE_CLIENT_ID`／`GOOGLE_CLIENT_SECRET`） | 正式站 dashboard 設定 |
| email | enabled | 不適用 | SMTP：供應商 Resend（`smtp.resend.com`，user `resend`）；寄件人 `no-reply@auth.sproutday.app`、名稱 `Sprout Day`；`smtp_pass`＝該網域的 per-domain sending key（id `ddd70bc8…`，token 在使用者本機 `~/.secrets`，不進 repo）；備援網域 `auth.littlesprout.xyz`（verified，舊 key 仍在，換回時 sender 與 key 必須成對一起換）；設定走 Management API `PATCH /v1/projects/{ref}/config/auth`（LS-487，2026-10-12） |

`uri_allow_list`：`littlesprout://auth/callback,sproutday://auth/callback`。

正式站值以 Management API `GET /v1/projects/{ref}/config/auth` 為準；改動走 PATCH 或 `supabase config push`，需使用者授權
（LS-78，當日 token）。`supabase/config.toml` 只是本機與文件對照，不會自動同步到正式站。

---

## 11. 營運操作手冊

LS-179（PLAN §10-A(3)／§10-B）：以下全部是**表擁有者**（Dashboard SQL Editor／
`supabase db query --linked`，兩者皆以 `postgres` 身分執行——`service_role` 目前
對這幾張表沒有 INSERT/UPDATE/SELECT 的 table grant，`BYPASSRLS` 只繞過 RLS、
不等於有 table privilege，R2 merge-review m4 實測 catalog 確認；若之後有
Edge Function 需要直接寫入，須另外明確 `grant ... to service_role`）手動下的
SQL，**改欄位當下立即生效，不需要改任何程式碼或重新部署**。實作見
`supabase/migrations/20260904212530_suspension_and_registrations.sql`；三者
共用的判斷 helper（`private.caller_is_active()`／`private.family_is_active(uuid)`／
`private.registrations_open()`）只讀對應旗標，不做任何額外邏輯。下方「更新
EULA 版本」是同一種手法的延伸（LS-197，實作見
`supabase/migrations/20260905051320_eula_consent.sql`），差別只在 `eula_version`
這一欄額外開了 client 端的欄位級 `SELECT`（見 §2／§3）。

**停權原因存在 `private.suspension_notes`（R2，MAJOR-1），不在 `profiles`／
`families` 上**——那兩張表對 `authenticated` 是表級 SELECT，任何欄位都會被
自動涵蓋，稽核原因不能放在那裡；`private` schema 對 `authenticated`／`anon`
只有 `usage`，沒有任何表格級 grant，這張表因此只有表擁有者讀寫得到。

### 停權一位使用者

```sql
update public.profiles set suspended_at = now() where id = '<user_id>';
insert into private.suspension_notes (subject_type, subject_id, reason)
values ('user', '<user_id>', '寫下原因（稽核用，client 讀不到）')
on conflict (subject_type, subject_id) do update set reason = excluded.reason, created_at = now();
```

生效範圍：這個使用者對「所有」家庭資料（不限於他目前所屬的家庭）的 RLS 讀寫、
Storage 讀寫上傳、既有 RPC 入口一律拒絕（`LS052`）；不影響其他使用者。他自己的
`profiles` 列（顯示名稱／頭像）與已核發、尚未過期的簽名 URL 不受影響（簽名 URL
本就短效，見 §6，本票不做撤銷）。**`delete_my_account()` 不受影響**（R2，
MAJOR-2）——被停權的使用者仍然能在 app 內刪除自己的帳號，這是 App Store
Guideline 5.1.1(v) 的硬規定，見 §4。

**解除停權**：

```sql
update public.profiles set suspended_at = null where id = '<user_id>';
delete from private.suspension_notes where subject_type = 'user' and subject_id = '<user_id>';
```

### 停權整個家庭

```sql
update public.families set suspended_at = now() where id = '<family_id>';
insert into private.suspension_notes (subject_type, subject_id, reason)
values ('family', '<family_id>', '寫下原因')
on conflict (subject_type, subject_id) do update set reason = excluded.reason, created_at = now();
```

生效範圍：這個家庭的全部成員（不分 owner／member／viewer，**含建立者本人**——
R2 訂正，見 §3 `families` 的 `suspended_at` 說明）對這個家庭的資料一律拒絕
讀寫（`LS053`）；成員若還屬於其他（未停權的）家庭，對那些家庭不受影響
（Phase 3 多家庭前置）。**該家庭裡任何成員的 `delete_my_account()` 依然可用**
（R2，MAJOR-2）。

**解除**：
```sql
update public.families set suspended_at = null where id = '<family_id>';
delete from private.suspension_notes where subject_type = 'family' and subject_id = '<family_id>';
```

### 關閉／重新開放新註冊

```sql
update public.app_settings set registrations_open = false, updated_at = now() where id = true;
```

生效範圍：**只擋自建新家庭**這一步（`LS054`）——既有使用者登入、既有家庭憑邀請
碼加入完全不受影響（PLAN §10-A(3) 的取捨：本票只做「關掉」，不做「候補名單」）。
Auth 端（Apple／Google／Email 註冊）也不受影響，避免與登入流程打架。
`delete_my_account()` 不受影響（自建家庭與刪帳號是兩條互不相干的路徑）。

**重新開放**：`update public.app_settings set registrations_open = true, updated_at = now() where id = true;`

### 更新 EULA 版本（LS-197，PLAN §6 第 7 項／§10-B）

```sql
update public.app_settings set eula_version = '<新版號>', updated_at = now() where id = true;
```

生效範圍：立即生效，不需要改程式碼或重新部署。既有已同意舊版本的使用者
`profiles.eula_accepted_version` 不會被連動改動，只有他們下一次呼叫
`accept_eula()` 時的比對基準會變成新版號——`p_version` 若還是舊版號一律回
`LS055`，逼呼叫端重新抓一次目前版本、重新顯示條款（見 §4）。**同意紀錄可
稽核**：`profiles.eula_accepted_version`／`eula_accepted_at` 兩欄只能透過
`accept_eula()` 寫入（client 直接 `.update()` 一律 `42501`，見 §3），任何一次
同意都會留下當時的版本與時間戳，不會被使用者自己竄改。

**本節（§11）下方所有 SQL 皆以表擁有者（postgres）身分執行，`where id = true`
在這個身分下沒有問題。client 端（`authenticated`）讀 `eula_version` 絕對不能
照抄這個寫法**——見 §4 `accept_eula` 的說明：`id` 沒有欄位級 `SELECT` 權限，
WHERE 子句引用到它一律 `42501`，client 端要用不帶任何 WHERE 的
`select eula_version from app_settings limit 1`。

### 查目前狀態

```sql
select id, suspended_at from public.profiles where suspended_at is not null;
select id, name, suspended_at from public.families where suspended_at is not null;
select * from private.suspension_notes;
select registrations_open from public.app_settings where id = true;
select eula_version from public.app_settings where id = true;  -- 表擁有者身分查詢，client 端見 §4 的替代寫法
select id, eula_accepted_version, eula_accepted_at from public.profiles
 where eula_accepted_version is not null;
```

### Supabase 用量水位與告警（LS-399，PLAN §10-A(2)）

§10-A 第二道防線：**接近方案上限時要先知道，別靠月結帳單或專案被限流才發現**。分兩半——腳本
（任何時候唯讀量一次）＋Dashboard 告警（Supabase 自己寄信）。

**腳本**：在已 `supabase link` 的目錄（主 checkout）執行——

```bash
bash scripts/ops/prod-usage-health.sh
```

唯讀量三個水位，各對方案上限（腳本頂端常數：免費方案 Storage 1 GiB、DB 500 MiB）算百分比：

| 水位 | 來源 | 對哪個上限 |
|---|---|---|
| (a) | `sum(families.storage_used_bytes)`——app 自己記的額度用量（未軟刪 media 的 `byte_size`） | Storage |
| (b) | `sum(storage.objects.metadata->>'size')`——bucket 實際物件大小（Supabase 計費口徑） | Storage |
| (c) | `pg_database_size(current_database())` | DB |

每行 `✓`（< 70%）／`⚠`（≥ 70%，exit 0）／`✗`（≥ 90%，exit 1）。另印 (a) 對 (b) 淨值的差額，並列出
(b) 原始、軟刪待清、(b) 淨值三個數——**(b) 淨值＝(b) 減去 `media.deleted_at is not null`（軟刪、尚未被
purge 硬刪）的原檔 `byte_size`**：這些原檔已從 (a) 扣掉額度卻還在 bucket，不扣的話正式站常態差額就超過
10%。淨差超過 10% 才印 `ⓘ` 並指向 `prod-storage-verify.sh`；縮圖物件不算 `byte_size`（見 §3 `byte_size`
段），淨值略大於 (a) 屬正常，差額突然變大才是孤兒物件或計數漂移的線索。
連線失敗一律 exit 1（沒量到不等於健康）。換方案時改腳本頂端兩個常數，並同步本段。

**Dashboard 告警設定（使用者本人操作）**——agent 沒有 Dashboard 權限，以下由專案擁有者登入
supabase.com 操作；介面名稱以 Dashboard 當下為準：

1. **看用量**：Organization → **Usage**，選正式站專案，逐項對照 Database size／Storage size／Egress
   跟方案配額。這頁是腳本 (b)(c) 的官方口徑，兩邊數字差很多時以這頁為準、回頭查腳本。
2. **email 告警收件人**：Organization → **Settings**／**Billing**，確認 billing email 與 org owner 的
   email 是會看的信箱——Supabase 的用量接近／超過配額通知寄到這裡，收不到等於沒有告警。
3. **spend cap**（Billing → **Cost Control**）：只有付費方案才有此設定。升級時**保持開啟**（超量時
   限流而不是自動加價），關掉前先想清楚 §10-A 的成本曝險；免費方案超量會被限制，不會產生帳單。

**水位到 70%（腳本印 `⚠`）的處置順序**——由便宜到貴，前一步解決就停：

1. **先查孤兒**：跑 `bash scripts/ops/prod-storage-verify.sh`，對照 (a) 對 (b) 淨值的差額；確認
   `purge-storage` 排程健康（`bash scripts/ops/prod-purge-health.sh`）——軟刪待清的原檔若沒被清，
   (b) 會一直漲。
2. **再看註冊開關**：成長來自新家庭湧入時，照本節「關閉／重新開放新註冊」暫停自建家庭
   （LS-179，既有家庭不受影響）。
3. **最後才談升級方案**：前兩步都不是原因（真實使用量成長），才評估付費方案——這是使用者的決定，
   agent 只提供水位數字。
