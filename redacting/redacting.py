#!/usr/bin/env python3
"""redacting: keep colleagues' names out of git.

Names live only in a local map (never in a repo). In git, a person appears as
a role: job title plus first and last name initials, e.g. DevOpsEngineer_VK.

  redacting init                 create the local map template
  redacting who                  show the map: team, title, role, name (local only)
  redacting clean|smudge         git filter: names -> roles | roles -> names (stdin/stdout)
  redacting check ...            report names that would leak (used by the hooks)
  redacting candidates [paths]   capitalised words not in the map, for review
  redacting install [repo]       set up the git filter and hooks in one repo

Map: ~/.config/redacting/names.tsv ($REDACTING_MAP overrides). Tab-separated:
  name  full name  aliases(comma)  team  title  [role override]
A leading = on a name or alias means case-sensitive (e.g. =Miles, not "miles").
"""
import argparse
import collections
import os
import re
import shlex
import subprocess
import sys

MARKER = "# redacting-managed"
TEMPLATE = """\
# redacting map: names stay in this file, outside every repo. Never commit it.
# Tab-separated columns:
#   name <TAB> full name <TAB> aliases (comma separated) <TAB> team <TAB> title [<TAB> role override]
# name       the short name you use day to day; roles turn back into it on checkout
# full name  first and last name; the role takes both initials (Alice Example -> AE)
# aliases    other forms: nickname, possessive typos ("alices")
# team       the bounded context: Platform, Engineering, QA, Product, Security ...
# title      job title; the role is Title + _ + initials (DevOpsEngineer_AE)
# A leading = on a name or alias means case-sensitive (=Miles matches Miles, not the word miles).
#
# Fictional example (delete the # and replace):
# Alice\tAlice Example\tAli\tPlatform\tDevOps Engineer
"""


class MapError(Exception):
    pass


def map_path():
    return os.environ.get("REDACTING_MAP") or os.path.join(
        os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"),
        "redacting", "names.tsv")


def _form(raw):
    raw = raw.strip()
    return raw.lstrip("="), raw.startswith("=")


class Person:
    def __init__(self, name, full, aliases, team, title, role_override=""):
        self.name = name.strip().lstrip("=")
        self.full = full.strip()
        extra = [self.full] if self.full else []
        self.forms = [_form(name)] + [_form(x) for x in extra + aliases.split(",") if x.strip()]
        self.team = team.strip()
        self.title = title.strip()
        self.role_override = role_override.strip()
        self.role = ""


def _camel(title):
    return "".join(w[0].upper() + w[1:] for w in re.split(r"[^A-Za-z0-9]+", title) if w)


def assign_roles(people):
    """Role = Title + _ + first initial + last initial. On a clash the later
    person gets more letters of the first name (AE, then AlE, AliE ...)."""
    used = {}
    for p in people:
        if p.role_override:
            role = p.role_override
        else:
            base = _camel(p.title)
            words = re.findall(r"[A-Za-z]+", p.full)
            if not base or len(words) < 2:
                raise MapError("%r needs a title and a full name (first and last) for its role" % p.name)
            first, last = words[0], words[-1]
            role = None
            for k in range(1, len(first) + 1):
                cand = "%s_%s%s" % (base, first[:k].capitalize(), last[0].upper())
                if cand not in used:
                    role = cand
                    break
            if role is None:
                raise MapError("no unique role for %r; add a role override" % p.name)
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", role):
            raise MapError("role %r must be letters, digits and _ only (a valid org tag)" % role)
        if role in used:
            raise MapError("duplicate role %r" % role)
        used[role] = p
        p.role = role


def load_people(path=None):
    path = path or map_path()
    if not os.path.exists(path):
        raise MapError("no map at %s (run: redacting init)" % path)
    people = []
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            cols = [c.strip() for c in line.rstrip("\n").split("\t")]
            if len(cols) < 5 or not cols[0] or not cols[1] or not cols[4]:
                raise MapError("%s:%d: need name, full name, aliases, team, title (tab separated)" % (path, n))
            cols += [""] * (6 - len(cols))
            people.append(Person(*cols[:6]))
    assign_roles(people)
    return people


class Redactor:
    def __init__(self, people):
        self.people = people
        self.lookup = {}
        for p in people:
            for form, cs in p.forms:
                key = form.lower()
                if key in self.lookup and self.lookup[key][2] is not p:
                    raise MapError("%r is listed for two people" % form)
                self.lookup[key] = (form, cs, p)
        forms = sorted(self.lookup, key=len, reverse=True)
        self.name_re = (re.compile(r"(?<!\w)(" + "|".join(re.escape(f) for f in forms) + r")(?!\w)", re.I)
                        if forms else None)
        self.roles = {p.role: p for p in people}
        roles = sorted(self.roles, key=len, reverse=True)
        self.role_re = (re.compile(r"(?<!\w)(" + "|".join(re.escape(r) for r in roles) + r")(?!\w)")
                        if roles else None)

    def _match(self, m):
        form, cs, p = self.lookup[m.group(1).lower()]
        if cs and m.group(1) != form:
            return None
        return p

    def hits(self, text):
        """Yield (line number, matched text, person) for each name in TEXT."""
        if not self.name_re:
            return
        for no, line in enumerate(text.split("\n"), 1):
            for m in self.name_re.finditer(line):
                p = self._match(m)
                if p:
                    yield no, m.group(1), p

    def clean(self, text):
        if not self.name_re:
            return text
        def swap(m):
            p = self._match(m)
            return p.role if p else m.group(0)
        return self.name_re.sub(swap, text)

    def smudge(self, text):
        if not self.role_re:
            return text
        return self.role_re.sub(lambda m: self.roles[m.group(1)].name, text)


# ── commands ────────────────────────────────────────────────────────────

def read_stdin():
    return sys.stdin.buffer.read().decode("utf-8", errors="surrogateescape")


def write_stdout(text):
    sys.stdout.buffer.write(text.encode("utf-8", errors="surrogateescape"))


def git(*args, cwd=None, check=True):
    r = subprocess.run(("git",) + args, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and r.returncode:
        raise MapError("git %s failed: %s" % (" ".join(args), r.stderr.decode().strip()))
    return r.stdout.decode("utf-8", errors="surrogateescape")


def report(red, label, text, leaks):
    for no, form, p in red.hits(text):
        leaks.append("%s:%d: %r -> %s" % (label, no, form, p.role))


def added_lines(diff):
    return "\n".join(l[1:] for l in diff.split("\n") if l.startswith("+") and not l.startswith("+++"))


def cmd_check(args):
    red = Redactor(load_people())
    leaks = []
    if args.staged:
        report(red, "staged", added_lines(git("diff", "--cached", "-U0", "--no-color")), leaks)
    if args.message_file:
        with open(args.message_file, encoding="utf-8", errors="surrogateescape") as f:
            report(red, "commit message", f.read(), leaks)
    if args.push:
        zero = "0" * 40
        for line in sys.stdin.read().splitlines():
            parts = line.split()
            if len(parts) != 4 or parts[1] == zero:
                continue
            rng = ([parts[1], "--not", "--remotes"] if parts[3] == zero else [parts[3] + ".." + parts[1]])
            report(red, "outgoing message", git("log", "--format=%B", *rng), leaks)
            report(red, "outgoing change", added_lines(git("log", "-p", "-U0", "--no-color", "--format=", *rng)), leaks)
    if args.stdin:
        report(red, "stdin", read_stdin(), leaks)
    for path in args.paths:
        with open(path, encoding="utf-8", errors="surrogateescape") as f:
            report(red, path, f.read(), leaks)
    if leaks:
        sys.stderr.write("redacting: %d colleague name(s) would leak:\n  %s\n"
                         "Fix the text (or run: redacting clean < FILE) and try again.\n"
                         % (len(leaks), "\n  ".join(leaks[:40])))
        return 1
    return 0


def iter_org(paths):
    for p in paths or ["."]:
        if os.path.isfile(p):
            yield p
            continue
        for root, dirs, files in os.walk(p):
            dirs[:] = [d for d in dirs if d != ".git"]
            for f in files:
                if f.endswith((".org", ".org_archive")):
                    yield os.path.join(root, f)


def cmd_candidates(args):
    red = Redactor(load_people())
    known = set(red.lookup) | {r.lower() for r in red.roles}
    ignore_file = os.path.join(os.path.dirname(map_path()), "ignore.txt")
    if os.path.exists(ignore_file):
        with open(ignore_file, encoding="utf-8") as f:
            known |= {l.strip().lower() for l in f if l.strip() and not l.startswith("#")}
    caps, lower, tags = collections.Counter(), set(), collections.Counter()
    for path in iter_org(args.paths):
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                for w in re.findall(r"\b[A-Z][a-z]{2,}\b", line):
                    caps[w] += 1
                lower.update(w for w in re.findall(r"\b[a-z]{3,}\b", line))
                m = re.search(r"\s(:[\w@#%:]+:)\s*$", line)
                if m:
                    for t in m.group(1).strip(":").split(":"):
                        if t and t[0].isupper():
                            tags[t] += 1
    out = [(w, n, "") for w, n in caps.items() if w.lower() not in lower and w.lower() not in known]
    out += [(t, n, "tag") for t, n in tags.items() if t.lower() not in known and t not in red.roles]
    for w, n, kind in sorted(out, key=lambda x: (-x[1], x[0])):
        print("%4d  %-24s %s" % (n, w, kind))
    return 0


def cmd_who(_args):
    people = load_people()
    by_team = collections.OrderedDict()
    for p in people:
        by_team.setdefault(p.team or "(no team)", []).append(p)
    for team, ps in by_team.items():
        print("* %s" % team)
        for p in ps:
            print("  - %-34s %s" % (p.role, p.name))
    return 0


def cmd_init(_args):
    path = map_path()
    if os.path.exists(path):
        print("already exists: %s" % path)
        return 0
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(TEMPLATE)
    os.chmod(path, 0o600)
    print("created %s (mode 600)" % path)
    return 0


def cmd_install(args):
    top = git("rev-parse", "--show-toplevel", cwd=args.repo).strip()
    script = shlex.quote(os.path.abspath(__file__))
    actions = []
    if not args.no_filter:
        for key, val in (("clean", "python3 %s clean" % script), ("smudge", "python3 %s smudge" % script),
                         ("required", "true")):
            actions.append(("git config filter.redacting.%s" % key, ("config", "filter.redacting." + key, val)))
    hooks_dir = os.path.join(top, git("rev-parse", "--git-path", "hooks", cwd=top).strip())
    hooks = {"pre-commit": "check --staged",
             "commit-msg": 'check --message-file "$1"',
             "pre-push": "check --push"}
    for name in hooks:
        path = os.path.join(hooks_dir, name)
        if os.path.exists(path) and MARKER not in open(path).read():
            raise MapError("%s exists and is not managed by redacting; merge by hand" % path)
    if args.dry_run:
        print("would configure: %s" % ", ".join(a[0] for a in actions))
        print("would write hooks: %s in %s" % (", ".join(hooks), hooks_dir))
        return 0
    for _label, cfg in actions:
        git(*cfg, cwd=top)
    os.makedirs(hooks_dir, exist_ok=True)
    for name, body in hooks.items():
        path = os.path.join(hooks_dir, name)
        with open(path, "w") as f:
            f.write("#!/bin/sh\n%s\nexec python3 %s %s\n" % (MARKER, script, body))
        os.chmod(path, 0o755)
    if not args.no_filter:
        ga = os.path.join(top, ".gitattributes")
        existing = open(ga).read() if os.path.exists(ga) else ""
        add = [l for l in ("*.org filter=redacting", "*.org_archive filter=redacting") if l not in existing]
        if add:
            with open(ga, "a") as f:
                f.write(("" if not existing or existing.endswith("\n") else "\n") + "\n".join(add) + "\n")
    print("installed in %s (not committed: review .gitattributes, then `git add --renormalize .`)" % top)
    return 0


def cmd_filter(args):
    red = Redactor(load_people())          # required=true: a missing map aborts the add
    write_stdout((red.clean if args.cmd == "clean" else red.smudge)(read_stdin()))
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(prog="redacting", description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("clean", "smudge"):
        s = sub.add_parser(name)
        s.add_argument("ignored", nargs="*")
        s.set_defaults(fn=cmd_filter)
    s = sub.add_parser("check")
    s.add_argument("--staged", action="store_true")
    s.add_argument("--message-file")
    s.add_argument("--push", action="store_true", help="read pre-push refs on stdin")
    s.add_argument("--stdin", action="store_true")
    s.add_argument("paths", nargs="*")
    s.set_defaults(fn=cmd_check)
    s = sub.add_parser("candidates")
    s.add_argument("paths", nargs="*")
    s.set_defaults(fn=cmd_candidates)
    sub.add_parser("who").set_defaults(fn=cmd_who)
    sub.add_parser("init").set_defaults(fn=cmd_init)
    s = sub.add_parser("install")
    s.add_argument("repo", nargs="?", default=".")
    s.add_argument("--no-filter", action="store_true", help="hooks only (block, never rewrite)")
    s.add_argument("--dry-run", action="store_true")
    s.set_defaults(fn=cmd_install)
    args = ap.parse_args(argv)
    try:
        return args.fn(args)
    except MapError as e:
        sys.stderr.write("redacting: %s\n" % e)
        return 2


if __name__ == "__main__":
    sys.exit(main())
