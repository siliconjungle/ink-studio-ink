"""Inventory the pinned Studio Node checks without executing the project.

python3 -B scripts/original_checks.py [--original /path/to/ink-studio] [--json]

The package script, runner inputs and source hashes come from the pinned
Git tree. Node checks syntax on small batches of isolated CommonJS bodies.
A separate lexical pass recognizes the reviewed node:test subset. Only
the three verified static tables are expanded. Unknown forms remain visible.
"""
import argparse
from collections import Counter
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys

spec = importlib.util.spec_from_file_location("studio_coverage", Path(__file__).with_name("coverage.py"))
coverage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(coverage)

TOKEN = re.compile(r'''\s+|//[^\r\n]*|/\*.*?\*/|'[^'\\]*(?:\\.[^'\\]*)*'|"[^"\\]*(?:\\.[^"\\]*)*"|[\w$]+|=>|\+\+|--|\.\.\.|.''', re.S)
REGEX = re.compile(r"/(?:\\.|[^\[/\\\n\r]|\[(?:\\.|[^\]\\\n\r])*\])+/[A-Za-z]*")
PREFIX = set("= ( [ { , ; : => ! ? | & + - * / % ~ > < return throw case typeof void".split())
TEMPLATE = re.compile(r"\\.|`|\$\{", re.S)
OPEN = {"(": ")", "{": "}", "[": "]"}


def tokenize(text, pos=0, inner=False):
    """Preserve offsets. Skip comments, regexes and template contents."""
    words, starts, braces = [], [], 0
    while pos < len(text):
        match = TOKEN.match(text, pos)
        start, pos = pos, match.end()
        word = match.group()
        if word.isspace() or word.startswith(("//", "/*")):
            continue
        if word in ("'", '"'):
            raise ValueError("unterminated string")
        if word == "/" and (not words or words[-1] in PREFIX):
            regex = REGEX.match(text, start)
            if not regex:
                raise ValueError("ambiguous slash")
            word, pos = "<regex>", regex.end()
        if word == "`":
            while True:
                part = TEMPLATE.search(text, pos)
                if not part:
                    raise ValueError("unterminated template")
                pos = part.end()
                if part.group() == "`":
                    break
                if part.group() == "${":
                    tokens, _, pos = tokenize(text, pos, True)
                    if "test" in tokens:
                        raise ValueError("possible test in template interpolation")
            word = "<template>"
        if word == "{":
            braces += 1
        if word == "}":
            if inner and not braces:
                return words, starts, pos
            braces -= 1
        words.append(word)
        starts.append(start)
    if inner:
        raise ValueError("unterminated interpolation")
    return words, starts, pos


class Source:
    def __init__(self, text):
        self.text = text
        self.words, self.starts, _ = tokenize(text)
        self.pairs, self.parent = {}, []
        stack = []
        for i, word in enumerate(self.words):
            self.parent.append(stack[-1] if stack else None)
            if word in OPEN:
                stack.append(i)
            elif word in (")", "]", "}"):
                if not stack or OPEN[self.words[stack[-1]]] != word:
                    raise ValueError("unbalanced delimiters")
                opening = stack.pop()
                self.pairs[opening] = i
                self.pairs[i] = opening
        if stack:
            raise ValueError("unclosed delimiter")

    def line(self, i):
        return self.text.count("\n", 0, self.starts[i]) + 1

    def parts(self, opening):
        """Top-level comma-separated ranges inside (), [] or {}."""
        end = self.pairs[opening]
        start = i = opening + 1
        while i < end:
            if self.words[i] == ",":
                yield start, i
                start = i + 1
            if self.words[i] in OPEN:
                i = self.pairs[i]
            i += 1
        if start < end:
            yield start, end

    def title(self, word):
        if word[:1] not in ('"', "'"):
            raise ValueError("nonliteral title")
        if re.search(r'''\\[^'"\\]''', word):
            raise ValueError("unsupported title escape")
        return re.sub(r'''\\(['"\\])''', r"\1", word[1:-1])

    def site(self, path, i):
        col = self.starts[i] - self.text.rfind("\n", 0, self.starts[i])
        return f"{path}:{self.line(i)}:{col}"

    def binding(self):
        # Both CommonJS forms are present, sometimes in a declaration list.
        w = self.words
        uses = [i for i, word in enumerate(w) if word in ("'node:test'", '"node:test"')]
        if len(uses) == 1 and uses[0] >= 5:
            i = uses[0]
            if (self.parent[i-2] is None and w[i-3:i] == ["=", "require", "("]
                    and w[i+1:i+2] == [")"] and w[i+2:i+3] in ([], [";"], [","])):
                if w[i-4] == "test" and w[i-5] in ("const", ","):
                    return i - 4
                if i >= 7 and w[i-6:i-3] == ["{", "test", "}"] and w[i-7] in ("const", ","):
                    return i - 5
        raise ValueError("unrecognized node:test binding")

    def options(self, a, b):
        w = self.words
        if b == a + 1:
            # Two suites use a top-level const skip/browser = {skip: ...}.
            definitions = [i+3 for i in range(a) if self.parent[i] is None
                           and w[i:i+4] == ["const", w[a], "=", "{"]]
            if len(definitions) != 1:
                raise ValueError("indirect test options")
            a = definitions[0]
            b = self.pairs[a] + 1
        if w[a] != "{" or self.pairs[a] != b - 1:
            raise ValueError("computed test options")
        flags = {}
        for start, limit in self.parts(a):
            key = w[start]
            if key in ("skip", "todo", "only"):
                flags[key] = "".join(w[start+2:limit]) or key
            elif key != "timeout":
                raise ValueError("unknown test option " + key)
        return flags


# Reviewed loop bindings. Keying by the actual Git blob and line prevents a
# changed table, loop or callback from inheriting the expansion of this pin.
RECIPES = "brick tile wood cloth weave fur cracks chips scratches rain-streaks patina organic-scatter".split()
TABLES = {
    # animation-simulation-graph, Object.entries(cases)
    ("9324f8eb8e94762add65eeb36235d5a5c9712555", 54):
        ("kind", "particles cloth strand smoke grain rigid flip feedback".split()),
    # material-recipe-library, both test calls inside for (const id of ids)
    ("db9ebcbf8d61200d5d725bba518119c9ba2c0fcb", 27): ("id", RECIPES),
    ("db9ebcbf8d61200d5d725bba518119c9ba2c0fcb", 48): ("id", RECIPES),
    # typography, two literal for-of lists
    ("568536a8031fa00af748dc8b519ba5dd910223c3", 203): ("format", ["4", "12"]),
    ("568536a8031fa00af748dc8b519ba5dd910223c3", 222): ("gpos", ["1", "2"]),
}
# Reviewed local bindings named 'test' outside registered callback bodies.
LOCAL = {
    "5a1a4f3228136b43d7f2121f6aa2c7a81c89b8a1": {34, 36},  # blind listening record
    "e9ea34bbf03263f0d154417e1946a1fbc1ce57fc": {8},       # ballot parameter
    "f8138e8a9741e8075f05582a4db4742cf0bb1465": {11, 13},  # temporary(test) cleanup
}


def registration(js, path, blob, i, owner=None):
    w = js.words
    args = list(js.parts(i+1))
    if len(args) not in (2, 3):
        raise ValueError("test without separate title and callback")
    a, b = args[0]
    start, limit = args[-1]
    callback = w[start:limit]
    if callback[:1] == ["async"]:
        callback = callback[1:]
    if not any(callback[:len(form)] == form for form in
               (["(", ")", "=>"], ["t", "=>"], ["(", "t", ")", "=>"])):
        raise ValueError("unreviewed callback form")
    flags = js.options(*args[1]) if len(args) == 3 else {}
    if any(w[k] == "t" and w[k+1:k+4] == [".", "skip", "("] for k in range(start, limit)):
        flags["runtime_skip"] = True
    site = js.site(path, i)
    table = TABLES.get((blob, js.line(i)))
    if table:
        variable, values = table
        parts = w[a:b:2]
        if w[a+1:b:2] != ["+"] * (len(parts)-1) or parts.count(variable) != 1:
            raise ValueError("unexpected table title")
        titles = ["".join(value if token == variable else js.title(token) for token in parts)
                  for value in values]
        return [dict(id=f"{site}#{k}", kind="table", title=title, options=flags)
                for k, title in enumerate(titles, 1)]
    if b != a + 1:
        raise ValueError("computed test title")
    if owner is None and (js.parent[i] is not None or w[i-1] not in (";", "}")):
        raise ValueError("unreviewed loop, helper or conditional")
    row = dict(id=site, kind="nested" if owner else "literal", title=js.title(w[a]), options=flags)
    if owner:
        # A context subtest must be a direct statement in the enclosing
        # t callback. A registration inside a nested helper or loop may
        # have a different multiplicity.
        block = js.parent[i]
        previous = i - 3 - int(w[i-3] == "await")
        if (not block or w[block] != "{" or w[previous] not in (";", "{", "}")
                or (w[block-2:block] != ["t", "=>"] and w[block-4:block] != ["(", "t", ")", "=>"])):
            raise ValueError("indirect subtest")
        row["parent"] = owner
    return [row]


def registrations(path, blob, text):
    js = Source(text)
    binding = js.binding()
    w = js.words
    rows, issues = [], []
    until, owner = -1, None
    for i, word in enumerate(w):
        if word != "test" or i == binding:
            continue
        inside = i < until
        member = w[i-1] == "."
        if member and w[i-2] != "t":
            continue  # RegExp.test and ordinary object properties
        if w[i+1:i+2] != ["("]:
            modifier = w[i+1:i+2] == ["."] and w[i+3:i+4] == ["("]
            if (inside and not modifier) or w[i+1:i+2] == [":"] or js.line(i) in LOCAL.get(blob, ()):
                continue
            issues.append(js.site(path, i) + " possible alias, modifier or helper")
            continue
        try:
            if member and (not inside or not owner):
                raise ValueError("unresolved subtest owner")
            records = registration(js, path, blob, i, owner if member else None)
            rows.extend(records)
            if not inside:
                until = js.pairs[i+1]
                owner = records[0]["id"] if len(records) == 1 else None
        except ValueError as error:
            issues.append(js.site(path, i) + " " + str(error))
    skips = [js.site(path, j) for j, v in enumerate(w) if v == "t" and w[j+1:j+4] == [".", "skip", "("]]
    return rows, issues, skips


def selftest(text):
    js = Source(text)
    w = js.words
    checks = []
    for i, word in enumerate(w):
        if word != "ok" or w[i-1] == "." or w[i+1] != "(":
            continue
        a, b = next(js.parts(i+1))
        row = dict(id=js.site("cli/selftest.js", i))
        if b == a + 1:
            row["title"] = js.title(w[a])
        else:
            row["expression"] = js.text[js.starts[a]:js.starts[b]].strip()
        checks.append(row)
    return checks


RUNNER = "node --test tests/*.test.js && node cli/ink-studio.js selftest"
SETUP = {"package.json", "cli/ink-studio.js", "cli/selftest.js"}
SCOPE = ("Static registrations only. Skip options, callbacks and tools are not evaluated. "
         "CLI ok() call sites are separate from Node tests and can run multiple times.")


def category(path):
    if path in SETUP:
        return "runner"
    if (path.startswith("tests/") and path.count("/") == 1
            and not path[6:].startswith(".") and path.endswith(".test.js")):
        return "suite"
    if path.startswith("tests/") or re.search(r"\.(?:spec|test)\.[cm]?[jt]s$", path):
        return "outside"


def sources(repo):
    git = ["git", "-C", str(repo)]
    env = dict(os.environ, GIT_NO_LAZY_FETCH="1", GIT_ALLOW_PROTOCOL="", GIT_NO_REPLACE_OBJECTS="1")
    tree = subprocess.check_output(git + ["ls-tree", "-rz", coverage.REV], env=env)
    with subprocess.Popen(git + ["cat-file", "--batch"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, env=env) as process:
        for entry in tree.decode("utf8").split("\0"):
            if not entry:
                continue
            info, path = entry.split("\t", 1)
            if not category(path):
                continue
            mode, kind, blob = info.split()
            if mode not in ("100644", "100755") or kind != "blob":
                raise ValueError("Unsupported tree entry " + path)
            process.stdin.write(blob.encode() + b"\n")
            process.stdin.flush()
            header = process.stdout.readline().decode().split()
            if len(header) != 3 or header[:2] != [blob, "blob"]:
                raise ValueError("Missing pinned blob for " + path)
            raw = process.stdout.read(int(header[2]))
            if len(raw) != int(header[2]) or process.stdout.read(1) != b"\n":
                raise ValueError("Truncated pinned blob for " + path)
            yield path, blob, raw
        process.stdin.close()
        if process.wait():
            raise ValueError("Failed to read pinned Git objects")


def check_syntax(batch):
    # --check parses stdin without evaluating require(), test setup or bodies.
    # Separate function scopes preserve the CommonJS file boundaries.
    source = b"".join(b"(function(){\n" + body + b"\n});\n" for body in batch.values())
    env = {k: v for k, v in os.environ.items() if k not in ("NODE_OPTIONS", "NODE_PATH")}
    env["NODE_DISABLE_COMPILE_CACHE"] = "1"
    process = subprocess.run(["node", "--max-old-space-size=48", "--v8-pool-size=1",
                              "--input-type=commonjs", "--check", "-"],
                             env=env, input=source, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if process.returncode:
        if len(batch) > 1:
            for path, raw in batch.items():
                check_syntax({path: raw})
            return
        raise ValueError(f"{next(iter(batch))} failed syntax check ({process.stderr.decode()[:320]})")


def inventory(entries):
    suites, outside, setup, issues = {}, {}, {}, {}
    batch, size = {}, 0
    for path, blob, raw in entries:
        meta = dict(blob=blob, sha256=hashlib.sha256(raw).hexdigest(), bytes=len(raw))
        kind = category(path)
        if kind == "outside":
            outside[path] = meta
            continue
        if kind == "runner":
            setup[path] = meta
            if path == "package.json":
                manifest = json.loads(raw)
                scripts = manifest["scripts"]
                if scripts.get("test") != RUNNER:
                    raise ValueError("Unreviewed test runner")
                meta["scripts"] = {k: scripts[k] for k in ("pretest", "test", "posttest") if k in scripts}
                meta["node"] = manifest["engines"]["node"]
                continue
            if path == "cli/ink-studio.js":
                if b"require('./selftest.js')(lib())" not in raw:
                    raise ValueError("Unreviewed selftest dispatch")
                continue
            meta["sites"] = selftest(raw.decode("utf8"))
        elif kind == "suite":
            try:
                checks, warnings, skips = registrations(path, blob, raw.decode("utf8"))
            except ValueError as error:
                checks, warnings, skips = [], [str(error)], []
            if warnings or not checks:
                issues[path] = warnings or ["no recognized registration"]
            suites[path] = dict(meta, checks=checks, runtime_skip_sites=skips)
        else:
            continue
        batch[path] = raw
        size += len(raw)
        if size >= 512 * 1024:
            check_syntax(batch)
            batch, size = {}, 0
    if batch:
        check_syntax(batch)
    if setup.keys() != SETUP or not suites:
        raise ValueError("Incomplete original runner inventory")

    checks = [item for suite in suites.values() for item in suite["checks"]]
    sites = setup["cli/selftest.js"]["sites"]
    ids = {item["id"] for item in checks + sites}
    if len(ids) != len(checks) + len(sites):
        raise ValueError("Duplicate check identifier")
    kinds = Counter(r["kind"] for r in checks)
    titles = Counter(r["title"] for r in checks)
    table_sites = {r["id"].rsplit("#", 1)[0] for r in checks if r["kind"] == "table"}
    counts = dict(suite_files=len(suites), outside_files=len(outside), unparsed_files=len(issues),
                  literal=kinds["literal"], table_sites=len(table_sites),
                  table_cases=kinds["table"], top_level=kinds["literal"] + kinds["table"],
                  nested=kinds["nested"], node_ids=len(checks), distinct_titles=len(titles),
                  skip_options=sum("skip" in r["options"] for r in checks),
                  runtime_skip_sites=sum(len(s["runtime_skip_sites"]) for s in suites.values()),
                  cli_ok_sites=len(sites), cli_literal_titles=sum("title" in r for r in sites))
    return dict(revision=coverage.REV, scope=SCOPE, counts=counts, runner=setup, suites=suites, outside=outside,
                unparsed=issues, repeated_titles={k: v for k, v in titles.items() if v > 1})


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    local = coverage.ROOT.parent / "ink-studio"
    parser.add_argument("--original", type=Path, default=local if local.is_dir() else local.parent.parent / "ink-studio")
    parser.add_argument("--json", action="store_true", help="include source hashes, case IDs and titles")
    args = parser.parse_args()
    try:
        data = inventory(sources(args.original))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    if args.json:
        json.dump(data, sys.stdout, sort_keys=True)
        print()
    else:
        print("Original", data["revision"])
        print("Pretest", data["runner"]["package.json"]["scripts"].get("pretest", "-"))
        print(RUNNER)
        print(data["scope"])
        for key, value in data["counts"].items():
            print(key, value, sep="\t")
        for path in data["outside"]:
            print("outside", path, sep="\t")
        for path, reasons in data["unparsed"].items():
            print("unparsed", path, *reasons, sep="\t")
    return int(bool(data["unparsed"]))


if __name__ == "__main__":
    sys.exit(main())
