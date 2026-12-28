"""Measure Studio's Ink test import graph without running Ink.

python3 -B scripts/test_reach.py [--json]

The JSON modules table lists importing roots by kind. Its gap is null
for a direct suite import, indirect_only for a suite dependency,
non_suite_only for reach limited to shader fixtures or other test files,
and source_only when no tests/*.ink file reaches the module.
The shader category identifies a graphics block in a non-suite file.
Membership does not imply inclusion in a particular build command.
"""
import argparse
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
SCOPE = ("Static import reach only. A suite is a tests/*.test.ink file. "
         "Counts include simple zero-argument test_* functions returning Bool. "
         "No test execution, behavior coverage or parity is inferred.")

# At top level only, read the tokens up to a semicolon or an opening brace.
# Skip whole strings and comments even inside bodies so braces cannot leak out.
COMMON = r'//[^\n]*|/\*|"[^"\\]*(?:\\.[^"\\]*)*"|["{}]'
HEADER = re.compile(COMMON + r'|->|\w+|\S', re.S)
BODY = re.compile(COMMON, re.S)
BLOCK = re.compile(r'/\*|\*/')


def headers(text):
    pos = depth = 0
    words = []
    while True:
        match = (BODY if depth else HEADER).search(text, pos)
        if not match:
            break
        token, pos = match.group(), match.end()
        if token.startswith("//"):
            continue
        if token == "/*":
            nesting = 1
            while nesting:
                end = BLOCK.search(text, pos)
                if not end:
                    raise ValueError("unterminated block comment")
                nesting += 1 if end.group() == "/*" else -1
                pos = end.end()
        elif token == '"':
            raise ValueError("unterminated string")
        elif token == "}":
            if not depth:
                raise ValueError("unexpected closing brace")
            depth -= 1
        elif token in (";", "{"):
            if not depth:
                yield words, token
                words = []
            if token == "{":
                depth += 1
        elif not depth:
            words.append(token)
    if depth:
        raise ValueError("unclosed brace")
    if words:
        yield words, ""


def scan(text):
    imports, tests = [], []
    graphics = False
    helpers = 0
    for words, end in headers(text):
        if words[:1] == ["import"]:
            if (end != ";" or len(words) != 4 or not words[1].startswith('"')
                    or words[2] != "as" or not words[3].isidentifier()):
                raise ValueError("unsupported or incomplete import declaration")
            imports.append(json.loads(words[1]))
        elif end == "{":
            if words == ["graphics"]:
                graphics = True
            if words[:1] == ["pub"]:
                words = words[1:]
            if words[:1] == ["fn"] and words[2:] == ["(", ")", "->", "Bool"]:
                if words[1].startswith("test_"):
                    tests.append(words[1])
                else:
                    helpers += 1
    return imports, graphics, tests, helpers


def target(path, name):
    # Resolve against the inventory, never open a path supplied by Ink. Reject
    # even an intermediate escape followed by a path back inside the checkout.
    if not name or name.startswith("/") or any(c in name for c in "\\:\x00\r\n"):
        raise ValueError("unsafe import path")
    parts = path.split("/")[:-1]
    for part in name.split("/"):
        if part == "..":
            if not parts:
                raise ValueError("import escapes the project")
            parts.pop()
        elif part not in ("", "."):
            parts.append(part)
    if not parts or not (parts[0] == "src" or (parts[0] == "tests" and len(parts) == 2)):
        raise ValueError("outside src/**/*.ink and tests/*.ink")
    return "/".join(parts)


def inventory(root):
    for folder, pattern in (("src", "**/*.ink"), ("tests", "*.ink")):
        base = root / folder
        if base.is_symlink() or not base.is_dir():
            raise ValueError(f"Expected a local directory at {base}")
        for file in sorted(base.glob(pattern)):
            if file.is_symlink() or not file.is_file():
                raise ValueError(f"Expected a regular Ink file at {file}")
            yield file.relative_to(root).as_posix()


def closure(graph, root):
    seen = {root}
    todo = [root]
    while todo:
        for child in graph[todo.pop()]:
            if child not in seen:
                seen.add(child)
                todo.append(child)
    return seen


def measure(root=ROOT):
    graph = {path: set() for path in inventory(root)}
    sources = [path for path in graph if path.startswith("src/")]
    if not sources:
        raise ValueError("No Studio Ink sources found")
    tests, problems = {}, []
    std = set()
    for path, edges in graph.items():
        try:
            imports, shader, names, helpers = scan((root / path).read_text(encoding="utf8"))
        except (OSError, ValueError) as error:
            raise ValueError(f"{path} failed to scan ({error})") from error
        if path.startswith("tests/"):
            kind = "suite" if path.endswith(".test.ink") else "shader" if shader else "other"
            tests[path] = dict(kind=kind, bool_tests=names, other_bool_functions=helpers)
        for name in imports:
            if name.startswith("std:"):
                std.add(name)
                continue
            try:
                dep = target(path, name)
                if dep not in graph:
                    raise ValueError("missing Ink file")
                edges.add(dep)
            except ValueError as error:
                problems.append(dict(file=path, target=name, reason=str(error)))

    # Process one root at a time. Record a suite once per source even when
    # several paths reach it. Direct imports take precedence within each root.
    groups = ("suite", "shader", "other")
    modules = {path: {kind: {} for kind in groups} for path in sources}
    for file, meta in tests.items():
        for path in closure(graph, file):
            if path in modules:
                modules[path][meta["kind"]][file] = "direct" if path in graph[file] else "indirect"

    reach = {}
    for kind in groups:
        direct = sum("direct" in row[kind].values() for row in modules.values())
        reached = sum(bool(row[kind]) for row in modules.values())
        reach[kind] = dict(files=sum(t["kind"] == kind for t in tests.values()),
                           direct=direct, indirect_only=reached - direct,
                           including_dependencies=reached, outside=len(sources) - reached)

    for row in modules.values():
        if "direct" in row["suite"].values():
            row["gap"] = None
        elif row["suite"]:
            row["gap"] = "indirect_only"
        elif row["shader"] or row["other"]:
            row["gap"] = "non_suite_only"
        else:
            row["gap"] = "source_only"

    suites = [t for t in tests.values() if t["kind"] == "suite"]
    counts = dict(source_files=len(sources), test_files=len(tests),
                  bool_tests=sum(len(t["bool_tests"]) for t in suites),
                  other_suite_bool_functions=sum(t["other_bool_functions"] for t in suites),
                  non_suite_only=sum(r["gap"] == "non_suite_only" for r in modules.values()),
                  source_only=sum(r["gap"] == "source_only" for r in modules.values()))
    return dict(scope=SCOPE, counts=counts, reach=reach, std_imports=sorted(std),
                problems=problems, tests=tests, modules=modules)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--json", action="store_true", help="Include each source and its importing roots")
    args = parser.parse_args()
    try:
        result = measure(args.root)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    if args.json:
        json.dump(result, sys.stdout, sort_keys=True)
        print()
    else:
        c = result["counts"]
        print(c["source_files"], "Ink sources and", c["test_files"], "files in tests/*.ink")
        print(c["bool_tests"], "simple Bool tests and", c["other_suite_bool_functions"],
              "other zero-argument Bool functions in suites")
        print("Roots              Files  Direct  Indirect only  Including dependencies  Outside")
        for kind, label in zip(("suite", "shader", "other"), ("Test suites", "Shader fixtures", "Other test files")):
            print((f"{label:<18}" + "{files:>6}{direct:>8}{indirect_only:>15}"
                   "{including_dependencies:>24}{outside:>9}").format(**result["reach"][kind]))
        print(c["non_suite_only"], "sources reached only from non-suite files and",
              c["source_only"], "outside all tests/*.ink imports")
        print(result["scope"])
        for problem in result["problems"]:
            print("Incomplete graph", problem, file=sys.stderr)
    return int(bool(result["problems"]))


if __name__ == "__main__":
    sys.exit(main())
