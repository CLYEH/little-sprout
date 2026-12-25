# LS-511 r2f · Underline 不相交修正

狀態：**ready_for_pitch**（內部視覺R1 APPROVE、交付R1 PASS）。基準 A6 `8d560bd819dbd43452f275cec7d918548dfc2085`；未commit。只有 WWqTf／EhhI9 的 vertical auto-layout gap由−3改0、padding底由12改9，保留上10／左右0，文字bounds不變；底線由y31移至y34、高1pt、寬fill_container、ink，44pt命中區不變。沒有負位移。其餘定義／節點不動。

Pencil 文字 underline 屬性不保存，底線以 Underline 節點表示，實作用 `underlineStyle .single`（WelcomeView+Legal.swift:44-54）。本輪依AABB不相交裁決，取代r2e「距基線2pt」的位置：兩者共用邊界，line.y = text.y + text.height。

凍結稿SHA256：`e5e4d4d02ebd0cbd3f1b24dc078a7b7b314b6a1b8aa3bcd5776b433e397ebcae`。1228節點／115定義／199refs不變；Get逐ref199/199解析，樣式override0、懸空0。12舊PNG與A6逐位元相同；其餘PNG、14素材、Notes、HwhMJ／jxHRS及除YiySC以外22根子樹不動。

## Get 絕對 bounds：10對皆不相交

畫布絕對座標，pt；x及寬為兩節點共用，文字高24、線高1；完整精度保存在manifest。條款子id lbnBW／oZyCh；隱私子id EHP1z／R7gFr。定義內兩者local x0，文字y10、線y34。表中y只顯示6位小數；全部用未四捨五入的Get數值驗算，gap0、交集面積0。

| 定義／實例path | x | w | 文字絕對y（h24） | Underline絕對y（h1） |
| --- | ---: | ---: | ---: | ---: |
| WWqTf | 820 | 102 | -8555.932766 | -8531.932766 |
| EhhI9 | 820 | 119 | -8411.932766 | -8387.932766 |
| s8zjTb | 820 | 102 | -8219.932766 | -8195.932766 |
| iUn9z | 939 | 119 | -8219.932766 | -8195.932766 |
| e31r6T | 888 | 102 | -8051.932766 | -8027.932766 |
| cNqzG | 1007 | 119 | -8051.932766 | -8027.932766 |
| i2xYF/s8zjTb | 5656 | 102 | 990.000000 | 1014.000000 |
| i2xYF/iUn9z | 5775 | 119 | 990.000000 | 1014.000000 |
| c6GPD8/e31r6T | 7134 | 102 | 978.000000 | 1002.000000 |
| c6GPD8/cNqzG | 7253 | 119 | 978.000000 | 1002.000000 |

A6的10項由orchestrator正典掃描回報；本輪自核為Get計算10對AABB，交集10→0，**不是**全樹掃描收據，也未宣稱收據六支已重跑。

## 三張2x匯出與來源

13只對照片矩形降128色、保留原alpha及四角原生像素；照片外RGBA全相同。16及legal lossless。Google G ROI x58–92/y1055–1088，以及Apple／Google完整按鈕區，交付對native最大通道差0、差異像素0。原生對r2e僅底線舊／新位置差異：13／16各1768pixels，legal5304pixels，文字與provider沒變。

| 檔案 | bytes | SHA256 |
| --- | ---: | --- |
| [exports/13-welcome.png](exports/13-welcome.png) | 353993 | `e055032f807cf243296f40dc11440290c14049267b8eec54c362f47626a006cb` |
| [exports/16-eula.png](exports/16-eula.png) | 122948 | `67181a125b88a46508a622b406b4b90727bb7cfff82a6b0fc9754533cc7f80c0` |
| [exports/00-components-entry-legal.png](exports/00-components-entry-legal.png) | 75120 | `aec90a5f3d3e1e7a299d4530789f3bd397f499dd2090df7694b2a26e2cf7de9a` |

## 複核與邊界

內部視覺R1 APPROVE，無新finding；交付R1 PASS。git diff --check通過。本輪6個修改路徑全在allowlist；開工前已存在的未追蹤 `design/evidence/LS-511-r5-overflow.json` 原樣保留，非本輪產出。只由主thread操作Pencil及官方save；無computer-use、無commit／push／PR／Linear操作。

新commit的正典全樹overflow／收據／gates由Claude執行。原生AX／Dynamic Type／捲動未驗；info-3／4與既有metadata／provider點陣限制依裁決保留，不屬本輪修改。

本輪證據`/tmp/LS-511-r2f-evidence`、原生匯出`/tmp/LS-511-r2f-native`。以下均為歷史凍結記錄，舊狀態、SHA與位置不代表本輪。

## r2e及先前凍結歷史（非本輪狀態／SHA）

# LS-511 r2e · C5 法務連結底線

狀態：**ready_for_pitch**（內部視覺R1 APPROVE、交付R1 PASS）；C1–C4、info-1／2 沿用 r2d 已完成成果。本輪只新增兩個 Underline 節點、重匯13／16／legal與同步本文件、manifest，未commit。

Pencil 文字 underline 屬性不保存，底線以 Underline 節點表示，實作用 `underlineStyle .single`（WelcomeView+Legal.swift:44-54）。

| 定義 | Underline id | Get bounds（元件內，pt） | 屬性 |
| --- | --- | --- | --- |
| WWqTf / Terms Inline | oZyCh | x0 y31 w102 h1 | width fill_container，fill $ink = #362B2F |
| EhhI9 / Privacy Inline | R7gFr | x0 y31 w119 h1 | width fill_container，fill $ink = #362B2F |

兩份官方PDF文字位置y10＋文字矩陣基線y19＝29pt；底線上緣31pt，距基線2pt。定義改為vertical、padding[10,0,12,0]、gap−3，使原文字bounds(x0,y10,w102／119,h24)保持不變；44pt命中區不變。無實例樣式override，13／16及legal specimen自動繼承。

凍結稿SHA256：`b0c2ef56db9e92842738fc33e4d0f3546daf57ab6662a2a852946ce0d34d49af`。1226→1228節點；115定義、199refs不變；Get逐ref解析199/199，樣式override0、懸空ref0。除YiySC外22個頂層子樹與r2d完全相同（含Notes、13舊板、8流程板）；兩個保護年齡content不動；12舊PNG與A5逐位元相同。14素材及其餘PNG未改。

## 本輪三張原生匯出

皆Pencil Export scale2。13只對照片矩形降128色並保留原alpha與四角原生像素；照片外RGBA全部原生。16及legal為lossless PNG。Google G ROI x58–92/y1055–1088、Apple完整區x32–747/y916–1003、Google完整區x32–747/y1032–1111，原生與交付RGBA最大通道差0、差異像素0。

| 檔案 | bytes | SHA256 |
| --- | ---: | --- |
| [exports/13-welcome.png](exports/13-welcome.png) | 353990 | `ef9389076ea938905401cd5e127e71384b98cf79384943e85916ad47469c9f73` |
| [exports/16-eula.png](exports/16-eula.png) | 122947 | `fe484343670ff39e15ec4090a6fee6f2cfb9c4e0cf8dae7aa796b89f4fe6adba` |
| [exports/00-components-entry-legal.png](exports/00-components-entry-legal.png) | 75110 | `0435f4920b443a298f71c4c918ef5e19d8ce1330c38aa21b20216b854ed59fa3` |

## 驗證邊界與沿革

內部視覺R1 APPROVE（C5定點複核，原生差異僅底線：13／16各884pixels、legal2652pixels）；交付R1 PASS。r2e精確6個檔案變動，連同保留的r2d共11個dirty路徑，全在allowlist；git diff --check通過。本輪未呼叫computer-use／Pen介面；只有主thread使用Pencil工具及官方save。收據／全樹overflow／gates仍由Claude在新commit後執行，未寫design/evidence。原生AX／Dynamic Type／捲動未驗。info-3／4及既有metadata／provider raster限制依裁決不動。

證據：`/tmp/LS-511-r2e-evidence`（官方Get、resolved refs、provider pixel、SHA），原生匯出`/tmp/LS-511-r2e-native`。以下全部是各輪歷史凍結紀錄，舊狀態、SHA與未完成項不代表本輪；r2d的C5已由本輪裁決解決。

## r2d及先前凍結歷史（非本輪狀態／SHA）

# LS-511 r2d · VR R4 附帶條件定點修

**needs_revision：C1–C4、info-1／2 已處理；C5 底線未生效。** 以 A5 `7d3c546c4f01015e86f28c964635e6b2d4543afc` 為基準，未commit。Pencil Update／Insert 的 `underline:true` 都未保留，Get兩個文字節點仍無underline屬性；UI存取亦被拒：`Computer Use was not approved to use Pen`。未繞過、未以手畫線條假冒文字底線。

凍結原生稿 SHA256：`1083c1ce1c0cbbb5490351c65ef692dae7c75b1442468acfa852869e39136ca6`。115定義、199refs；style override0、懸空0。原13板子樹與12舊PNG保持A5逐位元相同，HwhMJ／jxHRS未動。

| 條件 | 結果／驗證數字 |
| --- | --- |
| C1 | Google G @2x x58–92,y1055–1088，全通道差0。welcome及元件庫六個provider完整矩形也差0；照片區以外保留原生色值。 |
| C2 | SK0Rz文案「輸入邀請碼」，無強制換行，40pt文字高48pt／1行，按鈕保留120pt。a0Fl72與o5DrQ已註明自然換行容量；未加AX5。 |
| C3 | L5bTl／iefZm：label hug123pt、icon右緣123.5、label左緣131.5，間距8pt；群組中線179pt。 |
| C4 | xPvmr→PA7lz、CB8gW→F5SC1（新Entry Muted AX3）；文字#715C65，命中區44／64pt。對canvas對比5.614:1。 |
| C5 | **未完成，0/2通過**。lbnBW／EHP1z的underline未保留；13與16法務連結仍無底線。 |

info-1：WCU4U改為現有AX3靜態範例／原生待驗。info-2：photos與join-ax3的alpha與原生逐像素相同，不再壓成黑邊。info-3（碼類字型）、info-4（Card Join與程式差異）照裁決不動。Notes只改WCU4U／a0Fl72／o5DrQ；其餘21資料列不變。

## 本輪匯出與壓縮

9張受影響／指定匯出皆官方Export scale2，不縮放，單檔≤400000bytes。13／17只降照片區色，所有其餘RGBA保持原生。13四角各32px方塊保留原生像素，包含圓角外canvas與抗鋸齒，canvas最大差0。aCR12全圖RGB降色後還原原始alpha；QLCky保留整個provider原生矩形並還原alpha。必要時用已安裝ZopfliPNG做lossless濾波／壓縮；所有native/delivery SHA分列。其餘圖保持原樣。

| 檔案 | bytes | SHA256 |
| --- | ---: | --- |
| [exports/13-welcome.png](exports/13-welcome.png) | 353974 | `f41efcb877b252a8ae95cdb32aa1ee6916ae10401a45407ddcb6920405975f73` |
| [exports/14-email-sign-in.png](exports/14-email-sign-in.png) | 39635 | `ec629970eda870232d6ab6315a2f21a2ae2d2571b0db7cea004533d9a4be32cf` |
| [exports/17-fork.png](exports/17-fork.png) | 343618 | `d9fd3e6ab84286040fc86059c86136794231e29d942f289fd90c0d35d373ea7b` |
| [exports/20-fork-ax3.png](exports/20-fork-ax3.png) | 189681 | `3e3b3c7679bedca6046795be13bd40970757e4de434d896b8305a06d14958607` |
| [exports/00-components-entry.png](exports/00-components-entry.png) | 364702 | `c64d3d996a5a82e6f1d40fef214c320d74801d7d2ac83fcf01eb0525cad1c288` |
| [exports/00-components-entry-legal.png](exports/00-components-entry-legal.png) | 75035 | `ec7efeaaba7f20b7154f7aa4e5c5e78163e1adee5af975ff420e1a970fc96c7a` |
| [exports/00-components-entry-join-ax3.png](exports/00-components-entry-join-ax3.png) | 110339 | `020665afb38c5c0d0bed4a10dc1289c6fa0dbd51a213c233bb9f6832dc225e25` |
| [exports/00-components-entry-photos.png](exports/00-components-entry-photos.png) | 239349 | `cd4ca3ca37f3f7a79b77d9bb4cd8799f9059096b7737dc55698e8ece425e4e6a` |
| [exports/00-components-ax3.png](exports/00-components-ax3.png) | 390310 | `2e6a9fda786a053841657c4197011b336b93b343532f68b2f54b4c36387377eb` |

## 未完成與驗證邊界

C5需可持久化的文字底線能力或人工設定後，再Get核對並重匯13／16／legal。內部視覺R1檢視9張，抓到welcome圓角外背景量化後，R2單張修正複核通過；C1–C4及info-1／2核銷，總verdict仍ITERATE（C5未完成）。交付R1 PASS（僅資料一致性）；不能將本輪列為ready_for_pitch。最終10個變動路徑皆在allowlist、git diff --check通過。三worker只讀，主thread唯一Pencil操作者；gpt-6.1-sol/high。沒有commit／push／PR／Linear操作。正典全樹overflow與gates未跑、未寫收據；由Claude对下一個設計commit執行。原生AX／Dynamic Type／捲動仍未驗。

## 原始證據

官方Get、provider像素及native/export雜湊：`/tmp/LS-511-r2d-evidence`；原生匯出`/tmp/LS-511-r2d-native`。

## r2c及先前凍結歷史（非本輪狀態／SHA）

# LS-511 r2c · 家人照片與進入引導補正

狀態：**ready_for_pitch**（內部視覺R1 APPROVE、交付R1 PASS）。本輪以 A4 `e780617c5d56244c56b7116c2b6768fcc62c11ec` 為基準，未 commit。以下 r2c 段落是現行交付；後方 r2／r1 是凍結沿革，其狀態、數字與 SHA 不代表本輪。

## 本輪修正

歡迎板補回祖孫照片；字標以元件 image transform 裁掉原圖透明留白，與定位／法務同靠左16pt，素材位元組不變。Email 改白底 envelope 次鈕；法務連成一段並補「與」。三岔路補回家人照片、join 卡標題、完整邀請碼說明與「之後也可以再建立或加入其他家庭。」；一般版登出仍釘底。

EULA 補完整使用條款與隱私政策句，拒絕鈕改 muted。建立家庭 hint 與 CTA 上方 footnote 分開、逐字對程式；OTP Email 單獨 ink 色。19 板碼值改 Noto Sans TC600／26pt／字距0，11 板不動。14 板附註緊接欄位群組下24pt。字標 AX label 為「萌芽日記」。

AX3 為390×1400完整捲動示意：358內容寬、40pt正文，保留全部引導，照片省略。卡底主鈕「輸入／邀請碼」排兩行（原字串只插入排版換行，AX label仍「輸入邀請碼」），文字96pt高、命中區120pt；不是原生捲動驗證。Notes 22條既有九欄列不變；WCU4U只將13改22，追加o5DrQ說明捲動／藏照片／兩行樣本。

原生稿 SHA256：`68b67a37042dedc26910c8f929108c24b06cc6e1091a69d640d0cdfbef8af3a2`。114個元件定義、199個authored ref；61/61新增8板直接子節點均為cmp實例，樣式override0、懸空ref0。

## 8板與元件庫匯出

| 板／section | node | PNG | 尺寸（2x） | bytes | SHA256 |
| --- | --- | --- | --- | ---: | --- |
| C / 13 歡迎 | `E2o5e` | [exports/13-welcome.png](exports/13-welcome.png) | 780×1688 | 179851 | `2ab6e13d94513e0f4abc8c89426dd7a31b11cdb9e980c0ed9500d27890c1f5d7` |
| C / 14 Email 登入 | `dIi1J` | [exports/14-email-sign-in.png](exports/14-email-sign-in.png) | 780×1688 | 39635 | `ec629970eda870232d6ab6315a2f21a2ae2d2571b0db7cea004533d9a4be32cf` |
| C / 15 驗證碼 | `U9pViP` | [exports/15-otp.png](exports/15-otp.png) | 780×1688 | 31020 | `61753e8212bd2a043b4dbf5915cfbc16bf3cf04a475f0a0975db094d1e8d8986` |
| C / 16 同意條款 | `c1rvu` | [exports/16-eula.png](exports/16-eula.png) | 780×1688 | 122933 | `3485471256ad8505b661985d9cd9d9713314f8b84e14af618472eda191be39cc` |
| C / 17 三岔路 | `T1tn3h` | [exports/17-fork.png](exports/17-fork.png) | 780×1688 | 174098 | `6df34c124046bd9263bd8f73aeb30e6d800bed15afaa36341c5a947db3dccd1c` |
| C / 18 建立家庭 | `v9gr9` | [exports/18-create-family.png](exports/18-create-family.png) | 780×1688 | 36783 | `5d3177f9662c9d0c823d7fd7afd1092b02f0fc7af7df949cafd0e01708724e1d` |
| C / 19 輸入邀請碼 | `utKde` | [exports/19-join-code.png](exports/19-join-code.png) | 780×1688 | 65638 | `8d5b1126ee083427651bc8d92b3630348db89d2f1da49f14052a47b5ad7b9c72` |
| A11y / 17 三岔路 · AX3 | `D6cYC` | [exports/20-fork-ax3.png](exports/20-fork-ax3.png) | 780×2800 | 190161 | `c076de96a3273f7fa6a5da96b4bae4250c5bc9c3cd4e9579c66c762582af1b8b` |
| Library plate / main | `KnE0j` | [exports/00-components.png](exports/00-components.png) | 3216×3446 | 379110 | `46733822882f927a30a7bfd49fdd0d1d8e9a2a415e95128ec7a9765c5bdbefbd` |
| Library plate / inputs | `Y9pv2K` | [exports/00-components-inputs.png](exports/00-components-inputs.png) | 3216×2878 | 221206 | `5ef736133328daccf48d7ee358a52701c1922ced186198919f7ace896a530afe` |
| Library plate / content | `gSdyW` | [exports/00-components-content.png](exports/00-components-content.png) | 3216×1674 | 394259 | `70670feaa2ef17430e69a4766e4674960bfd04bf5c737fb9c8f6a0c77aae6ff4` |
| Library plate / ax3 | `QLCky` | [exports/00-components-ax3.png](exports/00-components-ax3.png) | 3216×2569 | 226533 | `c29759afc0d5195c86d68db256d0bf42a16fc0d35746a29ac12157892430324d` |
| Library plate / ax3inputs | `X8cyG` | [exports/00-components-ax3-inputs.png](exports/00-components-ax3-inputs.png) | 3216×1478 | 251592 | `6676d5144791bd90d62d6a198e353801136ef9ba889ed15f6e7db433de6db5ef` |
| Library plate / entry | `uLY4S` | [exports/00-components-entry.png](exports/00-components-entry.png) | 3216×2104 | 364702 | `c64d3d996a5a82e6f1d40fef214c320d74801d7d2ac83fcf01eb0525cad1c288` |
| Guidance column 1 | `aCR12` | [exports/00-components-entry-photos.png](exports/00-components-entry-photos.png) | 718×1649 | 290406 | `82978c88c6287b080e58081ee0bad1361faf98e1452c9a34652a4b838efdca32` |
| Guidance column 2 | `zEz7W` | [exports/00-components-entry-join.png](exports/00-components-entry-join.png) | 716×878 | 161869 | `43fe1a55d030e56c07f73cddaae255dac7dd25c979c2a70c2cacfef6e133a969` |
| Guidance column 3 | `VD2Nv` | [exports/00-components-entry-legal.png](exports/00-components-entry-legal.png) | 716×1520 | 63149 | `936cd66713dc17da4024c2d0bc837fae63e0767dea42634c0e8cace3cbf7290b` |
| Guidance column 4 | `WYybc` | [exports/00-components-entry-join-ax3.png](exports/00-components-entry-join-ax3.png) | 718×1664 | 104638 | `c3a0a5d0b7797f2ffea10eeee9dd2440c8880ec4d5683264d48c65c5e56f5ff3` |

全部原生 Pencil Export scale2；不縮放。aCR12／WYybc的358pt欄位原生Export為718px寬，推測額外外緣來自描邊；交付保持該原生尺寸。先做 lossless RGB PNG 壓縮；13／17與部分元件庫超400KB的圖使用256色、無dither量化，故這些交付PNG不宣稱與原生RGBA逐像素相同。每張原生SHA及壓縮方式記manifest。13原生→交付RGBA最大差102、差值>48像素0.041013489%；17最大45、>48為0%；其餘6張最大差0。量化作用於整張圖，包含照片外細邊及字標，不宣稱只有照片變色。新照片／引導庫teG5d拆為4欄，元件庫總共10張；單檔最大394259bytes。

## Get／實算核對

| 板 | 直接ref | 互動目標 | 最小命中區 | 最大相鄰垂直空白 |
| --- | ---: | ---: | --- | --- |
| C / 13 歡迎 | 9 | 5 | 102×44pt | 38pt |
| C / 14 Email 登入 | 7 | 3 | 92×44pt | 本條不適用 |
| C / 15 驗證碼 | 9 | 9 | 48×44pt | 本條不適用 |
| C / 16 同意條款 | 7 | 4 | 102×44pt | 本條不適用 |
| C / 17 三岔路 | 7 | 3 | 326×44pt | 72pt |
| C / 18 建立家庭 | 7 | 3 | 92×44pt | 本條不適用 |
| C / 19 輸入邀請碼 | 8 | 4 | 92×44pt | 本條不適用 |
| A11y / 17 三岔路 · AX3 | 7 | 3 | 326×64pt | 本條不適用 |

34個互動目標均≥44×44pt；8板targeted Get無裁切回報、直接兄弟重疊0。13／17最大間距38／72pt，Email欄位末端374→附註398＝24pt。圖示動作均有常駐文字；AX3主鈕40pt／48行高確實兩行。這些是局部Get检查，並非全樹overflow收據。

| 文字配對 | 實算WCAG對比 |
| --- | ---: |
| body and verification email #362B2F / #FAF3F5 | 12.442:1 |
| hint and disagree #715C65 / #FAF3F5 | 5.614:1 |
| join description and field hint #715C65 / #FFFFFF | 6.139:1 |
| primary #8E2447 / #F3C8D4 | 5.624:1 |
| secondary #8E2447 / #FFFFFF | 8.422:1 |
| error #B42318 / #FFFFFF | 6.574:1 |
| Apple #FFFFFF / #000000 | 21.0:1 |
| Google #3C4043 / #FFFFFF | 10.466:1 |

原13板官方Get子樹13/13相同，HwhMJ／jxHRS content未動。既有12張01–12PNG與A4逐位元相同、逐像素差0（由相同位元組保證），沒有重匯。新8板為本輪原生重匯。文字逐字來源：WelcomeView.swift:141–147/187/226–236、WelcomeView+Legal.swift:41–55、ForkView.swift:159–212、EULAConsentView.swift:142–144/197–210、CreateFamilyView.swift:83/93、OTPVerificationView.swift:65–70、EmailSignInView.swift:45。資料落點沿用現行Notes及API.md，本輪未改流程。

## 新增定義／素材provenance

| node | 定義 |
| --- | --- |
| `vOzQZ` | cmp/Brand Wordmark |
| `L54Az` | cmp/Entry Photo |
| `FOvaN` | cmp/Entry Photo / Join |
| `kBprv` | cmp/Body Text / Ink |
| `e7mXV` | cmp/Button Secondary / Envelope |
| `d6iK9` | cmp/Card Join |
| `WWqTf` | cmp/Button Text / Terms Inline |
| `EhhI9` | cmp/Button Text / Privacy Inline |
| `WV5ws` | cmp/Legal Links / Welcome |
| `jXZxc` | cmp/Legal Links / EULA |
| `PA7lz` | cmp/Button Text / Entry Muted |
| `SK0Rz` | cmp/Button Primary / Join Two Lines · AX3 |
| `vJu6R` | cmp/Card Join · AX3 |

12個新增定義；vOzQZ是字標定義替換（舊hA31B沿革），所以定義總數102→114。所有樣式在定義上，實例僅內容／context及位置尺寸。原14素材全部保留且SHA不變；本輪沒有下載、生成或改寫圖片。

| 現有素材／用途 | SHA256 |
| --- | --- |
| `assets/wordmark.png` / vOzQZ | `f17e92c5ffe215356ff5a8d54ad25f842efa11d4c49fbc6ced1707be3c38195b` |
| `assets/family-moment.jpg` / L54Az | `b603e388bdd7638b2a17c6cb9cfb1ac236e1394b2fe6c3bb06220af37a3a3754` |
| `assets/family-picnic.jpg` / FOvaN | `18d2601ab4bc6e4bbd737ff916aae6ca8368ecbdc6bba612577cbc405e2184ff` |

照片均為既有提案示範素材；family-moment對應HeroGrandma語意、family-picnic對應join卡家人合照，非宣稱與App asset相同檔案。Apple／Google官方358pt圖稿與provenance全部不變，官方來源／下載日期／SDK版本快照見下方r2 provenance及manifest.assets。

## 審查與未完成

內部視覺R1 APPROVE（8畫面＋10元件分圖，無新MAJOR/MINOR）；交付R1 PASS。12筆原PNG來源commit／文件SHA配對修正後已獨立重核，沒有額外視覺改稿輪次。最終16個變動路徑皆在allowlist，git diff --check通過。Claude新盲審及commitA正典收據待交接後執行。主thread獨占Pencil，三個指定worker只讀；模型gpt-6.1-sol、effort high（runtime turn_context核對）。沒有commit／push／PR／Linear操作。

- **info-1 · informational**：Google official40pt artwork inside44pt hit area and official low-contrast border；處置：Accepted unchanged; do not redraw official artwork.
- **info-2 · informational**：Original11 illustrative invitation code428615 contains invalid alphabet character1；處置：Preserve original13 visual bytes; deferred migration; no new ticket claimed.
- **info-3 · informational**：AX3 title uses proposal40pt rather than native title scaling；處置：Accepted unchanged; native Dynamic Type requires implementation validation.
- **native-validation · informational**：Static1400pt AX3 content is a scrolling illustration; VoiceOver, keyboard, long names, dark mode/iPad and native scrolling were not tested；處置：Implementation / migration verification; manifest is AX semantic source, inherited Pencil metadata not native behavior.
- **provider-raster · informational**：Provider AX3 is raster enlargement; GIS Web SDK differs from nativeiOS control；處置：Accepted r1g-r1i limitation; no provider changes this round.
- **receipt · informational**：Canonical full-tree overflow receipt and new Claude blind review not run by Codex；處置：Claude executes scripts/design/overflow-scan.js against next design commitA and records receipt/reviewB.

既有純icon待遷移清單仍在manifest.r2_icon_action_inventory及後方r1沿革；未新開票。原生AX語意逐實例保存在manifest，Pencil metadata繼承仍不作原生VoiceOver證明。

- **VR-I-01 · informational**：13/17 entire-frame PNG palette quantization affects photos and some text/logo/thin edges；處置：Disclosed native/delivery pixel results; visually readable. Does not affect original12 A4 byte equality.
- **VR-I-04 · informational**：Interactive refs may inherit generic definition AX labels (HUnpb, cZO50/WkC7g)；處置：Use current per-instance manifest semantics and context; native implementation must not use inherited generic labels.
- **VR-I-06 · informational**：WCU4U retains historical AX3尚未形成核准範例 sentence；處置：User authorized only count correction; retained sentence, appended o5DrQ supplies current AX3 interpretation.
- **VR-I-07 · informational**：18 original-board icon-only actions remain in existing inventory；處置：Original13 visuals frozen; migrate using labeled components later. No follow-up ticket created here.

## 凍結與查核證據

官方Get及局部量測位於 `/tmp/LS-511-r2c-evidence`；原生PNG位於 `/tmp/LS-511-r2c-native`。不寫design/evidence；Claude對下一個commitA跑正典scripts/design/overflow-scan.js並提交收據B。

## r2及r1歷史快照（非本輪狀態／SHA）

# LS-511 r2 · 進入流程

狀態：**ready_for_pitch**。基準 A3 `4b7ce3f9fc2a301dcc579ffa47a538e31d4e50b2`；本輪未 commit。原13板 authored 子樹及 Notes 既有節點完全不變，12張原PNG與A3逐位元相同，沒有重匯。

五項 minor 已修：Chip 未選外框與唯一樣本移除，Notes補配對規則；Text Field提示17pt／Error及40pt AX3；兩家官方provider素材同寬358pt；Focused OTP空格＋游標；rose別名與語意圖層命名整理。第一階段先save，再Get核對124/124 refs、style0、dangling0後才新增畫面。

本稿 102 個 reusable 定義、189 個 authored refs；全部官方 Get 可解析，樣式 override 0，懸空 ref 0。新增畫面直接子節點全部為 cmp/* ref；只更換內容、位置及容器尺寸。原生稿 SHA256：`79370e21c5f5fc3356a7b26342685b81501041cbc2cf929cc08455eaa64491d6`。

## 畫面與匯出

| 畫面 | node | 狀態 | PNG | bytes | SHA256 |
| --- | --- | --- | --- | ---: | --- |
| C / 13 歡迎 | `E2o5e` | welcome-default | [exports/13-welcome.png](exports/13-welcome.png) | 74362 | `650c55da00b18bdb551f00417b19a04bb5df25b1331d13d328606c53408209f5` |
| C / 14 Email 登入 | `dIi1J` | email-empty | [exports/14-email-sign-in.png](exports/14-email-sign-in.png) | 39633 | `75cd58ad7d7faa7ee54b1f52255770ef9994776d80b592b0566326ca312ebf70` |
| C / 15 驗證碼 | `U9pViP` | otp-empty-focused-resend-available | [exports/15-otp.png](exports/15-otp.png) | 31218 | `5ec9c7e9a982aabafbc0bc19afe88cf6d2f7616115c71b84f55530289c63def0` |
| C / 16 同意條款 | `c1rvu` | eula-consent-default | [exports/16-eula.png](exports/16-eula.png) | 119934 | `e66da56d84447abc840b97d0c7b730ddfde6042becdb2aca41dc5afd1b0b2001` |
| C / 17 三岔路 | `T1tn3h` | fork-no-family | [exports/17-fork.png](exports/17-fork.png) | 29110 | `922bfba9d30438bd9ec50c9fa4f7061f731981449f84f28134555270759ae4bc` |
| C / 18 建立家庭 | `v9gr9` | family-name-empty | [exports/18-create-family.png](exports/18-create-family.png) | 31757 | `c3960b1e08dd612ecadcb33fffad2c013967a951c85a5e870a7278ac69987ef7` |
| C / 19 輸入邀請碼 | `utKde` | invite-code-empty-placeholder | [exports/19-join-code.png](exports/19-join-code.png) | 65614 | `fe47a808ac830041f843a690abe0e868b6ff387c9953f29ab457e62a26430c88` |
| A11y / 17 三岔路 · AX3 | `D6cYC` | fork-no-family-AX3 | [exports/20-fork-ax3.png](exports/20-fork-ax3.png) | 89847 | `1f01c6811592f80dc3803974530ffaeed40f0b743331c924ba0c81ec3a873097` |

8張均780×1688／2x，原生Pencil Export後只做lossless RGB PNG壓縮；元件庫六張2x分圖都在YiySC，單檔≤400000bytes。大型庫圖256色無dither量化、無縮放；原生與交付SHA分列manifest。

## 文案與資料落點

文案以目前工作樹 Swift 為準：WelcomeView／AuthCopy／EmailSignInView／OTPVerificationView／EULAConsentView／ForkView／CreateFamilyView／JoinCodeView。OTP主鈕採「確認登入」、建立頁「建立家庭」、邀請頁「送出加入申請」。Email保留登與入間U+2060。EULA四點完整原文17pt；未創造額外同意checkbox。Fork一般與AX3均保留完整intro、邀請優先／建立次要及登出。

依 docs/API.md：Auth走GoTrue；同意條款accept_eula(p_version)；建立家庭是INSERT families(name, created_by)，DB trigger建立owner，不虛構create_family RPC；加入走request_join(p_code)，結果可能pending或joined。九欄Notes已追加8列，只引用現行板ID。

## 官方 provider provenance

[Apple Sign in with Apple 官方規範](https://developer.apple.com/design/human-interface-guidelines/sign-in-with-apple/)與[官方影像服務](https://developer.apple.com/documentation/signinwithapplerestapi/get-a-sign-in-with-apple-button-that-is-center-aligned)：2026-10-13下載，zh_TW／continue／black／width358／height44／scale2／radius12。原文「透過 Apple 繼續」，不改字、不重繪。
- `assets/apple-sign-in-zh-TW-358@2x.png`：11648 bytes；SHA256 `0610ce35e84e068147d10450574ecd71b1ecdcd6ae1d8be8276c7eadf1e2c6af`。

[Google Identity Services JS reference](https://developers.google.com/identity/gsi/web/reference/js-reference)／[branding](https://developers.google.com/identity/branding-guidelines)：官方 branding 包僅英文 PNG，繁中版由官方 SDK 渲染。GIS Web SDK為未公開SemVer的自動更新版本；2026-10-13 endpoint快照276700bytes、SHA256 `217de26e415f3d85403d2d8a0b7f37ad35e3abb1777d12214a5f32f9401b3bcd`。locale zh-TW；`google.accounts.id.renderButton` standard/outline/large/continue_with/rectangular/width358，Pencil整合Chromium以DPR2擷取原生358×40 CSS px。Google Sans 500／14px、#3C4043／白底／#DADCE0框均為SDK輸出；44pt hit container不改圖稿。
- `assets/google-sign-in-ios-light-zh-TW-358@2x.png`：16946 bytes；SHA256 `255ab8bc1da3e23413638dc3a2efa0d0609f4dc714b645126fff7c92dd0948fb`。

動詞不一致：Apple「透過 Apple 繼續」vs Google「透過 Google 帳戶繼續操作」為兩家官方字串，不是設計決定。AX label使用相同原文。先前小寬素材保留供AX3點陣示例與歷史沿革，不拿它宣稱40pt可重排文字。

## 已驗證與限制

新8板官方Get bounds：裁切回報0、直接兄弟重疊0；33個可互動目標均至少44×44（各板詳列manifest）。AX3內容寬358、正文40pt；本次顯示名為示意「小禾媽媽」，完整段落不截斷。ref AX metadata仍有Pencil繼承限制，實作語意以manifest逐實例accessibilityLabel／Hint／Role為準；不宣稱原生AX已測。

| 配對 | 實算對比 |
| --- | ---: |
| body #362B2F / #FAF3F5 | 12.441949:1 |
| hint #715C65 / #FAF3F5 | 5.613567:1 |
| field value #715C65 / #FFFFFF | 6.138704:1 |
| primary #8E2447 / #F3C8D4 | 5.623973:1 |
| secondary #8E2447 / #FFFFFF | 8.421919:1 |
| error #B42318 / #FFFFFF | 6.574289:1 |
| Apple #FFFFFF / #000000 | 21.0:1 |
| Google #3C4043 / #FFFFFF | 10.465779:1 |
| error hint on canvas #B42318 / #FAF3F5 | 6.01189:1 |
| text action on canvas #8E2447 / #FAF3F5 | 7.701464:1 |
| legal body on surface #362B2F / #FFFFFF | 13.605866:1 |

全樹overflow未跑、沒有手造收據；由Claude對新commit A執行正典scripts/design/overflow-scan.js。主thread完成Pencil；三worker gpt-6.1-sol/high只讀、沒有Pencil或下一層委派。REVIEW-RUBRIC R1–R3為無實作不適用，R4檢查allowlist。內部視覺1輪 APPROVE（兩條庫用途註記更正後重看），交付1輪 PASS（兩處manifest來源／Notes索引修正後複核）。沒有未解minor；r2外部盲審與commit A收據由Claude接續。

## r2 待辦／informational

原13板純icon動作的完整節點清單及建議文字沿用下方r1歷史與manifest.r2_icon_action_inventory，這批新畫面使用帶「返回」標籤變體；既有13板遷移不在本輪。原生鍵盤、VoiceOver、Dynamic Type、長使用者名稱、深色／iPad與其他錯誤／loading狀態需遷移實作驗證。GIS Web與iOS原生控件差異、provider AX3點陣限制、Tab AX3原生策略、單行Email原生水平捲動與corner_anchor=0皆保留informational；未新開票。

## 既有 r1 交付歷史（下列數字與SHA屬各輪快照）

# LS-511 · 柔粉社群共用元件提案

## r1g → r1i（2026-10-13）

狀態：**ready_for_pitch**。基準設計 A2 `349e2a19`、收據 B `b59e6338`。本輪只修共用元件庫與實例繼承；沒有繪製 r2 進入流程。

- 89 個 reusable 定義，含 18 個 AX3 定義；全部仍在 `C / Components · 共用元件`（`YiySC`）。原119個 authored refs 逐一保留沿革：既有板95、庫內24；新增6個OTP內容實例後共125，全部官方 Get 可解析。
- 樣式由定義繼承：根層嚴格樣式514→0（同值496、異值18）；明列10項禁用根層屬性479→0；遞迴後代樣式2093→0。VR原497同值／45異值口徑另含允許的context（21項）與文字content（7項）；根層image fill包含於514項樣式計數，完整數字保存在manifest。`geONL` 22pt段標現有3個實例。
- 實際狀態已成具名變體；選單觸發改`cmp/Menu Trigger`，新增文字動作改`cmp/Button Text / Add`，家庭提示改`cmp/Family Context Label`且role=text。Chip僅膠囊篩選；每個樣本有用途註記。
- `Button Icon` 命名統一；7個純圖示定義各有正確AX語意，另有水平／直向常駐文字版與AX3。Avatar依28／32／44／48／84排序。Notes既有列與`YPZvK`完全保留，只新增命名補註`V8lV2`。
- `HwhMJ`／`jxHRS`的content與Unicode分隔不變；13板ID不變。12張畫面重新原生匯出，交付PNG與A2每個RGBA通道差0，bytes亦相同。
- 已由主thread官方Pencil MCP編輯／Get／Export，官方CLI `save()`保存；未切檔、關閉或重啟Pen，保存後Get讀回。worker只讀檔／PNG／研究。未commit、push、PR或改Linear。

三位指定worker沿用 `gpt-6.1-sol / high`，無子層委派；實際thread資訊見manifest。`git status --porcelain`僅9個allowlist路徑，`git diff --check`通過。docs/REVIEW-RUBRIC.md的R1–R3因無實作不適用，R4 scope通過。

原生稿SHA256：`14cc71bc9376ea7b042f23ce3940b6163591a93a283f221b78624aa33c7439f8`。

### 逐板像素比較

每張780×1688；P模式畫面沿用原核准palette、無dither或縮放。比較最終交付PNG與Git A2，不把壓縮中間檔當交付。

| PNG | 最大通道差 | 變動像素 | bytes vs A2 |
| --- | ---: | ---: | --- |
| exports/01-home.png | 0 | 0 | 相同 |
| exports/02-memory.png | 0 | 0 | 相同 |
| exports/03-albums.png | 0 | 0 | 相同 |
| exports/04-child.png | 0 | 0 | 相同 |
| exports/05-food.png | 0 | 0 | 相同 |
| exports/06-family.png | 0 | 0 | 相同 |
| exports/07-composer.png | 0 | 0 | 相同 |
| exports/08-album-detail.png | 0 | 0 | 相同 |
| exports/09-notifications.png | 0 | 0 | 相同 |
| exports/10-search.png | 0 | 0 | 相同 |
| exports/11-invite.png | 0 | 0 | 相同 |
| exports/12-album-empty.png | 0 | 0 | 相同 |

r1e修改前重匯相對原LS-455圖已有0.051–0.082%噪訊的歷史、原>48門檻逐板結果仍保留於manifest screens.pixel_comparison與revision_history；本輪未調整門檻，直接要求A2 exact0。

### 元件庫匯出

以下5個section都在同一YiySC頂層板內，資料落點「元件庫，無」。全部2x；單檔≤400000bytes。較大圖採256色無dither量化，不重採樣；原生／交付SHA分列manifest。五圖原生vs交付RGB差>48占比依表序為0%、0.00003241%、0.00011145%、0.00963458%、0%，完整數字亦在manifest；此為元件庫量化差異，既有12畫面仍exact0。

| PNG | section ID | 像素尺寸 | bytes |
| --- | --- | --- | ---: |
| exports/00-components.png | `KnE0j` | 3216×3446 | 371755 |
| exports/00-components-inputs.png | `Y9pv2K` | 3216×2878 | 221114 |
| exports/00-components-content.png | `gSdyW` | 3216×1674 | 394259 |
| exports/00-components-ax3.png | `QLCky` | 3216×2569 | 226533 |
| exports/00-components-ax3-inputs.png | `X8cyG` | 3216×1454 | 212033 |

### AX3 實測

358pt＝390−16×2；正文／動作40pt、fixed-width與自動高度。表中行數來自官方Get文字高度÷行高，並以匯出圖視看。Tab四欄各89.5pt，四個標籤各1行。互動目標實測均≥44pt；靜態圖不代表原生Dynamic Type已測。

OTP依VR mn-4與品牌tokens.md的fs-otp規則使用Courier Prime 52pt；這是等寬數字例外，不把正文縮小。單格53×76pt，6格＋5個8pt間隔＝358pt。Apple／Google為官方點陣示意，實作用原生控制項，不宣稱點陣有可重排40pt文字。

| ID | 定義 | 寬 × 高 pt | 文字依序行數 |
| --- | --- | ---: | --- |
| `YWBav` | cmp/Button Primary · AX3 | 358 × 200.00 | 3 |
| `lAKcR` | cmp/Button Secondary · AX3 | 358 × 88.00 | 1 |
| `WzoZS` | cmp/Button Text · AX3 | 358 × 144.00 | 2 |
| `ZHbY7` | cmp/Chip · AX3 | 358 × 136.00 | 2 |
| `TYVis` | cmp/Nav Header · AX3 | 358 × 240.00 | 1／2 |
| `E7hep` | cmp/Section Title · AX3 | 358 × 112.00 | 2 |
| `Puhr6` | cmp/Family Scope Note · AX3 | 358 × 80.00 | 1 |
| `F7ROI` | cmp/List Row · AX3 | 358 × 370.00 | 1／2／1 |
| `x9L7US` | cmp/Tab Bar · AX3 | 358 × 140.00 | 1／1／1／1 |
| `xWtkY` | cmp/Empty State · AX3 | 358 × 620.00 | 2／4／1 |
| `VdPW8` | cmp/Button Apple · AX3 | 358 × 83.79 | 官方點陣，不適用 |
| `IDvsb` | cmp/Button Google · AX3 | 358 × 57.28 | 官方點陣，不適用 |
| `A2piF` | cmp/Text Field · AX3 | 358 × 320.00 | 1／2／2 |
| `F8AZF` | cmp/Button Icon / Labeled · AX3 | 358 × 80.00 | 1 |
| `hBVjU` | cmp/Button Icon / Labeled Vertical · AX3 | 358 × 124.00 | 1 |
| `P7DYXt` | cmp/OTP Cell · AX3 | 53 × 76.00 | 0 |
| `qQ0jL` | cmp/OTP Cell / Filled · AX3 | 53 × 76.00 | 1 |
| `DSnyu` | cmp/OTP Cell / Focused · AX3 | 53 × 76.00 | 1 |

### 官方登入圖稿 provenance

下載／渲染日期2026-10-13（Asia/Taipei）。兩個元件引用相對assets檔案，無data URI。

- Apple：[Sign in with Apple / 官方按鈕服務](https://developer.apple.com/documentation/signinwithapplerestapi/get-a-sign-in-with-apple-button-that-is-center-aligned)，black／continue／zh_TW／188×44pt／scale2，原文「透過 Apple 繼續」。既有376×88資產bytes與SHA不變；`zjeFm`188×44命中區不變。
- Google：[Google Identity Services for Web](https://developers.google.com/identity/gsi/web/reference/js-reference)官方`renderButton`，載入`https://accounts.google.com/gsi/client?hl=zh-TW`；locale `zh-TW`、standard／outline／large／continue_with／rectangular／width250。**官方 branding 包僅英文 PNG，繁中版由官方 SDK 渲染**。
- SDK版本：官方web endpoint自動更新、未公開semver；不捏造版本號。採2026-10-13同渲染瀏覽器取得的SDK快照識別：276700bytes，SHA256 `217de26e415f3d85403d2d8a0b7f37ad35e3abb1777d12214a5f32f9401b3bcd`。暫存來源檔另加1個換行，其檔案SHA為`cea33b43b48122e3f162394ec44ad62fefc2c1872f8ede8a73482fb4a7c9505f`；去掉新增換行即為上述官方response SHA。完整版本限制與fingerprint方法見manifest。
- SDK原文字串「透過 Google 帳戶繼續操作」，CSS字體Google Sans 500／14px，色值#3C4043、白底、#DADCE0框。使用官方輸出，未改字、改字體或自繪。Pen1.2.16的Chromium152.0.7977.130以deviceScaleFactor2截取完整250×40CSSpx按鈕，得到500×80 PNG；元件外層250×44pt命中區，圖稿不變形。
- 素材`assets/google-sign-in-ios-light-zh-TW@2x.png`，SHA256 `9b95700c661bfdafd7795fcc7e512859a6514ac4624f98860f5e1801988a640f`，16320bytes；一般定義`qmcWS`與AX3`IDvsb`都引用它，AX label與SDK原文相同。
- **動詞不一致**：Apple「透過 Apple 繼續」vs Google「透過 Google 帳戶繼續操作」為兩家官方字串，不是設計決定。r1i裁決採SDK原文／字體，取代r1h的短文案／Roboto條件。

此為SDK視覺渲染；使用placeholder client ID，未執行登入或宣稱原生驗證通過。

### 實算對比

使用WCAG sRGB相對亮度公式，全部≥4.5:1。主鈕5.624:1低於7:1的AAA期望，保留既定色票並列informational。

| 前景 | 背景 | 比值 |
| --- | --- | ---: |
| #8E2447 | #F3C8D4 | 5.624:1 |
| #8E2447 | #FFFFFF | 8.422:1 |
| #8E2447 | #F6DDE2 | 6.561:1 |
| #715C65 | #FAF3F5 | 5.614:1 |
| #715C65 | #FFFFFF | 6.139:1 |
| #362B2F | #FAF3F5 | 12.442:1 |
| #3C4043 | #FFFFFF | 10.466:1 |
| #FFFFFF | #000000 | 21.000:1 |

### r2 待辦

**已轉r2，附清單**。18個純icon動作跨10板，下面涵蓋全部13板。r2及遷移使用`cmp/Button Icon / Labeled`（`Vy6NW`）或`Labeled Vertical`（`Qzs1X`），每個動作有常駐文字。A2舊ID與目前可Get的路徑同列；沒有另開後續票。

| 板ID | 目前動作ID → 建議標籤（A2沿革） |
| --- | --- |
| `ev2Pc` | 無 |
| `rsm56` | `jhJOL/xWRP3` → 通知（A2 `jijrr`）；`fp3pA/oAT3c/wtgxf` → 更多選項（A2 `dnOUH`） |
| `M7qpWP` | `VR4q4/IRH6k` → 返回（A2 `TEBBy`）；`z34rVC/wtgxf` → 更多選項（A2 `tiEk3`）；`FHrWY` → 傳送留言（A2 `UBUlb`） |
| `WavOD` | 無 |
| `ftrBE` | 無 |
| `e347tY` | `PIYIA/krKB0` → 返回（A2 `oht9A`） |
| `CxGiV` | `x4pFP/n839ci` → 查看媽媽（A2 `gNxjn`）；`DkYgE/n839ci` → 查看爸爸（A2 `C6uU5E`）；`HHFSL/n839ci` → 查看阿嬤（A2 `wPjty`） |
| `LefzY` | `H1K2h/krKB0` → 返回（A2 `FtgLT`） |
| `m8Dfo` | `X8VMJ/nPBZb` → 返回（A2 `Q0cDAS`）；`X8VMJ/cFQSZ` → 更多選項（A2 `jhmIE`） |
| `Y506Lc` | `L0ok0/U15iFr` → 返回（A2 `X9nkc6`） |
| `MZghz` | `e7RVQ/IRH6k` → 返回（A2 `TaBbn`）；`Qcigg/OdDUh` → 清除搜尋（A2 `bYwoa`） |
| `g5YJ4r` | `imt1I/IRH6k` → 返回（A2 `fsjM4`） |
| `Qr7b0` | `y2k9h/nPBZb` → 返回（A2 `FxJ8l`）；`y2k9h/cFQSZ` → 更多選項（A2 `GoBqy`） |

### 實例AX與節點沿革

53筆source AX語意已全部對應新路徑，官方Get確認53/53 context原值保留；manifest `source_accessibility_annotations`記錄當前ID、A2舊ID、原metadata與繼承觀察值。**未宣稱ref metadata override已修復**；依r1g裁決採manifest作實作語意來源，屬informational。Family Context Label本身已改成非互動role=text。

| 板ID | A2 authored節點 | 現在 authored節點 | A2 refs | 現在 refs | 現在展開節點 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `ev2Pc` | 15 | 15 | 2 | 2 | 17 |
| `rsm56` | 17 | 17 | 10 | 10 | 70 |
| `M7qpWP` | 16 | 16 | 8 | 8 | 45 |
| `WavOD` | 17 | 17 | 11 | 11 | 61 |
| `ftrBE` | 39 | 39 | 9 | 9 | 72 |
| `e347tY` | 36 | 36 | 9 | 9 | 50 |
| `CxGiV` | 21 | 21 | 8 | 8 | 66 |
| `LefzY` | 21 | 21 | 9 | 9 | 43 |
| `m8Dfo` | 23 | 23 | 5 | 5 | 35 |
| `Y506Lc` | 38 | 38 | 8 | 8 | 52 |
| `MZghz` | 29 | 29 | 7 | 7 | 60 |
| `g5YJ4r` | 23 | 23 | 4 | 4 | 33 |
| `Qr7b0` | 10 | 10 | 5 | 5 | 43 |

### 新增／重建定義

包含真實畫面狀態變體、語意更正後的新定義ID與新增AX3。完整119實例前後沿革在manifest `original_ref_lineage`。

| ID | 定義 |
| --- | --- |
| `f05EGv` | cmp/Button Text / Comment |
| `B4AA9w` | cmp/Button Icon / More |
| `E6dox` | cmp/Button Icon / Back |
| `cRytC` | cmp/Button Icon / Notify |
| `FHO6v` | cmp/Button Icon / Send |
| `eJdEV` | cmp/Button Icon / Clear |
| `iMYQ4` | cmp/Button Icon / Disclosure |
| `f2bLlD` | cmp/Button Icon / Close |
| `Qzs1X` | cmp/Button Icon / Labeled Vertical |
| `qmcWS` | cmp/Button Google |
| `gKW4U` | cmp/Chip / Selected Filled |
| `YxEPY` | cmp/Chip / Unselected |
| `Sy8pQ` | cmp/Chip / Unselected on Page |
| `c8VHv` | cmp/Chip / Unselected Outlined |
| `o3fhUh` | cmp/Chip / Selected Avatar |
| `S2s15` | cmp/Family Context Label |
| `WC1e0` | cmp/Section Title / 17 pt Medium |
| `ySqEr` | cmp/Family Scope Note / Muted Privacy |
| `j8K62` | cmp/Family Scope Note / Muted |
| `BDSwB` | cmp/Family Scope Note / Muted Empty Album |
| `IDvsb` | cmp/Button Google · AX3 |
| `A2piF` | cmp/Text Field · AX3 |
| `F8AZF` | cmp/Button Icon / Labeled · AX3 |
| `hBVjU` | cmp/Button Icon / Labeled Vertical · AX3 |
| `P7DYXt` | cmp/OTP Cell · AX3 |
| `qQ0jL` | cmp/OTP Cell / Filled · AX3 |
| `DSnyu` | cmp/OTP Cell / Focused · AX3 |

### 全部共用元件

命名規則：`cmp/家族 / 狀態`；大字變體以` · AX3`結尾。

| ID | 定義 | authored實例數 |
| --- | --- | ---: |
| `omZ3B` | cmp/Status Bar | 12 |
| `HH1QX` | cmp/Nav Header | 1 |
| `P7mWr` | cmp/Nav Header / Back Balanced | 3 |
| `rDHvN` | cmp/Nav Header / Right Text | 3 |
| `J8CcLb` | cmp/Nav Header / Back and Text | 2 |
| `Wz0yi` | cmp/Nav Header / Back and Icon | 2 |
| `z6ri9` | cmp/Nav Header / Notification | 1 |
| `KQFqi` | cmp/Button Primary | 7 |
| `vMRIi` | cmp/Button Primary / Icon 44 | 1 |
| `o9DR9i` | cmp/Button Secondary | 1 |
| `AzENe` | cmp/Button Text / Icon on Surface | 1 |
| `RAFgI` | cmp/Button Text / Like | 1 |
| `f05EGv` | cmp/Button Text / Comment | 1 |
| `Sm3n8` | cmp/Button Text / Compact Add | 1 |
| `SpvTW` | cmp/Button Text / Add | 1 |
| `wsApu` | cmp/Button Text / Record Link | 1 |
| `spdU6` | cmp/Button Text / Compact | 4 |
| `r7FT9D` | cmp/Button Text / Outlined Link | 1 |
| `B4AA9w` | cmp/Button Icon / More | 2 |
| `E6dox` | cmp/Button Icon / Back | 4 |
| `cRytC` | cmp/Button Icon / Notify | 1 |
| `FHO6v` | cmp/Button Icon / Send | 1 |
| `eJdEV` | cmp/Button Icon / Clear | 1 |
| `iMYQ4` | cmp/Button Icon / Disclosure | 1 |
| `f2bLlD` | cmp/Button Icon / Close | 0 |
| `Vy6NW` | cmp/Button Icon / Labeled | 0 |
| `Qzs1X` | cmp/Button Icon / Labeled Vertical | 0 |
| `Umbo7` | cmp/Tab Bar | 2 |
| `rfO68` | cmp/Tab Bar / Selected 2 | 2 |
| `doiqi` | cmp/Tab Bar / Selected 3 | 1 |
| `o5gk0` | cmp/Tab Bar / Selected 4 | 1 |
| `zjeFm` | cmp/Button Apple | 0 |
| `qmcWS` | cmp/Button Google | 0 |
| `gKW4U` | cmp/Chip / Selected Filled | 3 |
| `TKP5U` | cmp/Chip / Selected Outlined | 2 |
| `YxEPY` | cmp/Chip / Unselected | 4 |
| `Sy8pQ` | cmp/Chip / Unselected on Page | 2 |
| `c8VHv` | cmp/Chip / Unselected Outlined | 1 |
| `AbF6y` | cmp/Chip / Unselected Avatar | 1 |
| `o3fhUh` | cmp/Chip / Selected Avatar | 0 |
| `dqH6x` | cmp/Menu Trigger / Avatar | 1 |
| `ztLwH` | cmp/Menu Trigger / Tag | 1 |
| `yG31M` | cmp/Menu Trigger / Date | 1 |
| `S2s15` | cmp/Family Context Label | 1 |
| `PkeXE` | cmp/Avatar / 28 pt | 2 |
| `NxYOK` | cmp/Avatar / 32 pt | 1 |
| `Xgk7U` | cmp/Avatar / 44 pt | 7 |
| `FF1yR` | cmp/Avatar / 48 pt | 1 |
| `fzLJC` | cmp/Avatar / 84 pt | 1 |
| `rtKjT` | cmp/Text Field | 0 |
| `V0xV0` | cmp/Text Field / Comment | 1 |
| `kgvVr` | cmp/Text Field / Multiline | 1 |
| `fBw8K` | cmp/Text Field / Search | 1 |
| `ojvcu` | cmp/OTP Cell | 0 |
| `B9wID` | cmp/OTP Cell / Filled | 0 |
| `v7CIP` | cmp/OTP Cell / Focused | 0 |
| `l0LrlB` | cmp/Section Title | 3 |
| `geONL` | cmp/Section Title / 22 pt | 3 |
| `WC1e0` | cmp/Section Title / 17 pt Medium | 1 |
| `TJsFD` | cmp/Family Scope Note | 1 |
| `ySqEr` | cmp/Family Scope Note / Muted Privacy | 1 |
| `j8K62` | cmp/Family Scope Note / Muted | 1 |
| `BDSwB` | cmp/Family Scope Note / Muted Empty Album | 1 |
| `dSNcO` | cmp/Card Post | 1 |
| `vhkQe` | cmp/Card Album | 4 |
| `VJPTn` | cmp/Comment Row | 1 |
| `rTQZR` | cmp/Post Author | 2 |
| `Xu5Bf` | cmp/Post Reaction Summary | 2 |
| `y9s1z` | cmp/Post Actions | 2 |
| `PiIWd` | cmp/List Row | 3 |
| `KeOi7` | cmp/Empty State | 1 |
| `YWBav` | cmp/Button Primary · AX3 | 0 |
| `lAKcR` | cmp/Button Secondary · AX3 | 0 |
| `WzoZS` | cmp/Button Text · AX3 | 0 |
| `ZHbY7` | cmp/Chip · AX3 | 0 |
| `TYVis` | cmp/Nav Header · AX3 | 0 |
| `E7hep` | cmp/Section Title · AX3 | 0 |
| `Puhr6` | cmp/Family Scope Note · AX3 | 0 |
| `F7ROI` | cmp/List Row · AX3 | 0 |
| `x9L7US` | cmp/Tab Bar · AX3 | 0 |
| `xWtkY` | cmp/Empty State · AX3 | 0 |
| `VdPW8` | cmp/Button Apple · AX3 | 0 |
| `IDvsb` | cmp/Button Google · AX3 | 0 |
| `A2piF` | cmp/Text Field · AX3 | 0 |
| `F8AZF` | cmp/Button Icon / Labeled · AX3 | 0 |
| `hBVjU` | cmp/Button Icon / Labeled Vertical · AX3 | 0 |
| `P7DYXt` | cmp/OTP Cell · AX3 | 0 |
| `qQ0jL` | cmp/OTP Cell / Filled · AX3 | 6 |
| `DSnyu` | cmp/OTP Cell / Focused · AX3 | 0 |

### 審查與未完成

本輪實際1輪內部凍結複核，含1次minor修正後追驗；視覺 reviewer 對目前原生SHA回報 APPROVE，delivery verifier 回報 PASS。最後只更新文件狀態與審查紀錄，設計及PNG維持凍結。先前r1f／r1e紀錄完整保留manifest revision_history，Claude VR R1的A2結論為ITERATE，不改寫歷史。

- 四項MAJOR與命名／排序／用途／AX3／2x匯出已修正；內部抓到未選外框Chip缺strokeWidth，已補1pt，只影響庫內範例。
- INFORMATIONAL：18純icon動作已轉r2；53實例AX依manifest；官方provider AX3點陣示意；無corner_anchor元件，皆依r1g裁決。
- INFORMATIONAL：原生VoiceOver／DynamicType／鍵盤／登入與既有整屏AX3未驗證，留r2／遷移。
- INFORMATIONAL：GIS不提供公開semver，以官方URL、日期、環境與來源SHA識別。
- INFORMATIONAL：保存＋Get讀回完成；共享Pen未關閉重開，獨立重開驗證未做。
- 待Claude：凍結下一個設計commit A、以`scripts/design/overflow-scan.js`跑正典全樹收據與gates、後續盲審。Codex未跑全樹scanner、未寫`design/evidence`，不填虛構0。

暫存官方Get／像素／AX尺寸佐證位於`/tmp/LS-511-r1g-evidence/`，原生重匯位於`/tmp/LS-511-r1i-final-native-v3/`。這些不是Git錨定收據。

### 目前交付 SHA256

README不自列hash，避免循環參照；manifest不自列hash，由本表列出。

| 路徑 | SHA256 |
| --- | --- |
| `.gitattributes` | `41d1d6b8931ca0534a187b19f57585d644616540ddc344cb1d0661a449524827` |
| `SCREEN-MANIFEST.json` | `018ed3fc29e010660cfe2d679c15d4a62e43cd98554a194ec9518cf7260bb8c9` |
| `assets/app-icon.png` | `356a7f56136abe8068c7c2d21a3dc73d6287e5faea88ec8186e79361d7d77a37` |
| `assets/apple-sign-in-zh-TW@2x.png` | `81c4419beb013011e511b2bed6976004c4d2c28a4316d09d9a66577f1449ece2` |
| `assets/child-leaf.jpg` | `f57ac0bbdab129a61dd51a99eb8c0444c531075cfd1705d6b651524645b8cf7f` |
| `assets/child.jpg` | `768dc67cfcb193a6fe344af6dabab781153c000926b871847917e38bfeebf127` |
| `assets/dad.jpg` | `2e5538256f84012de3f3f21f92682a29f10e620bc982f2ef0ec9ce71fcc19fd4` |
| `assets/family-moment.jpg` | `b603e388bdd7638b2a17c6cb9cfb1ac236e1394b2fe6c3bb06220af37a3a3754` |
| `assets/family-picnic.jpg` | `18d2601ab4bc6e4bbd737ff916aae6ca8368ecbdc6bba612577cbc405e2184ff` |
| `assets/google-sign-in-ios-light-zh-TW@2x.png` | `9b95700c661bfdafd7795fcc7e512859a6514ac4624f98860f5e1801988a640f` |
| `assets/grandma.jpg` | `2e4faf9cb95ca983c64d907a951998d67a9e55d1699e2f906f0a41c8b965ee5d` |
| `assets/mandarin-sticker.png` | `e25b803b978c20bf9e7f61ca30882aa766fdc06c2e8f97db049afa82b5bbef0b` |
| `assets/mom.jpg` | `dbef7acf304bd38e436824f3c0469724659da3d9c245879edff9f15e0774ccf4` |
| `assets/wordmark.png` | `f17e92c5ffe215356ff5a8d54ad25f842efa11d4c49fbc6ced1707be3c38195b` |
| `exports/00-components-ax3-inputs.png` | `abbdc13cab5c484c3e3edb2f396791451c28a2f702836192c755cc3eec7fad62` |
| `exports/00-components-ax3.png` | `c29759afc0d5195c86d68db256d0bf42a16fc0d35746a29ac12157892430324d` |
| `exports/00-components-content.png` | `70670feaa2ef17430e69a4766e4674960bfd04bf5c737fb9c8f6a0c77aae6ff4` |
| `exports/00-components-inputs.png` | `59ddce5113e21959e3d4a38124000fc0948b3d19ed15b30f01151ef0f8728af2` |
| `exports/00-components.png` | `7b9b6c3ff81d5a3ef1a0e35c4cf7ea74ac7bfd8723e327b4f69ae409f8c9185e` |
| `exports/01-home.png` | `1d60265c62df0752ece5e5b382b93db8b3ec1cb0c977c251713cc5171817d1ea` |
| `exports/02-memory.png` | `49b5bd789b08b60efaa5e051c1103e71950270b586a4db6f970082db3a8a2bee` |
| `exports/03-albums.png` | `29eb1594b70dc13e19094cbfc25538f12c1b138c02384eb3366de07c49f33f61` |
| `exports/04-child.png` | `8818254dd95ec5c304a72eab11a27973c275cb7a58d51e5c3a896d0b171aa710` |
| `exports/05-food.png` | `ea24ec45a2c9f13339100d01af3a7177b1a3f82eb8e8af76bd002751f1db16a7` |
| `exports/06-family.png` | `782181f16ad89e92275ad3d92f05067807238998c6b46dcce59b71b883f2eb7a` |
| `exports/07-composer.png` | `e6f353c5b2490ea45e414a2e0e03f63bd3e452f3fe4069360b246e825a6019b6` |
| `exports/08-album-detail.png` | `ec00fc0dcc62854d151bcf6d04cecb200978236d37c2d22b19ca5de683bf2fd9` |
| `exports/09-notifications.png` | `ababde8738b64ea370348fdf6a53996833630fb14e926078ccab08e1035b2765` |
| `exports/10-search.png` | `44d65177985d4304c6db1699218a11d5158ecbeac78b211feefbcfd552611e3b` |
| `exports/11-invite.png` | `427c717b8fe4df51fe8927b35be1a1d934d1e1df8da2976888ffa8e7a95694cd` |
| `exports/12-album-empty.png` | `52a583ade46b5adfe437580fd4b4e185584cd23d199b69ece15edcee22569356` |
| `littlesprout-soft-social.pen` | `14cc71bc9376ea7b042f23ce3940b6163591a93a283f221b78624aa33c7439f8` |
| `skill/SKILL.md` | `9b4a627dc735bf3f26209a6751d1002ef0ef8dd0800ae23eb099850f13a2e760` |
| `skill/agents/openai.yaml` | `ab452d2f8df8e0ec0342dd7beeef04bf4a33b3c3cb0091eec15348b250a26fa3` |
| `skill/references/baseline.md` | `b5208d9136068d815efd8f8e3e0dd4d8e0187c3b54870f6fa6974aa00c44a095` |
| `skill/references/images/growth.png` | `0a8369f1117f7b07b40956104417c0aa37e9a1282ef6632d450785ed0db67da2` |
| `skill/references/images/home.png` | `18b6fd6fa4ac9b460c1bd2ce1c12beec7cd0bcbbe363c75ab2fefaea69ed0377` |
| `skill/references/visual-system.md` | `3902d2565485113a6986fde314573a804157c26714dee254409822b062281e30` |
