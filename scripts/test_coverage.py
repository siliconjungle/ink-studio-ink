"""Run python3 -B scripts/test_coverage.py. The pinned check uses local Git objects."""
import contextlib
import copy
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import mock_open, patch

# Avoid the unrelated Python coverage package when discovered from another cwd.
spec = importlib.util.spec_from_file_location("studio_api", Path(__file__).with_name("coverage.py"))
api = importlib.util.module_from_spec(spec)
spec.loader.exec_module(api)

ROWS = """| `KIT.one` | namespace |  |  |
| `KIT.one.run` | function | `(a = {})` |  |
| `KIT.one.x` | value | `42` |  |
| `KIT.one.child` | alias | `Alias of KIT.two` |  |
| `KIT.two` | namespace |  |  |
| `KIT.two.run` | function | `(b)` |  |
| `node.one` | alias | `Alias of KIT.one` |  |
"""


class Coverage(unittest.TestCase):
    def test_document_calls(self):
        source = """
query read_tile() -> Image reads(Pixels) { return tile; }
change paint_tile(p: Point) -> Unit writes(Pixels) { }
fn hidden() -> Bool { return true; }
"""
        self.assertEqual(list(api.top_level(source, api.PUBLIC)), ["read_tile", "paint_tile"])

    def test_state_operations_are_source_endpoints_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "src").mkdir()
            (root / "tests").mkdir()
            (root / "src/drawing.ink").write_text('''
module Drawing;
private state Canvas: Bool = true;
pub query visible() -> Bool reads(Canvas) { return true; }
pub change clear() -> Unit writes(Canvas) {}
adaptive query monitor() -> Bool reads(Canvas) { return true; }
pub learn change update() -> Unit writes(Canvas) {}
pub adaptive fn weight() -> Bool { return true; }
pub /* explicit */ fn colour<T>(x:T) -> T { return x; }
fn local() -> String { return "} query inside() { "; }
spec query signature() -> Bool reads(Canvas);
spec change abstract_clear() -> Unit writes(Canvas);
// pub query stale() -> Bool { return true; }
/* nested /* comment */ change stale() -> Unit {} */
graphics { fn shader() -> Bool { return true; } }
pub fn test_fixture() -> Bool { return true; }
query test_debug() -> Bool { return false; }
''', encoding="utf8")
            (root / "src/private.test.ink").write_text("query fixture() -> Unit {}", encoding="utf8")
            (root / "tests/drawing.test.ink").write_text('''
query test_query() -> Bool { return true; }
change test_change() -> Bool { return false; }
graphics { fn test_shader() -> Bool { return true; } }
pub fn test_pencil() -> Bool { return true; }
fn test_seeded(seed:u64) -> Bool { return true; }
fn observation() -> Bool { return false; }
''', encoding="utf8")
            (root / "tests/manual.ink").write_text("fn test_other() -> Bool {}", encoding="utf8")
            hashes = {}
            public, evidence = api.symbols(root, hashes)
            self.assertEqual(public, {name: ["drawing." + name] for name in
                                      ("visible", "clear", "monitor", "update", "weight", "colour")})
            self.assertEqual(evidence, {"drawing.test_pencil", "probe:drawing.observation"})
            self.assertEqual(set(hashes), {"src/private.test.ink", "src/drawing.ink",
                                           "tests/drawing.test.ink", "tests/manual.ink"})

    def test_aliases(self):
        paths, aliases, routes = api.inventory([("sample", ROWS)])
        self.assertEqual(paths["KIT.one.run"], dict(signature="(a = {})", reference="sample:2"))
        self.assertEqual(len(paths), 2)
        self.assertEqual(len(aliases), 2)
        self.assertEqual(routes, {"node.one.run": "KIT.one.run",
                                  "node.one.child.run": "KIT.two.run",
                                  "KIT.one.child.run": "KIT.two.run"})
        self.assertEqual(api.subsystem("node.createSceneEditor().apply"), "node.createSceneEditor()")

    def test_bad_reference(self):
        for body in [ROWS * 2, ROWS.replace("Alias of KIT.two", "Alias of KIT.one"),
                     ROWS.replace("Alias of KIT.two", "Alias of lost")]:
            with self.assertRaises(ValueError):
                api.inventory([("broken", body)])

    def test_name_is_not_evidence(self):
        paths, _, _ = api.inventory([("sample", ROWS)])
        exports = {"run": ["a.run", "b.run"]}
        checks = {"b.test_run", "probe:b.trace"}
        mapping = "KIT.one.run partial b.run b.test_run,probe:b.trace"
        rows = list(api.audit(paths, exports, checks, mapping))
        self.assertEqual(rows[1]["name_matches"], exports["run"])
        self.assertEqual(api.counts(rows), dict(functions=2, implemented=0, partial=1, unmapped=1,
                                                name_only=1, with_evidence=1, mapped_without_evidence=0))
        for bad in ["KIT.one.run implemented a.run missing.test_run",
                    "KIT.one.run partial c.run -", "node.one.run implemented a.run -",
                    mapping + "\n" + mapping]:
            with self.assertRaises(ValueError):
                list(api.audit(paths, exports, checks, bad))

    def test_additive_files(self):
        paths, _, _ = api.inventory([("sample", ROWS)])
        starter = "KIT.one.run partial a.run -"
        other = "KIT.two.run implemented b.run b.test_run # café"
        directory = Path("coverage")
        files = [directory / "z.txt", directory / "a.txt"]
        with patch.object(api, "AUDIT", starter), patch.object(Path, "glob", return_value=files) as glob, \
                patch.object(Path, "read_text", side_effect=[other, "# empty"]) as read:
            sources = list(api.mappings(directory))
            self.assertEqual(sources, [("AUDIT", starter), ("a.txt", other), ("z.txt", "# empty")])
            glob.assert_called_once_with("*.txt")
            read.assert_called_with(encoding="utf8")
        rows = list(api.audit(paths, {"run": ["a.run", "b.run"]}, {"b.test_run"}, sources))
        self.assertEqual([r["scope"] for r in rows], ["partial", "implemented"])
        with patch.object(Path, "glob", return_value=[]):
            self.assertEqual(list(api.mappings(directory)), [("AUDIT", api.AUDIT)])

    def test_cross_file_validation(self):
        paths, _, _ = api.inventory([("sample", ROWS)])
        row = "KIT.one.run partial a.run -"
        for bad, reason in [(row, "first mapped at first.txt:1"),
                            ("node.one.run partial a.run -", "canonical function"),
                            ("KIT.none partial a.run -", "canonical function"),
                            ("KIT.two.run partial missing.run -", "undefined reference"),
                            ("KIT.two.run partial a.run", "four mapping columns")]:
            sources = [("first.txt", row), ("next.txt", "# note\n" + bad)]
            with self.assertRaisesRegex(ValueError, "next.txt:2: .*" + reason):
                list(api.audit(paths, {"run": ["a.run"]}, set(), sources))

    def test_document_filters(self):
        docs = [("api-one.md", ROWS), ("api-empty.md", "")]
        with patch.object(api, "documents", return_value=docs), patch.object(api, "symbols", return_value=({}, set())), \
                patch.object(api, "mappings", return_value=[]):
            result = api.report(None, prefix="KIT.two")
        self.assertEqual(result["documents"]["api-one.md"], result["counts"])
        self.assertEqual(result["counts"]["functions"], 1)
        self.assertEqual(result["documents"]["api-empty.md"], api.counts([]))

    def test_ink_declarations(self):
        code = """
// pub fn commented() {}
/* fn test_deleted()->Bool {return false;} */
pub fn active()->String {return "fn test_fake()->Bool {";}
fn test_wrong(x:u32)->Bool {return false;}
fn test_value()->u32 {return 0;}
fn test_good() -> Bool {return true;}
"""
        self.assertEqual(list(api.top_level(code, api.PUBLIC)), ["active"])
        self.assertEqual(list(api.top_level(code, api.BOOLEAN)), ["test_good"])

    def test_pixel_document_actions(self):
        source = (api.ROOT / "src/pixel_document.ink").read_text(encoding="utf8")
        public = set(api.top_level(source, api.PUBLIC))
        for kind, example in (("query", "pixel_edit_links"), ("change", "observe_pixel_edit")):
            declarations = {words[1] for words, end in api.ink.headers(source)
                            if end == "{" and words[:1] == [kind]}
            self.assertIn(example, declarations)
            self.assertFalse(declarations - public)
        self.assertNotIn("snapshot_editor", public)

    def test_pinned_inventory_and_audit(self):
        repo = api.ROOT.parent / "ink-studio"
        if not repo.is_dir():
            repo = api.ROOT.parent.parent / "ink-studio"
        if not repo.is_dir():
            self.skipTest("No local original repository")
        result = api.report(repo)
        self.assertEqual(result["counts"]["functions"], 5698)
        self.assertEqual(len(result["namespace_aliases"]), 560)
        self.assertEqual(len(result["callable_aliases"]), 418)
        self.assertEqual(result["callable_aliases"]["toolkit.FacingColors.shade"],
                         "KIT.surface.facingColors.shade")
        self.assertEqual(sum(x["functions"] for x in result["subsystems"].values()), 5698)
        for field, count in result["counts"].items():
            self.assertEqual(sum(x[field] for x in result["documents"].values()), count)
        self.assertIn("api-kit-a-f.md", result["documents"])
        self.assertEqual(result["rows"], sorted(result["rows"], key=lambda r: r["path"]))
        self.assertGreater(result["counts"]["with_evidence"], 0)
        by_path = {row["path"]: row for row in result["rows"]}
        for path, action in (
                ("node.createPixelEditor().apply", "observe_pixel_edit"),
                ("node.createPixelEditor().apply", "pixel_edit_links"),
                ("KIT.pixelSelectionTransforms.capture", "copy_pixel_editor_selection"),
                ("KIT.pixelSelectionTransforms.stage", "paint_pixel_editor"),
                ("KIT.pixelInspection.document", "inspect_pixel_command"),
                ("KIT.pixelLayerStack.image", "rasterize_pixel_editor")):
            with self.subTest(path=path, action=action):
                self.assertIn("pixel_document." + action, by_path[path]["implementations"])


class CommittedInputs(unittest.TestCase):
    sha = "ab" * 20

    def test_invalid_revision_and_object_type(self):
        for name in ("HEAD", self.sha[:12], self.sha + "^", "g" * 40, "1" * 39 + "\n"):
            with self.subTest(name=name), patch.object(api.subprocess, "check_output") as git:
                with self.assertRaisesRegex(ValueError, "40-character"):
                    api.committed_inputs(api.ROOT, name, {})
                git.assert_not_called()
        for kind in ("blob", "tree", "tag", "missing"):
            output = f"{self.sha} {kind}\n".encode()
            with self.subTest(kind=kind), patch.object(api.subprocess, "check_output", return_value=output):
                with self.assertRaisesRegex(ValueError, "available Ink commit"):
                    api.committed_inputs(api.ROOT, self.sha, {})

    def test_unsafe_tree_or_bad_batch(self):
        for path in ("scripts/coverage.py", "scripts/coverage", "scripts/coverage/a.txt",
                     "src", "src/nested", "src/a.ink", "tests/a.test.ink"):
            with self.subTest(path=path), self.assertRaisesRegex(ValueError, "symlink"):
                api.selected_blobs(f"120000 blob {self.sha}\t{path}\0".encode())
        with self.assertRaisesRegex(ValueError, "missing committed"):
            api.selected_blobs(b"")
        for reply in ("missing", "0" * 40 + " blob 0\n\n", self.sha + " blob 5\na\n"):
            with self.assertRaisesRegex(ValueError, "cat-file"):
                api.read_blob(io.BytesIO(reply.encode()), self.sha.encode())
        for code in (b"AUDIT = load()", b"AUDIT = ''\nAUDIT += 'other'", b"x = 1"):
            with self.assertRaisesRegex(ValueError, "AUDIT"):
                api.committed_audit(code)

    def test_revision_cli_reads_only_selected_blobs(self):
        # Model a Git tree and the batch protocol in memory. The live script
        # and files must never supply missing symbols or replace these bytes.
        files = {
            "scripts/coverage.py": b"raise RuntimeError()\nAUDIT = 'KIT.one.run implemented sub/a.run a.test_run'\n",
            "scripts/coverage/z.txt": b"KIT.two.run partial sub/a.run probe:a.trace",
            "src/sub/a.ink": b"pub fn run()->Bool {return true;}\r\n",
            "src/hidden.test.ink": b"pub fn other()->Bool {return true;}",
            "tests/a.test.ink": b"fn test_run()->Bool {return true;}\nfn trace()->Bool {return true;}",
            "tests/fixture.ink": b"fn helper()->Bool {return false;}",
        }
        listing = b"040000 tree " + self.sha.encode() + b"\tsrc\0"
        requests = replies = b""
        for i, path in enumerate(sorted(files, key=Path), 1):
            oid = f"{i:040x}".encode()
            raw = files[path]
            listing += b"100644 blob " + oid + b"\t" + path.encode() + b"\0"
            requests += oid + b"\n"
            replies += oid + b" blob %d\n" % len(raw) + raw + b"\n"
        for name in ("scripts/coverage/sub/z.txt", "tests/more/z.ink", "src/data.dat"):
            listing += b"100644 blob " + self.sha.encode() + b"\t" + name.encode() + b"\0"
        stream = io.StringIO()
        argv = ["coverage.py", "--ink-revision", self.sha.upper(), "--json"]
        with patch.object(api.sys, "argv", argv), contextlib.redirect_stdout(stream), \
                patch.object(api, "documents", return_value=[("api-test.md", ROWS)]), \
                patch.object(api, "AUDIT", "invalid disk mapping"), \
                patch.object(api, "symbols", side_effect=AssertionError("read worktree")), \
                patch.object(api, "mappings", side_effect=AssertionError("read worktree")), \
                patch.object(api.subprocess, "check_output", side_effect=[self.sha.encode() + b" commit\n", listing]), \
                patch.object(api.subprocess, "Popen") as process:
            batch = process.return_value.__enter__.return_value
            batch.wait.return_value = 0
            batch.stdout = io.BytesIO(replies)
            api.main()
            self.assertEqual(process.call_args.args[0][-2:], ["cat-file", "--batch"])
            self.assertEqual(b"".join(c.args[0] for c in batch.stdin.write.call_args_list), requests)
        result = json.loads(stream.getvalue())
        self.assertEqual(result["ink_revision"], self.sha)
        self.assertEqual(result["revision"], api.REV)
        self.assertEqual([row["evidence"] for row in result["rows"]], [["a.test_run"], ["probe:a.trace"]])
        self.assertEqual(result["ink_files"]["sha256"], {
            path: hashlib.sha256(raw).hexdigest() for path, raw in files.items() if path.endswith(".ink")
        })
        baseline = copy.deepcopy(result)
        del baseline["ink_revision"]
        self.assertEqual(api.compare(baseline, result)["rows"], [])
        self.assertEqual(api.compare(result, baseline)["rows"], [])


class Comparison(unittest.TestCase):
    old = """
KIT.demo.up partial mod.b mod.test_a
KIT.demo.down implemented mod.a mod.test_b
KIT.demo.remove partial mod.a mod.test_a
KIT.demo.swap implemented mod.a,mod.b mod.test_a,probe:mod.trace
KIT.demo.same implemented mod.a,mod.b mod.test_a,mod.test_b
"""
    new = """
KIT.demo.up implemented mod.b mod.test_a
KIT.demo.down partial mod.a mod.test_b
KIT.demo.add implemented mod.a mod.test_a
KIT.demo.swap implemented mod.b,mod.c mod.test_b
KIT.demo.same implemented mod.b,mod.a mod.test_b,mod.test_a
"""

    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        (self.root / "src").mkdir()
        (self.root / "tests").mkdir()
        (self.root / "src/mod.ink").write_text("".join(
            f"pub fn {name}()->Bool {{return true;}}\n" for name in "abc"), encoding="utf8")
        (self.root / "tests/mod.test.ink").write_text("".join(
            f"fn {name}()->Bool {{return true;}}\n" for name in ("test_a", "test_b", "trace")), encoding="utf8")
        self.doc = "| `KIT.demo` | namespace |  |  |\n"
        self.doc += "".join(f"| `KIT.demo.{key}` | function | `()` |  |\n"
                            for key in ("up", "down", "add", "remove", "swap", "same"))
        self.doc += "| `node.demo` | alias | `Alias of KIT.demo` |  |\n"

    def report(self, mapping, **options):
        with patch.object(api, "ROOT", self.root), patch.object(api, "AUDIT", mapping), \
                patch.object(api, "documents", return_value=[("api-demo.md", self.doc), ("api-empty.md", "")]):
            return api.report(None, **options)

    def test_mapping_status_evidence_and_declaration_changes_are_independent(self):
        delta = api.compare(self.report(self.old), self.report(self.new))
        self.assertEqual(delta["counts"], dict(
            mappings_added=1, mappings_removed=1, upgraded=1, downgraded=1, reclassified=2,
            scope_changed=4, implementations_added=2, implementations_lost=2,
            stable_scope_implementation_changes=1, named_tests_added=2, named_tests_lost=2,
            first_named_link=1, last_named_link_lost=1, probes_added=0, probes_lost=1))
        rows = {r["path"]: r for r in delta["rows"]}
        self.assertNotIn("KIT.demo.same", rows)
        self.assertEqual(rows["KIT.demo.down"]["transition"], "downgraded")
        self.assertEqual(rows["KIT.demo.swap"]["changes"],
                         dict(implementations=dict(added=["mod.c"], lost=["mod.a"]),
                              named_tests=dict(added=["mod.test_b"], lost=["mod.test_a"]),
                              probes=dict(added=[], lost=["probe:mod.trace"])))
        self.assertEqual(delta["files"]["changed"], [])

    def test_probes_do_not_replace_named_links(self):
        before = self.report("KIT.demo.up implemented mod.a mod.test_a")
        after = self.report("KIT.demo.up implemented mod.a probe:mod.trace")
        self.assertEqual(before["counts"], after["counts"])
        counts = api.compare(before, after)["counts"]
        self.assertEqual((counts["last_named_link_lost"], counts["probes_added"], counts["scope_changed"]),
                         (1, 1, 0))

    def test_raw_file_edits_keep_stable_mapping_status(self):
        unlinked = self.root / "src/old.ink"
        unlinked.write_text("// old\n", encoding="utf8")
        before = self.report(self.old)
        unlinked.unlink()
        (self.root / "tests/fixture.ink").write_text("fn test_unlisted()->Bool {return true;}", encoding="utf8")
        for file in ["src/mod.ink", "tests/mod.test.ink"]:
            path = self.root / file
            path.write_bytes(path.read_bytes().replace(b"\n", b"\r\n"))
        after = self.report(self.old)
        delta = api.compare(before, after)
        self.assertFalse(any(delta["counts"].values()))
        self.assertEqual(delta["files"], dict(available=True, added=["tests/fixture.ink"],
                                               removed=["src/old.ink"], changed=["src/mod.ink", "tests/mod.test.ink"],
                                               stable_rows_with_file_edits=5))
        self.assertTrue(all(r["changed_files"] == delta["files"]["changed"] for r in delta["rows"]))

    def test_published_format_has_unknown_file_changes(self):
        before = self.report(self.old)
        for field in ("ink_files", "schema", "filters"):
            del before[field]
        with patch.object(Path, "open", mock_open(read_data=json.dumps(before))) as opened:
            loaded = api.read_baseline("previous.json")
            opened.assert_called_once_with(encoding="utf8")
        delta = api.compare(loaded, self.report(self.new))
        self.assertFalse(delta["files"]["available"])
        self.assertEqual(delta["counts"]["scope_changed"], 4)

    def test_limits_alerts_without_burying_downgrades(self):
        delta = api.compare(self.report(self.old), self.report(self.new))
        upgrade = next(row for row in delta["rows"] if row["transition"] == "upgraded")
        delta["rows"][:0] = [dict(upgrade, path=f"KIT.demo.added{x}") for x in range(18)]
        summary = io.StringIO()
        with contextlib.redirect_stdout(summary):
            api.show_comparison(delta, False)
        self.assertIn("Showing 12 of 21", summary.getvalue())
        self.assertIn("KIT.demo.down", summary.getvalue())
        self.assertIn("KIT.demo.remove", summary.getvalue())
        self.assertEqual(len(delta["rows"]), 23)

    def test_incompatible_and_incomplete_baselines(self):
        now = self.report(self.new)
        for mutation, reason in [
            (lambda d: d.update(revision="other"), "revision"),
            (lambda d: d["rows"].append(d["rows"][0]), "duplicate coverage"),
            (lambda d: d["rows"].pop(), "incomplete"),
            (lambda d: d["rows"][0].update(path="KIT.demo.fake"), "canonical path set"),
            (lambda d: d["rows"][0].update(signature="new"), "reference"),
            (lambda d: d["rows"][0].update(subsystem="KIT.other"), "metadata"),
            (lambda d: d["rows"][0].update(scope="unmapped"), "scope"),
            (lambda d: d["rows"][0].pop("evidence"), "references"),
            (lambda d: d["rows"][0]["implementations"].append("mod.a"), "duplicate references"),
            (lambda d: d["counts"].update(implemented=0), "counts"),
            (lambda d: d["documents"].pop("api-empty.md"), "counts"),
            (lambda d: d["subsystems"].clear(), "counts"),
            (lambda d: d["namespace_aliases"].clear(), "alias table"),
            (lambda d: d["callable_aliases"].update({"node.demo.add": "KIT.demo.down"}), "alias table"),
            (lambda d: d["ink_files"]["sha256"].update({"src/mod.ink": "bad"}), "invalid Ink"),
            (lambda d: d["ink_files"]["sha256"].clear(), "incomplete Ink"),
        ]:
            with self.subTest(reason=reason), self.assertRaisesRegex(ValueError, reason):
                prior = copy.deepcopy(now)
                mutation(prior)
                api.compare(prior, now)
        for filtered in (dict(prefix="KIT.demo"), dict(gaps=True)):
            with self.assertRaisesRegex(ValueError, "unfiltered"):
                api.compare(self.report(self.old, **filtered), now)
        with patch.object(api.sys, "stdin", io.StringIO('{"rows": [], "rows": []}')), \
                self.assertRaisesRegex(ValueError, "duplicate baseline JSON key"):
            api.read_baseline("-")

    def test_cli_allows_reusing_full_json_and_calls_out_losses(self):
        def command(*args):
            output = io.StringIO()
            baseline = json.dumps(self.report(self.old))
            with patch.object(api, "report", return_value=self.report(self.new)), \
                    patch.object(api.sys, "argv", ["coverage.py", "--baseline", "-", *args]), \
                    patch.object(api.sys, "stdin", io.StringIO(baseline)), \
                    contextlib.redirect_stdout(output):
                api.main()
            return output.getvalue()

        summary = command()
        self.assertIn("KIT.demo.down\timplemented\t->\tpartial", summary)
        self.assertIn("KIT.demo.remove\tpartial\t->\tunmapped", summary)
        self.assertNotIn("KIT.demo.swap", summary)
        self.assertIn("KIT.demo.swap", command("--list"))
        loaded = json.loads(command("--json"))
        self.assertEqual(loaded["comparison"]["counts"]["downgraded"], 1)
        self.assertEqual(api.compare(loaded, self.report(self.new))["rows"], [])
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            command("--gaps")


if __name__ == "__main__":
    unittest.main()
