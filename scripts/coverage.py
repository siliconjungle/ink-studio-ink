"""Audit the pinned Studio API against standalone Ink definitions.

python3 scripts/coverage.py --original /path/to/ink-studio
python3 scripts/coverage.py --prefix KIT.authoring --gaps
python3 scripts/coverage.py --json

Counts describe source mappings. This script neither runs tests nor infers parity.
"""
import argparse
from collections import Counter, defaultdict
import json
import os
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
REV = "ee23e527e767bd90a47edc8a817c6774dbfd7a83"
DOCS = "docs/reference"

# ## Source audit methodology
# - Count each documented `function` once. Namespace aliases have separate routes.
# - Group the same filtered rows by subsystem and originating `api-*.md` file.
# - Only reviewed rows link implementations. Exact names are discovery hints.
# - Evidence checks declarations only. Run the Ink tests separately.
#
# ## Reviewed mappings
# Add UTF-8 `scripts/coverage/*.txt` files using the same four columns as AUDIT.
# Each canonical path has one owner across all files. A trailing # starts a comment.
# Canonical path, scope, src/<stem>.ink symbols, tests/<stem>.test.ink symbols.
# Comma-separate multiple stem.function references. Use - for absent evidence.
# Prefix a zero-argument Bool comparison entry point with probe: (same test file convention).
# implemented means the operation exists under Ink types, partial means a subset
# or component kernel. Review the actual call and assertions before adding rows.
AUDIT = """
KIT.V.add implemented geometry_math.add reference_vectors.test_add_components
KIT.V.sub implemented geometry_math.sub reference_vectors.test_sub_order
KIT.V.mul implemented geometry_math.mul reference_vectors.test_mul_scalar_and_signed_zero
KIT.V.dot implemented geometry_math.dot reference_vectors.test_dot_mixed_signs
KIT.V.cross implemented geometry_math.cross reference_vectors.test_cross_handedness
KIT.V.len implemented geometry_math.len reference_vectors.test_len_scaled_hypot,reference_vectors.test_len_nonfinite_precedence,reference_vectors.test_len_binary64_limits
KIT.V.norm implemented geometry_math.norm geometry_math.test_opposing_turn,reference_vectors.test_norm_threshold_and_fallback,reference_vectors.test_norm_default_and_scaled,reference_vectors.test_norm_nonfinite_division,reference_vectors.test_norm_binary64_limits
KIT.V.lerp implemented geometry_math.lerp reference_vectors.test_lerp_extrapolation
KIT.V.mad implemented geometry_math.mad reference_vectors.test_mad_scales_second_operand
KIT.V.dist implemented geometry_math.dist reference_vectors.test_dist_scaled_differences,reference_vectors.test_dist_nonfinite_differences
KIT.V.perp implemented geometry_math.perp geometry_math.test_perp_axis_switch,geometry_math.test_perp_fallback,reference_vectors.test_perp_raw_axis_and_direction,reference_vectors.test_perp_small_cross_fallback

KIT.surface.facingColors.prepareDirection partial facing_colors.prepareDirection facing_colors.test_direction
KIT.surface.facingColors.shadeDirection implemented facing_colors.shadeDirection facing_colors.test_direction,facing_colors.test_signed_transition
KIT.surface.facingColors.prepare partial facing_colors.prepareFacing facing_colors.test_inherited_shift_and_zero_area
KIT.surface.facingColors.shade implemented facing_colors.shade,facing_colors.shadeInto facing_colors.test_inherited_shift_and_zero_area,facing_colors.test_explicit_output_survives_null_band
KIT.surface.facingColors.table partial facing_colors.table facing_colors.test_table_layout,facing_colors.test_null_and_unbound
KIT.surface.facingColors.pose partial facing_colors.pose,facing_colors.poseTable facing_colors.test_pose_releases_axes

KIT.authoring.assemblyReview.prepare partial portauthor_review.lighting,portauthor_review.named -
KIT.authoring.assemblyReview.plan partial portauthor_review.visible,portauthor_review.show -
KIT.authoring.assemblyReview.check partial portauthor_review.conflict -
KIT.authoring.assemblyStretch.plan partial portauthor_review.overLimit,portauthor_review.outsideLimit -
KIT.authoring.breakables.prepare partial portauthor_breaks.claims,portauthor_breaks.anchored -
KIT.authoring.breakables.bind partial portauthor_breaks.assign -
KIT.authoring.breakables.suggest partial portauthor_breaks.closest,portauthor_breaks.cluster -
KIT.authoring.brushRegions.prepare partial portauthor_regions.gridBudget,portauthor_regions.shape -
KIT.authoring.brushRegions.create partial portauthor_regions.distance,portauthor_regions.scatter -
KIT.authoring.prefabCombination.plan partial portauthor_variants.conflicts,portauthor_variants.redirect -
KIT.authoring.prefabVariant.plan partial portauthor_variants.conflicts -
KIT.authoring.prefabSourceEdit.plan partial portauthor_variants.nextRevision,portauthor_variants.override -
KIT.authoring.prefabReplacement.plan partial portauthor_variants.replacement,portauthor_variants.mergeAction -
"""


def documents(repo):
    def git(*args):
        return subprocess.check_output(["git", "-C", str(repo), *args],
                                       encoding="utf8", env=dict(os.environ, GIT_NO_LAZY_FETCH="1", GIT_ALLOW_PROTOCOL=""))
    tree = REV + ":" + DOCS
    names = sorted(n for n in git("ls-tree", "--name-only", tree).splitlines()
                   if n.startswith("api-") and n.endswith(".md"))
    if not names:
        raise ValueError("No API documents at " + tree)
    for name in names:
        yield name, git("show", tree + "/" + name)


def inventory(docs):
    members, aliases, functions = {}, {}, {}
    for name, body in docs:
        for line, row in enumerate(body.splitlines(), 1):
            if not row.startswith("| `"):
                continue
            location = f"{name}:{line}"
            match = re.match(r"\| `([^`]+)` \| (\w+) \| (.*?) \| ", row)
            if not match:
                raise ValueError(location + ": malformed row")
            path, kind, detail = match.groups()
            if path in members:
                raise ValueError(location + ": duplicate " + path)
            members[path] = kind
            if kind == "function":
                functions[path] = dict(signature=detail.strip("`"), reference=location)
            elif kind == "alias":
                target = re.fullmatch(r"`Alias of ([^`]+)`", detail)
                if not target:
                    raise ValueError(location + ": malformed alias")
                aliases[path] = target[1]
            elif kind not in {"namespace", "registry", "value", "accessor"}:
                raise ValueError(location + ": unknown kind " + kind)
    if not functions:
        raise ValueError("No function rows")
    return functions, aliases, expand(members, aliases)


def expand(members, aliases):
    # Include namespaces which themselves expose aliases. Keep empty aliases in
    # the original table even when they expose only constants.
    children = defaultdict(list)
    for path, kind in members.items():
        if kind in ("alias", "function"):
            parent = path.rpartition(".")[0]
            while parent:
                children[parent].append(path)
                parent = parent.rpartition(".")[0]

    routes = {}

    def visit(prefix, target, seen):
        if target in seen or members.get(target) != "namespace":
            raise ValueError("Cyclic or unresolved namespace alias " + prefix)
        for child in children[target]:
            path = prefix + child[len(target):]
            if child in aliases:
                visit(path, aliases[child], seen | {target})
            else:
                if path in routes or path in members:
                    raise ValueError("Ambiguous alias " + path)
                routes[path] = child

    for path, target in sorted(aliases.items()):
        visit(path, target, set())
    return routes


# Ignore quoted examples and commented-out declarations.
NONCODE = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"', re.S)
# State-backed APIs are exported as queries and changes by Ink. They are
# callable even though they do not have a 'pub fn' declaration.
PUBLIC = re.compile(r"^\s*(?:pub\s+fn|query|change)\s+(\w+)\s*(?:<[^>{}]*>)?\s*\(", re.M)
BOOLEAN = re.compile(r"^\s*(?:pub\s+)?fn\s+(\w+)\s*\(\s*\)\s*->\s*Bool\s*\{", re.M)


def symbols(root):
    exports = defaultdict(list)
    evidence = set()
    for file in sorted((root / "src").rglob("*.ink")):
        stem = file.relative_to(root / "src").with_suffix("").as_posix()
        for name in PUBLIC.findall(NONCODE.sub(" ", file.read_text(encoding="utf8"))):
            exports[name].append(stem + "." + name)
    for file in sorted((root / "tests").glob("*.test.ink")):
        stem = file.name[:-len(".test.ink")]
        code = NONCODE.sub(" ", file.read_text(encoding="utf8"))
        for name in BOOLEAN.findall(code):
            prefix = "" if name.startswith("test_") else "probe:"
            evidence.add(prefix + stem + "." + name)
    return exports, evidence


def mappings(directory):
    yield "AUDIT", AUDIT
    for file in sorted(directory.glob("*.txt")):
        yield file.name, file.read_text(encoding="utf8")


def reviewed_lines(sources):
    for name, body in sources:
        for number, line in enumerate(body.splitlines(), 1):
            fields = line.partition("#")[0].split()
            if fields:
                location = f"{name}:{number}"
                if len(fields) != 4:
                    raise ValueError(f"{location}: expected four mapping columns")
                yield location, fields


def audit(functions, exports, evidence, mapping):
    known = {ref for group in exports.values() for ref in group}
    reviewed = {}
    owners = {}
    sources = [("AUDIT", mapping)] if isinstance(mapping, str) else mapping
    for location, (path, scope, refs, checks) in reviewed_lines(sources):
        if path not in functions:
            raise ValueError(f"{location}: expected a canonical function, got {path}")
        if path in owners:
            raise ValueError(f"{location}: duplicate {path}, first mapped at {owners[path]}")
        if scope not in ("partial", "implemented"):
            raise ValueError(f"{location}: invalid scope {scope} for {path}")
        owners[path] = location
        refs = refs.split(",")
        checks = [] if checks == "-" else checks.split(",")
        for items, available in [(refs, known), (checks, evidence)]:
            if len(set(items)) != len(items) or not set(items) <= available:
                raise ValueError(f"{location}: duplicate or undefined reference for {path}: {items}")
        reviewed[path] = scope, refs, checks
    for path, doc in sorted(functions.items()):
        scope, refs, checks = reviewed.get(path, ("unmapped", [], []))
        matches = exports.get(path.split(".")[-1], []) if not refs else []
        yield dict(path=path, scope=scope, implementations=refs, evidence=checks,
                   name_matches=matches, **doc)


def subsystem(path):
    parts = path.split(".")
    if len(parts) > 1 and (parts[0] == "KIT" or parts[1].endswith("()")):
        return ".".join(parts[:2])
    return parts[0]


def counts(rows):
    scopes = Counter(row["scope"] for row in rows)
    return dict(functions=len(rows), implemented=scopes["implemented"], partial=scopes["partial"],
                unmapped=scopes["unmapped"], name_only=sum(bool(r["name_matches"]) for r in rows),
                with_evidence=sum(bool(r["evidence"]) for r in rows),
                mapped_without_evidence=sum(bool(r["implementations"]) and not r["evidence"] for r in rows))


def report(repo, prefix="", gaps=False):
    categories = {}

    def originals():
        for name, body in documents(repo):
            categories[name] = []
            yield name, body

    functions, aliases, routes = inventory(originals())
    exports, evidence = symbols(ROOT)
    rows = list(audit(functions, exports, evidence, mappings(ROOT / "scripts" / "coverage")))
    by_path = {r["path"]: r for r in rows}

    def wanted(path):
        return not prefix or path == prefix or path.startswith(prefix + ".")

    def include(row):
        return not gaps or row["scope"] != "implemented" or not row["evidence"]

    rows = [r for r in rows if wanted(r["path"]) and include(r)]
    groups = defaultdict(list)
    for row in rows:
        row["subsystem"] = subsystem(row["path"])
        groups[row["subsystem"]].append(row)
        categories[row["reference"].rsplit(":", 1)[0]].append(row)
    links = {p: target for p, target in sorted(routes.items())
             if wanted(p) and include(by_path[target])}
    return dict(revision=REV, counts=counts(rows),
                subsystems={key: counts(group) for key, group in sorted(groups.items())},
                documents={name: counts(group) for name, group in categories.items()},
                namespace_aliases={p: t for p, t in sorted(aliases.items()) if wanted(p)},
                callable_aliases=links, rows=rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sibling = ROOT.parent / "ink-studio"
    parser.add_argument("--original", type=Path,
                        default=sibling if sibling.is_dir() else ROOT.parent.parent / "ink-studio",
                        help="local Git repository containing the pinned revision")
    parser.add_argument("--json", action="store_true", help="include every row and alias")
    parser.add_argument("--prefix", default="", help="exact path or namespace, e.g. KIT.V")
    parser.add_argument("--gaps", action="store_true", help="list unmapped, partial and unevidenced paths")
    parser.add_argument("--list", action="store_true", help="list selected functions and callable aliases")
    args = parser.parse_args()
    try:
        data = report(args.original, args.prefix, args.gaps)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    if args.json:
        print(json.dumps(data, indent=2))
        return
    print("Original", REV, " / Source audit only. Evidence identifies definitions, not test outcomes.")
    print("Namespace aliases", len(data["namespace_aliases"]), " / Callable aliases", len(data["callable_aliases"]))
    print("Canonical counts. Name-only is a subset of unmapped. Evidence includes partials.")
    print("subsystem", *data["counts"], sep="\t")
    print("TOTAL", *data["counts"].values(), sep="\t")
    for key, stats in data["subsystems"].items():
        print(key, *stats.values(), sep="\t")
    if args.gaps or args.list:
        for row in data["rows"]:
            print(row["path"], row["scope"], ",".join(row["implementations"]) or "-",
                  ",".join(row["evidence"]) or "-", row["reference"], sep="\t")
        for alias, target in data["callable_aliases"].items():
            print(alias, "alias", target, sep="\t")


if __name__ == "__main__":
    main()
