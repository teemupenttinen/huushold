"""Splits a merge conflict into the parts that can be picked on their own (Tools/canvas_merge.py).

All parts from one side always give that side's text back exactly, and any mix keeps the brackets in pairs.
"""

import re
from difflib import SequenceMatcher

CODE = (".swift", ".js", ".mjs", ".css", ".html", ".py", ".json", ".xcstrings")
TOKEN = re.compile(r'"[^"\n]*"|\'[^\'\n]*\'|#[0-9A-Fa-f]{6}\b|0x[0-9A-Fa-f]{6}\b|\d+(?:\.\d+)?|\.\d+|[^\W\d]+|\s+|.', re.S)
OPEN, CLOSE = "([{", ")]}"
# What may be written in place of both versions. A text can't end the string it's in or start code there.
VALUES = {"number": r"\d{1,5}(\.\d{1,3})?", "colour": r"[0-9A-F]{6}", "text": r"[^\"'\\`<>{}$\x00-\x1f]{1,200}"}


def string_end(text, i):
    """Where the string that starts at i ends, with any code inside it. The next character when it isn't a whole string."""
    quote, at = text[i], i + 1
    while at < len(text):
        if text.startswith("\\(", at) and quote == '"' or text.startswith("${", at) and quote == "`":
            at = code_end(text, at + 2)
        elif text[at] == "\\":
            at += 2
        elif text[at] == quote:
            return at + 1
        elif text[at] == "\n" and quote != "`":
            break
        else:
            at += 1
    return i + 1


def code_end(text, i):
    """Just after the bracket that closes the code starting at i."""
    depth = 1
    while i < len(text) and depth:
        if text[i] in "\"'`":
            i = string_end(text, i)
            continue
        depth += (text[i] in OPEN) - (text[i] in CLOSE)
        i += 1
    return i


def code(text):
    """(place, character) for everything outside strings and comments."""
    i = 0
    while i < len(text):
        if text[i] in "\"'`":
            i = string_end(text, i)
        elif text.startswith("//", i) and text[i - 1:i] != ":":
            i = text.find("\n", i) if "\n" in text[i:] else len(text)
        else:
            yield i, text[i]
            i += 1


def balance(text):
    """How many of each bracket are left open."""
    found = dict.fromkeys(OPEN, 0)
    for _, c in code(text):
        if c in OPEN:
            found[c] += 1
        elif c in CLOSE:
            found[OPEN[CLOSE.index(c)]] -= 1
    return tuple(found.values())


def units(text):
    """One line cut before each .modifier( and after each comma and semicolon, outside brackets."""
    cuts, depth = [0], 0
    for i, c in code(text):
        if depth == 0 and c == "." and i and re.match(r"\.\w+\(", text[i:]):
            cuts.append(i)
        depth += (c in OPEN) - (c in CLOSE)
        if depth == 0 and c in ",;":
            cuts.append(i + 1)
    cuts = sorted({*cuts, len(text)})
    return [text[a:b] for a, b in zip(cuts, cuts[1:])]


def tags(text):
    """HTML cut into tags and what is between them, leaving ${…} whole."""
    cuts, i = [0], 0
    while i < len(text):
        if text.startswith("${", i):
            i = code_end(text, i + 2)
            continue
        if text[i] == "<":
            cuts.append(i)
        elif text[i] == ">":
            cuts.append(i + 1)
        i += 1
    cuts = sorted({*cuts, len(text)})
    return [text[a:b] for a, b in zip(cuts, cuts[1:])]


def part(ours, theirs):
    return ours if ours == theirs else {"ours": ours, "theirs": theirs}


def inside(text):
    """(before, inside, after) of the first brackets, when nothing but space and punctuation comes after them."""
    first = next((i for i, c in code(text) if c in OPEN), None)
    if first is None:
        return None
    depth = 0
    for i, c in code(text):
        depth += (c in OPEN) - (c in CLOSE)
        if i > first and depth == 0:
            return text[:first + 1], text[first + 1:i], text[i:]
    return None


def deeper(ours, theirs):
    """Two versions of one unit, as small as they can be told apart."""
    if ours == theirs:
        return [ours]
    a, b = ours.strip(), theirs.strip()
    if a[:1] == b[:1] == "`" and string_end(a, 0) == len(a) and string_end(b, 0) == len(b) or a[:1] == b[:1] == "<":
        one, two = tags(ours), tags(theirs)
        kind = lambda cut: re.match(r"</?[\w-]*|", cut)[0]
        if len(one) == len(two) > 1 and [kind(c) for c in one] == [kind(c) for c in two]:
            return [part(x, y) for x, y in zip(one, two)]
    one, two = inside(ours), inside(theirs)
    if one and two and one[0] == two[0] and one[2] == two[2] and one[1].strip() and two[1].strip() and len(units(one[1])) == len(units(two[1])):
        return [one[0], *line(one[1], two[1]), one[2]]
    one, two = strings(ours), strings(theirs)
    if len(one) == len(two) > 1 and one[::2] == two[::2] and "".join(one[::2]):
        return [piece for x, y in zip(one, two) for piece in deeper(x, y)]
    return [part(ours, theirs)]


def strings(text):
    """What is around the strings and the strings themselves, by turns."""
    found, i, start = [], 0, 0
    while i < len(text):
        end = string_end(text, i) if text[i] in "\"'`" else i + 1
        if end > i + 1:
            found += [text[start:i], text[i:end]]
            start = end
        i = end
    return [*found, text[start:]]


def line(ours, theirs):
    a, b, found = units(ours), units(theirs), []
    for kind, i, j, k, m in SequenceMatcher(None, a, b, False).get_opcodes():
        if kind == "replace" and j - i == m - k:
            for x, y in zip(a[i:j], b[k:m]):
                found += deeper(x, y)
        else:
            found.append(part("".join(a[i:j]), "".join(b[k:m])))
    return found


def blocks(text):
    """Added lines as whole statements: a block with its end, a comment with what it's about, a view with its modifiers."""
    found, now = [], ""
    lines = text.splitlines(keepends=True)
    for n, row in enumerate(lines):
        now += row
        after = lines[n + 1].strip() if n + 1 < len(lines) else ""
        if not any(balance(now)) and row.strip() and not row.strip().startswith(("//", "@", "/*", "*")) and not after.startswith((".", "else", "}")) and after:
            found.append(now)
            now = ""
    return [*found, now] if now else found


def split(name, ours, theirs, base):
    """The conflict as a list of text both versions have, and parts {ours, theirs, link}. Parts with the same link go together."""
    a, b = ours.splitlines(keepends=True), theirs.splitlines(keepends=True)
    if not name.endswith(CODE):
        balanced = lambda *_: True
    else:
        balanced = lambda x, y: balance(x) == balance(y)
    whole = all(not text or text.endswith("\n") for text in (ours, theirs))
    same = SequenceMatcher(None, a, b, False)
    if base is not None and not base.strip() and whole and ours and theirs and same.ratio() < 0.5:
        # Both added something of their own, so each piece is kept or left out.
        found = [{"ours": text, "theirs": ""} for text in blocks(ours)] + [{"ours": "", "theirs": text} for text in blocks(theirs)]
    else:
        found = []
        for kind, i, j, k, m in same.get_opcodes():
            x, y = "".join(a[i:j]), "".join(b[k:m])
            if kind == "replace" and j - i == m - k and all(balanced(*pair) for pair in zip(a[i:j], b[k:m])):
                for one, two in zip(a[i:j], b[k:m]):
                    alike = SequenceMatcher(None, TOKEN.findall(one.strip()), TOKEN.findall(two.strip()), False).ratio() >= 0.4
                    found += line(one, two) if alike and name.endswith(CODE) else [part(one, two)]
            else:
                found.append(part(x, y))
    pieces = []
    for piece in found:
        if isinstance(piece, str) and pieces and isinstance(pieces[-1], str):
            pieces[-1] += piece
        elif piece:
            pieces.append(piece)
    for n, piece in enumerate(p for p in pieces if isinstance(p, dict)):
        # An opening bracket and its end are one part, even with shared lines between them.
        piece["link"] = n if balanced(piece["ours"], piece["theirs"]) else -1
    changed_by(pieces, ours, theirs, base)
    return pieces


def changed_by(pieces, ours, theirs, base):
    """Marks each part with who changed it, o or t, or None when both did or it isn't known."""
    kept = {side: unchanged(pieces, side, text, base) for side, text in (("ours", ours), ("theirs", theirs))}
    for n, piece in enumerate(pieces):
        if isinstance(piece, dict):
            mine, other = n in kept["ours"], n in kept["theirs"]
            if base is not None and not base.strip() and not (piece["ours"] and piece["theirs"]):
                mine, other = not piece["ours"], not piece["theirs"]
            piece["by"] = None if mine == other else "t" if mine else "o"


def unchanged(pieces, side, text, base):
    """The parts that are the same on this side as before both changes."""
    if base is None:
        return set()
    now, before = TOKEN.findall(text), TOKEN.findall(base)
    place = {}
    for i, j, size in SequenceMatcher(None, now, before, False).get_matching_blocks():
        place.update((i + n, j + n) for n in range(size))
    starts, at = {}, 0
    for n, token in enumerate(now):
        starts[at] = n
        at += len(token)
    starts[at] = len(now)
    place[-1], place[len(now)] = -1, len(before)
    found, at = set(), 0
    for n, piece in enumerate(pieces):
        size = len(piece if isinstance(piece, str) else piece[side])
        i, j = starts.get(at), starts.get(at + size)
        at += size
        if isinstance(piece, dict) and i is not None and j is not None and i - 1 in place and j in place:
            if "".join(before[place[i - 1] + 1:place[j]]) == piece[side]:
                found.add(n)
    return found


def value(ours, theirs):
    """When two versions differ by one number, colour or text: {kind, ours, theirs, before, after}."""
    a, b = TOKEN.findall(ours), TOKEN.findall(theirs)
    differ = [n for n, (x, y) in enumerate(zip(a, b)) if x != y]
    if len(a) != len(b) or len(differ) != 1:
        return None
    n = differ[0]
    x, y = a[n], b[n]
    head, tail = "".join(a[:n]), "".join(a[n + 1:])
    if all(re.fullmatch(r"\d*\.?\d+", v) for v in (x, y)):
        return {"kind": "number", "ours": x, "theirs": y, "before": head, "after": tail}
    for mark in ("#", "0x"):
        if x.startswith(mark) and y.startswith(mark) and len(x) == len(y) == len(mark) + 6:
            return {"kind": "colour", "ours": x[len(mark):].upper(), "theirs": y[len(mark):].upper(), "before": head + mark, "after": tail}
    if x[0] == y[0] and x[0] in "\"'" and len(x) > 1 < len(y):
        return {"kind": "text", "ours": x[1:-1], "theirs": y[1:-1], "before": head + x[0], "after": x[0] + tail}
    return None


def same_value(a, b):
    """Whether two files differ by the same value: 0.8 in Swift is .8 in CSS."""
    plain = lambda v: float(v) if a["kind"] == "number" else v
    return a["kind"] == b["kind"] and plain(a["ours"]) == plain(b["ours"]) and plain(a["theirs"]) == plain(b["theirs"])
