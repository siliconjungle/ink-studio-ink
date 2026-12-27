"""Check all Studio Ink source files, including modules outside the test graph.

Run python3 scripts/check-library.py [--json]. Set INK to the compiler path.
This is a source check. The unit tests and render builds run in scripts/check.sh.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
IMPORT = re.compile(r'^\s*import\s+"([^"]+)"\s+as\s+\w+\s*;', re.MULTILINE)


def inventory():
    # The import scan only orders work. A file is counted as checked when
    # the compiler returns a matching source digest with a successful check.
    paths = sorted((ROOT / "src").rglob("*.ink"))
    if not paths:
        raise ValueError("No Ink library sources found")
    digests = {}
    imports = {}
    for path in paths:
        if path.is_symlink() or path.resolve() != path:
            raise ValueError(f"Unexpected source link {path}")
        body = path.read_bytes()
        digests[path] = hashlib.sha256(body).hexdigest()
        imports[path] = dependencies(path, body.decode("utf-8"))
    return digests, imports


def dependencies(path, text):
    return {(path.parent / name).resolve() for name in IMPORT.findall(text)
            if not name.startswith("std:")}


def unit_imports(imports):
    direct = set()
    for path in (ROOT / "tests").rglob("*.test.ink"):
        direct.update(dependencies(path, path.read_text(encoding="utf-8")))
    direct.intersection_update(imports)
    reachable = set()
    todo = list(direct)
    while todo:
        path = todo.pop()
        if path not in reachable:
            reachable.add(path)
            todo.extend(imports[path].intersection(imports))
    return direct, reachable


def run(compiler):
    digests, imports = inventory()
    direct, reachable = unit_imports(imports)
    checked = set()
    incoming = set().union(*imports.values())
    failures = {}
    runs = 0
    for path in sorted(digests, key=lambda p: (p in incoming, p)):
        if path in checked:
            continue
        runs += 1
        proc = subprocess.run([compiler, "check", str(path), "--json"], cwd=ROOT,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            result = json.loads(proc.stdout)
        except json.JSONDecodeError:
            result = {}
        if proc.returncode or result.get("ok") is not True:
            failures[str(path.relative_to(ROOT))] = (
                result.get("diagnostics") or proc.stderr.strip() or f"No successful receipt, exit {proc.returncode}")
            continue
        for source in result["sources"]:
            file = (ROOT / source["path"]).resolve()
            if file in digests and digests[file] == source.get("sha256"):
                checked.add(file)
        if path not in checked:
            failures[str(path.relative_to(ROOT))] = "No matching root digest in compiler receipt"

    current, _ = inventory()
    if current != digests:
        raise ValueError("Studio sources changed while the check was running. Check a stable revision.")
    return {
        "source_files": len(digests), "checked_sources": len(checked), "compiler_runs": runs,
        "direct_unit_imports": len(direct), "transitive_unit_imports_including_direct": len(reachable),
        "scope": "Compiler receipts and source imports only. No behavior or port-completion percentage.",
        "outside_unit_import_graph": sorted(str(p.relative_to(ROOT)) for p in digests.keys() - reachable),
        "failures": failures,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    result = run(os.environ.get("INK", "ink"))
    if args.json:
        print(json.dumps(result, indent=2))
    else:
        print("Source files checked", result["checked_sources"], "of", result["source_files"])
        print("Unit test imports", result["direct_unit_imports"], "direct and",
              result["transitive_unit_imports_including_direct"], "including dependencies")
        print(result["scope"])
        for name, issue in result["failures"].items():
            print(name, issue, file=sys.stderr)
    return int(bool(result["failures"]) or result["checked_sources"] != result["source_files"])


if __name__ == "__main__":
    sys.exit(main())
