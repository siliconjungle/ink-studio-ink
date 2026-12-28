"""Check reviewed Studio API links for static Ink call paths.

python3 -B scripts/api_reach.py [--original /path/to/ink-studio] [--prefix KIT] [--gaps] [--json]

Each reviewed test is checked against all implementation symbols on its
row. JSON paths are shortest chains of named calls. --gaps lists rows with
any untraced link or symbol, including rows without named tests. Totals
always cover the entire prefix. Simple names and import aliases are
resolved statically. Calls through function values are not inferred.
"""
import argparse
from collections import Counter, deque
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys


def sibling(name):
    # Import by filename to avoid the unrelated Python coverage package.
    spec = importlib.util.spec_from_file_location("studio_" + name, Path(__file__).with_name(name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


api = sibling("coverage")
files = sibling("test_reach")
TOKEN = re.compile(files.COMMON + r'|->|=>|\.\.|\w+|\S', re.S)


def blocks(text):
    """Yield top-level Ink statements and balanced bodies, excluding comments."""
    header, body = [], []
    pos = depth = 0
    while True:
        match = TOKEN.search(text, pos)
        if not match:
            break
        tok, pos = match.group(), match.end()
        if tok.startswith("//"):
            continue
        if tok == "/*":
            nesting = 1
            while nesting:
                end = files.BLOCK.search(text, pos)
                if not end:
                    raise ValueError("unterminated block comment")
                nesting += 1 if end.group() == "/*" else -1
                pos = end.end()
            continue
        if tok == '"':
            raise ValueError("unterminated string")
        if tok == "{":
            depth += 1
            if depth == 1:
                continue
        if tok == "}":
            depth -= 1
            if depth < 0:
                raise ValueError("unexpected closing brace")
        if not depth and tok in (";", "}"):
            if header:
                yield header, body if tok == "}" else None
            header, body = [], []
        elif depth:
            body.append(tok)
        else:
            header.append(tok)
    if depth or header[:1] == ["import"]:
        raise ValueError("unfinished declaration")


def invocation(words, pos):
    """The opening parenthesis can follow explicit (even nested) type arguments."""
    if words[pos] == "<":
        depth = 1
        pos += 1
        while depth and pos < len(words):
            tok = words[pos]
            if tok == "<":
                depth += 1
            elif tok == ">":
                depth -= 1
            elif tok not in (",", ".") and not tok.isidentifier():
                return False
            pos += 1
    return pos < len(words) and words[pos] == "("


def calls(header, body):
    # Keep local bindings and lambda arguments separate. In a.fold(fn(m)=>
    # m.read(), fn(e)=>m.read()), only the second m may name a module.
    params = {header[i - 1] for i, tok in enumerate(header) if i and tok == ":"}
    scopes = [(params, set())]
    for i, name in enumerate(body[:-1]):
        local, args = scopes[-1]
        if name in ("(", "[", "{"):
            scopes.append((set(), set()))
        elif name in (")", "]", "}"):
            if len(scopes) == 1:
                raise ValueError("unbalanced closing delimiter")
            scopes.pop()
        elif name in (",", ";"):
            args.clear()
        elif name == "=>" and i and body[i - 1] == ")":
            before = i - 2
            while before >= 0 and (body[before].isidentifier() or body[before] == ","):
                before -= 1
            if before > 0 and body[before - 1:before + 1] == ["fn", "("]:
                args.update(body[before + 1:i - 1:2])
        elif name in ("let", "var", "for"):
            local.add(body[i + 1])
        if body[i + 1] not in ("(", "<") or not name.isidentifier() or not invocation(body, i + 1):
            continue
        # An object method is never a local call. An alias in a longer
        # field chain (object.alias.f()) cannot be a module reference.
        alias = None
        if i and body[i - 1] == ".":
            if i < 2 or (i >= 3 and body[i - 3] == "."):
                continue
            alias = body[i - 2]
        if not any((alias or name) in variables or (alias or name) in arguments
                   for variables, arguments in scopes):
            yield alias, name


def parse(path, text):
    imports, defs, tests = {}, {}, set()
    for head, body in blocks(text):
        if head[0] == "import":
            if len(head) != 4 or head[2] != "as" or not head[1].startswith('"'):
                raise ValueError("unsupported import")
            name = json.loads(head[1])
            if not name.startswith("std:"):
                imports[head[3]] = files.target(path, name)
            continue
        if head[0] == "pub":
            head = head[1:]
        modified = head[:2] in (["adaptive", "fn"], ["adaptive", "query"], ["learn", "change"])
        if modified:
            head = head[1:]
        if body is None or len(head) < 3 or head[0] not in ("fn", "change", "query"):
            continue
        name = head[1]
        defs[name] = set(calls(head, body))
        if (not modified and path.endswith(".test.ink") and path.startswith("tests/") and name.startswith("test_")
                and head[0] == "fn" and head[2:] == ["(", ")", "->", "Bool"]):
            tests.add((path, name))
    return imports, defs, tests


def graph(root):
    """Keep the edges only. Read each file in the suite import graph once."""
    inventory = set(files.inventory(root))
    todo = sorted(p for p in inventory if p.startswith("tests/") and p.endswith(".test.ink"))
    edges, seen, starts = {}, set(), set()
    while todo:
        path = todo.pop()
        if path in seen:
            continue
        seen.add(path)
        try:
            aliases, defs, tests = parse(path, (root / path).read_text(encoding="utf8"))
        except ValueError as error:
            raise ValueError(f"{path} ({error})") from error
        starts.update(tests)
        for dep in aliases.values():
            if dep not in inventory:
                raise ValueError(f"{path} imports missing file {dep}")
            todo.append(dep)
        for name, targets in defs.items():
            edges[path, name] = {(path, fn) if alias is None else (aliases[alias], fn)
                                 for alias, fn in targets if alias in aliases or (alias is None and fn in defs)}
    # In a source import an ordinary fn can be an intermediate call target
    # too (e.g. pixel_look.prepareTone). Only the reviewed public end points
    # from coverage.py are counted as evidence.
    for node, children in edges.items():
        edges[node] = sorted(child for child in children if child in edges)
    return edges, starts


def paths(edges, roots):
    parents = dict.fromkeys(roots)
    todo = deque(parents)
    while todo:
        item = todo.popleft()
        for child in edges.get(item, ()):
            if child not in parents:
                parents[child] = item
                todo.append(child)
    return parents


def source(ref):
    path, name = ref.rsplit(".", 1)
    return "src/" + path + ".ink", name


def suite(ref):
    path, name = ref.rsplit(".", 1)
    return "tests/" + path + ".test.ink", name


NOTE = ("Only syntactic calls from named zero-argument Bool tests count. "
        "Direct takes precedence over transitive-only within each link and row. "
        "Manual probes and unreviewed hits never count as named evidence. "
        "A path does not establish execution, assertions, behavior or parity.")


def trace(refs, parents):
    """One shortest chain per reached symbol, including the starting test."""
    result = {}
    for ref in refs:
        item = source(ref)
        if item not in parents:
            continue
        chain = []
        while item is not None:
            chain.append("::".join(item))
            item = parents[item]
        result[ref] = chain[::-1]
    return result


def classify(row, edges, starts, any_test):
    refs, links = row["implementations"], []
    reached = set()
    for check in row["evidence"]:
        if check.startswith("probe:"):
            links.append(dict(test=check, status="manual_probe", paths={}))
            continue
        root = suite(check)
        chains = trace(refs, paths(edges, [root])) if root in starts else {}
        reached.update(chains)
        if not chains:
            status = "no_path"
        elif any(len(chain) == 2 for chain in chains.values()):
            status = "direct"
        else:
            status = "transitive_only"
        links.append(dict(test=check, status=status, paths=chains))

    statuses = {link["status"] for link in links}
    best = next((key for key in ("direct", "transitive_only", "no_path") if key in statuses),
                "probe_only" if links else "no_link")
    missed = [name for name in refs if name not in reached]
    # Unreviewed matches are discovery hints. Keep them out of reached.
    hints = [name for name in refs if source(name) in any_test] if not links else []
    return dict(path=row["path"], scope=row["scope"], status=best, implementations=refs,
                links=links, unreached=missed, unreviewed_hits=hints,
                gap=bool(missed) or "no_path" in statuses)


def counts(rows):
    status = Counter(r["status"] for r in rows)
    links = Counter(link["status"] for row in rows for link in row["links"])
    return dict(mapped=len(rows), direct=status["direct"], transitive_only=status["transitive_only"],
                no_path=status["no_path"], probe_only=status["probe_only"], no_link=status["no_link"],
                no_link_with_hits=sum(bool(row["unreviewed_hits"]) for row in rows),
                gaps=sum(row["gap"] for row in rows),
                named_links=links["direct"] + links["transitive_only"] + links["no_path"],
                direct_links=links["direct"], transitive_only_links=links["transitive_only"],
                no_path_links=links["no_path"], probes_excluded=links["manual_probe"])


def measure(rows, root=api.ROOT, gaps=False):
    edges, starts = graph(root)
    any_test = set(paths(edges, starts))
    reviewed = []
    unmapped = 0
    for row in sorted(rows, key=lambda r: r["path"]):
        if row["scope"] == "unmapped":
            unmapped += 1
        else:
            reviewed.append(classify(row, edges, starts, any_test))
    scopes = {key: counts([r for r in reviewed if r["scope"] == key]) for key in ("implemented", "partial")}
    return dict(note=NOTE, test_declarations=len(starts), unmapped=unmapped,
                counts=counts(reviewed), scopes=scopes, gaps_only=gaps,
                rows=[r for r in reviewed if r["gap"] or not gaps])


def report(repo, prefix="", gaps=False):
    # coverage.py's --gaps filter drops implemented rows with named evidence.
    # Check all such rows before applying our own call-path gap filter.
    canonical = api.report(repo, prefix)
    return dict(revision=canonical["revision"], prefix=prefix, **measure(canonical["rows"], api.ROOT, gaps))


def show(data):
    print("Original", data["revision"])
    print(data["note"])
    print("Simple Bool tests in Studio", data["test_declarations"])
    print("Unmapped functions outside this check", data["unmapped"])
    groups = {"total": data["counts"], **data["scopes"]}
    for columns in (("mapped", "direct", "transitive_only", "no_path", "probe_only", "no_link", "no_link_with_hits", "gaps"),
                    ("named_links", "direct_links", "transitive_only_links", "no_path_links", "probes_excluded")):
        print("scope", *columns, sep="\t")
        for key, group in groups.items():
            print(key, *(group[field] for field in columns), sep="\t")
    print("Gaps include unproven named links and any symbols unreached by reviewed tests.")
    if not data["gaps_only"] and data["counts"]["no_path_links"]:
        print("Unresolved named links")
        for row in data["rows"]:
            for link in row["links"]:
                if link["status"] == "no_path":
                    print(row["path"], row["scope"], link["test"], sep="\t")
    if data["gaps_only"]:
        print("path", "scope", "best", "tests_without_path", "unreached_symbols", "unreviewed_hits", sep="\t")
        for row in data["rows"]:
            missing = [link["test"] for link in row["links"] if link["status"] == "no_path"]
            print(row["path"], row["scope"], row["status"], ",".join(missing) or "-",
                  ",".join(row["unreached"]) or "-", ",".join(row["unreviewed_hits"]) or "-", sep="\t")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    local = api.ROOT.parent / "ink-studio"
    parser.add_argument("--original", type=Path, default=local if local.is_dir() else local.parent.parent / "ink-studio")
    parser.add_argument("--prefix", default="", help="original API path or namespace")
    parser.add_argument("--json", action="store_true", help="include per-test call paths and unmapped counts")
    parser.add_argument("--gaps", action="store_true", help="list gap rows only, preserving full totals")
    args = parser.parse_args()
    try:
        data = report(args.original, args.prefix, args.gaps)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    if args.json:
        json.dump(data, sys.stdout, sort_keys=True)
        print()
    else:
        show(data)


if __name__ == "__main__":
    main()
