"""Count the top-level locals of a Lua file (Lua allows 200 active locals per
function, the main chunk included).

Usage: python tools/count-locals.py [-v] [file.lua ...]   (-v: list the names)
(default: lua/scripts/ModtownMadness/main.lua)

Tokenizes the file (comments and strings stripped, long brackets too) and
tracks blocks. Prints, per file:
  top-level   names declared by `local` at the chunk's own block level
              (outside every function and nested block): these stay active
              to the end of the file, and are the number that grows
  max active  the most locals active at once anywhere in the main chunk
              (nested blocks of the chunk included, for-loop variables and
              Lua's hidden for-loop control slots too), which is what the
              200 limit is checked against
"""
import os
import re
import sys

KEYWORDS = {
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function",
    "goto", "if", "in", "local", "nil", "not", "or", "repeat", "return", "then",
    "true", "until", "while",
}


def tokens(src):
    i, n = 0, len(src)
    name = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
    longopen = re.compile(r"\[(=*)\[")
    while i < n:
        c = src[i]
        if c in " \t\r\n":
            i += 1
            continue
        if src.startswith("--", i):
            m = longopen.match(src, i + 2)
            if m:
                close = "]" + m.group(1) + "]"
                j = src.find(close, m.end())
                i = n if j < 0 else j + len(close)
            else:
                j = src.find("\n", i)
                i = n if j < 0 else j + 1
            continue
        m = longopen.match(src, i)
        if m:
            close = "]" + m.group(1) + "]"
            j = src.find(close, m.end())
            i = n if j < 0 else j + len(close)
            yield ("str", None)
            continue
        if c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            i = j + 1
            yield ("str", None)
            continue
        m = name.match(src, i)
        if m:
            w = m.group(0)
            i = m.end()
            yield ("kw" if w in KEYWORDS else "name", w)
            continue
        m = re.compile(r"\d[\w.]*([eEpP][+-]\d+)?").match(src, i)
        if m:
            i = m.end()
            yield ("num", None)
            continue
        yield ("op", c)
        i += 1


def count(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        toks = list(tokens(f.read()))
    # block stack: entries [kind, locals declared in it]; kind "function"
    # starts a new function (its locals don't count for the chunk)
    stack = [["chunk", 0]]
    pending_do = 0
    top_level = 0
    max_active = 0
    names = []

    def chunk_active():
        total = 0
        for kind, cnt in reversed(stack):
            if kind == "function":
                return None
            total += cnt
        return total

    def add(k, label=None):
        nonlocal top_level, max_active
        stack[-1][1] += k
        if len(stack) == 1:
            top_level += k
            if label:
                names.append(label)
        a = chunk_active()
        if a is not None:
            max_active = max(max_active, a)

    i = 0
    while i < len(toks):
        t, w = toks[i]
        if t == "kw":
            if w == "local":
                if i + 1 < len(toks) and toks[i + 1] == ("kw", "function"):
                    add(1, toks[i + 2][1])
                    i += 2
                    stack.append(["function", 0])
                    # parameters belong to the function
                else:
                    j = i + 1
                    decl = []
                    while j < len(toks) and toks[j][0] == "name":
                        decl.append(toks[j][1])
                        j += 1
                        # Lua 5.4 attribs <const>/<close>
                        if j < len(toks) and toks[j] == ("op", "<"):
                            j += 3
                        if j < len(toks) and toks[j] == ("op", ","):
                            j += 1
                        else:
                            break
                    for d in decl:
                        add(1, d)
                    i = j
                    continue
            elif w == "function":
                stack.append(["function", 0])
            elif w in ("if", "repeat"):
                stack.append([w, 0])
            elif w in ("while", "for"):
                stack.append([w, 0])
                pending_do += 1
                if w == "for":
                    # loop variables up to `=` or `in`, plus hidden slots
                    j = i + 1
                    vars_ = 0
                    while j < len(toks) and toks[j][0] == "name":
                        vars_ += 1
                        j += 1
                        if toks[j] == ("op", ","):
                            j += 1
                        else:
                            break
                    hidden = 3
                    add(vars_ + hidden)
            elif w == "do":
                if pending_do > 0:
                    pending_do -= 1
                else:
                    stack.append(["do", 0])
            elif w in ("else", "elseif"):
                stack[-1][1] = 0
            elif w in ("end", "until"):
                if len(stack) > 1:
                    stack.pop()
                else:
                    print(f"{path}: unbalanced `{w}`", file=sys.stderr)
        i += 1
    if len(stack) != 1:
        print(f"{path}: {len(stack) - 1} block(s) left open", file=sys.stderr)
    return top_level, max_active, names


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    files = sys.argv[1:]
    verbose = "-v" in files
    files = [f for f in files if f != "-v"]
    files = files or [os.path.join(here, "..", "lua", "scripts", "ModtownMadness", "main.lua")]
    for p in files:
        top, act, names = count(p)
        print(f"{os.path.normpath(p)}: top-level {top}, max active {act} (limit 200)")
        if verbose:
            print("  " + " ".join(names))


if __name__ == "__main__":
    main()
