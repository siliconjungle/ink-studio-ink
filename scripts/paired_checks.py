"""Static assertion pairs for the pinned Studio Node runner.

Run python3 -B scripts/paired_checks.py [--original PATH] [--json]
The ledger records one reviewed comparison per selected registration ID.
Review the actual inputs, expected value and residual before adding a row.
The anchors must be an exact JS assertion and a checked Ink return term.
Neither a title match nor a call graph creates a row. Parsing verifies
location and shape, not control flow, semantic equivalence or execution.
"""
import argparse
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys


def sibling(name):
    spec = importlib.util.spec_from_file_location("studio_" + name, Path(__file__).with_name(name + ".py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


original = sibling("original_checks")
reach = sibling("test_reach")
ROOT = reach.ROOT
LEDGER = ROOT / "scripts/coverage/paired_checks.json"
LOCAL = ROOT.parent / "ink-studio"
REPO = LOCAL if LOCAL.is_dir() else LOCAL.parent.parent / "ink-studio"
NOTE = ("Reviewed partial assertion overlap only. No test results or parity inferred. "
        "All Node registrations including skips, table cases and nested tests count once. "
        "CLI ok() sites are separate. Remaining means no reviewed pair.")


def reviewed_loop(js, block):
    """Recognize nonempty for-of lists and zero-based ascending counts."""
    w = js.words
    if block is None or w[block] != "{" or w[block-1] != ")":
        return False
    start = js.pairs[block-1]
    if w[start-1] != "for":
        return False
    args = w[start+1:block-1]
    if len(args) > 5 and args[0] == "const" and args[2:4] == ["of", "["]:
        return js.pairs[start+4] == block-2
    if len(args) == 11:
        name, count = args[1], args[7]
        return (count.isdecimal() and int(count) > 0 and
                args == ["let", name, "=", "0", ";", name, "<", count, ";", name, "++"])
    return False


def assertion_line(js, path, check, assertion):
    """Require an exact standalone assertion inside the registered callback."""
    if check["kind"] != "literal" or check["options"]:
        raise ValueError("only ordinary unflagged callbacks are reviewed")
    w = js.words
    i, = [i for i, word in enumerate(w) if word == "test" and js.site(path, i) == check["id"]]
    _, end = list(js.parts(i + 1))[-1]
    body = js.pairs.get(end - 1, 0)
    if w[body] != "{" or w[body-1] != "=>":
        raise ValueError("expected arrow block")
    matches = []
    for j in range(body + 1, end - 1):
        if w[j] not in ("assert", "near", "vec", "close") or w[j-1] not in ("{", ";", "}"):
            continue
        opening = j + 1
        if w[j] == "assert" and w[opening] == ".":
            opening += 2
        if w[opening] != "(":
            continue
        last = js.pairs[opening]
        if js.text[js.starts[j]:js.starts[last]+1] != assertion or w[last+1] != ";":
            continue
        # Do not descend into subtests, local functions or callback values.
        parent = js.parent[j]
        while parent != body and reviewed_loop(js, parent):
            parent = js.parent[parent]
        if parent == body and not any(w[k] in ("return", "throw") and js.parent[k] == body
                                      for k in range(body + 1, j)):
            matches.append(js.line(j))
    if len(matches) != 1:
        raise ValueError("missing or ambiguous assertion in " + check["id"])
    return matches[0]


def ink_tokens(text):
    pos = 0
    while match := reach.HEADER.search(text, pos):
        pos = match.end()
        token = match.group()
        if token == "/*":
            level = 1
            while level:
                part = reach.BLOCK.search(text, pos)
                if not part:
                    raise ValueError("unterminated comment")
                level += 1 if part.group() == "/*" else -1
                pos = part.end()
        elif not token.startswith("//"):
            yield token, match.start()


def ink_line(text, test, term):
    """Restrict evidence to comparisons in the named test's final return."""
    if reach.scan(text)[2].count(test) != 1:
        raise ValueError("missing or ambiguous zero-argument Bool test " + test)
    tokens = list(ink_tokens(text))
    words = [v for v, _ in tokens]
    depth = 0
    body = None
    for i, word in enumerate(words):
        if word == "{":
            if depth == 0 and i >= 6 and words[i-6:i] == ["fn", test, "(", ")", "->", "Bool"]:
                body = i
            depth += 1
        if word == "}":
            depth -= 1
            if depth == 0 and body is not None:
                break
    if body is None or words[i-1] != ";" or words[body:i].count("return") != 1:
        raise ValueError("expected a single final return in " + test)
    start = words.index("return", body, i)
    comparison = r"==|!=|<=|>=|(?<![-=])[<>]|\b(?:same|near|point|sameRows)\("
    rejects = r"\.fold\(fn\(\w+\)=>false,fn\(\w+\)=>true\)$"
    code = "".join(t if not t.startswith('"') else '""' for t, _ in ink_tokens(term))
    if not re.search(comparison, code) and not re.search(rejects, code):
        raise ValueError("expected a comparison in " + test)
    matches = []
    for j in range(start + 1, i - 1):
        pos = tokens[j][1]
        if not text.startswith(term, pos):
            continue
        if j != start + 1 and words[j-2:j] != ["&", "&"]:
            continue
        end = pos + len(term)
        if not re.match(r"\s*(?:&&|;)", text[end:]):
            continue
        prefix = words[start+1:j]
        if (prefix.count("(") != prefix.count(")") or prefix.count("[") != prefix.count("]")
                or any(prefix[k:k+3] == ["false", "&", "&"] for k in range(len(prefix)))
                or any(k in ("if", "return", "let", "{", "}", ";", "|")
                       for k, p in tokens[start+1:i] if p < end)):
            continue
        matches.append(text.count("\n", 0, pos) + 1)
    if len(matches) != 1:
        raise ValueError("missing or ambiguous checked return term in " + test)
    return matches[0]


def counts(total, paired):
    return dict(total=total, paired=paired, remaining=total-paired)


def report(data, ledger, sources, root=ROOT):
    if data["unparsed"] or data["revision"] != ledger["revision"] or data["counts"]["node_ids"] != ledger["node_ids"]:
        raise ValueError("original inventory incomplete or changed, review the ledger")
    known = {}
    files = {}
    for path, suite in data["suites"].items():
        files[path] = dict(blob=suite["blob"], checks=[])
        for check in suite["checks"]:
            row = dict(check, evidence=None)
            files[path]["checks"].append(row)
            known[row["id"]] = (path, row)
    if len(known) != ledger["node_ids"]:
        raise ValueError("inconsistent denominator")
    ink_files = set(reach.inventory(root))
    seen = set()
    for pair in ledger["pairs"]:
        fields = {"id", "title", "assertion", "candidate", "excerpt", "overlap", "residual"}
        if set(pair) != fields or any(not isinstance(v, str) or not v.strip() for v in pair.values()):
            raise ValueError("expected complete, nonempty pair")
        key = pair["id"]
        if key not in known or key in seen:
            raise ValueError("unknown or duplicate registration " + key)
        seen.add(key)
        path, row = known[key]
        if row["title"] != pair["title"]:
            raise ValueError("registration title changed for " + key)
        js = original.Source(sources[path])
        line = assertion_line(js, path, row, pair["assertion"])
        file, _, test = pair["candidate"].partition(":")
        if file not in ink_files or not file.startswith("tests/") or not file.endswith(".test.ink"):
            raise ValueError("unknown candidate file " + file)
        anchor = ink_line((root / file).read_text(encoding="utf8"), test, pair["excerpt"])
        row["evidence"] = dict(original_line=line, candidate_line=anchor,
                               **{k: v for k, v in pair.items() if k not in ("id", "title")})
    for suite in files.values():
        checks = suite["checks"]
        suite["counts"] = counts(len(checks), sum(r["evidence"] is not None for r in checks))
    return dict(revision=data["revision"], scope=NOTE, counts=counts(len(known), len(seen)),
                inventory=data["counts"], files=files)


def read_ledger(primary=LEDGER):
    ledger = json.loads(primary.read_text(encoding="utf8"))
    for path in sorted(primary.parent.glob("paired_*.json")):
        if path == primary:
            continue
        part = json.loads(path.read_text(encoding="utf8"))
        if (set(part) != {"revision", "node_ids", "pairs"} or
                part["revision"] != ledger["revision"] or part["node_ids"] != ledger["node_ids"] or
                not isinstance(part["pairs"], list)):
            raise ValueError("mismatched original inventory in " + path.name)
        # report checks that no two reviews claim the same registration.
        ledger["pairs"].extend(part["pairs"])
    return ledger


def measure(repo):
    ledger = read_ledger()
    wanted = {pair["id"].partition(":")[0] for pair in ledger["pairs"]}
    selected = {}

    def inputs():
        for path, blob, raw in original.sources(repo):
            if path in wanted and original.category(path) == "suite":
                selected[path] = raw.decode("utf8")
            yield path, blob, raw

    return report(original.inventory(inputs()), ledger, selected)


def display(data, all_files):
    print("Original", data["revision"])
    print(data["scope"])
    print("Node registrations {total}   paired {paired}   remaining {remaining}".format(**data["counts"]))
    print("Suite files", len(data["files"]), "  CLI ok() sites", data["inventory"]["cli_ok_sites"])
    if not all_files:
        print("Showing files with pairs. Use --all-files or --json for every file.")
    print("total\tpaired\tremaining\tfile")
    for path, suite in data["files"].items():
        if all_files or suite["counts"]["paired"]:
            print("{total}\t{paired}\t{remaining}".format(**suite["counts"]), path, sep="\t")
    for path, suite in data["files"].items():
        for row in suite["checks"]:
            e = row["evidence"]
            if e:
                print("\n", row["id"], "  ", row["title"], sep="")
                print("  JS", e["original_line"], e["assertion"])
                print("  Ink", e["candidate"], "line", e["candidate_line"], e["excerpt"])
                print("  Overlap", e["overlap"])
                print("  Remaining", e["residual"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--original", type=Path, default=REPO)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--all-files", action="store_true")
    args = parser.parse_args()
    try:
        data = measure(args.original)
    except (ValueError, OSError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    if args.json:
        json.dump(data, sys.stdout, sort_keys=True)
        print()
    else:
        display(data, args.all_files)


if __name__ == "__main__":
    main()
