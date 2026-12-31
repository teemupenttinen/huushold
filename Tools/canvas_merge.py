"""Merge conflicts on the design canvas (html/merge.js): shows both versions of a view and writes the one that's picked.

Two ways in: a branch that isn't merged yet, which is only looked at until "Merge" is pressed, and a merge, rebase or
stash that git has already stopped in the middle of. Conflicts in html/ and in the Swift code about the same change are
picked together. Nothing is ever committed here.
"""

import hashlib
import json
import re
import subprocess
import tempfile
from pathlib import Path

SYNCED = "Tools/html-synced.json"
# Written by scripts from other files, so nobody has to pick between versions of these.
GENERATED = {"html/strings.js", "html/prompts.js", SYNCED}
START, BASE, MIDDLE, END = (re.compile(mark + r"( .*)?\r?\n?") for mark in (r"<{7}", r"\|{7}", r"={7}", r">{7}"))
PICKS = {"o": "ours", "t": "theirs", "b": "both"}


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
    return {w.upper() for w in re.findall(r"\b[0-9A-Fa-f]{6}\b|\d+(?:\.\d+)?|[^\W\d_]{2,}", text)}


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
        groups = self.grouped(hunks)
        for n, group in enumerate(groups):
            for hunk in group:
                hunk["group"] = n
        key = hashlib.sha256(repr((branch, tree, [(h["file"], h["ours"], h["theirs"]) for h in hunks])).encode("utf-8", "surrogateescape")).hexdigest()[:16]
        shown = [group for group in groups if any(h["file"] not in GENERATED for h in group)]
        # The ones nobody picks come last, so a pick's place is its conflict's number.
        order = {id(group): n for n, group in enumerate(shown + [g for g in groups if g not in shown])}
        for group in groups:
            for hunk in group:
                hunk["group"] = order[id(group)]
        plan = {"key": key, "branch": branch, "tree": tree, "files": files, "count": len(shown), "names": names, "groups": shown}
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
                if not other["file"].startswith("html/") and o & o2 and t & t2 and len(both & both2) > score:
                    best, score = other, len(both & both2)
            if best:
                home[id(best)].append(h)
            else:
                alone.append([h])
        return sorted(groups + alone, key=lambda g: min(h["n"] for h in g))

    def described(self, plan):
        """The plan as the page needs it."""
        shown = []
        for group in plan["groups"]:
            hunks = [h for h in group if h["file"] not in GENERATED]
            shown.append({
                "canvas": any(h["file"].startswith("html/") for h in hunks), "app": any(h["file"].endswith((".swift", ".xcstrings")) for h in hunks),
                "both": not any(h.get("whole") or h["file"].endswith(".css") and ";" not in h["ours"] for h in hunks),
                "hunks": [{"file": h["file"], **{side: ("Deleted" if h["whole"][side] is None else "The whole file") if h.get("whole") else h[side].strip("\n")[:4000] for side in ("ours", "theirs")}} for h in hunks]})
        files = len(self.out("diff", "--name-only", "HEAD", plan["tree"]).splitlines()) if plan["tree"] else None
        return {"key": plan["key"], "branch": plan["branch"], "names": plan["names"], "conflicts": shown, "files": files}

    # MARK: With the picks in

    @staticmethod
    def solved(file, picks):
        """The bytes of a file with every conflict picked, or None when the pick is that it's deleted."""
        text = ""
        for part in file["parts"]:
            if isinstance(part, str):
                text += part
                continue
            pick = PICKS[picks[part["group"]] if part["group"] < len(picks) else "o"]
            if part.get("whole"):
                return part["whole"]["theirs" if pick == "theirs" else "ours"]
            text += part["ours"] + part["theirs"] if pick == "both" else part[pick]
        return text.encode()

    def page(self, key, picks, name):
        """A file of html/ as it would be with these picks. None when it's the one in the folder."""
        plan = self.plans.get(key)
        if not plan or not re.fullmatch("[otb]*", picks) or ".." in name.split("/") or not name.startswith("html/"):
            raise ValueError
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
        if not isinstance(picks, str) or not re.fullmatch("[otb]*", picks) or len(picks) != plan["count"]:
            raise ValueError("Pick every conflict first.")
        plan, began = self.plans[key], False
        head = self.out("rev-parse", "HEAD").strip()
        if plan["branch"]:
            if self.out("status", "--porcelain", "--untracked-files=no").strip():
                raise ValueError("Some files have changes that aren’t committed. Commit them first, so the merge can be undone safely.")
            done = self.git("merge", "--no-ff", "--no-commit", plan["branch"], ok=None)
            began = self.stopped() == "merge"
            if not began:
                raise ValueError((done.stderr or done.stdout).decode("utf-8", "replace").strip()[-600:] or "Git couldn’t merge.")
        # Git's own versions of the files, to put back with Undo when the merge was there before.
        was = {name: self.read(name) for name in {*plan["files"], *GENERATED}}
        try:
            for name, file in plan["files"].items():
                self.write(name, self.solved(file, picks))
            alone = {h["file"] for group in plan["groups"] for h in group if not any(x["file"].startswith("html/") for x in group)}
            self.synced(head, plan, alone)
            strings = self.node("html-strings.mjs")
            self.git("add", "-A", "--", *sorted({*plan["files"], *(name for name in GENERATED if self.read(name) is not None)}))
            check = self.node("check-html.mjs", "--ignore-synced")
        except BaseException:
            if began:
                self.git("merge", "--abort", ok=None)
            else:
                self.back(was, plan)
            raise
        self.done = {"began": began, "head": head, "was": was, "plan": plan, "after": self.now()}
        self.plans.clear()
        failed = strings if strings.returncode else check if check.returncode else None
        return (failed.stderr or failed.stdout).strip()[-1500:] if failed else None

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
            self.back(done["was"], done["plan"])
        self.done = None

    def back(self, was, plan):
        """The conflicts again, with what was in the files."""
        self.git("checkout", "--merge", "--", *plan["files"], ok=None)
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
