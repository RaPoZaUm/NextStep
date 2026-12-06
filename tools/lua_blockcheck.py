"""Cheap Lua sanity check (for machines without a Lua interpreter): strips comments/strings, then checks
that block keywords (function/if/for/while/do/repeat ... end/until) and (), {}, [] balance.
Usage: python lua_blockcheck.py file.lua [...]   -> exit code 1 on problems."""
import re, sys

UNFINISHED = []   # line numbers of short strings that hit a raw line break or the end of the file

def strip(src):
    out, i, n = [], 0, len(src)
    while i < n:
        if src.startswith("--", i):
            m = re.match(r"--\[(=*)\[", src[i:])
            if m:
                close = "]" + m.group(1) + "]"
                j = src.find(close, i)
                j = n if j < 0 else j + len(close)
            else:
                j = src.find("\n", i)
                j = n if j < 0 else j
            out.append("\n" * src.count("\n", i, j)); i = j; continue
        m = re.match(r"\[(=*)\[", src[i:])
        if m:
            close = "]" + m.group(1) + "]"
            j = src.find(close, i); j = n if j < 0 else j + len(close)
            out.append('""' + "\n" * src.count("\n", i, j)); i = j; continue
        c = src[i]
        if c in "\"'":
            j = i + 1
            bad = False
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 2; continue          # escape (a backslash-newline is legal Lua)
                if src[j] == "\n": bad = True; break
                j += 1
            if j >= n: bad = True
            if bad: UNFINISHED.append(src.count("\n", 0, i) + 1)
            out.append('""'); i = j + 1; continue
        out.append(c); i += 1
    return "".join(out)

def check(path):
    del UNFINISHED[:]
    s = strip(open(path, encoding="utf-8").read())
    stack, probs, skip_do = [], [], 0
    probs += [f"{path}:{ln}: unfinished string (line break inside quotes)" for ln in UNFINISHED]
    for ln, line in enumerate(s.split("\n"), 1):
        for tok in re.findall(r"[A-Za-z_][A-Za-z0-9_]*|[(){}\[\]]", line):
            if tok in ("function", "if", "repeat"):
                stack.append((tok, ln))
            elif tok in ("for", "while"):
                stack.append((tok, ln)); skip_do += 1
            elif tok == "do":
                if skip_do: skip_do -= 1
                else: stack.append(("do", ln))
            elif tok in ("end", "until"):
                if not stack: probs.append(f"{path}:{ln}: unexpected '{tok}'"); continue
                opener, oln = stack.pop()
                if (tok == "until") != (opener == "repeat"):
                    probs.append(f"{path}:{ln}: '{tok}' closes '{opener}' from line {oln}")
            elif tok in "({[":
                stack.append((tok, ln))
            elif tok in ")}]":
                want = {")": "(", "}": "{", "]": "["}[tok]
                if not stack or stack[-1][0] != want:
                    probs.append(f"{path}:{ln}: unbalanced '{tok}' (open: {stack[-1] if stack else None})")
                    if stack and stack[-1][0] == want: stack.pop()
                else:
                    stack.pop()
    for opener, oln in stack:
        probs.append(f"{path}:{oln}: '{opener}' never closed")
    return probs

bad = []
for p in sys.argv[1:]:
    bad += check(p)
print("\n".join(bad[:20]) if bad else "lua block check: OK")
sys.exit(1 if bad else 0)
