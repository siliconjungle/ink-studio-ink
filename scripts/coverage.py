"""Audit the pinned Studio API against standalone Ink definitions.

python3 scripts/coverage.py --original /path/to/ink-studio
python3 scripts/coverage.py --prefix KIT.authoring --gaps
python3 scripts/coverage.py --json
python3 scripts/coverage.py --ink-revision FULL_40_CHARACTER_SHA --json
python3 scripts/coverage.py --baseline previous-full-audit.json [--json | --list]

Counts describe source mappings. This script neither runs tests nor infers parity.
Use --baseline - to read a full --json report from stdin. Compare only audits
of the same original API. Raw Ink file hashes track edits independently of
reviewed declarations. File changes alone do not establish port progress.
"""
import argparse
import ast
from collections import Counter, defaultdict
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
REV = "ee23e527e767bd90a47edc8a817c6774dbfd7a83"
DOCS = "docs/reference"

# Share the top-level lexer with the test import audit. Nested graphics
# functions, quoted examples and block comments are not module operations.
spec = importlib.util.spec_from_file_location("studio_ink_headers", Path(__file__).with_name("test_reach.py"))
ink = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ink)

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


# Ink 4fb0057c core/src/syntax.rs accepts optional pub on queries and changes.
# src/packages/api.rs treats both as callable. Source imports can also reach
# plain fn helpers, but only explicit pub fn and state operations are eligible
# as public endpoints in this audit. A spec has no implementation.
PUBLIC = re.compile(r"^\s*(?:pub\s+(?:adaptive\s+)?fn|(?:pub\s+)?(?:(?:adaptive\s+)?query|(?:learn\s+)?change))"
                    r"\s+(?!test_)(\w+)\s*(?:<[^>{}]*>)?\s*\(", re.M)
BOOLEAN = re.compile(r"^\s*(?:pub\s+)?fn\s+(\w+)\s*\(\s*\)\s*->\s*Bool\s*\{", re.M)


def top_level(text, pattern):
    for words, delimiter in ink.headers(text):
        if delimiter == "{":
            match = pattern.match(" ".join(words) + " {")
            if match:
                yield match[1]


def collect_symbols(files, hashes):
    """Use the same declaration and raw byte rules for Git and disk inputs."""
    exports = defaultdict(list)
    evidence = set()
    for file, raw in files:
        if hashes is not None:
            hashes[file.as_posix()] = hashlib.sha256(raw).hexdigest()
        body = raw.decode("utf8")
        if file.parts[0] == "src":
            if file.name.endswith(".test.ink"):
                continue
            stem = file.relative_to("src").with_suffix("").as_posix()
            for name in top_level(body, PUBLIC):
                exports[name].append(stem + "." + name)
        elif file.name.endswith(".test.ink"):
            stem = file.name[:-len(".test.ink")]
            for name in top_level(body, BOOLEAN):
                prefix = "" if name.startswith("test_") else "probe:"
                evidence.add(prefix + stem + "." + name)
    return exports, evidence


def symbols(root, hashes=None):
    def files():
        for file in sorted((root / "src").rglob("*.ink")):
            yield file.relative_to(root), file.read_bytes()
        for file in sorted((root / "tests").glob("*.ink")):
            if hashes is not None or file.name.endswith(".test.ink"):
                yield file.relative_to(root), file.read_bytes()
    return collect_symbols(files(), hashes)


def committed_audit(raw):
    # AUDIT is data in the selected version of this script. Never import
    # or evaluate Python from the commit being inspected.
    try:
        module = ast.parse(raw, filename="scripts/coverage.py")
    except SyntaxError as error:
        raise ValueError("cannot parse committed scripts/coverage.py") from error
    values = [stmt.value for stmt in module.body if isinstance(stmt, ast.Assign)
              and any(isinstance(t, ast.Name) and t.id == "AUDIT" for t in stmt.targets)]
    assignments = [node for node in ast.walk(module)
                   if isinstance(node, ast.Name) and node.id == "AUDIT" and isinstance(node.ctx, ast.Store)]
    if (len(assignments) != 1 or len(values) != 1 or not isinstance(values[0], ast.Constant)
            or not isinstance(values[0].value, str)):
        raise ValueError("expected one committed AUDIT string in scripts/coverage.py")
    return values[0].value


def selected_blobs(tree):
    blobs = {}
    for entry in tree.split(b"\0"):
        if not entry:
            continue
        header, name = entry.split(b"\t", 1)
        mode, kind, oid = header.split()
        path = Path(name.decode("utf8"))
        if mode == b"040000" and kind == b"tree":
            continue
        if mode not in (b"100644", b"100755") or kind != b"blob":
            raise ValueError(f"unexpected symlink or non-file in committed inputs: {path}")
        if (path == Path("scripts/coverage.py") or
                (path.parent == Path("scripts/coverage") and path.name.endswith(".txt")) or
                ((path.parts[0] == "src" or path.parent == Path("tests")) and path.name.endswith(".ink"))):
            if path in blobs or not re.fullmatch(rb"[0-9a-f]{40}", oid):
                raise ValueError(f"invalid committed input: {path}")
            blobs[path] = oid
    if Path("scripts/coverage.py") not in blobs:
        raise ValueError("missing committed scripts/coverage.py")
    return sorted(blobs.items())


def read_blob(stream, oid):
    header = stream.readline().split()
    if len(header) != 3 or header[:2] != [oid, b"blob"] or not header[2].isdigit():
        raise ValueError("unexpected git cat-file response for " + oid.decode())
    size = int(header[2])
    raw = stream.read(size)
    if len(raw) != size or stream.read(1) != b"\n":
        raise ValueError("truncated git cat-file response for " + oid.decode())
    return raw


def committed_inputs(root, revision, hashes):
    if not re.fullmatch("[0-9a-fA-F]{40}", revision):
        raise ValueError("--ink-revision requires a full 40-character commit SHA")
    git = ["git", "-C", str(root)]
    env = dict(os.environ, GIT_NO_LAZY_FETCH="1", GIT_ALLOW_PROTOCOL="", GIT_NO_REPLACE_OBJECTS="1")
    revision = revision.lower()
    identity = subprocess.check_output(git + ["cat-file", "--batch-check=%(objectname) %(objecttype)"],
                                       input=revision.encode() + b"\n", env=env)
    if identity != revision.encode() + b" commit\n":
        raise ValueError("--ink-revision must name an available Ink commit")
    tree = subprocess.check_output(git + ["ls-tree", "-r", "-t", "-z", "--full-tree", revision,
                                          "--", "src", "tests", "scripts/coverage.py", "scripts/coverage"], env=env)
    entries = selected_blobs(tree)
    sources = []

    # Request and consume one object at a time. Filenames never enter the
    # batch protocol and Git attributes cannot rewrite the bytes.
    def files(batch):
        for path, oid in entries:
            batch.stdin.write(oid + b"\n")
            batch.stdin.flush()
            raw = read_blob(batch.stdout, oid)
            if path == Path("scripts/coverage.py"):
                sources.append(("AUDIT", committed_audit(raw)))
            elif path.parts[0] == "scripts":
                sources.append((path.name, raw.decode("utf8")))
            else:
                yield path, raw

    with subprocess.Popen(git + ["cat-file", "--batch"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, env=env) as batch:
        exports, evidence = collect_symbols(files(batch), hashes)
        batch.stdin.close()
        if batch.wait():
            raise ValueError("git cat-file failed while reading Ink revision")
    sources.sort(key=lambda row: (row[0] != "AUDIT", row[0]))
    return exports, evidence, sources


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


def report(repo, prefix="", gaps=False, ink_revision=None):
    categories = {}

    def originals():
        for name, body in documents(repo):
            categories[name] = []
            yield name, body

    functions, aliases, routes = inventory(originals())
    hashes = {}
    if ink_revision is None:
        exports, evidence = symbols(ROOT, hashes)
        sources = mappings(ROOT / "scripts" / "coverage")
    else:
        exports, evidence, sources = committed_inputs(ROOT, ink_revision, hashes)
    rows = list(audit(functions, exports, evidence, sources))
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
    metadata = {} if ink_revision is None else {"ink_revision": ink_revision.lower()}
    return dict(revision=REV, schema=2, filters=dict(prefix=prefix, gaps=gaps), **metadata,
                ink_files=dict(count=len(hashes), sha256=hashes), counts=counts(rows),
                subsystems={key: counts(group) for key, group in sorted(groups.items())},
                documents={name: counts(group) for name, group in categories.items()},
                namespace_aliases={p: t for p, t in sorted(aliases.items()) if wanted(p)},
                callable_aliases=links, rows=rows)


def read_baseline(name):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError("duplicate baseline JSON key " + key)
            result[key] = value
        return result

    if name == "-":
        return json.load(sys.stdin, object_pairs_hook=unique)
    with Path(name).open(encoding="utf8") as stream:
        return json.load(stream, object_pairs_hook=unique)


def linked_file(ref, test=False):
    stem, _, name = ref.removeprefix("probe:").rpartition(".")
    if (not stem or not name.isidentifier() or any(p in ("", ".", "..") for p in stem.split("/"))
            or ":" in stem or "\\" in stem or (test and "/" in stem)
            or ref.startswith("probe:") != (test and not name.startswith("test_"))):
        raise ValueError("invalid declaration reference " + ref)
    return "tests/" + stem + ".test.ink" if test else "src/" + stem + ".ink"


def checked_hashes(data):
    # Published pre-schema JSON contains neither selection metadata nor hashes.
    # Its complete row and alias sets are still checked against the current pin.
    if not any(k in data for k in ("schema", "filters", "ink_files")):
        return None
    if data.get("schema") != 2 or data.get("filters") != dict(prefix="", gaps=False):
        raise ValueError("baseline must be an unfiltered full coverage report")
    inventory = data.get("ink_files")
    hashes = inventory.get("sha256") if isinstance(inventory, dict) else None
    if not isinstance(hashes, dict) or inventory.get("count") != len(hashes):
        raise ValueError("incomplete Ink file inventory")
    for path, digest in hashes.items():
        if (not re.fullmatch(r"(src/.+|tests/[^/]+)\.ink", path)
                or any(p in ("", ".", "..") for p in path.split("/")) or "\\" in path
                or not isinstance(digest, str) or not re.fullmatch("[0-9a-f]{64}", digest)):
            raise ValueError("invalid Ink file hash for " + path)
    return hashes


def checked_rows(data, current):
    if not isinstance(data, dict) or data.get("revision") != REV:
        raise ValueError("incompatible original revision, expected " + REV)
    hashes = checked_hashes(data)
    for key in ("namespace_aliases", "callable_aliases"):
        aliases = data.get(key)
        if not isinstance(aliases, dict):
            raise ValueError("incompatible original alias table " + key)
        if aliases != current[key]:
            changed = sorted(p for p in aliases.keys() | current[key].keys()
                             if p not in aliases or p not in current[key] or aliases[p] != current[key][p])
            first = changed[0]
            raise ValueError(f"incompatible original alias table {key} ({len(changed)} differences, "
                             f"{first} changed from {aliases.get(first, '<absent>')} "
                             f"to {current[key].get(first, '<absent>')})")
    if not isinstance(data.get("rows"), list):
        raise ValueError("expected a full coverage JSON report with rows")
    index = {}
    groups = defaultdict(list)
    docs = {name: [] for name in current["documents"]}
    for row in data["rows"]:
        if not isinstance(row, dict) or not isinstance(row.get("path"), str):
            raise ValueError("incomplete baseline row")
        path = row["path"]
        if path in index:
            raise ValueError("duplicate coverage row " + path)
        index[path] = row
        for field in ("implementations", "evidence", "name_matches"):
            refs = row.get(field)
            if (not isinstance(refs, list) or not all(isinstance(x, str) for x in refs)
                    or len(refs) != len(set(refs))):
                raise ValueError(f"{path} missing or duplicate references in {field}")
            for ref in refs:
                file = linked_file(ref, field == "evidence")
                if hashes is not None and file not in hashes:
                    raise ValueError(f"{path} missing Ink file hash for {file}")
        scope = row.get("scope")
        if (scope not in ("implemented", "partial", "unmapped")
                or bool(row["implementations"]) != (scope != "unmapped")
                or (row["evidence"] and scope == "unmapped")
                or (row["name_matches"] and scope != "unmapped")):
            raise ValueError("invalid mapping scope or references for " + path)
        if (row.get("subsystem") != subsystem(path) or not isinstance(row.get("signature"), str)
                or not isinstance(row.get("reference"), str)):
            raise ValueError("incomplete canonical metadata for " + path)
        doc = row["reference"].rsplit(":", 1)[0]
        if doc not in docs:
            raise ValueError("incompatible original reference for " + path)
        groups[row["subsystem"]].append(row)
        docs[doc].append(row)
    if (counts(data["rows"]) != data.get("counts")
            or {k: counts(v) for k, v in groups.items()} != data.get("subsystems")
            or {k: counts(v) for k, v in docs.items()} != data.get("documents")):
        raise ValueError("incomplete or inconsistent coverage counts")
    return index, hashes


def file_changes(old, new):
    if old is None or new is None:
        return dict(available=False, reason="Pre-schema report has no Ink file hashes")
    return dict(available=True,
                added=sorted(new.keys() - old.keys()), removed=sorted(old.keys() - new.keys()),
                changed=sorted(p for p in old.keys() & new.keys() if old[p] != new[p]),
                stable_rows_with_file_edits=0)


def declarations(row):
    return dict(implementations=set(row["implementations"]),
                named_tests={x for x in row["evidence"] if not x.startswith("probe:")},
                probes={x for x in row["evidence"] if x.startswith("probe:")})


def compare(baseline, current):
    """Compare sets per canonical API path. Aliases and name hints never count."""
    new, new_hashes = checked_rows(current, current)
    old, old_hashes = checked_rows(baseline, current)
    if old.keys() != new.keys():
        raise ValueError(f"baseline has a different canonical path set ({len(new.keys() - old.keys())} missing, "
                         f"{len(old.keys() - new.keys())} extra), expected a full report")
    files = file_changes(old_hashes, new_hashes)
    edits = set(files.get("changed", ()))
    totals = dict.fromkeys(("mappings_added mappings_removed upgraded downgraded "
                            "implementations_added implementations_lost stable_scope_implementation_changes "
                            "named_tests_added named_tests_lost first_named_link last_named_link_lost "
                            "probes_added probes_lost").split(), 0)
    rows = []
    for path in sorted(new):
        before, after = old[path], new[path]
        if any(before[k] != after[k] for k in ("signature", "reference")):
            raise ValueError("incompatible original reference for " + path)
        a, b = before["scope"], after["scope"]
        transition = "unchanged"
        if a != b:
            if a == "unmapped":
                transition = "mappings_added"
            elif b == "unmapped":
                transition = "mappings_removed"
            else:
                transition = "upgraded" if b == "implemented" else "downgraded"
            totals[transition] += 1

        prev, now = declarations(before), declarations(after)
        delta = {}
        for field, refs in now.items():
            added, lost = sorted(refs - prev[field]), sorted(prev[field] - refs)
            if added or lost:
                delta[field] = dict(added=added, lost=lost)
                totals[field + "_added"] += len(added)
                totals[field + "_lost"] += len(lost)
        if a == b and "implementations" in delta:
            totals["stable_scope_implementation_changes"] += 1
        if bool(prev["named_tests"]) != bool(now["named_tests"]):
            totals["first_named_link" if now["named_tests"] else "last_named_link_lost"] += 1

        # A changed file may contain many untouched functions. Only show
        # direct file associations, never infer a function edit or execution.
        touched = sorted(edits.intersection(
            linked_file(ref, field != "implementations")
            for field in now for ref in now[field] | prev[field]
        )) if edits else []
        if touched and a == b and not delta:
            files["stable_rows_with_file_edits"] += 1
        if a != b or delta or touched:
            rows.append(dict(path=path, before=a, after=b, transition=transition,
                             changes=delta, changed_files=touched))
    totals["reclassified"] = totals["upgraded"] + totals["downgraded"]
    totals["scope_changed"] = totals["mappings_added"] + totals["mappings_removed"] + totals["reclassified"]
    return dict(note="Fixed canonical inventory. Links count per operation. File edits alone do not establish progress.",
                baseline_counts=baseline["counts"], counts=totals, files=files, rows=rows)


def show_comparison(result, detailed):
    c = result["counts"]
    print("Original", REV)
    print(result["note"])
    print("Mapping status changes", c["scope_changed"], "including", c["mappings_added"], "added,",
          c["mappings_removed"], "removed and", c["reclassified"], "reclassified",
          f"({c['upgraded']} upgraded, {c['downgraded']} downgraded)")
    print("Implementation declarations", c["implementations_added"], "added,", c["implementations_lost"],
          "lost,", c["stable_scope_implementation_changes"], "rows changed at the same status")
    print("Named test links", c["named_tests_added"], "added,", c["named_tests_lost"], "lost")
    print("Operations gaining a first named test", c["first_named_link"],
          "and losing their last", c["last_named_link_lost"])
    print("Manual probes", c["probes_added"], "added,", c["probes_lost"], "lost")
    files = result["files"]
    if files["available"]:
        print("Ink files", len(files["added"]), "added,", len(files["removed"]), "removed,",
              len(files["changed"]), "edited,", files["stable_rows_with_file_edits"], "unchanged rows linked to edits")
        if detailed:
            for kind in ("added", "removed", "changed"):
                for path in files[kind]:
                    print("file", kind, path, sep="\t")
    else:
        print("File comparison unavailable.", files["reason"])
    rows = result["rows"]
    if not detailed:
        # Show losses first so that a large batch of upgrades cannot hide them.
        alerts = [r for kind in ("downgraded", "mappings_removed", "upgraded")
                  for r in rows if r["transition"] == kind]
        rows = alerts[:12]
        if len(alerts) > len(rows):
            print("Showing", len(rows), "of", len(alerts), "reclassifications and losses. Use --list for all changes.")
    for row in rows:
        details = [json.dumps(row["changes"], sort_keys=True), ",".join(row["changed_files"])] if detailed else []
        print(row["path"], row["before"], "->", row["after"], *details, sep="\t")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sibling = ROOT.parent / "ink-studio"
    parser.add_argument("--original", type=Path,
                        default=sibling if sibling.is_dir() else ROOT.parent.parent / "ink-studio",
                        help="local Git repository containing the pinned revision")
    parser.add_argument("--json", action="store_true", help="include every row and alias")
    parser.add_argument("--ink-revision", metavar="FULL_40_CHARACTER_SHA",
                        help="read Ink sources, tests and mappings from a local commit instead of the worktree")
    parser.add_argument("--baseline", metavar="PATH", help="compare a prior unfiltered --json report (- for stdin)")
    parser.add_argument("--prefix", default="", help="exact path or namespace, e.g. KIT.V")
    parser.add_argument("--gaps", action="store_true", help="list unmapped, partial and unevidenced paths")
    parser.add_argument("--list", action="store_true", help="list functions and aliases or all comparison changes")
    args = parser.parse_args()
    if args.baseline is not None and (args.prefix or args.gaps):
        parser.error("--baseline requires an unfiltered audit, omit --prefix and --gaps")
    try:
        data = report(args.original, args.prefix, args.gaps, args.ink_revision)
        if args.baseline is not None:
            data["comparison"] = compare(read_baseline(args.baseline), data)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    if args.json:
        json.dump(data, sys.stdout, indent=2)
        print()
        return
    if args.ink_revision is not None:
        print("Ink commit", data["ink_revision"])
    if args.baseline is not None:
        show_comparison(data["comparison"], args.list)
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
