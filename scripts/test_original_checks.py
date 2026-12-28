"""Run python3 -B scripts/test_original_checks.py. No original code executes."""
import hashlib
import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("studio_original", Path(__file__).with_name("original_checks.py"))
checks = importlib.util.module_from_spec(spec)
spec.loader.exec_module(checks)

HEADER = "const test = require('node:test');\n"
LOCAL = checks.coverage.ROOT.parent / "ink-studio"
REPO = LOCAL if LOCAL.is_dir() else LOCAL.parent.parent / "ink-studio"


def scan(text):
    return checks.registrations("tests/check.test.js", "unreviewed", text)


class Recognition(unittest.TestCase):
    def test_comments_regex_and_templates_do_not_register(self):
        text = HEADER + r'''
        // test('skip', () => {});
        /* test("ignore", ()=>{}); */
        const re = /[{}'\]]test\(/gi;
        const line = `test('nested browser', () => { }) ${format(`inner ${3 + 1}`)}`;
        test('it\'s 🌧', async () => {
          const fake = "test('ignore', ()=>{})";
          if (/a[)]/.test(fake)) return 1 / 2;
        });
        '''
        rows, issues, _ = scan(text)
        self.assertEqual(issues, [])
        self.assertEqual([r["title"] for r in rows], ["it's 🌧"])

    def test_two_call_sites_can_share_a_title_and_line(self):
        rows, issues, _ = scan(HEADER + "test('repeat',()=>{}); test('repeat',()=>{});")
        self.assertFalse(issues)
        self.assertEqual(len(rows), 2)
        self.assertNotEqual(rows[0]["id"], rows[1]["id"])

    def test_options_and_subtest_are_distinct(self):
        rows, issues, sites = scan("""
        const assert = require('node:assert'), {test} = require('node:test');
        const optional = { skip: !enabled, timeout: 4000 };
        test('parent', optional, async t => {
          if (!ready) t.skip('unavailable');
          await t.test('child', {skip: !browser}, () => {});
        });
        """)
        self.assertFalse(issues)
        self.assertEqual(rows[0]["options"], dict(skip="!enabled", runtime_skip=True))
        self.assertEqual(rows[1]["parent"], rows[0]["id"])
        self.assertEqual(rows[1]["kind"], "nested")
        self.assertEqual(rows[1]["options"], dict(skip="!browser"))
        self.assertEqual(len(sites), 1)

    def test_unverified_loops_helpers_options_and_aliases_are_visible(self):
        for statement in (
            "for (const name of cases) test(name,()=>{});",
            "for (const x of [1,2]) {test('one',()=>{});}",
            "if (runtime) test('two',()=>{});",
            "function add(){test('three',()=>{});} add();",
            "test('four', settings(), ()=>{});",
            "test.only('five',()=>{});",
            "const register=test; register('six',()=>{});",
        ):
            with self.subTest(statement=statement):
                rows, issues, _ = scan(HEADER + statement)
                self.assertTrue(issues)
                self.assertEqual(rows, [])
        with self.assertRaises(ValueError):
            scan("const run = require('node:test'); run('x',()=>{});")
        rows, issues, _ = scan(HEADER + "test('outer', t=>{for (const n of set) {t.test('inner',()=>{});}});")
        self.assertEqual([row["title"] for row in rows], ["outer"])
        self.assertTrue(issues)

    def test_syntax_validation_rejects_invalid_and_never_runs_bodies(self):
        checks.check_syntax({"check.js": b"throw new Error('must not execute');"})
        with self.assertRaisesRegex(ValueError, "broken.js"):
            checks.check_syntax({"ok.js": b"const x = 1;", "broken.js": b"const x = ;"})

    def test_cli_sites_are_not_expanded(self):
        rows = checks.selftest("ok('name', 1); for (const i of rows) {ok('case '+i, yes);} obj.ok('n', yes);")
        self.assertEqual(rows[0]["title"], "name")
        self.assertEqual(rows[1]["expression"], "'case '+i")
        self.assertEqual(len(rows), 2)

    def test_runner_glob(self):
        self.assertEqual(checks.category("tests/name.test.js"), "suite")
        for path in ("tests/sub/name.test.js", "tests/input.json", "tests/.hidden.test.js",
                     "tests/lib.js", "elsewhere/extra.spec.mjs"):
            self.assertEqual(checks.category(path), "outside")
        self.assertIsNone(checks.category("src/example.js"))


@unittest.skipUnless(REPO.is_dir(), "pinned sibling checkout unavailable")
class Pinned(unittest.TestCase):
    def test_source_manifest_and_reviewed_expansions(self):
        starts, hashes, tables = {}, {}, {}

        def supplied():
            for path, blob, raw in checks.sources(REPO):
                self.assertEqual(hashlib.sha1(b"blob %d\0" % len(raw) + raw).hexdigest(), blob)
                hashes[path] = hashlib.sha256(raw).hexdigest()
                if checks.category(path) == "suite":
                    # Independent layout invariant of this pin, used only as a
                    # cross-check of all the lexically resolved literal starts.
                    starts[path] = [n for n, line in enumerate(raw.splitlines(), 1) if line.startswith(b"test(")]
                if any(known == blob for known, _ in checks.TABLES):
                    tables[path] = raw.decode()
                yield path, blob, raw

        result = checks.inventory(supplied())
        self.assertFalse(result["unparsed"])
        actual = {**result["suites"], **result["outside"], **result["runner"]}
        self.assertEqual({p: row["sha256"] for p, row in actual.items()}, hashes)
        self.assertEqual(result["counts"], dict(suite_files=1246, outside_files=4, unparsed_files=0,
                         literal=6336, table_sites=5, table_cases=36, top_level=6372, nested=1,
                         node_ids=6373, distinct_titles=6373, skip_options=262, runtime_skip_sites=4,
                         cli_ok_sites=190, cli_literal_titles=187))
        self.assertEqual(sum(bool(r["options"].get("runtime_skip")) for suite in result["suites"].values()
                             for r in suite["checks"]), 2)
        for path, suite in result["suites"].items():
            self.assertEqual(starts[path], [int(r["id"].rsplit(":", 2)[1]) for r in suite["checks"]
                                            if r["kind"] == "literal"], path)

        # Check every hand-reviewed expansion against the fixture's table.
        self.assertEqual(len(tables), 3)
        for path, text in tables.items():
            source = checks.Source(text)
            for (blob, line), (var, expected) in checks.TABLES.items():
                if blob != result["suites"][path]["blob"]:
                    continue
                if var in ("kind", "id"):
                    w = source.words
                    key = "cases" if var == "kind" else "ids"
                    pos = next(i+3 for i in range(len(w)) if w[i:i+3] == ["const", key, "="])
                    self.assertEqual([w[a].strip("'") for a, _ in source.parts(pos)], expected)
                else:
                    self.assertIn("[" + ", ".join(expected) + "]", text.splitlines()[line-2])
                row_ids = [r["id"] for r in result["suites"][path]["checks"] if r["kind"] == "table"]
                self.assertEqual(sum(f":{line}:" in item for item in row_ids), len(expected))


if __name__ == "__main__":
    unittest.main()
