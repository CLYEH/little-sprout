#!/usr/bin/env python3
# gh_marker_guard.py — LS-682：擋 agent 用 `gh` 把核可標記／正式站部署 token 寫進 GitHub（PreToolUse hook 的判定引擎）。
# 由 scripts/hooks/gh-marker-guard.sh 呼叫（stdin 餵完整 hook JSON），不直接註冊進 settings.json。
#
# 為什麼：破壞性變更的核可 gate（approval-comment-check.sh）認「repo owner 帳號的 PR 留言、標記獨佔一行」。agent 用的就是
# owner 的 gh 登入，留言裡只要把標記引用成一行，就會被算成使用者核可。這裡在寫出去之前擋；核可 gate 認定的條件不動，
# 使用者自己留標記（網頁／手機／自己的終端機）不經過這個 hook。
#
# 字樣（MARKERS）：與 destructive-approval-check.sh、migration-immutable-check.sh、prod-push-guard.sh 相同，自測從那三支腳本
# 讀出來比對，改名會紅。只要出現就擋，不看是否獨佔一行——判斷「引用得安不安全」不值得冒險，要提到時寫「核可標記」即可。
#
# 管哪些命令（gh 2.103 逐一對過 `gh pr --help`／`gh issue --help`）：`gh pr|issue` 帶 body／comment 的全部子命令——create（別名
# new）、comment、review、edit、close、reopen、merge、revert（issue artifact create／edit 同樣命中）——以及會寫入的 `gh api`
#（非 GET 的 method，或帶欄位／--input 而沒有明寫 GET）。主 session 與 subagent 都擋。唯讀的 gh（view／list／api GET）不管。
#
# 規則（任一命中即 deny）：
#   G0 輸入或引擎異常、判定超過 TIME_LIMIT 秒。Claude Code 對逾時的 hook 預設是放行，所以要在它逾時之前自己先擋
#      （接線另設 onFailure: block，管 bash 殼或 python 本身卡住）。
#   G1 命令會執行 gh 寫入，且命令文字任何位置出現字樣——含 heredoc、引號拆開、變數拼接、`$'\x..'`、printf 格式字串。
#   G2 內文來源檔出現字樣：--body-file／-F、`gh api -F k=@檔`、--input、`< 檔`、管線上游與命令替換所讀的檔（含 glob）、
#      xargs 帶進來的內容、同一條命令先寫出內文檔時寫它的那段命令所讀的檔（重導、tee、cp／mv／install／rsync／ln 含複製到
#      目錄、sed -i；包在 bash -c／eval／命令替換裡寫的也算）。路徑跟著 cd 走，離開子殼就回到原處（LS-687）。
#   G3 內文來源無法靜態解析：檔案不存在或讀不到、路徑或內文裡的變數查不到來源（read／while read／未賦值）、內文用到位置參數
#      （$1、$@）或陣列、gh 的旗標放在展不開的變數裡、內文由程式產生（含 `--body "$(程式)"`、同一條命令先用程式碰過內文檔
#      ——curl -o、dd、patch、git checkout 與任何不認得的命令，參數提到該檔就算）、gh 寫入由 python／node 等內嵌程式呼叫、
#      命令無法斷詞。值查得到的旗標變數（`O="-F 檔"; gh … $O`）攤開後照 G2 掃。
#      函式本體裡的 gh 同樣看，單行或多行寫法都算（LS-690）；本體裡 cd 過，之後的相對路徑視為看不到。
#      命令替換裡輸出不會是使用者文字的命令（date、git rev-parse、gh 只取編號／網址之類）不算。
# 引號裡以 gh 開頭的整句字面當命令看（`watch 'gh …'`、`echo 'gh …' | bash`）。echo／printf／grep／rg／git commit 之類的引數
# 符合下列任一條才當說明文字放過（白名單，LS-690），其餘照命令掃：
#   (a) 輸出只到終端機：在最外層（不在命令替換、函式、bash -c 裡），沒寫檔，下游都在 TEXT_PIPE_CMDS，所在的群組沒接管線或寫檔；
#   (b) 整條命令每一段都在 INERT_CMDS／INERT_GIT，沒有東西會執行文字或檔案。
#
# 已知盲區（docs/COLLABORATION.md §7）——這道守門防的是無意間引用，不是刻意繞過：
#   - 只管 Claude Code 的 Bash 工具。其他以同一帳號留言的管道不經過它：Codex、瀏覽器、連接器類工具、curl 直打 API。
#   - gh 寫入包在腳本檔裡執行（`bash x.sh`、`python3 x.py`）；自訂的 gh alias／extension。
#   - 同一條命令裡由下列方式改掉內文檔：shell 腳本（`bash x.sh 內文檔`——先驗內文再送出是日常寫法，不能擋）、參數沒寫出檔名的
#     命令（tar／unzip／git stash pop／gh run download／scp 到目錄）、sed／awk 程式裡的 r／w 檔名、迴圈後段（下一圈才讀到）、
#     `&` 背景工作、目的地展不開而且檔名也對不上的寫檔（`cp 檔 "$未知"`、`> "$未知"`）。
#   - `env -C <目錄> gh …`：目錄不跟，內文檔仍以原本的目錄解析。
#   - 印出來再執行、但字面不是以 gh 開頭（`echo 'cd x; gh …' | bash`、`git log --format='gh …' | sh`）。
#   - `case` 分支裡同一行的 `gh "$@"`（`a) gh "$@" ;;`）、把內文藏進 alias；`rsync -t 檔 檔`（單獨的 -t 被當成
#     目錄旗標，-a／-rt 不受影響）。
#   - PR 內文取自 commit 訊息（--fill 系列）、範本或編輯器（--template／--recover／--editor）。
#   - 命令執行當下才組出來的字樣：文字經 sed／tr／awk 改寫後才變成字樣、內文檔在判定之後被別的行程改掉。
#   - `gh api` 只追 body／query 欄位的變數來源；其他欄位與標題只看命令文字。gh discussion／release 不管（核可 gate 不讀它們）。
import glob
import json
import os
import re
import signal
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pretool_engine as E  # noqa: E402  斷詞、保留字、賦值判定
import main_checkout_guard as M  # noqa: E402  命令位置、位置參數、重導判定

COLL_REF = "docs/COLLABORATION.md §7"
MARKERS = ("DESTRUCTIVE-APPROVED", "MIGRATION-REWRITE-APPROVED", "PROD-PUSH-APPROVED-BY-USER")
TIME_LIMIT = 4  # 秒；須明顯小於 settings.json 的 timeout（10）
MAX_DEPTH = 8

KINDS = ("pr", "issue", "api")
WRITE_VERBS = {"new", "create", "comment", "review", "edit", "close", "reopen", "merge", "revert"}
GH_RE = re.compile(r"(?<![\w.-])gh(?![\w.-])|\$\S{1,60}\s+(?:pr|issue|api)\s")
LOOSE_SPLIT_RE = re.compile(r"[\s'\",;|&()\[\]`]+")
GH_WINDOW = 40   # 判斷是不是 gh 寫入時，gh 之後最多看這麼多個字（限制長命令的成本）
# 內嵌程式直接呼叫 gh：["gh", "pr", …] 或 system("gh pr …")。只是在字串裡提到 gh（改文件、改票文）不算
CALL_RE = re.compile(r"""(['"])gh\1\s*,|\b(?:run|call|check_call|check_output|getoutput|system|popen\d?|exec\w*|spawn\w*|qx)\s*[({]?\s*"""
                     r"""[rfb]{0,2}['"`]{1,3}[^'"`\n]{0,200}?(?<![\w.-])gh\s""", re.I)
EXEC_RE = re.compile(r"\bsubprocess\b|\bos\.(?:system|popen)|\bchild_process\b|\bsystem\s*\(")
# 前處理把命令替換換成 $__S<n>__、heredoc 內文換成 $__H<n>__
VAR_RE = re.compile(r"\$(?:\{([A-Za-z_]\w*)\}|(__[SH]\d+__)|([A-Za-z_]\w*))")
PARAM_RE = re.compile(r"\$\{([A-Za-z_]\w*)(?!\[)[^}\w][^}]*\}")   # ${x%…}、${x:-…}：值不展開，只追來源
# 去掉上面兩種之後還剩的 `$`：位置參數 $1／$@／$*、陣列 ${a[@]}、間接 ${!x}——靜態看不出內容
OPAQUE_RE = re.compile(r"\$(?:[0-9@*]|\{)")
FLAG_RE = re.compile(r"--?[A-Za-z]")
QUOTED_RE = re.compile(r"'[^']*'|\"(?:\\.|[^\"\\])*\"|\\.", re.S)
DURATION_RE = re.compile(r"\d+(?:\.\d+)?[smhd]?")
WHOLE_VAR_RE = re.compile(r"^\$\{?\w+\}?(?:/\S*)?$")
FD_DUP_RE = re.compile(r"\d*>&(?:\d|-)")
APPEND_ASSIGN_RE = re.compile(r"^([A-Za-z_]\w*)\+=(.*)$", re.S)
BODY_FILE_RE = re.compile(r"^(?:--body-file(?:=(.*))?|-[dfwacresm]*F(.*))$", re.S)
API_TEXT_KEY_RE = re.compile(r"body|query", re.I)
GLOB_RE = re.compile(r"[*?\[]")
LIT = "\ue000"   # 不會展開的 `$`（單引號內、跳脫過）
TICK = "\ue001"  # 同上，反引號
STDIN = {"-", "/dev/stdin"}
GROUP = ("(…)", False)
# 內容完全由「命令文字＋所讀的檔」決定的命令：掃過這兩者就知道它會輸出什麼
LITERAL_CMDS = {"echo", "printf"}
COPY_CMDS = {"cp", "mv", "install", "rsync", "ln"}
CONCAT_CMDS = {"cat", "head", "tail", "tee"} | COPY_CMDS
FILTER_CMDS = {"sed", "awk", "grep", "tr", "cut", "sort", "uniq", "fold", "nl", "jq", "rev", "tac", "paste"}
# 輸出不會是使用者寫的文字
SAFE_CMDS = {"date", "basename", "dirname", "pwd", "wc", "mktemp", "seq", "uname", "hostname", "whoami", "id", "nproc",
             "shasum", "sha256sum", "md5", "md5sum", "true", ":", "test", "[", "cd", "pushd", "popd", "set", "sleep"}
SAFE_GIT = {"rev-parse", "rev-list", "merge-base", "describe", "symbolic-ref", "hash-object", "branch"}
SAFE_GH_FIELDS = {"number", "url", "state", "headRefOid", "headRefName", "baseRefName", "databaseId", "id", "conclusion",
                  "status", "event", "createdAt", "updatedAt", "mergedAt", "closedAt", "isDraft", "mergeStateStatus",
                  "mergeable", "mergeCommit", "additions", "deletions", "changedFiles", "attempt", "headSha"}
SCRIPT_CMDS = {"sed", "awk", "grep", "jq"}   # 第一個位置參數是程式或樣式，不是檔案
# 參數裡提到內文檔也不會改它的命令；其餘（curl -o、dd of=、patch、不認得的程式）一律當成碰過
NO_WRITE_CMDS = LITERAL_CMDS | CONCAT_CMDS | FILTER_CMDS | SAFE_CMDS | {
    "ls", "stat", "file", "diff", "cmp", "less", "more", "bat", "rg", "egrep", "fgrep", "xxd", "od", "strings", "rm", "mkdir",
    "rmdir", "touch", "chmod", "gh", "open", "column", "export", "local", "declare", "readonly", "typeset", "unset", "source",
    ".", "exit", "return", "kill", "wait", "sleep", "[[", "for", "case", "function"}
VAR_READERS = {"read", "mapfile", "readarray", "getopts"}
GREP_CMDS = {"grep", "egrep", "fgrep", "rg"}
TEXT_GIT = {"commit", "grep", "log", "show", "diff", "tag", "merge"}   # rebase --exec、submodule foreach 會執行引數，不在內
# 說明文字的白名單（LS-690 R2）。列「會執行的寫法」列不完，所以只列確定不會執行的；不在內的一律當成可能執行。
# sed／awk 有執行命令的語法（e、system），rg 有 --pre，都不列。
TEXT_PIPE_CMDS = {"cat", "head", "tail", "grep", "egrep", "fgrep", "tr", "cut", "sort", "uniq", "fold", "nl", "rev", "tac", "paste",
                  "wc", "jq", "column"}
INERT_CMDS = (TEXT_PIPE_CMDS | LITERAL_CMDS | SAFE_CMDS | COPY_CMDS | VAR_READERS | {
    None, "rg", "tee", "ls", "stat", "file", "diff", "cmp", "rm", "mkdir", "rmdir", "touch", "chmod", "gh", "export", "local", "declare",
    "readonly", "typeset", "unset", "exit", "return", "[["}) - {"rsync"}
INERT_GIT = SAFE_GIT | {"grep", "log", "show", "diff", "status", "add"}   # commit／push／merge 會跑 git hook，不在內
FUNC_RE = re.compile(r"[({]*[^\s(){}$'\"=]+\(\)(.*)", re.S)   # `post(){`、`post()(gh`
# install 的短旗標：前面可以黏不帶值的字母（-Dm 644）；-D／-S／-T 在 BSD 與 GNU 意思不同，一律當成不帶值（只會多擋）
INSTALL_FLAG_RE = re.compile(r"-[bCcDdpsv]*([mogfBhlMNt])(.*)", re.S)
INSTALL_LONG = {"--mode", "--owner", "--group", "--suffix"}
DECL_CMDS = {None, "export", "local", "declare", "readonly", "typeset"}


class Deny(Exception):
    pass


class TooSlow(Exception):
    pass


def has_marker(text):
    return any(m in text for m in MARKERS)


def deny_marker(where):
    raise Deny(f"{where}含有核可標記或正式站部署 token 的字樣。這些字樣只能由使用者本人寫——agent 與使用者共用同一個 GitHub "
               f"帳號，寫出去就會被 gate 當成使用者核可。請改寫成「核可標記」之類的說法；需要核可時停下回報使用者")


def deny_unseen(why):
    raise Deny(f"看不到要送出的內文（{why}），無法確認有沒有核可標記。請先把內文寫成檔案（字面路徑），再用另一條命令 "
               f"`gh … --body-file <檔>` 送出")


def unescape(s):
    """`$'…'`、printf 格式、echo -e 的跳脫序列。"""
    def rep(m):
        x = m.group(1)
        if x[0] in "xuU" and len(x) > 1:
            return chr(min(int(x[1:], 16), 0x10FFFF))
        if x[0] in "01234567":
            return chr(int(x, 8) & 0xFF)
        return {"n": "\n", "t": "\t", "r": "\r"}.get(x, x)
    return re.sub(r"\\(x[0-9A-Fa-f]{1,2}|u[0-9A-Fa-f]{1,4}|U[0-9A-Fa-f]{1,8}|[0-7]{1,4}|.)", rep, s, flags=re.S)


def norm(tok):
    """`${X}` 與 `$X` 視為同一個寫法：路徑展不開時靠字面對上「先寫檔、後引用」的兩處。"""
    return VAR_RE.sub(lambda m: "$" + (m.group(1) or m.group(2) or m.group(3)), tok)


def clean(tok, quoted):
    """同 pretool_engine.clean_tok，但不剝掉 `${X}` 的右括號與 xargs 的 `{}`。"""
    if quoted or "{}" in tok:
        return tok
    return tok.lstrip("({!;&").rstrip(");&!" if "${" in tok else "){};&!")


# ============================================================================
# 前處理：一趟引號感知掃描，把 $(…)、反引號、<(…)、heredoc 內文抽成佔位變數（來源留在 defs），去掉註解與續行。
# 抽掉之後引號必定平衡，斷詞才不會被內文裡的單引號弄壞。
# ============================================================================
class Lexer:
    def __init__(self, defs):
        self.defs = defs

    def hold(self, kind, text):
        name = f"__{kind}{len(self.defs)}__"
        self.defs[name] = text
        return "$" + name

    def lex(self, s, i=0, close=None):
        """掃到 close（None＝字串尾），回 (處理後文字, 下一個位置)。"""
        out, pend, depth, n = [], [], 0, len(s)
        while i < n:
            c = s[i]
            if c == "\\":
                if i + 1 < n and s[i + 1] != "\n":
                    out.append(LIT if s[i + 1] == "$" else TICK if s[i + 1] == "`" else c + s[i + 1])
                i += 2
            elif c == "'" or s.startswith("$'", i):
                ansi = c == "$"
                j = i + 1 + ansi
                while j < n and s[j] != "'":
                    j += 2 if ansi and s[j] == "\\" else 1
                if j >= n:
                    raise E.Ambiguous()
                body = s[i + 1 + ansi:j]
                if ansi:
                    body = unescape(body).replace("'", "’")
                out.append("'" + self.lit(body) + "'")
                i = j + 1
            elif c == '"':
                body, i = self.dquote(s, i + 1, '"')
                out.append('"' + body + '"')
            elif s.startswith("$((", i):
                _, i = self.lex(s, i + 2, ")")
                out.append("0")
            elif s.startswith(("$(", "<(", ">("), i):
                inner, i = self.lex(s, i + 2, ")")
                out.append(("" if c == "$" else " ") + self.hold("S", inner))
            elif c == "`":
                if close == "`":
                    return "".join(out), i + 1
                inner, i = self.lex(s, i + 1, "`")
                out.append(self.hold("S", inner))
            elif c == "#" and (not out or out[-1][-1:] in " \t\n;&|("):
                while i < n and s[i] != "\n":
                    i += 1
            elif s.startswith("<<<", i):
                out.append("<<<")
                i += 3
            elif s.startswith("<<", i):
                m = re.compile(r"<<(-?)[ \t]*(?:'([^']*)'|\"([^\"]*)\"|(\\?[^\s;|&()<>'\"]+))").match(s, i)
                if not m:
                    raise E.Ambiguous()
                quoted = m.group(4) is None or m.group(4).startswith("\\")
                tag = next(g for g in m.groups()[1:] if g is not None).lstrip("\\")
                name = self.hold("H", "")
                pend.append((tag, bool(m.group(1)), quoted, name[1:]))
                out.append(f"<< {name} ")
                i = m.end()
            elif c == "\n":
                out.append(c)
                i += 1
                for tag, dash, quoted, name in pend:
                    lines = []
                    while i < n:
                        j = s.find("\n", i)
                        line = s[i:] if j < 0 else s[i:j]
                        text = line.lstrip("\t") if dash else line
                        if text == tag:
                            i = n if j < 0 else j + 1
                            break
                        if close == ")" and text.startswith(tag + ")"):   # `EOF)` 同一行收掉命令替換
                            i += len(line) - len(line.lstrip("\t")) + len(tag)
                            break
                        lines.append(line)
                        i = n if j < 0 else j + 1
                    body = "\n".join(lines)
                    self.defs[name] = self.lit(body) if quoted else self.dquote(body, 0, None)[0]
                pend = []
            elif c == ")" and close == ")" and depth == 0:
                return "".join(out), i + 1
            else:
                depth += (c == "(") - (c == ")" and depth > 0)
                out.append(c)
                i += 1
        if close:
            raise E.Ambiguous()
        return "".join(out), i

    @staticmethod
    def lit(s):
        return s.replace("$", LIT).replace("`", TICK)

    def dquote(self, s, i, close):
        out, n = [], len(s)
        while i < n:
            c = s[i]
            if c == close:
                return "".join(out), i + 1
            if c == "\\" and i + 1 < n:
                x = s[i + 1]
                if x != "\n":
                    out.append(LIT if x == "$" else TICK if x == "`" else c + x)
                i += 2
            elif s.startswith("$((", i):
                _, i = self.lex(s, i + 2, ")")
                out.append("0")
            elif s.startswith("$(", i):
                inner, i = self.lex(s, i + 2, ")")
                out.append(self.hold("S", inner))
            elif c == "`":
                inner, i = self.lex(s, i + 1, "`")
                out.append(self.hold("S", inner))
            else:
                out.append(c)
                i += 1
        if close:
            raise E.Ambiguous()
        return "".join(out), i


def loose_gh_write(text):
    """不看語法，只看字面：gh 之後不遠處有沒有寫入子命令（內嵌程式、斷詞失敗時用）。"""
    toks = LOOSE_SPLIT_RE.split(text)
    return any(gh_write([(x, False) for x in toks[i:i + GH_WINDOW]], {})
               for i, t in enumerate(toks) if t.rsplit("/", 1)[-1] == "gh")


def gh_write(pairs, env):
    """這段若是會寫入的 gh → (kind, 其後的 token, gh 的位置)；否則 None。gh 可以在 xargs／timeout 5 之後，也可以放在變數裡。"""
    for i, (t, q) in enumerate(pairs):
        head, unknown = [t], False
        if "$" in t:
            v = expand(t, env)
            unknown = v is None
            head = [t] if unknown else (v.split() or [""])
        if head[0].rsplit("/", 1)[-1] != "gh" and not unknown:
            continue
        args = head[1:] + [a for a, _ in pairs[i + 1:i + GH_WINDOW]]
        if unknown and args[:1] not in [[k] for k in KINDS]:
            continue
        k = next((j for j, a in enumerate(args) if a in KINDS), None)
        if k is None:
            continue
        if args[k] != "api":
            if any((expand(a, env) or "") in WRITE_VERBS for a in args[k + 1:]):
                return "body", head[1:] + [a for a, _ in pairs[i + 1:]], i
            continue
        method, fields = None, False
        for j, a in enumerate(args):
            if a in ("-X", "--method"):
                method = args[j + 1] if j + 1 < len(args) else ""
            elif a.startswith("--method="):
                method = a.split("=", 1)[1]
            elif a.startswith("-X"):
                method = a[2:]
            elif re.match(r"^(?:-[fF]|--field|--raw-field|--input)", a):
                fields = True
        if (method is None and fields) or (method is not None and method.upper() != "GET"):
            return "api", head[1:] + [a for a, _ in pairs[i + 1:]], i
    return None


def is_opaque(tok):
    """含位置參數、陣列或間接引用：內容靜態看不出來。"""
    return "$" in tok and bool(OPAQUE_RE.search(PARAM_RE.sub(lambda m: m.group(0)[2:-1], VAR_RE.sub("", tok))))


def expand(tok, env):
    """展開命令內賦值過的變數與環境變數；有展不開的（未賦值、命令替換、${x%…}）回 None。"""
    bad = bool(PARAM_RE.search(tok) or is_opaque(tok))

    def rep(m):
        nonlocal bad
        name = m.group(1) or m.group(2) or m.group(3)
        val = env[name] if name in env else os.environ.get(name)
        if val is None:
            bad = True
            return ""
        return val
    out = VAR_RE.sub(rep, tok)
    return None if bad else out.replace(LIT, "$").replace(TICK, "`")


def strip_reserved(pairs):
    """do／then／if／{ 之後才是命令。"""
    while pairs and not pairs[0][1] and pairs[0][0] in E.RESERVED_KEYWORDS | {""}:
        pairs = pairs[1:]
    return pairs


def find_cmd(pairs):
    """同 main_checkout_guard.find_cmd，但跳過 `timeout 60` 的秒數。"""
    c, idx = M.find_cmd(pairs)
    while c and idx and DURATION_RE.fullmatch(c):
        c, i = M.find_cmd(pairs[idx + 1:])
        idx = idx + 1 + i if c else None
    return c, idx


def is_redir(tok):
    """這個 token 之後接的是重導或 heredoc 的對象。"""
    m = M.REDIR_RE.match(tok)
    return tok in ("<", "<<", "<<<") or bool(m and not m.group(3))


def takes_value(prev):
    """前一個 token 之後接的是它的值，不是獨立參數。"""
    return is_redir(prev) or (len(prev) > 1 and prev[0] == "-" and "=" not in prev)


def peel_func(tokens):
    """單行函式定義 `post(){ gh …`／`function post { gh …`：去掉函式頭，讓本體第一個命令回到命令位置。
    回 (token 列, 是不是函式定義)。"""
    i = 0
    while i < len(tokens) and not tokens[i][1] and tokens[i][0] != "function" \
            and tokens[i][0].strip("({!") in E.RESERVED_KEYWORDS | {""}:
        i += 1
    rest = tokens[i:]
    keyword = rest[:1] == [("function", False)]
    if keyword:
        rest = rest[1:]
    if not rest or rest[0][1]:
        return tokens, False
    m = FUNC_RE.fullmatch(rest[0][0])
    if m:
        return [(m.group(1), False)] + rest[1:], True
    if len(rest) > 1 and not rest[1][1] and rest[1][0].startswith("()"):
        return [(rest[1][0][2:], False)] + rest[2:], True
    return (rest[1:], True) if keyword else (tokens, False)


def install_args(args):
    """拿掉 install 帶值旗標的值（-m 644、--owner x），免得被當成來源檔；`-Dt 目錄`／`-t目錄` 寫成 dest_of 認得的樣子。"""
    out, i = [], 0
    while i < len(args):
        t, q = args[i]
        if t == "--" and not q:
            return out + args[i:]
        m = None if q else INSTALL_FLAG_RE.fullmatch(t)
        i += 1
        if m and m.group(1) == "t":
            out += [("-t", False)] + ([(m.group(2), True)] if m.group(2) else args[i:i + 1])
            i += not m.group(2)
        elif m or (t in INSTALL_LONG and not q):
            i += not (m and m.group(2))
        else:
            out.append((t, q))
    return out


class Guard:
    def __init__(self, raw):
        self.raw = raw
        self.defs = {}    # 變數／佔位 → 來源（處理後的文字）
        self.env = {}     # 變數 → 展開後的值；None＝展不開
        self.touched = [] # 被程式碰過的 token：之後的內文檔若是它，內容不可信
        self.walked = set()  # 走訪過的命令替換：副作用（寫檔）只算一次
        self.in_sub = 0   # 正在走訪命令替換：裡面印出的文字可能被外層拿去執行
        self.top = ""     # 整條命令（處理後的文字）
        self.inert = None # 整條命令沒有任何一段會執行別的東西（惰性算一次）
        self.code = []    # 執行過的內嵌程式原文：裡面提到內文檔路徑同樣算碰過

    # ---- 檔案 ----
    def scan_file(self, path, label):
        if path == "/dev/null":
            return
        try:
            if not os.path.isfile(path):
                deny_unseen(f"{label} 不存在或不是一般檔案")
            with open(path, "rb") as f:
                data = f.read()
        except OSError as e:
            deny_unseen(f"{label} 讀不到：{type(e).__name__}")
        if has_marker(data.decode("utf-8", "replace")):
            deny_marker(f"內文來源檔 {label} ")

    def path_of(self, tok, cur):
        self.env["PWD"] = cur   # 環境變數裡的是 hook 行程自己的目錄
        p = expand(tok, self.env)
        if not p:
            return None
        p = os.path.expanduser(p)
        if not os.path.isabs(p):
            if cur is None:
                return None
            p = os.path.join(cur, p)
        return os.path.normpath(p)

    def check_source(self, tok, cur, writers):
        """內文檔：同一條命令先寫過它就追寫它的命令，否則掃現在的內容。"""
        tok = norm(tok)
        label = self.render(tok) or "（空路徑）"
        p = self.path_of(tok, cur)
        for t in self.touched:
            if norm(t) == tok or (p and self.path_of(t, cur) == p):
                deny_unseen(f"{label} 在同一條命令裡先被程式處理過")
        if p and any(os.path.basename(p) in c for c in self.code):
            deny_unseen(f"{label} 在同一條命令裡先被內嵌程式處理過")
        hits = [w for w in writers if (p and w["path"] == p) or w["tok"] == tok]
        if p and any(w["tree"] and w["path"] and p.startswith(w["path"].rstrip("/") + "/") for w in writers):
            deny_unseen(f"{label} 所在的目錄在同一條命令裡先被整批複製過")
        # 一邊的路徑展不開、檔名相同：可能是同一個檔，寫它的命令也要查（現在的內容照掃）
        maybe = [w for w in writers if w not in hits and not (p and w["path"]) and os.path.basename(w["tok"]) == os.path.basename(tok)]
        rest = [w for w in writers if w not in hits and w not in maybe]
        for w in hits + maybe:
            self.check_producers(w["stages"], rest)
        if hits and not any(w["append"] for w in hits):
            return
        if p is None:
            if not hits:
                deny_unseen(f"路徑 {label} 展不開")
        elif GLOB_RE.search(p) and not os.path.exists(p):
            found = glob.glob(p, recursive=True)
            if not found:
                deny_unseen(f"{label} 沒有對到任何檔")
            for f in found:
                self.scan_file(f, f)
        elif not hits or os.path.exists(p):
            self.scan_file(p, label)

    # ---- 文字與變數的來源 ----
    def render(self, tok, depth=0):
        """把佔位變數還原成原文，供字面比對與重新解析。"""
        if depth > MAX_DEPTH:
            return ""

        def rep(m):
            n = m.group(2)
            if not n or n not in self.defs:
                return m.group(0)
            body = self.render(self.defs[n], depth + 1)
            return f"$({body})" if n.startswith("__S") else body
        return VAR_RE.sub(rep, tok).replace(LIT, "$").replace(TICK, "`")

    def check_text(self, tok, cur, writers, seen=frozenset()):
        """要送出的文字：字面、每個變數的來源、每個命令替換都要看得到。"""
        if has_marker(self.render(tok)) or has_marker(expand(tok, self.env) or ""):
            deny_marker("命令文字")
        if is_opaque(tok):
            deny_unseen("內文用到位置參數或陣列")
        names = [m.group(1) or m.group(2) or m.group(3) for m in VAR_RE.finditer(tok)]
        for name in names + [m.group(1) for m in PARAM_RE.finditer(tok)]:
            if name in seen:
                continue
            if name.startswith("__S"):
                self.check_sub(self.defs[name], cur, writers)
            elif name in self.defs:
                self.check_text(self.defs[name], cur, writers, seen | {name})
            elif name in ("PWD", "OLDPWD"):
                continue
            elif name in self.env or name not in os.environ or name == "_":
                deny_unseen(f"變數 {name} 的內容來源不明")

    def check_sub(self, text, cur, writers):
        """命令替換的輸出會進到內文：每條管線的最後輸出都要看得到。"""
        pipeline, stack = [], []
        for pairs, piped, last, group, (opens, closes), _ in self.segments(text):
            stack += [cur] * opens
            pairs = strip_reserved(pairs)
            pipeline = (pipeline if piped else []) + [(group + pairs, cur)]
            if last:
                self.check_producers(pipeline, writers)
            cur = self.leave(closes, stack, self.chdir(pairs, cur))

    def chdir(self, pairs, cur):
        """這段若是 cd／pushd／popd，回它之後的目錄（展不開＝None）；否則不變。"""
        c, idx = find_cmd(pairs)
        if c in ("cd", "pushd"):
            dst = M.positionals(pairs[idx + 1:])
            return os.path.expanduser("~") if not dst else None if dst[0] == "-" else self.path_of(dst[0], cur)
        return None if c == "popd" else cur

    @staticmethod
    def leave(closes, stack, cur):
        """離開子殼：目錄回到進去之前。"""
        for _ in range(closes):
            cur = stack.pop() if stack else cur
        return cur

    @staticmethod
    def is_safe(cmd, args):
        """輸出不會帶使用者文字的命令。"""
        if cmd in SAFE_CMDS:
            return True
        if cmd == "git":
            sub = M.positionals([(a, False) for a in args if a not in ("-C",)])
            if any(s in SAFE_GIT for s in sub[:2]):
                return True
            fmt = next((a for a in args if a.startswith(("--format=", "--pretty="))), "")
            return "log" in sub[:2] and bool(fmt) and re.fullmatch(r"(?:[^%]|%[hHatci][tsIdrD]?)*", fmt.split("=", 1)[1]) is not None
        if cmd == "gh" and any(a in ("create", "new", "comment") for a in args[1:2]):
            return True   # 只印網址；它自己的內文另外檢查
        if cmd == "gh" and "--json" in args:
            fields = args[args.index("--json") + 1:][:1]
            return bool(fields) and set(fields[0].split(",")) <= SAFE_GH_FIELDS
        return False

    def check_producers(self, stages, writers):
        """產生內文的命令：管線上游、命令替換，或同一條命令裡先寫出內文檔的那段。stages：[(token 對, 當時的目錄)]。"""
        cmd, files, texts = None, [], []
        for pairs, cur in reversed(stages):
            cmd, idx = find_cmd(pairs)
            rest = pairs[idx + 1:] if cmd else []
            if cmd == "<":   # $(< 檔)
                cmd, rest = "cat", pairs[idx:]
            args = [t for t, _ in rest]
            if any(t for t, _ in pairs) and cmd in DECL_CMDS and all(E.ASSIGN_RE.match(t) for t, _ in pairs if t and t != cmd):
                continue
            if self.is_safe(cmd, args):
                return   # 最後一段的輸出就不含使用者文字，上游不必看
            files, texts = self.operands(cmd, rest)
            for t in texts:
                self.check_text(t, cur, writers)
            if cmd in LITERAL_CMDS:
                self.check_text(" ".join(args), cur, writers)
                self.check_printf(args)
                return   # 不讀 stdin
            if cmd in CONCAT_CMDS:
                for t in files:
                    self.check_source(t, cur, writers)
            elif cmd in FILTER_CMDS:
                self.check_filter_args(cmd, args, cur, writers)
                for t in files:
                    p = self.path_of(t, cur)
                    known = p and (os.path.isfile(p) or (GLOB_RE.search(p) and glob.glob(p)))
                    if known or any(w["tok"] == norm(t) or (p and w["path"] == p) for w in writers) or (p is None and WHOLE_VAR_RE.match(t)):
                        self.check_source(t, cur, writers)
            else:
                deny_unseen(f"內文由 {self.render(cmd) if cmd and not M.REDIR_RE.match(cmd) else '複合命令'} 產生")
        if cmd in ("cat", "head", "tail", "tee") and not files and not texts:   # 最上游還在讀 stdin
            deny_unseen(f"{cmd} 讀的 stdin 看不到來源")

    def check_filter_args(self, cmd, args, cur, writers):
        """sed／awk 之類帶變數的參數：程式文字裡的變數會進到輸出；路徑只有一部分展不開也算看不到。"""
        script = cmd in SCRIPT_CMDS and not any(a in ("-e", "-f", "--expression", "--file") for a in args)
        prev = ""
        for t in args:
            if not t:   # BSD 的 sed -i ''
                continue
            flag = t.startswith("-") and len(t) > 1
            if "$" in t and expand(t, self.env) is None and not WHOLE_VAR_RE.match(t) and prev not in ("<<", "<<<"):
                if script and not flag or prev.startswith("-") or flag:
                    if cmd != "grep":
                        self.check_text(t, cur, writers)
                else:
                    self.check_source(t, cur, writers)
            script = script and flag
            prev = t

    @staticmethod
    def operands(cmd, rest):
        """(檔案參數, 直接當成文字的參數)：排除旗標、重導目標；heredoc／here-string 是文字。"""
        files, texts = [], []
        skip = False
        for i, (t, q) in enumerate(rest):
            nxt = rest[i + 1][0] if i + 1 < len(rest) else ""
            if skip:
                skip = False
            elif not q and t in ("<<", "<<<"):
                texts.append(nxt)
                skip = True
            elif not q and t == "<":
                files.append(nxt)
                skip = True
            elif not q and M.REDIR_RE.match(t):
                skip = not M.REDIR_RE.match(t).group(3)
            elif cmd in ("head", "tail") and t in ("-n", "-c", "--lines", "--bytes"):
                skip = True
            elif t in STDIN or t == "" or (t.startswith("-") and not q):
                continue
            elif cmd != "tee":
                files.append(t)
        return files, texts

    def check_printf(self, args):
        """格式字串拼出來的字樣：printf '…%s…' x、echo -e、\\x 跳脫。"""
        vals = [expand(a, self.env) or "" for a in args if not a.startswith("-")]
        if vals:
            it = iter(vals[1:])
            text = re.sub(r"%[-+ 0#]*\d*(?:\.\d+)?[sbdq]", lambda m: next(it, ""), unescape(vals[0]))
            if has_marker(text) or has_marker(unescape(" ".join(vals))):
                deny_marker("命令文字")

    # ---- gh 寫入段 ----
    def is_text(self, c, args, segs, i, depth):
        """segs[i] 的引號字面只是說明文字，不會被當成命令執行。判定不了就回 False（當命令看）。"""
        if c in GREP_CMDS:
            if any(t.startswith(("--pre", "--hostname-bin")) for t, _ in args):   # rg 會執行它的值
                return False
        elif c == "git":
            sub = M.git_parse(args, None)[1]
            if sub not in TEXT_GIT or ("-c", False) in args[:[t for t, _ in args].index(sub)]:   # -c core.pager=… 會執行
                return False
        elif c not in LITERAL_CMDS or args[:1] == [("-v", False)]:   # printf -v：文字進了變數，不是印出來
            return False
        if re.search(r"\$\{?_\b", self.raw):   # $_ 是上一個命令的最後一個引數
            return False
        if depth == 0 and not self.in_sub and self.to_terminal(segs, i):
            return True
        if self.inert is None:
            self.inert = all(self.is_inert(seg) for t in [self.top] + [v for k, v in self.defs.items() if k.startswith("__S")]
                             for seg in self.segments(t))
        return self.inert

    @staticmethod
    def to_terminal(segs, i):
        """segs[i] 的輸出只會印到終端機：沒寫檔、下游都是純文字命令，所在的群組也沒有被接走。"""
        def writes(pairs):
            for k, (t, q) in enumerate(pairs):
                m = None if q else M.REDIR_RE.match(t)
                if m and (m.group(3) or (pairs[k + 1][0] if k + 1 < len(pairs) else "")) != "/dev/null":
                    return True
            return False
        if sum(seg[4][0] - seg[4][1] for seg in segs):   # `$(case a in a) echo …)`：分支的 `)` 被當成替換的結尾，層次不可信
            return False
        for pairs, _, last, _, (opens, closes), (func, _, rbrace) in segs:
            if func or {("exec", False), ("alias", False)} & set(pairs):   # 函式的輸出去哪要看呼叫端；exec 會改掉整個 shell 的輸出
                return False
            closing = rbrace or closes > opens or (pairs and pairs[0] in [("done", False), ("fi", False), ("esac", False)])
            if closing and (not last or writes(pairs)):
                return False
        while not writes(segs[i][0]):
            if segs[i][2]:
                return True
            i += 1
            pairs, _, _, _, (opens, _), (_, lbrace, _) = segs[i]
            if opens or lbrace or strip_reserved(pairs) != pairs or not Guard.runs_only(pairs, TEXT_PIPE_CMDS):
                return False
            c, idx = find_cmd(pairs)
            if c == "sort" and any(re.match(r"-\w*o|--[oc]", t) for t, _ in pairs) or c == "uniq" and M.positionals(pairs[idx + 1:]):
                return False   # sort -o 檔、uniq 輸入 輸出：不靠重導也會寫檔
        return False

    @staticmethod
    def runs_only(pairs, cmds):
        c, idx = find_cmd(pairs)
        # ./cat、"$PATH_TO/cat" 不是系統的 cat
        return c in cmds and (c is None or "/" not in pairs[idx][0] or pairs[idx][0].startswith(("/bin/", "/usr/bin/")))

    @staticmethod
    def is_inert(seg):
        """這段不會執行任何文字或檔案。"""
        pairs = seg[0]
        if pairs[:1] == [("for", False)]:
            return True
        pairs = strip_reserved(pairs)
        c, idx = find_cmd(pairs)
        if c == "git":
            args = pairs[idx + 1:]
            return args[:1] != [("-c", False)] and M.git_parse(args, None)[1] in INERT_GIT
        return Guard.runs_only(pairs, INERT_CMDS)

    def spread(self, pairs):
        """gh 之後放在變數裡的旗標與子命令攤開成實際參數；攤不開又可能藏著內文旗標的就擋。"""
        at = None
        for i, (t, _) in enumerate(pairs):
            v = expand(t, self.env) if "$" in t else t
            if v is None and pairs[i + 1:i + 2] and pairs[i + 1][0] in KINDS:
                at, head = i, [(t, False)]
                break
            words = (v or "").split()
            if words and words[0].rsplit("/", 1)[-1] == "gh":
                at, head = i, [(w, False) for w in words]
                break
        if at is None:
            return pairs
        # gh 在命令位置（前面只有 env／timeout 60／xargs -I{} 之類），不是別的命令的參數
        is_cmd = all(t in M.TRANSPARENT or t in ("xargs", "{}", "") or t[:1] == "-" or E.ASSIGN_RE.match(t) or DURATION_RE.fullmatch(t)
                     for t, _ in pairs[:at])
        out, words, prev = pairs[:at] + head, [t for t, _ in head[1:]], ""
        for t, q in pairs[at + 1:]:
            new = [(t, q)]
            if "$" in t:
                v = expand(t, self.env)
                m = VAR_RE.fullmatch(t)
                if v is not None:
                    v = Lexer.lit(v)
                elif m and not m.group(2):   # 值裡還有展不開的變數：旗標看得到，內文交給後面追
                    v = self.defs.get(m.group(1) or m.group(3))
                if v is not None and (FLAG_RE.match(v) or not takes_value(prev)):
                    new = [(v, q)] if q else [(w, False) for w in v.split()]
            for w, _ in new:
                if self.hides_flags(w, words, prev, is_cmd):
                    deny_unseen(f"gh 的參數 {self.render(t)} 展不開，可能帶著內文旗標")
                if w[:1] != "-" and not takes_value(prev):
                    words.append(w)
                prev = w
            out += new
        return out

    def hides_flags(self, tok, words, prev, is_cmd):
        """words：gh 之後已看到的位置參數。PR 編號與 API 路徑的位置允許看不出內容，其他位置不行。"""
        if tok[:1] != "$" or expand(tok, self.env) is not None:
            return False
        many = re.search(r"\$\{?[@*]|\[[@*]\]", tok)   # 可以展開成好幾個參數
        if not words:
            return is_cmd and not takes_value(prev)
        if words[0] not in KINDS:
            return False
        if words[0] != "api" and len(words) > 1 and words[1] not in WRITE_VERBS and "$" not in words[1]:
            return False   # 唯讀子命令
        if many:
            return True
        if takes_value(prev):
            return False
        free = 1 if words[0] == "api" else 0 if words[1:2] in (["create"], ["new"]) else 2
        return len(words) != free

    def check_gh(self, kind, args, gh_at, pairs, upstream, cur, writers):
        if has_marker(self.raw):
            deny_marker("命令文字")
        for t in args:
            if has_marker(self.render(t)) or has_marker(expand(t, self.env) or ""):
                deny_marker("命令文字")
        files, texts, stdin_seen = [], [], False
        close = any(a in ("close", "reopen") for a in args)
        for j, a in enumerate(args):
            nxt = args[j + 1] if j + 1 < len(args) else ""
            if a == "<":
                files.append(nxt)
                stdin_seen = True
            elif a in ("<<", "<<<"):
                texts.append(nxt)
                stdin_seen = True
            elif kind == "body":
                m = BODY_FILE_RE.match(a)
                if m:
                    v = m.group(1) if m.group(1) is not None else m.group(2)
                    files.append(v.lstrip("=") if v else nxt)
                elif a in ("-b", "--body", "--comment") or (a == "-c" and close):
                    if a != "--comment" or close:
                        texts.append(nxt)
                elif a.startswith(("--body=", "--comment=")):
                    texts.append(a.split("=", 1)[1])
                elif re.match(r"^-b.", a) or (close and re.match(r"^-c.", a)):
                    texts.append(a[2:])
            elif a == "--input":
                files.append(nxt)
            elif a.startswith("--input="):
                files.append(a.split("=", 1)[1])
            else:
                m = re.match(r"^(?:(-f|-F|--field|--raw-field)|(-[fF]|--field=|--raw-field=)(.+))$", a, re.S)
                if not m:
                    continue
                flag, val = m.group(1) or m.group(2).rstrip("="), m.group(3) or nxt
                key, _, v = val.partition("=")
                if flag in ("-F", "--field") and v.startswith("@"):
                    files.append(v[1:])
                elif API_TEXT_KEY_RE.search(key):
                    texts.append(v)
        for t in texts:
            self.check_text(t, cur, writers)
        for t in files:
            if t not in STDIN:
                self.check_source(t, cur, writers)
            elif upstream:
                self.check_producers(upstream, writers)
            elif not stdin_seen:
                deny_unseen("內文來自 stdin，但看不到來源")
        self.check_xargs([t for t, _ in pairs[:gh_at]], args, texts + files, upstream, cur, writers)

    def check_xargs(self, before, args, values, upstream, cur, writers):
        """`cat 檔 | xargs … gh … --body`：接在尾端、或以 {} 代入內文的內容來自上游（或 -a 檔）。"""
        if "xargs" not in before:
            return
        repl = None
        for i, t in enumerate(before):
            if re.match(r"^(-I|--replace|-i)", t):
                repl = re.sub(r"^(-I|--replace=?|-i)", "", t) or (before[i + 1] if t == "-I" and i + 1 < len(before) else "{}")
        # 結尾是等著收值的 -b／--body-file 之類，或內文含代入符號
        flows = any(repl in v for v in values) if repl else "" in values
        if not flows:
            return
        for i, t in enumerate(before):
            if t in ("-a", "--arg-file") and i + 1 < len(before):
                self.check_source(before[i + 1], cur, writers)
                return
        if not upstream:
            deny_unseen("內文由 xargs 帶入，但看不到來源")
        self.check_producers(upstream, writers)

    # ---- 走訪命令 ----
    def segments(self, text):
        """[(token 對, 是否接在管線之後, 是否為該管線最後一段, 群組記號, (左括號數, 右括號數), (是否函式定義, 左大括號數, 右大括號數))]。
        text 已經過 Lexer。
        群組記號：這段收掉前面開的 `(`——它的輸出是整個群組的，不只這一段，當內文來源時不能只看這段。"""
        text = FD_DUP_RE.sub("", text.replace(">|", "> ").replace("&>", ">")).replace("|&", "|")
        segs, _ = E.tokenize_segments(text)
        out, pos, piped = [], 0, False
        for seg in segs:
            pos = text.find(seg["raw"], pos) + len(seg["raw"])
            pipe = text[pos:pos + 1] == "|" and text[pos:pos + 2] != "||"
            tokens, func = peel_func(seg["tokens"])
            pairs = [(clean(t, q), q) for t, q in tokens]
            words = [t for t, q in seg["tokens"] if not q]
            braces = (func, sum(t == "{" or t.endswith("(){") for t in words), sum(t.rstrip(")") == "}" for t in words))
            bare = QUOTED_RE.sub("", seg["raw"]).replace("()", "")   # `f()` 不是子殼
            opens, closes = bare.count("("), bare.count(")")
            out.append((pairs, piped, not pipe, [GROUP] if closes > opens else [], (opens, closes), braces))
            piped = pipe
        return out

    def assign(self, name, val):
        self.defs[name] = val
        self.env[name] = expand(val, self.env)

    def note_vars(self, pairs, c, args):
        if c in DECL_CMDS:
            for t, _ in pairs:
                m = APPEND_ASSIGN_RE.match(t)
                if m:
                    self.assign(m.group(1), self.defs.get(m.group(1), "") + m.group(2))
                elif E.ASSIGN_RE.match(t):
                    self.assign(*t.split("=", 1))
        elif c == "printf" and args[:1] == [("-v", False)] and len(args) > 2:
            words = " ".join("'" + t.replace("'", "’") + "'" for t, _ in args[2:])
            self.assign(args[1][0], Lexer(self.defs).hold("S", "printf " + words))
        elif c in VAR_READERS:
            for t in M.positionals(args):
                self.defs.pop(t, None)
                self.env[t] = None

    def walk(self, text, cur, depth=0, writers=None):
        """走訪一段處理過的命令文字，遇到 gh 寫入就檢查；回走完之後的目錄。writers：到目前為止寫出的檔。"""
        if depth > MAX_DEPTH:
            deny_unseen("命令巢狀過深")
        writers = [] if writers is None else writers
        pipeline, stack, left = [], [], 0
        depth_now, funcs = 0, []   # 大括號深度；還沒收掉的函式定義：(深度, 進去之前的目錄)
        segs = self.segments(text)
        for n, (pairs, piped, _, group, (opens, closes), (func, lbrace, rbrace)) in enumerate(segs):
            cur = self.leave(left, stack, cur)
            left = closes
            stack += [cur] * opens
            if func:
                funcs.append((depth_now, cur))
            depth_now += lbrace - rbrace
            if rbrace and funcs and depth_now <= funcs[-1][0]:
                before = funcs.pop()[1]
                cur = cur if cur == before else None   # 本體裡 cd 過：何時呼叫看不出來，之後的目錄不明
            pipeline = pipeline if piped else []
            for t, _ in pairs:
                self.walk_subs(t, cur, depth, writers)
            if pairs and pairs[0] == ("for", False) and len(pairs) > 2:   # for x in a b：值就是字面
                name = pairs[1][0]
                self.defs[name] = " ".join(t for t, _ in pairs[3:])
                self.env[name] = pairs[3][0] if len(pairs) == 4 and "$" not in pairs[3][0] else None
                continue
            pairs = strip_reserved(pairs)
            c, idx = find_cmd(pairs)
            args = pairs[idx + 1:] if c else []
            m = APPEND_ASSIGN_RE.match(pairs[0][0]) if pairs else None
            self.note_vars(pairs, None if m else c, args)
            new = self.chdir(pairs, cur)
            if new != cur:
                self.env["OLDPWD"], cur = cur, new

            seen = [(t, q) for t, q in pairs if not (q and len(t.split()) > 1)] if self.is_text(c, args, segs, n, depth) else pairs
            gh_pairs = self.spread(seen)
            gh = gh_write(gh_pairs, self.env)
            if gh:
                self.check_gh(gh[0], gh[1], gh[2], gh_pairs, pipeline, cur, writers)
            pipeline = pipeline + [(group + pairs, cur)]
            self.note_writes(pairs, c, args, pipeline, cur, writers)
            if not gh:
                self.note_touch(c, args)
            for i, (t, _) in enumerate(pairs):   # 也涵蓋 xargs／timeout／find -exec 之後的 bash -c
                after = self.walk_payloads(t.rsplit("/", 1)[-1], pairs[i + 1:], cur, depth, writers)
                cur = after if c == "eval" and i == idx else cur
        return self.leave(left, stack, cur)

    def walk_subs(self, tok, cur, depth, writers):
        for m in VAR_RE.finditer(tok):
            n = m.group(2) or ""
            if n not in self.defs or n in self.walked:
                continue
            self.walked.add(n)
            if n.startswith("__S"):
                self.in_sub += 1
                self.walk(self.defs[n], cur, depth + 1, writers)
                self.in_sub -= 1
            else:
                self.walk_subs(self.defs[n], cur, depth, writers)

    def note_touch(self, c, args):
        """不認得的程式參數裡提到的檔，之後當內文檔就不可信。shell 腳本除外（先驗內文再送出是日常寫法，列在盲區）。"""
        flat = [t for t, _ in args]
        if c is None or c == "<" or M.REDIR_RE.match(c) or c in M.SHELLS or c == "eval" or c.endswith(".sh"):
            return
        if c == "git" and not {"checkout", "restore"} & set(flat):
            return
        if c == "sort":
            flat = [flat[i + 1] for i, t in enumerate(flat[:-1]) if t in ("-o", "--output")]
        elif c == "find" and not any(t.startswith(("-exec", "-ok", "-fprint")) for t in flat):
            return
        elif c in NO_WRITE_CMDS and not (c == "awk" and "inplace" in flat):
            return
        for i, t in enumerate(flat):
            if i and flat[i - 1] in ("<", "<<", "<<<"):
                continue
            self.touched += [t] + t.split("=", 1)[1:] + ([t[2:]] if re.match(r"-\w.", t) else [])
            if c in ("curl", "wget"):   # -O：以網址最後一段為檔名
                self.touched.append(t.rsplit("/", 1)[-1])

    def walk_payloads(self, c, args, cur, depth, writers):
        """bash -c／eval 遞迴重評（寫出的檔算進同一份 writers），回走完之後的目錄；python／node 等內嵌程式只能看字面。"""
        def after(pred):
            return [args[i + 1][0] for i, (t, q) in enumerate(args[:-1]) if not q and (t in ("<<", "<<<") or pred(t))]
        if c in M.SHELLS or c == "eval":
            payloads = after(lambda t: E.BASH_SHORT_FLAG_RE.match(t) and "c" in t) if c != "eval" else [" ".join(t for t, _ in args)]
            for p in payloads:
                p = self.render(expand(p, self.env) if expand(p, self.env) is not None else p)
                cur = self.walk(Lexer(self.defs).lex(p)[0], cur, depth + 1, writers)
        elif c in M.INTERPRETERS:
            for p in after(lambda t: t in M.PAYLOAD_FLAGS):
                code = self.render(p)
                if EXEC_RE.search(code) and has_marker(self.raw) and loose_gh_write(code):
                    deny_marker("命令文字")
                if CALL_RE.search(code) and loose_gh_write(code):
                    deny_unseen(f"gh 由 {c} 內嵌程式呼叫")
            self.code += [self.render(p) for p in after(lambda t: t in M.PAYLOAD_FLAGS)]
            self.touched += [t for t, q in args if not t.startswith("-") and t not in ("<", "<<", "<<<")]

    def note_writes(self, pairs, c, args, stages, cur, writers):
        """記下這段寫出的檔（重導、tee、複製類命令、sed -i），供之後同一條命令的 gh 讀它時追來源。"""
        def add(tok, append, own=pairs, tree=False):
            tok = norm(tok)
            if not tok:
                return
            path = self.path_of(tok, cur)
            if not append and not tree:
                writers[:] = [w for w in writers if not ((path and w["path"] == path) or w["tok"] == tok)]
                self.touched = [t for t in self.touched if norm(t) != tok]
            writers.append({"tok": tok, "path": path, "append": append, "tree": tree, "stages": stages[:-1] + [(own, cur)]})

        for i, (t, q) in enumerate(pairs):
            m = None if q else M.REDIR_RE.match(t)
            if m:
                add(m.group(3) or (pairs[i + 1][0] if i + 1 < len(pairs) else ""), m.group(2) == ">>", stages[-1][0])
        args = [x for i, x in enumerate(args)   # `cp a b 2>/dev/null`：重導的對象不是參數
                if not (not x[1] and (is_redir(x[0]) or M.REDIR_RE.match(x[0])) or i and not args[i - 1][1] and is_redir(args[i - 1][0]))]
        if c == "tee":
            for t in M.positionals(args):
                add(t, any(a in ("-a", "--append") for a, _ in args), stages[-1][0])
        elif c == "sed" and any(M.INPLACE_RE.match(t) for t, q in args if not q):
            for t in M.inplace_files(args):
                add(t, True)
        elif c in COPY_CMDS:
            args = install_args(args) if c == "install" else args
            dest = M.dest_of(c, args) or ""
            srcs = M.positionals(args)
            if dest in srcs:   # 最後一個；`-t 目錄` 可能寫在來源前面
                del srcs[len(srcs) - 1 - srcs[::-1].index(dest)]
            where = self.path_of(dest, cur)
            # 寫了 -t 就一定是目錄，即使它在同一條命令裡才建立（rsync 的 -t 是保留時間，不是目錄）
            to_dir = c != "rsync" and any(not q and (t == "-t" or t.startswith("--target-directory")) for t, q in args)
            if dest and (to_dir or len(srcs) != 1 or dest.endswith(("/", ".")) or not where or os.path.isdir(where)):   # 放進目錄：檔名沿用來源
                for src in srcs:
                    sp = self.path_of(src, cur)
                    for f in (glob.glob(sp) if sp and GLOB_RE.search(sp) else [src]):
                        add(dest.rstrip("/") + "/" + os.path.basename(f.rstrip("/")), False, [(c, False), (f, True)])
                    if sp is None or os.path.isdir(sp):
                        add(dest, False, tree=True)
            if not to_dir and (not where or not os.path.isdir(where)):
                add(dest, False, [(c, False)] + [(x, True) for x in srcs])


def judge(cmd, cwd):
    """放行回 None；擋回理由。"""
    if not GH_RE.search(cmd):
        return None
    g = Guard(cmd.replace("\\\n", ""))
    try:
        g.top = Lexer(g.defs).lex(cmd)[0]
        g.walk(g.top, cwd)
    except Deny as e:
        return str(e)
    except (E.Ambiguous, RecursionError):
        if not loose_gh_write(cmd):
            return None
        try:
            if has_marker(g.raw):
                deny_marker("命令文字")
            deny_unseen("命令無法斷詞，引號或括號不平衡")
        except Deny as e:
            return str(e)
    return None


def main():
    try:
        d = json.loads(sys.stdin.read())
        ti = d.get("tool_input")
        cmd = ti.get("command") if isinstance(ti, dict) else None
    except (ValueError, AttributeError):
        print(f"G0：hook JSON 無法解析（fail-closed，見 {COLL_REF}）")
        return 2
    if not isinstance(cmd, str):
        return 0

    def on_alarm(*_):
        raise TooSlow()
    signal.signal(signal.SIGALRM, on_alarm)
    signal.setitimer(signal.ITIMER_REAL, TIME_LIMIT)
    why = judge(cmd, str(d.get("cwd") or "") or os.getcwd())
    signal.setitimer(signal.ITIMER_REAL, 0)
    if why is None:
        return 0
    # 理由會被 bash 殼直接嵌進 JSON 字串：路徑裡的引號／反斜線／換行先換掉
    print(re.sub(r'["\\\x00-\x1f]', "'", f"LS-682：{why}（{COLL_REF}）"))
    return 2


if __name__ == "__main__":
    try:
        rc = main()
    except TooSlow:
        print(f"G0：判定超過 {TIME_LIMIT} 秒，fail-closed。機器忙碌時可原樣重試；命令太長時先把內文寫成檔，再用另一條命令送出，見 {COLL_REF}")
        rc = 2
    except Exception as e:  # noqa: BLE001 — 任何未預期錯誤都 fail-closed
        print(f"G0：gh_marker_guard.py 執行異常（{type(e).__name__}），fail-closed，見 {COLL_REF}")
        rc = 2
    sys.exit(rc)
