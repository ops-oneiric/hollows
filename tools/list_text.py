#!/usr/bin/env python3
"""Lists every piece of text a player can see, and where it lives, in docs/text.md.

    python3 tools/list_text.py

Reads the data files (names, descriptions, contract goals and so on) and the
string literals in the game's scripts. In scripts it keeps strings that read
as words (a space, or a capital letter followed by lowercase ones) and drops
the ones only a developer sees: dictionary keys, prints, errors, paths. It is
a sieve, not a parser: a stray internal string may slip through, and text
built from fragments shows as its fragments.
"""

import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "text.md")

# Data files: which fields a player reads, and what the file is shown as.
DATA = [
    ("asteroids.json", "Rocks: the drop card, workshop and help", ["name", "twist"]),
    ("rigs.json", "Rigs: the drop card and workshop", ["name", "strength", "weakness"]),
    ("devices.json", "Devices: the tray and workshop", ["name", "hint"]),
    ("enemies.json", "Sleepers and bosses", ["name"]),
    ("upgrades.json", "Upgrades and relics: the pick card", ["name", "text"]),
    ("hazards.json", "Hazard levels and modifiers: the drop card", ["name", "text"]),
    ("contracts.json", "Contracts: the contract card and results", ["name", "goal", "short"]),
    ("center.json", "Game Center achievements, as entered in App Store Connect", ["name", "before", "after"]),
    ("unlocks.json", "Workshop items and rig feats", ["name", "text"]),
]

# Scripts, in the order a reviewer meets them, and what each one draws.
SCRIPTS = [
    ("game/game.gd", "Every screen and card: home, settings, help, drop, workshop, results, toasts"),
    ("game/voice.gd", "The rig's spoken lines and the guided first drop"),
    ("game/board.gd", "Words drawn on the board during play"),
    ("game/progress.gd", "Lock reasons on the drop card and workshop"),
    ("game/store.gd", "Purchase and restore messages"),
    ("game/center.gd", "How a daily score stands on its leaderboard, and sign-in trouble"),
    ("sim/world.gd", "Why a tap was refused, shown as a toast"),
]

SKIP_LINE = re.compile(
    r"\b(print|prints|printerr|push_error|push_warning|assert|preload|load|get_meta|has_meta|set_meta|"
    r"find_children|get_node|has_feature|get_setting|add_theme_\w+|connect|emit_signal|"
    r"get_cmdline_user_args|class_exists|instantiate|has_singleton|get_singleton|_log|_trace)\s*\(")
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
WORDS = re.compile(r"[A-Za-z]")
FUNC = re.compile(r"^(?:static\s+)?func\s+(\w+)")


def reads_as_words(t: str) -> bool:
    if not WORDS.search(t) or "://" in t or t.startswith("#"):
        return False
    if re.fullmatch(r"[a-z0-9_/.]+", t):
        return False
    stripped = re.sub(r"\[/?\w+(=[^\]]*)?\]|\{\w+\}|%[-+0-9.]*[dsf%]", "", t).strip()
    if not WORDS.search(stripped):
        return False
    if "\\" in t or t in ("Label", "Button"):
        return False  # a pattern, or a node's name
    return " " in stripped or bool(re.match(r"[A-Z][a-z]|[A-Z]{3,}", stripped))


def cell(t: str) -> str:
    return t.replace("|", "\\|").replace("\n", " ")


def scan_script(path: str):
    """(function, its doc line, line number, key, text) for each kept literal."""
    out = []
    func, doc, pending_doc = "(top of file)", "", []
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        lines = f.read().split("\n")
    for n, line in enumerate(lines, 1):
        s = line.strip()
        if s.startswith("##"):
            pending_doc.append(s.lstrip("#").strip())
            continue
        m = FUNC.match(line)
        if m:
            func, doc = m.group(1), " ".join(pending_doc)
            pending_doc = []
            continue
        if not line.startswith(("\t", " ")) and s:
            cm = re.match(r"(?:static\s+)?(?:const|var)\s+(\w+)", line)
            if cm:
                func, doc = cm.group(1), " ".join(pending_doc)
            pending_doc = []
        if s.startswith("#") or SKIP_LINE.search(line):
            continue
        for lm in LITERAL.finditer(line):
            t = lm.group(1)
            after = line[lm.end():lm.end() + 2].lstrip()
            if after.startswith(":"):
                continue  # a dictionary key
            if not reads_as_words(t):
                continue
            key = ""
            km = re.match(r'\s*"(\w+)"\s*:\s*"', line)
            if km and lm.start() > line.index(":"):
                key = km.group(1)
            out.append((func, doc, n, key, t.encode().decode("unicode_escape", "ignore") if "\\" in t else t))
    return out


def scan_data(name: str, fields):
    """(entry id, field, text) for each player-facing field."""
    with open(os.path.join(ROOT, "data", name), encoding="utf-8") as f:
        data = json.load(f)
    out = []

    def walk(x, owner):
        if isinstance(x, dict):
            here = str(x.get("id", owner))
            for k, v in x.items():
                if isinstance(v, str) and k in fields and WORDS.search(v):
                    out.append((here, k, v))
                elif isinstance(v, (dict, list)):
                    walk(v, here if "id" in x else ".".join(p for p in (owner, k) if p))
        elif isinstance(x, list):
            for v in x:
                walk(v, owner)

    walk(data, "")
    return out


def main() -> None:
    md = [
        "# Every word the player sees",
        "",
        "Made by `python3 tools/list_text.py`; run it again after text changes. "
        "Each entry gives the file and line (or the data entry) it comes from, so a change can name it.",
        "",
        "How to read the text:",
        "",
        "- `[color=#...]word[/color]` colors a word. `{ore}`, `{amber}` and `{power}` draw their icon in the line.",
        "- `%d` and `%s` are filled in when shown: a number or a name. `%%` is a percent sign.",
        "- Some lines are built from pieces (\"Daily rock\" plus \"  ·  done\"); the pieces are listed where they live.",
        "",
        "## Contents",
        "",
    ]
    body = []
    for name, title, fields in DATA:
        rows = scan_data(name, fields)
        anchor = "data-" + name.replace(".json", "")
        md.append("- [%s](#%s) (`data/%s`, %d)" % (title, anchor, name, len(rows)))
        body += ["", '<a id="%s"></a>' % anchor, "## %s" % title, "", "`data/%s`" % name, "",
                 "| Entry | Field | Text |", "| --- | --- | --- |"]
        for owner, field, text in rows:
            body.append("| %s | %s | %s |" % (cell(owner), field, cell(text)))
    for path, title in SCRIPTS:
        rows = scan_script(path)
        anchor = "code-" + path.replace("/", "-").replace(".gd", "")
        md.append("- [%s](#%s) (`%s`, %d)" % (title, anchor, path, len(rows)))
        body += ["", '<a id="%s"></a>' % anchor, "## %s" % title, "", "`%s`" % path]
        last = None
        for func, doc, n, key, text in rows:
            if func != last:
                last = func
                body += ["", "### `%s`" % func + (" — %s" % doc if doc else ""), "",
                         "| Line | Text |", "| --- | --- |"]
            label = "%d" % n + (" (`%s`)" % key if key else "")
            body.append("| %s | %s |" % (label, cell(text)))
    with open(OUT, "w", encoding="utf-8") as f:
        f.write("\n".join(md + body) + "\n")
    print("wrote", os.path.relpath(OUT, ROOT))


if __name__ == "__main__":
    main()
