#!/usr/bin/env python3
"""Ratchet v0 — 宣言言語の最小実装（意味論は SPEC.md）。

使い方: python3 ratchet.py compile <file.rat> --out <dir>
標準ライブラリのみ。S式を読み、台帳・檻・レポートを生成し、
前回状態と照合してチェック集合の単調性（ラチェット）を検査する。
"""
import json
import sys
from pathlib import Path

R_LEVELS = ["R0", "R1", "R2", "R3"]
CODE_RISKS = ["low", "medium", "high"]


# ---------- S式パーサ ----------
def tokenize(text):
    toks, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == ";":
            while i < n and text[i] != "\n":
                i += 1
        elif c in "()":
            toks.append(c); i += 1
        elif c == '"':
            j = i + 1; buf = []
            while j < n and text[j] != '"':
                if text[j] == "\\" and j + 1 < n:
                    buf.append(text[j + 1]); j += 2
                else:
                    buf.append(text[j]); j += 1
            toks.append(("str", "".join(buf))); i = j + 1
        elif c.isspace():
            i += 1
        else:
            j = i
            while j < n and not text[j].isspace() and text[j] not in "();":
                j += 1
            toks.append(text[i:j]); i = j
    return toks


def parse(text):
    toks = tokenize(text)
    pos = 0

    def one():
        nonlocal pos
        t = toks[pos]; pos += 1
        if t == "(":
            out = []
            while pos < len(toks) and toks[pos] != ")":
                out.append(one())
            if pos >= len(toks):
                raise ValueError("unbalanced parens")
            pos += 1
            return out
        if isinstance(t, tuple):
            return t[1]
        try:
            return int(t)
        except ValueError:
            return t

    forms = []
    while pos < len(toks):
        forms.append(one())
    return forms


def kwargs(items):
    """[atom, ':k', v, ':k2', v2, ...] -> (head_atom, {k: v})"""
    kw = {}
    i = 1
    while i < len(items):
        k = items[i]
        if isinstance(k, str) and k.startswith(":") and i + 1 < len(items):
            kw[k[1:]] = items[i + 1]
            i += 2
        else:
            raise ValueError(f"expected keyword, got {k!r} in {items[0]!r}")
    return items[0], kw


# ---------- 意味論 ----------
class Program:
    def __init__(self):
        self.targets = {}    # name -> {risk, note}
        self.codes = {}      # name -> {risk, needs, up_to, calls}
        self.checks = {}     # check_id -> description
        self.incidents = {}  # id -> {symptom, branch, added}
        self.retires = {}    # check_id -> reason
        self.undeclared_targets = set()
        self.undeclared_codes = set()

    def target_risk(self, name):
        if name in self.targets:
            return self.targets[name]["risk"]
        self.undeclared_targets.add(name)
        return "R2"  # 未宣言は R2 扱い

    def code_decl(self, name):
        if name in self.codes:
            return self.codes[name]
        self.undeclared_codes.add(name)
        return {"risk": "high", "needs": [], "up_to": "R0", "calls": []}

    def effective_risk(self, name, seen=None):
        # 最大値伝播。循環は訪問済みを打ち切って不動点近似にする。
        seen = seen or set()
        if name in seen:
            return "low"
        seen = seen | {name}
        decl = self.code_decl(name)
        r = decl["risk"]
        for callee in decl["calls"]:
            cr = self.effective_risk(callee, seen)
            if CODE_RISKS.index(cr) > CODE_RISKS.index(r):
                r = cr
        return r


def load_program(forms):
    p = Program()
    for f in forms:
        if not isinstance(f, list) or not f:
            raise ValueError(f"bad form: {f!r}")
        head = f[0]
        if head == "target":
            name, kw = kwargs(f[1:])
            risk = kw.get("risk", "R2")
            if risk not in R_LEVELS:
                raise ValueError(f"target {name}: bad risk {risk}")
            p.targets[name] = {"risk": risk, "note": kw.get("note", "")}
        elif head == "code":
            name, kw = kwargs(f[1:])
            risk = kw.get("risk", "high")
            if risk not in CODE_RISKS:
                raise ValueError(f"code {name}: bad risk {risk}")
            up_to = kw.get("up-to", "R0")
            if up_to not in R_LEVELS:
                raise ValueError(f"code {name}: bad up-to {up_to}")
            p.codes[name] = {
                "risk": risk,
                "needs": kw.get("needs", []),
                "up_to": up_to,
                "calls": kw.get("calls", []),
            }
        elif head == "invariant":
            target, kw = kwargs(f[1:])
            cid = f"invariant:{target}/{kw['name']}"
            p.checks[cid] = kw.get("text", "")
            p.target_risk(target)
        elif head == "scenario":
            name, kw = kwargs(f[1:])
            cid = f"scenario:{name}"
            p.checks[cid] = str(kw.get("expect", ""))
            p.target_risk(kw["target"])
        elif head == "incident":
            iid, kw = kwargs(f[1:])
            p.incidents[iid] = {
                "symptom": kw.get("symptom", ""),
                "branch": kw.get("branch", "unknown"),
                "added": kw.get("added-checks", []),
            }
        elif head == "retire":
            cid, kw = kwargs(f[1:])
            if "reason" not in kw:
                raise ValueError(f"retire {cid}: :reason is required (ratchet)")
            p.retires[cid] = kw["reason"]
        else:
            raise ValueError(f"unknown form: {head}")
    # incident の結線先が実在するか
    check_names = {cid.split(":", 1)[1].split("/")[-1] for cid in p.checks}
    for iid, inc in p.incidents.items():
        for a in inc["added"]:
            if a not in check_names:
                raise ValueError(f"incident {iid}: added-check {a!r} not found")
    return p


def compute_uncovered(p, forms):
    uncovered = []
    for iid, inc in sorted(p.incidents.items()):
        if inc["branch"] == "unknown":
            uncovered.append(f"事故 {iid}：枝が unknown のまま（症状 {inc['symptom']}）")
    inv_targets = {cid.split(":")[1].split("/")[0] for cid in p.checks if cid.startswith("invariant:")}
    sc_targets = set()
    for f in forms:
        if isinstance(f, list) and f and f[0] == "scenario":
            sc_targets.add(kwargs(f[1:])[1]["target"])
    for t in sorted(p.targets):
        if t not in inv_targets:
            uncovered.append(f"対象 {t}：invariant が無い")
        if t not in sc_targets:
            uncovered.append(f"対象 {t}：scenario が無い")
    for n in sorted(p.undeclared_codes):
        uncovered.append(f"コード {n}：未宣言（最狭の檻で扱う）")
    for n in sorted(p.undeclared_targets):
        uncovered.append(f"対象 {n}：未宣言（R2 扱い）")
    return uncovered


# ---------- 生成 ----------
def cage_for(p, name):
    decl = p.code_decl(name)
    cage = {"fs_write": [], "net_out": [], "exec": [], "heap_max": None}
    for need in decl["needs"]:
        if isinstance(need, list) and need:
            kind = need[0]
            if kind == "fs-write":
                cage["fs_write"].append(need[1])
            elif kind == "net-out":
                cage["net_out"].append({"host": need[1], "port": need[2]})
            elif kind == "exec":
                cage["exec"].append(need[1])
            elif kind == "heap-max":
                cage["heap_max"] = need[1]
    return {
        "effective_risk": p.effective_risk(name),
        "up_to": decl["up_to"],
        "allow": cage,
    }


def load_forms(src_path, chain=None):
    forms = parse(Path(src_path).read_text(encoding="utf-8"))
    if chain and Path(chain).exists():
        forms = forms + parse(Path(chain).read_text(encoding="utf-8"))
    return forms


def compile_program(src, outdir, chain=None):
    forms = load_forms(src, chain)
    p = load_program(forms)
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    state_path = out / "ratchet-state.json"
    prev = json.loads(state_path.read_text()) if state_path.exists() else {"checks": [], "retired": {}}

    # ラチェット検査：チェックは理由なく減らせない
    now = set(p.checks)
    missing = set(prev["checks"]) - now - set(p.retires)
    if missing:
        print("RATCHET VIOLATION: checks disappeared without retire:", file=sys.stderr)
        for m in sorted(missing):
            print(f"  - {m}", file=sys.stderr)
        return 1
    bad_retire = set(p.retires) - set(prev["checks"])
    if bad_retire:
        print(f"retire of unknown check: {sorted(bad_retire)}", file=sys.stderr)
        return 1
    retired = dict(prev["retired"])
    retired.update(p.retires)

    # 接触行列：対象R <= code上限 なら可
    matrix = {}
    for cname in p.codes:
        cap = R_LEVELS.index(p.codes[cname]["up_to"])
        matrix[cname] = {
            tname: ("allow" if R_LEVELS.index(p.target_risk(tname)) <= cap else "deny")
            for tname in p.targets
        }

    cages = {name: cage_for(p, name) for name in p.codes}
    (out / "cage.json").write_text(
        json.dumps({"codes": cages, "touch_matrix": matrix}, ensure_ascii=False, indent=2))

    lines = ["# Ratchet 台帳", "", "## 対象", "", "| 対象 | R | 根拠 |", "|---|---|---|"]
    for n, t in sorted(p.targets.items()):
        lines.append(f"| {n} | {t['risk']} | {t['note']} |")
    lines += ["", "## コード", "", "| コード | 実効リスク | 上限 |", "|---|---|---|"]
    for n in sorted(p.codes):
        lines.append(f"| {n} | {cages[n]['effective_risk']} | {cages[n]['up_to']} |")
    lines += ["", "## チェック", ""]
    for cid in sorted(p.checks):
        lines.append(f"- {cid}")
    (out / "ledger.md").write_text("\n".join(lines) + "\n")

    uncovered = compute_uncovered(p, forms)

    rep = ["# Ratchet レポート", "",
           f"収束指標：未カバー {len(uncovered)} 件 / チェック {len(p.checks)} 件", "",
           "## 未カバー集合", ""]
    rep += [f"- {u}" for u in uncovered] or ["- （なし）"]
    rep += ["", "## 廃止履歴（理由つき置き換え）", ""]
    rep += [f"- {k}：{v}" for k, v in sorted(retired.items())] or ["- （なし）"]
    (out / "report.md").write_text("\n".join(rep) + "\n")

    state_path.write_text(json.dumps(
        {"checks": sorted(now), "retired": retired}, ensure_ascii=False, indent=2))
    print(f"OK: checks={len(now)} uncovered={len(uncovered)} -> {out}")
    return 0


# ---------- 管理画面（読み取り専用サーバー） ----------
def render_dashboard(src, outdir, chain=None):
    import html as H
    forms = load_forms(src, chain)
    p = load_program(forms)
    out = Path(outdir)
    state = json.loads((out / "ratchet-state.json").read_text()) if (out / "ratchet-state.json").exists() else {"checks": [], "retired": {}}
    cages = {n: cage_for(p, n) for n in p.codes}
    for t in p.targets:
        p.target_risk(t)
    uncovered = compute_uncovered(p, forms)
    e = H.escape
    rows_t = "".join(f"<tr><td>{e(n)}</td><td>{e(t['risk'])}</td><td>{e(t['note'])}</td></tr>" for n, t in sorted(p.targets.items()))
    rows_c = ""
    for n in sorted(p.codes):
        c = cages[n]
        allow = c["allow"]
        bits = []
        if allow["fs_write"]:
            bits.append("書込: " + ", ".join(allow["fs_write"]))
        if allow["net_out"]:
            bits.append("接続: " + ", ".join(f"{x['host']}:{x['port']}" for x in allow["net_out"]))
        if allow["exec"]:
            bits.append("実行: " + ", ".join(allow["exec"]))
        if allow["heap_max"]:
            bits.append(f"ヒープ上限: {allow['heap_max']}")
        rows_c += f"<tr><td>{e(n)}</td><td>{e(c['effective_risk'])}</td><td>{e(c['up_to'])}</td><td>{e(' / '.join(bits) or '（なし）')}</td></tr>"
    matrix_head = "".join(f"<th>{e(t)}</th>" for t in sorted(p.targets))
    matrix_rows = ""
    for cn in sorted(p.codes):
        cap = R_LEVELS.index(p.codes[cn]["up_to"])
        cells = "".join(
            f"<td class='{'ok' if R_LEVELS.index(p.target_risk(t)) <= cap else 'ng'}'>{'可' if R_LEVELS.index(p.target_risk(t)) <= cap else '不可'}</td>"
            for t in sorted(p.targets))
        matrix_rows += f"<tr><td>{e(cn)}</td>{cells}</tr>"
    checks = "".join(f"<li>{e(c)}</li>" for c in sorted(p.checks))
    uncov = "".join(f"<li>{e(u)}</li>" for u in uncovered) or "<li>（なし）</li>"
    incs = "".join(f"<tr><td>{e(i)}</td><td>{e(v['symptom'])}</td><td>{e(v['branch'])}</td><td>{e(', '.join(v['added']))}</td></tr>" for i, v in sorted(p.incidents.items())) or "<tr><td colspan=4>（なし）</td></tr>"
    retired = "".join(f"<li>{e(k)}：{e(v)}</li>" for k, v in sorted(state["retired"].items())) or "<li>（なし）</li>"
    return f"""<!DOCTYPE html>
<html lang="ja"><head><meta charset="utf-8"><title>Ratchet 管理画面</title>
<style>
body{{font-family:sans-serif;margin:2em auto;max-width:960px;padding:0 1em;color:#222}}
h1{{font-size:1.4em}} h2{{font-size:1.1em;margin-top:1.6em;border-bottom:1px solid #ccc;padding-bottom:.2em}}
table{{border-collapse:collapse;width:100%}} td,th{{border:1px solid #ddd;padding:.35em .6em;text-align:left;font-size:.92em}}
.ok{{color:#177245}} .ng{{color:#b02a2a}} .big{{font-size:1.15em}}
</style></head><body>
<h1>Ratchet 管理画面（読み取り専用）</h1>
<p class="big">収束指標：未カバー <strong>{len(uncovered)}</strong> 件 / チェック <strong>{len(p.checks)}</strong> 件</p>
<h2>対象（台帳）</h2><table><tr><th>対象</th><th>R</th><th>根拠</th></tr>{rows_t}</table>
<h2>コードと檻</h2><table><tr><th>コード</th><th>実効リスク</th><th>上限</th><th>許可</th></tr>{rows_c}</table>
<h2>接触行列</h2><table><tr><th>コード＼対象</th>{matrix_head}</tr>{matrix_rows}</table>
<h2>チェック</h2><ul>{checks}</ul>
<h2>事故</h2><table><tr><th>ID</th><th>症状</th><th>枝</th><th>追加チェック</th></tr>{incs}</table>
<h2>未カバー集合</h2><ul>{uncov}</ul>
<h2>廃止履歴</h2><ul>{retired}</ul>
<p>生成物: <a href="/ledger.md">ledger.md</a> / <a href="/report.md">report.md</a> / <a href="/cage.json">cage.json</a></p>
</body></html>"""


MCP_TOOLS = [
    {"name": "get_status",
     "description": "Ratchet の現在状態（チェック数、未カバー、事故の一覧）を返す",
     "inputSchema": {"type": "object", "properties": {}}},
    {"name": "submit_incident",
     "description": "事故を incident 文として連鎖ファイルへ追記する（検証を通ったものだけ）",
     "inputSchema": {"type": "object", "properties": {
         "id": {"type": "string"}, "symptom": {"type": "string"},
         "branch": {"type": "string"}}, "required": ["id", "symptom"]}},
    {"name": "submit_proposal",
     "description": "scenario / invariant の提案を保留置き場へ送る（有効化は人間の承認後）",
     "inputSchema": {"type": "object", "properties": {
         "text": {"type": "string"}}, "required": ["text"]}},
]


def q(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def mcp_call(src, outdir, chain, name, args):
    forms = load_forms(src, chain)
    p = load_program(forms)
    if name == "get_status":
        for n in p.codes:
            cage_for(p, n)
        unc = compute_uncovered(p, forms)
        return {"checks": len(p.checks), "uncovered": unc,
                "incidents": {i: v["branch"] for i, v in p.incidents.items()}}
    if name == "submit_incident":
        iid, symptom = args.get("id", ""), args.get("symptom", "")
        branch = args.get("branch", "unknown")
        if not iid or not symptom:
            raise ValueError("id と symptom が必要")
        if iid in p.incidents:
            raise ValueError(f"事故 {iid} は既に登録済み")
        line = f"(incident {iid} :symptom {q(symptom)} :branch {branch})\n"
        parse(line)  # 構文検証を通してから追記する
        Path(chain).parent.mkdir(parents=True, exist_ok=True)
        with open(chain, "a", encoding="utf-8") as f:
            f.write(line)
        return {"appended": line.strip(), "note": "連鎖ファイルへ追記した"}
    if name == "submit_proposal":
        text = args.get("text", "")
        forms2 = parse(text)
        if len(forms2) != 1 or not isinstance(forms2[0], list) or forms2[0][0] not in ("scenario", "invariant"):
            raise ValueError("scenario か invariant の文を1つだけ送ること")
        dest = Path(outdir) / "proposals.rat"
        dest.parent.mkdir(parents=True, exist_ok=True)
        with open(dest, "a", encoding="utf-8") as f:
            f.write(text.strip() + "\n")
        return {"stored": str(dest), "note": "保留中（有効化には人間の承認が要る）"}
    raise ValueError(f"未知のツール {name}")


def serve(src, outdir, port, chain=None):
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
    out = Path(outdir)
    chain = chain or str(Path(src).with_suffix(".chain.rat"))

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path in ("/", "/index.html"):
                body = render_dashboard(src, outdir, chain).encode("utf-8")
                ctype = "text/html; charset=utf-8"
            elif self.path in ("/ledger.md", "/report.md", "/cage.json") and (out / self.path[1:]).exists():
                body = (out / self.path[1:]).read_bytes()
                ctype = "application/json" if self.path.endswith(".json") else "text/plain; charset=utf-8"
            else:
                self.send_response(404); self.end_headers(); return
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_POST(self):
            if self.path != "/mcp":
                self.send_response(404); self.end_headers(); return
            try:
                req = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))))
            except Exception:
                self.send_response(400); self.end_headers(); return
            method, rid = req.get("method", ""), req.get("id")
            if rid is None:
                self.send_response(202); self.end_headers(); return
            try:
                if method == "initialize":
                    result = {"protocolVersion": "2024-11-05",
                              "capabilities": {"tools": {}},
                              "serverInfo": {"name": "ratchet", "version": "0.3"}}
                elif method == "tools/list":
                    result = {"tools": MCP_TOOLS}
                elif method == "tools/call":
                    params = req.get("params", {})
                    r = mcp_call(src, outdir, chain, params.get("name", ""), params.get("arguments", {}))
                    result = {"content": [{"type": "text", "text": json.dumps(r, ensure_ascii=False)}]}
                else:
                    raise ValueError(f"未知のメソッド {method}")
                payload = {"jsonrpc": "2.0", "id": rid, "result": result}
            except Exception as ex:
                payload = {"jsonrpc": "2.0", "id": rid,
                           "error": {"code": -32000, "message": str(ex)}}
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *a):
            pass

    print(f"Ratchet console: http://127.0.0.1:{port}/ (read-only, Ctrl-C to stop)")
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
    return 0



# ---------- ターミナル（REPL） ----------
def repl(src, outdir, chain=None):
    chain = chain or str(Path(src).with_suffix(".chain.rat"))
    print("Ratchet REPL. (help) で使い方、(quit) で終了。")
    print("文を入力すると検証して連鎖ファイルへ追記する。")

    def current():
        forms = load_forms(src, chain)
        return forms, load_program(forms)

    buf = ""
    while True:
        try:
            line = input("ratchet> " if not buf else "...> ")
        except EOFError:
            print()
            break
        buf = (buf + " " + line).strip()
        if not buf:
            continue
        if buf.count("(") > buf.count(")"):
            continue
        text, buf = buf, ""
        try:
            forms_in = parse(text)
        except Exception as ex:
            print(f"構文エラー: {ex}")
            continue
        if len(forms_in) != 1 or not isinstance(forms_in[0], list) or not forms_in[0]:
            print("文を1つ入力してください")
            continue
        f = forms_in[0]
        head = f[0]
        if head == "quit":
            break
        if head == "help":
            print("(status) 状態 / (uncovered) 未カバー / (checks) チェック一覧")
            print("(compile) 生成物を書き直す / 文の入力で連鎖へ追記 / (quit) 終了")
            continue
        if head in ("status", "uncovered", "checks"):
            forms, p = current()
            for n in p.codes:
                cage_for(p, n)
            if head == "status":
                print(f"チェック {len(p.checks)} 件 / 未カバー {len(compute_uncovered(p, forms))} 件 / 事故 {len(p.incidents)} 件")
            elif head == "uncovered":
                for u in compute_uncovered(p, forms):
                    print(f"  - {u}")
            else:
                for c in sorted(p.checks):
                    print(f"  - {c}")
            continue
        if head == "compile":
            rc = compile_program(src, outdir, chain)
            print("コンパイル完了" if rc == 0 else "コンパイル失敗（上の表示を確認）")
            continue
        if head in ("target", "code", "invariant", "scenario", "incident", "retire"):
            forms, p = current()
            try:
                load_program(forms + [f])  # 追記前に全体で検証する
            except Exception as ex:
                print(f"検証で拒否: {ex}")
                continue
            Path(chain).parent.mkdir(parents=True, exist_ok=True)
            with open(chain, "a", encoding="utf-8") as fh:
                fh.write(text + "\n")
            print(f"連鎖へ追記した: {text[:60]}")
            continue
        print(f"未知の入力: {head}")
    return 0


def main():
    chain = sys.argv[sys.argv.index("--chain") + 1] if "--chain" in sys.argv else None
    if len(sys.argv) >= 2 and sys.argv[1] == "compile":
        src = sys.argv[2]
        outdir = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else "ratchet-out"
        return compile_program(src, outdir, chain)
    if len(sys.argv) >= 2 and sys.argv[1] == "serve":
        src = sys.argv[2]
        outdir = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else "ratchet-out"
        port = int(sys.argv[sys.argv.index("--port") + 1]) if "--port" in sys.argv else 8377
        return serve(src, outdir, port, chain)
    if len(sys.argv) >= 2 and sys.argv[1] == "repl":
        src = sys.argv[2]
        outdir = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else "ratchet-out"
        return repl(src, outdir, chain)
    if len(sys.argv) >= 2 and sys.argv[1] == "snapshot":
        src = sys.argv[2]
        outdir = sys.argv[sys.argv.index("--out") + 1] if "--out" in sys.argv else "ratchet-out"
        dest = sys.argv[sys.argv.index("--html") + 1]
        Path(dest).write_text(render_dashboard(src, outdir, chain), encoding="utf-8")
        print(f"snapshot -> {dest}")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
