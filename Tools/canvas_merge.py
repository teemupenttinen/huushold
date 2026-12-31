"""Merge conflicts on the design canvas (html/merge.js): shows both versions of a view and writes the one that's picked.

Two ways in: a branch that isn't merged yet, which is only looked at until "Merge" is pressed, and a merge, rebase or
stash that git has already stopped in the middle of. Conflicts in html/ and in the Swift code about the same change are
picked together. A conflict is picked whole or part by part (Tools/canvas_parts.py). What was picked is written in
canvas-notes/merges/, for the same commit. Nothing is ever committed here.
"""

import hashlib
import json
import re
import subprocess
import tempfile
import time
from pathlib import Path

from canvas_parts import VALUES, same_value, split, value

SYNCED = "Tools/html-synced.json"
RECORDS = "canvas-notes/merges"
# Written by scripts from other files, so nobody has to pick between versions of these.
GENERATED = {"html/strings.js", "html/prompts.js", SYNCED}
START, BASE, MIDDLE, END = (re.compile(mark + r"( .*)?\r?\n?") for mark in (r"<{7}", r"\|{7}", r"={7}", r">{7}"))
# One pick for each part, with "-" between: ours, theirs, both, or a value of one's own as UTF-8 in hex.
PICK = r"[otb]|v(?:[0-9a-f]{2}){1,800}"
PICKED = re.compile(rf"(?:(?:{PICK})(?:-(?:{PICK}))*)?")


def parse(text):
    """The file as a list of plain text and conflicts {ours, theirs, base}. Only text when a mark is missing."""
    parts, plain, now, side = [], [], None, None
    for line in text.splitlines(keepends=True):
        if now is None:
            if START.fullmatch(line):
                now, side = {"ours": "", "theirs": "", "base": None}, "ours"
            else:
                plain.append(line)
        elif side == "ours" and BASE.fullmatch(line):
            now["base"], side = "", "base"
        elif side in ("ours", "base") and MIDDLE.fullmatch(line):
            side = "theirs"
        elif side == "theirs" and END.fullmatch(line):
            parts += ["".join(plain), now]
            plain, now = [], None
        else:
            now[side] += line
    return [text] if now else [*parts, "".join(plain)]


def finer(hunk):
    """Splits a conflict in CSS by declaration: a line there holds many values, and often only one was changed by both."""
    if hunk["base"] is None:
        return [hunk]
    ours, theirs, base = (re.split(r"(;)", hunk[side]) for side in ("ours", "theirs", "base"))
    if not len(ours) == len(theirs) == len(base):
        return [hunk]
    parts = []
    for o, t, b in zip(ours, theirs, base):
        parts.append(o if o == t or t == b else t if o == b else {"ours": o, "theirs": t, "base": b})
    return parts


def words(text):
    """Numbers, colours and words, the same way for Swift and CSS: sectionGap and --section-gap are section and gap."""
    text = re.sub(r"([a-z])([A-Z])", r"\1 \2", re.sub(r"#|0x", " ", text))
    found = re.findall(r"\b[0-9A-Fa-f]{6}\b|\d+(?:\.\d+)?|\.\d+|[^\W\d_]{2,}", text)
    return {f"{float(w):g}" if re.fullmatch(r"\d{0,5}\.?\d{1,5}", w) else w.upper() for w in found}


class Merge:
    def __init__(self, project, node):
        self.project, self.node = project, node
        self.blobs, self.plans = {}, {}
        self.done = None  # What the last merge from here wrote, for undoing it

    # MARK: Git

    def git(self, *command, ok=(0,)):
        done = subprocess.run(["git", "-c", "core.quotepath=off", *command], cwd=self.project, capture_output=True, timeout=60)
        if ok and done.returncode not in ok:
            raise ValueError((done.stderr or done.stdout).decode("utf-8", "replace").strip()[-600:] or "Git couldn’t do that.")
        return done

    def out(self, *command, ok=(0,)):
        return self.git(*command, ok=ok).stdout.decode("utf-8", "surrogateescape")

    def blob(self, where, name):
        """A file in a commit or tree, or None."""
        key = (where, name)
        if key not in self.blobs:
            done = self.git("cat-file", "blob", f"{where}:{name}", ok=None)
            self.blobs[key] = done.stdout if done.returncode == 0 else None
        return self.blobs[key]

    def unmerged(self):
        """The files git has stopped on, as {name: {stage: blob}}."""
        found = {}
        done = self.git("ls-files", "-u", "-z", ok=None)
        for line in done.stdout.decode("utf-8", "surrogateescape").split("\0") if done.returncode == 0 else []:
            if line:
                about, name = line.split("\t", 1)
                _, blob, stage = about.split()
                found.setdefault(name, {})[stage] = blob
        return found

    def stopped(self):
        """What git is in the middle of, or None."""
        folder = self.project / self.out("rev-parse", "--git-dir").strip()
        for name, kind in (("rebase-merge", "rebase"), ("rebase-apply", "rebase"), ("MERGE_HEAD", "merge"), ("CHERRY_PICK_HEAD", "cherry-pick"), ("REVERT_HEAD", "revert")):
            if (folder / name).exists():
                return kind
        return None

    def branches(self):
        """Branches with something that isn't here yet, newest first."""
        found = self.out("for-each-ref", "--no-merged", "HEAD", "--sort=-committerdate", "--count=30", "--format=%(refname:short)%09%(symref)", "refs/heads", "refs/remotes")
        return [name for name, symref in (line.split("\t") for line in found.splitlines()) if not symref]

    # MARK: Finding the conflicts

    def state(self):
        """For the page, often, so it's quick."""
        try:
            files = self.unmerged()
            return {"stopped": sorted(name for name in files if name not in GENERATED), "undo": bool(self.done)}
        except (ValueError, OSError, subprocess.SubprocessError):
            return None

    def plan(self, branch=None):
        """Every conflict, for a branch or for what git has stopped on."""
        if branch is None:
            files, tree, names = self.from_files()
        else:
            files, tree, names = self.from_branch(branch)
        hunks = []
        for name, file in sorted(files.items()):
            for part in file["parts"]:
                if isinstance(part, dict):
                    part["file"], part["n"] = name, len(hunks)
                    hunks.append(part)
        groups = [group for group in self.grouped(hunks) if any(h["file"] not in GENERATED for h in group)]
        parts = [found for group in groups for found in self.parts(group)]
        for n, found in enumerate(parts):
            for piece in found["pieces"]:
                piece["part"] = n
        key = hashlib.sha256(repr((branch, tree, [(h["file"], h["ours"], h["theirs"]) for h in hunks])).encode("utf-8", "surrogateescape")).hexdigest()[:16]
        plan = {"key": key, "branch": branch, "tree": tree, "files": files, "names": names, "groups": groups, "parts": parts}
        self.plans[key] = plan
        while len(self.plans) > 4:
            self.plans.pop(next(iter(self.plans)))
        return plan

    def from_branch(self, branch):
        if branch not in self.branches():
            raise ValueError("That branch is no longer there, or everything in it is already here.")
        if self.stopped() or self.unmerged():
            raise ValueError("Git is in the middle of another merge. Finish that first.")
        ours, theirs = self.out("rev-parse", "HEAD").strip(), self.out("rev-parse", branch + "^{commit}").strip()
        done = self.git("-c", "merge.conflictStyle=diff3", "merge-tree", "--write-tree", "--name-only", "--no-messages", "-z", ours, theirs, ok=(0, 1))
        tree, *conflicted = [part for part in done.stdout.decode("utf-8", "surrogateescape").split("\0") if part]
        files = {name: self.file(name, self.blob(tree, name), self.blob(ours, name), self.blob(theirs, name)) for name in conflicted}
        return files, tree, {"ours": "Yours", "theirs": branch}

    def from_files(self):
        files = {}
        for name, stages in self.unmerged().items():
            path = self.project / name
            base, ours, theirs = (self.git("cat-file", "blob", stages[s]).stdout if s in stages else None for s in "123")
            files[name] = self.file(name, path.read_bytes() if path.is_file() else None, ours, theirs, base)
        # In a rebase git calls the branch underneath "ours" and the person's own commit "theirs".
        own = self.stopped() == "rebase"
        return files, None, {"ours": "The other branch" if own else "Yours", "theirs": "Yours" if own else "The other branch"}

    def file(self, name, merged, ours, theirs, base=None):
        """A conflicted file: its text with conflicts in it, or the whole file as one when git left no marks."""
        try:
            parts = parse(merged.decode()) if merged is not None else [""]
        except UnicodeDecodeError:
            parts = [""]
        if len(parts) == 1:
            if ours is None and theirs is None:
                raise ValueError(f"{name} was moved or deleted in both versions. Solve that one in Git first.")
            return {"parts": [{"ours": "", "theirs": "", "base": None, "whole": {"ours": ours, "theirs": theirs}}]}
        if ours and theirs and base is not None and any(isinstance(p, dict) and p["base"] is None for p in parts):
            # What it was before both changes, as long as the marks are still the ones git wrote.
            again = parse(self.with_base(ours, base, theirs))
            mine, git = ([p for p in found if isinstance(p, dict)] for found in (parts, again))
            if [(h["ours"], h["theirs"]) for h in mine] == [(h["ours"], h["theirs"]) for h in git]:
                parts = again if all(a == b for a, b in zip(parts, again) if isinstance(a, str)) else parts
        if name.endswith(".css"):
            parts = [piece for part in parts for piece in (finer(part) if isinstance(part, dict) else [part])]
        return {"parts": parts}

    def with_base(self, *versions):
        with tempfile.TemporaryDirectory(prefix="huushold-merge-") as folder:
            paths = [Path(folder) / name for name in ("ours", "base", "theirs")]
            for path, data in zip(paths, versions):
                path.write_bytes(data)
            return self.git("merge-file", "-p", "--diff3", *map(str, paths), ok=None).stdout.decode("utf-8", "replace")

    @staticmethod
    def grouped(hunks):
        """Conflicts in html/ together with the one in the app about the same change: the same new values on both sides."""
        only = [(words(h["ours"]) - words(h["theirs"]), words(h["theirs"]) - words(h["ours"]), words(h["ours"]) | words(h["theirs"])) for h in hunks]
        groups = [[h] for h in hunks if not h["file"].startswith("html/")]
        home = {id(g[0]): g for g in groups}
        alone = []
        for h, (o, t, both) in zip(hunks, only):
            if not h["file"].startswith("html/"):
                continue
            best, score = None, 0
            for other, (o2, t2, both2) in zip(hunks, only):
                if not other["file"].startswith("html/") and (o & o2 and (t & t2 or not t | t2) or t & t2 and not o | o2) and len(both & both2) > score:
                    best, score = other, len(both & both2)
            if best:
                home[id(best)].append(h)
            else:
                alone.append([h])
        return sorted(groups + alone, key=lambda g: min(h["n"] for h in g))

    def parts(self, group):
        """What can be picked on its own in a conflict, with the same change in html/ and in the app as one."""
        units = []
        for hunk in (h for h in group if h["file"] not in GENERATED):
            whole = hunk.get("whole")
            hunk["pieces"] = [{"ours": "", "theirs": "", "whole": whole, "link": 0, "by": None}] if whole else split(hunk["file"], hunk["ours"], hunk["theirs"], hunk["base"])
            links = {}
            for piece in hunk["pieces"]:
                if isinstance(piece, dict):
                    links.setdefault(piece["link"], []).append(piece)
            for pieces in links.values():
                units.append({"file": hunk["file"], "n": len(units), "pieces": pieces, **{side: " ".join(p[side] for p in pieces) for side in ("ours", "theirs")}})
        found = []
        for same in self.grouped(units):
            pieces = [piece for unit in same for piece in unit["pieces"]]
            by = {piece["by"] for piece in pieces}
            values = [None if piece.get("whole") else value(piece["ours"], piece["theirs"]) for piece in pieces]
            own = values[0] if all(values) and all(same_value(v, values[0]) for v in values) else None
            for piece, v in zip(pieces, values):
                piece["own"] = (v["before"], v["after"]) if own else None
            lines = all(p["ours"].endswith("\n") and p["theirs"].endswith("\n") and p["link"] >= 0 for p in pieces)
            found.append({"pieces": pieces, "files": {unit["file"] for unit in same}, "by": by.pop() if len(by) == 1 else None,
                          "own": own and {side: own[side] for side in ("kind", "ours", "theirs")}, "both": lines and not own})
        return found

    def described(self, plan):
        """The plan as the page needs it."""
        shown, web = [], lambda names: any(n.startswith("html/") for n in names)
        app = lambda names: any(n.endswith((".swift", ".xcstrings")) for n in names)
        cut = lambda text: text if len(text) <= 4000 else text[:2000] + "\n…\n" + text[-2000:]
        for group in plan["groups"]:
            hunks, numbers = [], set()
            for h in group:
                if h["file"] in GENERATED:
                    continue
                pieces = []
                for piece in h["pieces"]:
                    if isinstance(piece, str):
                        pieces.append(cut(piece))
                        continue
                    numbers.add(piece["part"])
                    text = {side: ("Deleted" if piece["whole"][side] is None else "The whole file") if piece.get("whole") else cut(piece[side]) for side in ("ours", "theirs")}
                    pieces.append({"part": piece["part"], **text})
                hunks.append({"file": h["file"], "pieces": pieces})
            names = {h["file"] for h in hunks}
            parts = [{"n": n, "canvas": web(p["files"]), "app": app(p["files"]), **{k: p[k] for k in ("by", "own", "both")}} for n in sorted(numbers) for p in [plan["parts"][n]]]
            shown.append({"canvas": web(names), "app": app(names), "hunks": hunks, "parts": parts})
        files = len(self.out("diff", "--name-only", "HEAD", plan["tree"]).splitlines()) if plan["tree"] else None
        return {"key": plan["key"], "branch": plan["branch"], "names": plan["names"], "conflicts": shown, "files": files}

    # MARK: With the picks in

    @staticmethod
    def picked(plan, picks):
        """The picks as a list, one for each part."""
        if not isinstance(picks, str) or not PICKED.fullmatch(picks):
            raise ValueError("Those picks can’t be read.")
        found = []
        for pick, part in zip(picks.split("-") if picks else [], plan["parts"]):
            if pick == "b" and not part["both"]:
                raise ValueError("Both can’t be kept there.")
            if pick[0] == "v":
                try:
                    pick = "v" + bytes.fromhex(pick[1:]).decode()
                except UnicodeDecodeError:
                    pick = "v"
                if not part["own"] or not re.fullmatch(VALUES[part["own"]["kind"]], pick[1:]):
                    raise ValueError("That value can’t be written there.")
            found.append(pick)
        return found

    @staticmethod
    def solved(file, picks):
        """The bytes of a file with every part picked, or None when the pick is that it's deleted. Yours where nothing is picked."""
        text = ""
        for hunk in file["parts"]:
            if isinstance(hunk, str):
                text += hunk
                continue
            if hunk.get("whole"):
                piece = next(iter(hunk.get("pieces", [])), {})
                return hunk["whole"]["theirs" if piece and picks[piece["part"]:][:1] == ["t"] else "ours"]
            for piece in hunk.get("pieces", [hunk["ours"]]):
                if isinstance(piece, str):
                    text += piece
                    continue
                pick = picks[piece["part"]] if piece["part"] < len(picks) else "o"
                if pick[0] == "v":
                    text += piece["own"][0] + pick[1:] + piece["own"][1]
                else:
                    text += {"o": piece["ours"], "t": piece["theirs"], "b": piece["ours"] + piece["theirs"]}[pick]
        return text.encode()

    def page(self, key, picks, name):
        """A file of html/ as it would be with these picks. None when it's the one in the folder."""
        plan = self.plans.get(key)
        if not plan or ".." in name.split("/") or not name.startswith("html/"):
            raise ValueError
        picks = self.picked(plan, picks)
        if name in plan["files"]:
            return self.solved(plan["files"][name], picks) or b""
        return self.blob(plan["tree"], name) if plan["tree"] else None

    @staticmethod
    def readable(data):
        """A page file git has written conflicts in, with the first version of each, so the canvas still opens."""
        if b"<<<<<<< " not in data:
            return data
        return "".join(p if isinstance(p, str) else p["ours"] for p in parse(data.decode("utf-8", "replace"))).encode()

    # MARK: Doing it

    def apply(self, key, picks):
        """Writes the picks. Returns what the check says about the result, or None."""
        plan = self.plans.get(key)
        if not plan or self.plan(plan["branch"])["key"] != key:
            raise ValueError("The files or the branch have changed since. Open the conflicts again.")
        plan, began = self.plans[key], False
        if not isinstance(picks, str) or len(picks.split("-") if picks else []) != len(plan["parts"]):
            raise ValueError("Pick every conflict first.")
        picks = self.picked(plan, picks)
        head = self.out("rev-parse", "HEAD").strip()
        if plan["branch"]:
            if self.out("status", "--porcelain", "--untracked-files=no").strip():
                raise ValueError("Some files have changes that aren’t committed. Commit them first, so the merge can be undone safely.")
            done = self.git("merge", "--no-ff", "--no-commit", plan["branch"], ok=None)
            began = self.stopped() == "merge"
            if not began:
                raise ValueError((done.stderr or done.stdout).decode("utf-8", "replace").strip()[-600:] or "Git couldn’t merge.")
        record = self.record_name(plan) if plan["parts"] else None
        told = record and self.record(plan, picks)
        # Git's own versions of the files, to put back with Undo when the merge was there before.
        was = {name: self.read(name) for name in {*plan["files"], *GENERATED, *([record] if record else [])}}
        try:
            for name, file in plan["files"].items():
                self.write(name, self.solved(file, picks))
            self.synced(head, plan, self.alone(plan, picks))
            if record:
                self.write(record, told.encode("utf-8", "surrogateescape"))
            strings = self.node("html-strings.mjs")
            self.git("add", "-A", "--", *sorted({*plan["files"], *([record] if record else []), *(name for name in GENERATED if self.read(name) is not None)}))
            check = self.node("check-html.mjs", "--ignore-synced")
        except BaseException:
            if began:
                self.git("merge", "--abort", ok=None)
            else:
                self.back(was, plan, record)
            raise
        self.done = {"began": began, "head": head, "was": was, "plan": plan, "record": record, "after": self.now()}
        self.plans.clear()
        failed = strings if strings.returncode else check if check.returncode else None
        return (failed.stderr or failed.stdout).strip()[-1500:] if failed else None

    @staticmethod
    def alone(plan, picks):
        """Files whose pick html/ may not have: conflicts only in the app, and mixes with a part that isn't in both."""
        found = set()
        for group in plan["groups"]:
            names = {h["file"] for h in group if h["file"] not in GENERATED}
            web = {name for name in names if name.startswith("html/")}
            parts = {p["part"] for h in group for p in h.get("pieces", []) if isinstance(p, dict)}
            mixed = {picks[n] for n in parts} not in ({"o"}, {"t"})
            if not web or mixed and any(not files & web or not files - web for files in (plan["parts"][n]["files"] for n in parts)):
                found |= names - web
        return found

    # MARK: What was decided

    def other(self, plan):
        """The branch that comes in, as far as git knows its name."""
        if plan["branch"]:
            return plan["branch"]
        said = self.project / self.out("rev-parse", "--git-path", "MERGE_MSG").strip()
        found = re.match(r"Merge (?:remote-tracking )?branch '([^']+)'", said.read_text("utf-8", "replace")) if self.stopped() == "merge" and said.is_file() else None
        return found[1] if found else None

    def record_name(self, plan):
        """A new file for the picks, named by the day and the branch."""
        folder = self.project / RECORDS
        if folder.is_symlink() or folder.parent.is_symlink():
            raise ValueError("canvas-notes/ has a link in it, so the picks can’t be saved.")
        about = re.sub(r"[^a-z0-9]+", "-", (self.other(plan) or self.stopped() or "merge").lower()).strip("-")[:50] or "merge"
        name, n = f"{time.strftime('%Y-%m-%d')}-{about}", 1
        while (folder / f"{name}{f'-{n}' if n > 1 else ''}.md").exists():
            n += 1
        return f"{RECORDS}/{name}{f'-{n}' if n > 1 else ''}.md"

    def record(self, plan, picks):
        """The picks to read later: for each part both versions, and which was kept."""
        def shown(file, code):
            code = code.strip("\n")
            fence = "`" * max(3, 1 + max(map(len, re.findall("`+", code)), default=0))
            kind = {".swift": "swift", ".css": "css", ".js": "js", ".md": "markdown"}.get(Path(file).suffix, "")
            return f"{fence}{kind}\n{code}\n{fence}"

        def line(pieces, i, side):
            """The part with the rest of its line, or nothing when it isn't in this version."""
            text = [p if isinstance(p, str) else p[side] for p in pieces]
            whole = any(pieces[i][s].endswith("\n") for s in ("ours", "theirs"))
            if whole:
                return text[i]
            return ("".join(text[:i]).rpartition("\n")[2] + text[i] + "".join(text[i + 1:]).partition("\n")[0]).strip()

        names, other, kind = plan["names"], self.other(plan), self.stopped() or "merge"
        here = self.out("rev-parse", "--abbrev-ref", "HEAD").strip()
        moved = self.project / self.out("rev-parse", "--git-path", "rebase-merge/head-name").strip()
        if kind == "rebase" and moved.is_file():
            here = moved.read_text("utf-8", "replace").strip().removeprefix("refs/heads/")
        # "Yours" says nothing to the next reader.
        better = {"Yours": here if here != "HEAD" else "Yours", "The other branch": other or "The other version"}
        names = {side: better.get(name, name) for side, name in names.items()}
        title = f"Merge {other} into {here}" if other and here != "HEAD" else f"Conflicts in a {kind}" + (f" of {here}" if here != "HEAD" else "")
        said = [f"# {title}", f"{time.strftime('%Y-%m-%d %H:%M')}. Picked on the canvas."]
        for n, group in enumerate(plan["groups"], 1):
            hunks = [h for h in group if h["file"] not in GENERATED]
            files = dict.fromkeys(h["file"] for h in hunks)
            said.append(f"## {n}. " + ", ".join(f"`{name}`" for name in files))
            for part in sorted({p["part"] for h in hunks for p in h["pieces"] if isinstance(p, dict)}):
                pick = picks[part]
                said.append("**Kept " + {"o": names["ours"], "t": names["theirs"], "b": "both, one after the other"}.get(pick, f"a new value: {'#' if plan['parts'][part]['own'] and plan['parts'][part]['own']['kind'] == 'colour' else ''}{pick[1:]}") + "**")
                for h in hunks:
                    for i, piece in enumerate(h["pieces"]):
                        if isinstance(piece, str) or piece["part"] != part:
                            continue
                        for side in ("ours", "theirs"):
                            if piece.get("whole"):
                                said.append(f"{names[side]}, `{h['file']}`: " + ("deleted" if piece["whole"][side] is None else "the whole file"))
                            else:
                                code = line(h["pieces"], i, side)
                                said.append(f"{names[side]}, `{h['file']}`:" + (f"\n\n{shown(h['file'], code)}" if code.strip() else " left out"))
        return "\n\n".join(said) + "\n"

    def synced(self, head, plan, alone):
        """html/ is in step with a Swift file when it was in both versions, and the pick was made for both at once."""
        listed = json.loads(self.node("html-synced.mjs", "--json").stdout)["versions"] if self.solves_synced(plan) else None
        if listed is None:
            return
        theirs = next((found for name in ([plan["branch"]] if plan["branch"] else ["MERGE_HEAD", "REBASE_HEAD", "CHERRY_PICK_HEAD"])
                       if (found := self.out("rev-parse", "-q", "--verify", name, ok=(0, 1)).strip())), head)
        sides = []
        for commit in (head, theirs):
            data = self.blob(commit, SYNCED)
            hashes = {name: about.split()[2] for about, name in (line.split("\t", 1) for line in self.out("ls-tree", "-r", "-z", commit).split("\0") if line)}
            sides.append((json.loads(data) if data else {}, hashes))
        fine = lambda name: name not in alone and all(marks.get(name) == hashes.get(name) for marks, hashes in sides)
        marks = {name: version if fine(name) else "0" * 40 for name, version in listed.items()}
        self.write(SYNCED, (json.dumps(dict(sorted(marks.items())), indent=1) + "\n").encode())

    def solves_synced(self, plan):
        return plan["branch"] is not None or self.stopped() == "merge" or SYNCED in plan["files"]

    def undo(self):
        done = self.done
        if not done:
            raise ValueError("There is no merge to undo.")
        if self.out("rev-parse", "HEAD").strip() != done["head"] or self.now() != done["after"]:
            self.done = None
            raise ValueError("The merge has been committed or changed since, so undo it in Git.")
        if done["began"]:
            self.git("merge", "--abort")
        else:
            self.back(done["was"], done["plan"], done["record"])
        self.done = None

    def back(self, was, plan, record):
        """The conflicts again, with what was in the files."""
        self.git("checkout", "--merge", "--", *plan["files"], ok=None)
        if record:
            self.git("rm", "-q", "--cached", "--ignore-unmatch", "--", record, ok=None)
        for name, data in was.items():
            self.write(name, data)

    def now(self):
        return hashlib.sha256(self.git("diff", "HEAD", "--binary").stdout).hexdigest()

    def read(self, name):
        path = self.project / name
        return path.read_bytes() if path.is_file() else None

    def write(self, name, data):
        path = self.project / name
        if data is None:
            path.unlink(missing_ok=True)
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
