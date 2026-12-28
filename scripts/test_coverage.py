"""Run python3 -B scripts/test_coverage.py. The pinned check uses local Git objects."""
import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch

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
query read_tile() -> Image reads(Pixels) {
change paint_tile(p: Point) -> Unit writes(Pixels) {
fn hidden() -> Bool {
"""
        self.assertEqual(api.PUBLIC.findall(source), ["read_tile", "paint_tile"])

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
        code = api.NONCODE.sub(" ", """
// pub fn commented() {}
/* fn test_deleted()->Bool {return false;} */
pub fn active()->String {return "fn test_fake()->Bool {";}
fn test_wrong(x:u32)->Bool {return false;}
fn test_value()->u32 {return 0;}
fn test_good() -> Bool {return true;}
""")
        self.assertEqual(api.PUBLIC.findall(code), ["active"])
        self.assertEqual(api.BOOLEAN.findall(code), ["test_good"])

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


if __name__ == "__main__":
    unittest.main()
