#!/usr/bin/env python3
"""Lists every piece of text a player can see: with where it lives, in
docs/text.md, and plainly by screen, for editing, in docs/text.txt.

    python3 tools/list_text.py
    python3 tools/list_text.py --changes FILE

The second compares an edited copy of docs/text.txt with the game as it is now,
and says what was changed and where each piece lives.

Reads the data files (names, descriptions, contract goals and so on) and the
string literals in the game's scripts. In scripts it keeps strings that read
as words (a space, or a capital letter followed by lowercase ones) and drops
the ones only a developer sees: dictionary keys, prints, errors, paths. It is
a sieve, not a parser: a stray internal string may slip through, and text
built from fragments shows as its fragments. ALSO names the short words it
cannot tell from internal ones, and NOT_SHOWN the strings it wrongly takes.
"""

import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "text.md")
PLAIN = os.path.join(ROOT, "docs", "text.txt")

# Data files: which fields a player reads, and what the file is shown as.
DATA = [
    ("asteroids.json", "Rocks: the drop card, workshop and help", ["name", "twist"]),
    ("paints.json", "Paint jobs: the paint shop", ["name"]),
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

# Words a player reads that look like internal ones: (script, function) to texts.
ALSO = {
    ("game/game.gd", "_show_home"): ["drop", "drops"],
    ("game/game.gd", "_show_settings"): ["lock", "own"],
    ("game/game.gd", "_show_results"): ["{ore} banked"],
    ("game/game.gd", "_same_button"): ["%s again"],
    ("game/game.gd", "_and_list"): ["%s and %s"],
    ("game/game.gd", "_show_daily"): ["%s rig", "day", "days"],
    ("game/game.gd", "_show_center"): ["%d achievements."],
    ("game/game.gd", "_contract_row"): [" and %s"],
    ("game/voice.gd", "reset"): [" and "],
    ("game/progress.gd", "shop_name"): ["%s rig", "%s paint"],
}
# Strings that read as words but are only compared with or cut from others.
NOT_SHOWN = {("game/game.gd", "_device_button"): ["Seismic ", "Blast ", "Arc "]}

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
        if s.startswith("#"):
            continue
        also = ALSO.get((path, func), [])
        if SKIP_LINE.search(line) and ("set_meta" in line or not any('"%s"' % t in line for t in also)):
            continue
        for lm in LITERAL.finditer(line):
            t = lm.group(1)
            after = line[lm.end():lm.end() + 2].lstrip()
            if after.startswith(":"):
                continue  # a dictionary key
            if t in NOT_SHOWN.get((path, func), []) or re.search(r'==\s*$', line[:lm.start()]):
                continue
            if t not in also and not reads_as_words(t):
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


# The plain list: screens in the order a player meets them. Each takes whole
# data files, or functions of a script.
SCREENS = [
    ("home", "HOME SCREEN", "game/game.gd", ["_show_home", "_workshop_button", "_resume_saved"]),
    ("drop", "PICK A ROCK (the drop card)", "game/game.gd", ["_show_drop", "_rock_row", "ROCK_TAGS"]),
    ("lock", "WHY SOMETHING IS LOCKED, AND WHAT OPENS NEXT", "game/progress.gd", None),
    ("contract", "CONTRACTS CARD, AND CONTRACTS DURING A RUN", "game/game.gd", ["_show_contracts", "_contract_row", "_show_jobs", "_check_contracts"]),
    ("play", "DURING A RUN: buttons, meters and tips", "game/game.gd", ["_update_hud", "_build", "_device_button", "_pick_device", "_pointer_up", "_start_stroke", "_tap", "_hold", "_long_press_fill", "_finish"]),
    ("board", "WORDS THAT POP UP ON THE ROCK", "game/board.gd", None),
    ("refuse", "WHY A TAP WAS REFUSED", "sim/world.gd", None),
    ("guide", "GUIDED FIRST DROP", "game/voice.gd", ["STEPS", "RESUME"]),
    ("voice", "THE RIG'S SPOKEN LINES", "game/voice.gd", ["LINES", "reset"]),
    ("pick", "WAVE CLEARED (pick an upgrade)", "game/game.gd", ["_show_pick"]),
    ("pause", "PAUSE MENU", "game/game.gd", ["_show_menu"]),
    ("giveup", "GIVING UP A SAVED RUN", "game/game.gd", ["_give_up_first"]),
    ("results", "RESULTS", "game/game.gd", ["_show_results", "_same_button"]),
    ("daily", "DAILY ROCK", "game/game.gd", ["_show_daily", "_countdown"]),
    ("workshop", "WORKSHOP", "game/game.gd", ["_show_workshop", "_shop_row"]),
    ("paint", "PAINT SHOP", "game/game.gd", ["_show_paints"]),
    ("mastery", "MASTERY CARD", "game/game.gd", ["_show_mastery"]),
    ("full", "FULL GAME (the purchase card)", "game/game.gd", ["_show_unlock", "_and_list"]),
    ("store", "PURCHASE MESSAGES", "game/store.gd", None),
    ("center", "GAME CENTER CARD", "game/game.gd", ["_show_center"]),
    ("centerline", "GAME CENTER MESSAGES", "game/center.gd", None),
    ("settings", "SETTINGS", "game/game.gd", ["_show_settings", "SETTING_NAMES", "SETTING_GROUPS", "_confirm_reset"]),
    ("credits", "CREDITS AND LICENSES (the notices themselves must stay as they are)", "game/game.gd", ["_show_credits", "_show_notice"]),
    ("help", "HOW TO PLAY", "game/game.gd", ["_show_help", "_rig_help"]),
]
DATA_TITLES = {
    "asteroids": "ROCKS: names and descriptions", "paints": "PAINT JOBS: names", "rigs": "RIGS: names, strengths and weaknesses", "devices": "DEVICES: names and hints",
    "enemies": "SLEEPERS AND BOSSES: names", "upgrades": "UPGRADES AND RELICS: names and descriptions",
    "hazards": "HAZARD LEVELS AND ROCK MODIFIERS", "contracts": "CONTRACTS: tiers and goals", "unlocks": "WORKSHOP FITTINGS AND RIG FEATS",
    "center": "GAME CENTER ACHIEVEMENTS (players see what is in App Store Connect, so change it there too)",
}
SINGULAR = {"asteroids": "rock", "paints": "paintjob", "rigs": "rig", "devices": "device", "enemies": "sleeper", "upgrades": "upgrade", "hazards": "hazard",
    "contracts": "goal", "unlocks": "fitting", "center": "achievement"}
# Outside the scripts and data: (label, file, how to find it).
ELSEWHERE = [
    ("name", "project.godot", r'config/name="(.*)"', "Under the app's icon"),
    ("splash", "tools/make_splash.py", r'msg = "(.*)"', "On the opening picture"),
    ("microphone", "export_presets.cfg", r'microphone_usage_description="(.*)"', "For Apple's checks; never shown, as the game never asks"),
]
INTRO = """DRILLBOT: ALL THE TEXT IN THE GAME

HOW TO EDIT
  Each line is   label = text.   Change only what is after the "=" and leave
  the label alone, so each change finds its way back to the right place.
  To remove a piece of text, leave nothing after the "=". To suggest something
  new, write it on a line of its own that starts with  NEW: 

WHAT THE SYMBOLS MEAN (please keep them in the text)
  %d  %s  {n}  {m}      filled in by the game: a number or a name
  %%                    a percent sign
  {ore} {amber} {power} the little picture of it
  [color=#ffd23f]word[/color]   a colored word
  "quotes"              round text that starts or ends with a space, which
                        matters because it is joined to other text
  In "Wave cleared", each upgrade carries its family's tag (family. below).
  Short words such as "day" and "days" are dropped into a longer line nearby.
"""


def plain_rows():
    """Sections of the plain list: (title, [(label, text, where it lives)])."""
    out = []
    used = set()
    rows = []
    for label, path, find, note in ELSEWHERE:
        with open(os.path.join(ROOT, path), encoding="utf-8") as f:
            for n, line in enumerate(f, 1):
                m = re.search(find, line)
                if m:
                    rows.append(("app." + label, m.group(1), "%s:%d" % (path, n)))
                    break
            else:
                raise SystemExit("%s: nothing matches %s" % (path, find))
    for (path, func), texts in ALSO.items():
        for t in texts:
            if not any(r[0] == func and r[4] == t for r in scan_script(path)):
                raise SystemExit("ALSO names %r in %s, which is not there" % (t, func))
    out.append(("THE APP ITSELF: its name, the opening picture, and a note for Apple", rows))
    scripts = {path: scan_script(path) for path, _ in SCRIPTS}
    for label, title, path, funcs in SCREENS:
        rows, seen = [], set()
        order = funcs or list(dict.fromkeys(r[0] for r in scripts[path]))
        for func in order:
            for f, _, n, key, text in scripts[path]:
                if f != func:
                    continue
                used.add((path, func))
                if text in seen:
                    # The same words twice on one screen are one entry.
                    old = next(i for i, r in enumerate(rows) if r[1] == text)
                    rows[old] = rows[old][:2] + (rows[old][2] + ", %d" % n,)
                    continue
                seen.add(text)
                # Spoken lines go by their own names.
                name = "%s.%s" % (label, key if func == "LINES" else "%02d" % (len(rows) + 1))
                rows.append((name, text, "%s:%d" % (path, n)))
        out.append((title, rows))
    left = {(p, r[0]) for p in scripts for r in scripts[p]} - used
    if left:
        raise SystemExit("In no screen of the plain list: %s" % sorted(left))
    for name, _, fields in DATA:
        base = name.replace(".json", "")
        rows, count = [], {}
        for owner, field, text in scan_data(name, fields):
            label = "%s.%s.%s" % (SINGULAR[base], owner.split("drillbot.")[-1] or "all", field)
            if owner.endswith(".feat"):
                label = "feat." + owner.split(".")[1]
            if owner in ("levels", "tiers"):
                label = "%s.%d" % ("level" if owner == "levels" else "tier", count.get(owner, 0) + 1)
                count[owner] = count.get(owner, 0) + 1
            count[label] = count.get(label, 0) + 1
            if count[label] > 1:
                label += ".%d" % count[label]
            rows.append((label, text, "data/%s, %s, %s" % (name, owner, field)))
        if base == "upgrades":
            # The tag on each card is the family's own name in capitals.
            with open(os.path.join(ROOT, "data", name), encoding="utf-8") as f:
                families = dict.fromkeys(u["family"] for u in json.load(f))
            rows = [("family." + x, x.upper(), "data/%s, family" % name) for x in families] + rows
        out.append((DATA_TITLES[base], rows))
    return out


def shown(text: str) -> str:
    return '"%s"' % text if text != text.strip() else text


def write_plain() -> None:
    lines = [INTRO.rstrip(), ""]
    labels = set()
    for title, rows in plain_rows():
        lines += ["", "=" * 72, title, "=" * 72, ""]
        for label, text, _ in rows:
            assert label not in labels, "two entries are called " + label
            assert "\n" not in text, label
            labels.add(label)
            lines.append("%s = %s" % (label, shown(text)))
    with open(PLAIN, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print("wrote", os.path.relpath(PLAIN, ROOT), "with", len(labels), "entries")


def straight(text: str) -> str:
    """Without curled quotes: an editor may curl them by itself."""
    return text.translate({0x201C: '"', 0x201D: '"', 0x2018: "'", 0x2019: "'"})


def changes(path: str) -> None:
    now = {label: (shown(text), where) for _, rows in plain_rows() for label, text, where in rows}
    seen = set()
    with open(path, encoding="utf-8-sig") as f:
        for n, line in enumerate(f.read().split("\n"), 1):
            m = re.match(r"\s*([a-z]+\.[\w.]+) =\s?(.*?)\s*$", line)
            if m and m.group(1) in now:
                label, text = m.groups()
                seen.add(label)
                if straight(text) != straight(now[label][0]):
                    print("%s  (%s)\n  - %s\n  + %s" % (label, now[label][1], now[label][0], text))
            elif m or line.lstrip().startswith("NEW:"):
                print("line %d: %s" % (n, line.strip()))
    for label in now:
        if label not in seen:
            print("%s  (%s) is missing\n  - %s" % (label, now[label][1], now[label][0]))


def main() -> None:
    if len(sys.argv) == 3 and sys.argv[1] == "--changes":
        changes(sys.argv[2])
        return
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
    write_plain()


if __name__ == "__main__":
    main()
