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
# 管哪些命令：`gh pr|issue` 的 comment／review／create／edit／close／reopen，以及會寫入的 `gh api`（非 GET 的 method，或帶欄位／
# --input 而沒有明寫 GET）。主 session 與 subagent 都擋。唯讀的 gh（view／list／api GET）不管。
#
# 規則（G1–G3 任一命中即 deny；G0＝引擎或輸入異常，同樣 deny）：
#   G1 命令文字（含 heredoc 內文、`$(cat <<…)`、引號拆開或變數拼起來的寫法）出現字樣。
#   G2 內文來源檔的內容出現字樣：--body-file／-F、`gh api -F k=@檔`、--input、`< 檔`、`cat 檔 | gh … -F -`、`$(cat 檔)`、
#      以及同一條命令裡先寫出內文檔時，寫它的那段命令所讀的檔。
#   G3 內文來源在執行前看不到，無法確認 → 一樣擋（fail-closed）：內文檔不存在或讀不到、路徑含展不開的變數、內文由程式產生後
#      直接接進 gh（`python x.py | gh … -F -`、`python x.py > f && gh … -F f`）。解法寫在訊息裡：先把內文寫成檔，再另一條命令留言。
#
# 已知盲區（docs/COLLABORATION.md §7）：gh 包在 .sh 裡執行、`--body "$(程式)"` 或 shell 環境變數帶進來的內文、`--fill` 取自
# commit 訊息的 PR 內文、同一條命令先用程式就地改寫既有內文檔、curl 直打 API。這道守門防的是無意間引用，不是刻意繞過。
#
# heredoc 剝除、斷詞、命令位置判定重用 pretool_engine／main_checkout_guard，不另寫一套。
import json
import os
import re
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pretool_engine as E  # noqa: E402
import main_checkout_guard as M  # noqa: E402

COLL_REF = "docs/COLLABORATION.md §7"
MARKERS = ("DESTRUCTIVE-APPROVED", "MIGRATION-REWRITE-APPROVED", "PROD-PUSH-APPROVED-BY-USER")

WRITE_VERBS = {"comment", "review", "create", "edit", "close", "reopen"}
GH_RE = re.compile(r"(?<![\w.-])gh(?![\w.-])")
FB_WRITE_RE = re.compile(
    r"(?<![\w.-])gh\s+(?:[^\n;|&]*?\s)?(?:(?:pr|issue)\s[^\n;|&]*?\b(?:comment|review|create|edit|close|reopen)\b|api\s)")
FB_FILE_RE = re.compile(r"(?:--body-file|--input|\s-F)[=\s]*(\"[^\"]*\"|'[^']*'|[^\s;|&)]+)")
FB_CD_RE = re.compile(r"(?:^|[\n;&(]\s*)cd\s+(\"[^\"]*\"|'[^']*'|[^\s;|&)]+)")
# `$(cat <<'EOF' … EOF)` 常包在雙引號裡，內文的單引號會讓斷詞失敗——內文已由 G1 掃過，斷詞前先拿掉
SUB_HEREDOC_RE = re.compile(r"\$\(\s*cat\s*<<-?\s*(['\"]?)(\w+)\1[ \t]*\n(?:.*?\n)?[ \t]*\2(?=\s*\))", re.S)
CAT_SUB_RE = re.compile(r"\$\(\s*(?:cat\s+|<\s*)(\"[^\"]*\"|'[^']*'|[^\s)<]+)")
FD_DUP_RE = re.compile(r"\d*>&(?:\d|-)")
VAR_RE = re.compile(r"\$(?:\{([A-Za-z_]\w*)\}|([A-Za-z_]\w*))")
BODY_FILE_RE = re.compile(r"^(?:--body-file(?:=(.*))?|-[dfwacre]*F(.*))$", re.S)
STDIN = {"-", "/dev/stdin"}
# 內容完全由「命令文字＋所讀的檔」決定的命令：掃過這兩者就知道它會輸出什麼
LITERAL_CMDS = {"echo", "printf"}
CONCAT_CMDS = {"cat", "head", "tail", "cp", "mv", "tee"}
FILTER_CMDS = {"sed", "awk", "grep", "tr", "cut", "sort", "uniq", "fold", "nl", "jq"}


class Deny(Exception):
    pass


def has_marker(text):
    return any(m in text for m in MARKERS)


def norm(tok):
    """`${X}` 與 `$X` 視為同一個寫法：路徑展不開時靠字面對上「先寫檔、後引用」的兩處。"""
    return VAR_RE.sub(lambda m: "$" + (m.group(1) or m.group(2)), tok)


def deny_marker(where):
    raise Deny(f"{where}含有核可標記或正式站部署 token 的字樣。這些字樣只能由使用者本人寫——agent 與使用者共用同一個 GitHub "
               f"帳號，寫出去就會被 gate 當成使用者核可。請改寫成「核可標記」之類的說法；需要核可時停下回報使用者")


def deny_unseen(why):
    raise Deny(f"看不到要送出的內文（{why}），無法確認有沒有核可標記。請先把內文寫成檔案（字面路徑），再用另一條命令 "
               f"`gh … --body-file <檔>` 送出")


class Guard:
    def __init__(self, raw):
        self.raw = raw

    def scan_file(self, path, label):
        try:
            if not os.path.isfile(path):
                deny_unseen(f"{label} 不存在或不是一般檔案")
            with open(path, "rb") as f:
                data = f.read()
        except OSError as e:
            deny_unseen(f"{label} 讀不到：{type(e).__name__}")
        if has_marker(data.decode("utf-8", "replace")):
            deny_marker(f"內文來源檔 {label} ")

    @staticmethod
    def expand(tok, env):
        """展開命令內賦值過的變數與環境變數；有展不開的（或命令替換）回 None。"""
        bad = []

        def rep(m):
            name = m.group(1) or m.group(2)
            val = env[name] if name in env else os.environ.get(name)
            if val is None:
                bad.append(name)
                return ""
            return val
        out = VAR_RE.sub(rep, tok)
        return None if bad or "`" in out or "$(" in out else out

    def path_of(self, tok, cur, env):
        p = self.expand(tok, env)
        if not p:
            return None
        p = os.path.expanduser(p)
        if not os.path.isabs(p):
            if cur is None:
                return None
            p = os.path.join(cur, p)
        return os.path.normpath(p)

    def scan_args(self, toks, cur, env):
        for t in toks:
            p = self.path_of(t, cur, env)
            if p and os.path.isfile(p):
                self.scan_file(p, t)

    # ---- 產生內文的命令（pipeline 上游，或同一條命令裡先寫出內文檔的那段）----
    def check_producers(self, stages, cur, env):
        for pairs in stages:
            cmd, idx = M.find_cmd(pairs)
            args = [t for t, _ in pairs[idx + 1:]] if cmd else []
            if cmd in LITERAL_CMDS:
                self.check_tokens(args, env)
            elif cmd in CONCAT_CMDS or cmd in FILTER_CMDS:
                if cmd in CONCAT_CMDS:
                    for t in M.positionals(pairs[idx + 1:]):
                        if "$" in t and self.path_of(t, cur, env) is None:
                            deny_unseen(f"{cmd} 的來源 {t} 展不開")
                self.scan_args(args, cur, env)
            else:
                deny_unseen(f"內文由 {cmd or '複合命令'} 產生")

    def check_tokens(self, toks, env):
        """引號拆開（DES""TR…）或變數拼起來的字樣：看斷詞、展開後的 token。"""
        for t in toks:
            if has_marker(t) or has_marker(self.expand(t, env) or ""):
                deny_marker("命令文字")

    def check_source(self, tok, cur, env, writers):
        tok = norm(tok)
        p = self.path_of(tok, cur, env)
        hits = [w for w in writers if (p and w["path"] == p) or w["tok"] == tok]
        for w in hits:
            self.check_producers(w["stages"], w["cur"], env)
        if hits and not any(w["append"] for w in hits):
            return
        if p is None:
            if not hits:
                deny_unseen(f"路徑 {tok or '（命令替換）'} 展不開")
        elif not hits or os.path.exists(p):
            self.scan_file(p, tok)

    # ---- gh 寫入段 ----
    @staticmethod
    def gh_write(pairs):
        """這段若是會寫入的 gh → (kind, gh 之後的 token)；否則 None。gh 可以在 xargs／do／timeout 5 之後。"""
        for i, (t, _) in enumerate(pairs):
            if t.rsplit("/", 1)[-1] != "gh":
                continue
            args = [a for a, _ in pairs[i + 1:]]
            k = next((j for j, a in enumerate(args) if a in ("pr", "issue", "api")), None)
            if k is None:
                continue
            if args[k] != "api":
                if any(a in WRITE_VERBS for a in args[k + 1:]):
                    return "body", args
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
                return "api", args
        return None

    @staticmethod
    def sources(kind, args):
        """gh 參數裡的內文來源 token（檔案路徑，或 `-`＝stdin）。"""
        out = []
        for j, a in enumerate(args):
            nxt = args[j + 1] if j + 1 < len(args) else ""
            if a == "<":
                out.append(nxt)
            elif kind == "body":
                m = BODY_FILE_RE.match(a)
                if m:
                    v = m.group(1) if m.group(1) is not None else m.group(2)
                    out.append(v.lstrip("=") if v else nxt)
            elif a == "--input":
                out.append(nxt)
            elif a.startswith("--input="):
                out.append(a.split("=", 1)[1])
            else:
                if a in ("-F", "--field"):
                    a = nxt
                elif a.startswith("--field="):
                    a = a.split("=", 1)[1]
                elif a.startswith("-F"):
                    a = a[2:]
                else:
                    continue
                if "=@" in a:
                    out.append(a.split("=@", 1)[1])
        return out

    def check_gh(self, kind, args, upstream, cur, env, writers):
        if has_marker(self.raw):
            deny_marker("命令文字")
        self.check_tokens(args, env)
        for tok in self.sources(kind, args):
            if tok not in STDIN:
                self.check_source(tok, cur, env, writers)
            elif upstream:
                self.check_producers(upstream, cur, env)
            elif not any(a in ("<", "<<", "<<<") for a in args):
                deny_unseen("內文來自 stdin，但看不到來源")
        for m in CAT_SUB_RE.finditer(self.raw):
            self.scan_args([m.group(1).strip("\"'")], cur, env)

    # ---- 走訪命令 ----
    def walk(self, cmd, cur, env, depth=0):
        """回傳這段命令（含遞迴）有沒有 gh 寫入。"""
        if depth > E.MAX_DEPTH:
            return False
        cmd = SUB_HEREDOC_RE.sub("$(cat", cmd)
        bodies = M.heredoc_bodies(cmd)
        text, bad = E.strip_heredocs(cmd)
        text = FD_DUP_RE.sub("", text.replace(">|", "> ").replace("&>", ">"))
        try:
            if bad:
                raise E.Ambiguous()
            segs, subs = E.tokenize_segments(text)
        except E.Ambiguous:
            return self.fallback(cmd, cur, env)
        found = False
        pos = 0
        pipeline, writers = [], []
        prev_pipe = False
        for seg in segs:
            pairs = [(E.clean_tok(t, q), q) for t, q in seg["tokens"]]
            start = text.find(seg["raw"], pos)
            pos = start + len(seg["raw"])
            pipeline = pipeline if prev_pipe else []
            prev_pipe = text[pos:pos + 1] == "|" and text[pos:pos + 2] != "||"
            seg_bodies = [bodies.pop(0) for t, q in pairs if t == "<<" and not q and bodies]
            while pairs and not pairs[0][1] and pairs[0][0] in E.RESERVED_KEYWORDS | {""}:
                pairs = pairs[1:]   # do／then／if／{ 之後才是命令
            has_sub = "$(" in seg["raw"] or "`" in seg["raw"]

            c, idx = M.find_cmd(pairs)
            if c in (None, "export", "local", "declare", "readonly"):
                for t, _ in pairs:
                    if E.ASSIGN_RE.match(t):
                        name, val = t.split("=", 1)
                        env[name] = None if has_sub else self.expand(val, env)
            args = pairs[idx + 1:] if c else []
            if c in ("cd", "pushd"):
                dst = M.positionals(args)
                cur = self.path_of(dst[0], cur, env) if dst else os.path.expanduser("~")
            elif c == "popd":
                cur = None

            gh = self.gh_write(pairs)
            if gh:
                found = True
                self.check_gh(gh[0], gh[1], pipeline, cur, env, writers)
            pipeline = pipeline + [pairs]
            self.note_writes(pairs, c, args, pipeline, cur, env, writers)

            if c in M.SHELLS:
                payloads = list(seg_bodies) + [
                    args[i + 1][0] for i, (t, q) in enumerate(args[:-1])
                    if not q and (t == "<<<" or (E.BASH_SHORT_FLAG_RE.match(t) and "c" in t))]
            elif c == "eval":
                payloads = [" ".join(t for t, _ in args)]
            else:
                payloads = []
            for p in payloads:
                found = self.walk(p, cur, dict(env), depth + 1) or found
        for sub in subs:
            found = self.walk(sub, cur, dict(env), depth + 1) or found
        if found:   # $(sed … 檔)／BODY=$(head 檔) 之類：命令替換所讀的檔一併掃
            for sub in subs:
                self.scan_sub(sub, cur, env)
        return found

    def scan_sub(self, sub, cur, env):
        try:
            segs, _ = E.tokenize_segments(E.strip_heredocs(sub)[0])
        except E.Ambiguous:
            return
        for seg in segs:
            pairs = [(E.clean_tok(t, q), q) for t, q in seg["tokens"]]
            c, idx = M.find_cmd(pairs)
            if c in CONCAT_CMDS or c in FILTER_CMDS or c == "<":
                self.scan_args([t for t, _ in pairs[idx + 1:]], cur, env)

    def note_writes(self, pairs, c, args, stages, cur, env, writers):
        """記下這段寫出的檔（重導、tee、cp／mv 目的地），供之後同一條命令的 gh 讀它時追來源。"""
        targets = []
        for i, (t, q) in enumerate(pairs):
            m = None if q else M.REDIR_RE.match(t)
            if m:
                targets.append((m.group(3) or (pairs[i + 1][0] if i + 1 < len(pairs) else ""), m.group(2) == ">>", i))
        if c == "tee":
            append = any(t in ("-a", "--append") for t, _ in args)
            targets += [(t, append, None) for t in M.positionals(args)]
        elif c in ("cp", "mv"):
            targets.append((M.dest_of(c, args) or "", False, None))
        for tok, append, i in targets:
            tok = norm(tok)
            if not tok:
                continue
            own = stages[-1]
            if i is not None:   # 重導與其目標不是命令的來源參數
                own = [x for j, x in enumerate(own) if j != i and not (j == i + 1 and not M.REDIR_RE.match(pairs[i][0]).group(3))]
            elif c == "tee":
                own = [("cat", False)]
            else:
                own = [x for x in own if norm(x[0]) != tok]
            path = self.path_of(tok, cur, env)
            if not append:
                writers[:] = [w for w in writers if not ((path and w["path"] == path) or w["tok"] == tok)]
            writers.append({"tok": tok, "path": path, "append": append, "stages": stages[:-1] + [own], "cur": cur})

    def fallback(self, cmd, cur, env):
        """斷詞失敗（引號不平衡等）：字面比對；內文檔找不到就擋。"""
        if not FB_WRITE_RE.search(cmd):
            return False
        if has_marker(self.raw):
            deny_marker("命令文字")
        for m in FB_CD_RE.finditer(cmd):
            cur = self.path_of(m.group(1).strip("\"'"), cur, env)
        for m in FB_FILE_RE.finditer(cmd):
            tok = m.group(1).strip("\"'")
            if "=@" in tok:
                tok = tok.split("=@", 1)[1]
            elif "=" in tok:
                continue   # gh api -F k=v
            if tok in STDIN:
                if "<<" not in cmd:
                    deny_unseen("命令無法斷詞、內文來自 stdin")
                continue
            p = self.path_of(tok, cur, env)
            if p is None:
                deny_unseen(f"路徑 {tok} 展不開")
            self.scan_file(p, tok)
        for m in CAT_SUB_RE.finditer(self.raw):
            self.scan_args([m.group(1).strip("\"'")], cur, env)
        return True


def main():
    try:
        d = json.loads(sys.stdin.read())
        ti = d.get("tool_input")
        cmd = ti.get("command") if isinstance(ti, dict) else None
    except (ValueError, AttributeError):
        print(f"G0：hook JSON 無法解析（fail-closed，見 {COLL_REF}）")
        return 2
    if not isinstance(cmd, str) or not GH_RE.search(cmd):
        return 0
    raw = cmd.replace("\\\n", "")
    try:
        Guard(raw).walk(raw, str(d.get("cwd") or "") or os.getcwd(), {})
    except Deny as e:
        # 理由會被 bash 殼直接嵌進 JSON 字串：路徑裡的引號／反斜線／換行先換掉
        print(re.sub(r'["\\\x00-\x1f]', "'", f"LS-682：{e}（{COLL_REF}）"))
        return 2
    return 0


if __name__ == "__main__":
    try:
        rc = main()
    except Exception as e:  # noqa: BLE001 — 任何未預期錯誤都 fail-closed
        print(f"G0：gh_marker_guard.py 執行異常（{type(e).__name__}），fail-closed，見 {COLL_REF}")
        rc = 2
    sys.exit(rc)
