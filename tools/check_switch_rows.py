#!/usr/bin/env python3
"""Fails when a switch can add or remove rows above itself.

A switch shows or hides rows only below itself, so flipping it never moves
the page (docs/DESIGN_GUIDE.md, "Switches add rows below themselves"; John,
2026-12-05: Shared Device added Switch Profile and Read as Guest above the
switch and the whole Settings page jumped).

For every `Toggle` in App/Sources and App/Sources-iOS this finds the value
it binds (`isOn: $draft.syncProgress`, `get: { model.sharedDevice }`), and
every Bool property that wraps that value (`var showsProfiles: Bool {
sharedDevice }`, followed through any number of wrappers, in any file).
A condition earlier in the same file and the same view (an `if`, a `guard`
or a `? :` that reads the value or a wrapper) is above the switch on the
screen in nearly every view, so it fails.

File order isn't always screen order. When the condition is really below
the switch, or never on the same screen (another platform), end its line
with `// rows-above-ok: <reason>`. `SettingsSwitchStabilityUITests` checks
the screens themselves.

Run: python3 tools/check_switch_rows.py   (CI runs it on every PR)
"""
import pathlib
import re
import sys

APP = pathlib.Path(__file__).resolve().parent.parent / "App"
ROOTS = [APP / "Sources", APP / "Sources-iOS"]
OK = "rows-above-ok:"

TOGGLE = re.compile(r"\bToggle\s*\(")
# isOn: $model.foo.bar  /  isOn: $bar  /  get: { model.bar }  /  get: { !model.bar }
BINDING = re.compile(r"isOn:\s*\$([A-Za-z_][\w.]*)|get:\s*\{\s*!?\s*([A-Za-z_][\w.]*)")
BOOL_VAR = re.compile(r"\bvar\s+([A-Za-z_]\w*)\s*:\s*Bool\s*\{(.*)$")
VIEW = re.compile(r"^\s*(?:private\s+|fileprivate\s+)?struct\s+\w+\s*:\s*[^{]*\bView\b")


def strip_comment(line: str) -> str:
    """Drops a trailing // comment that isn't inside a string literal."""
    in_string = False
    i = 0
    while i < len(line):
        c = line[i]
        if c == "\\" and in_string:
            i += 2
            continue
        if c == '"':
            in_string = not in_string
        elif not in_string and line.startswith("//", i):
            return line[:i]
        i += 1
    return line


def strip_strings(code: str) -> str:
    return re.sub(r'"(?:\\.|[^"\\])*"', '""', code)


files = {p: p.read_text(encoding="utf-8").splitlines() for root in ROOTS for p in sorted(root.rglob("*.swift"))}

# Bool computed properties and the names their bodies read.
bodies: dict[str, set[str]] = {}
for lines in files.values():
    for i, line in enumerate(lines):
        m = BOOL_VAR.search(strip_comment(line))
        if not m:
            continue
        name, rest = m.group(1), m.group(2)
        body = [rest]
        depth = rest.count("{") - rest.count("}") + 1
        j = i + 1
        while depth > 0 and j < len(lines) and j < i + 40:
            code = strip_comment(lines[j])
            body.append(code)
            depth += code.count("{") - code.count("}")
            j += 1
        words = set(re.findall(r"[A-Za-z_]\w*", strip_strings(" ".join(body))))
        bodies.setdefault(name, set()).update(words)


def wrappers(key: str) -> set[str]:
    """The key and every Bool property that reads it, directly or not."""
    found = {key}
    changed = True
    while changed:
        changed = False
        for name, words in bodies.items():
            if name not in found and words & found:
                found.add(name)
                changed = True
    return found


def is_condition(code: str) -> bool:
    return bool(re.search(r"^\s*(?:\}\s*else\s+)?(?:if|guard)\b", code)) or " ? " in code


errors = []
for path, lines in files.items():
    view_start = 0
    for n, line in enumerate(lines):
        code = strip_comment(line)
        if VIEW.search(code):
            view_start = n
        if not TOGGLE.search(code):
            continue
        # The binding may sit on the next line or two.
        window = " ".join(strip_comment(l) for l in lines[n:n + 3])
        m = BINDING.search(window)
        if not m:
            continue
        key = (m.group(1) or m.group(2)).split(".")[-1]
        names = wrappers(key)
        pattern = re.compile(r"\b(?:" + "|".join(sorted(map(re.escape, names))) + r")\b")
        for k in range(view_start, n):
            if OK in lines[k]:
                continue
            cond = strip_strings(strip_comment(lines[k]))
            if is_condition(cond) and pattern.search(cond):
                rel = path.relative_to(APP.parent).as_posix()
                errors.append(f"{rel}:{k + 1}: reads `{key}` above its switch (line {n + 1}): rows it shows or hides "
                              "would move the switch. Put them under the switch, or keep them and dim them "
                              "(docs/DESIGN_GUIDE.md, \"Switches add rows below themselves\"); if this is really "
                              f"below the switch on screen, end the line with `// {OK} <reason>`")

if errors:
    print("\n".join(errors))
    sys.exit(1)
print("No switch shows or hides rows above itself.")
