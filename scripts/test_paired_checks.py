"""Run python3 -B scripts/test_paired_checks.py. No original tests run."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("studio_pairs", Path(__file__).with_name("paired_checks.py"))
pairs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pairs)

PATH = "tests/demo.test.js"
ASSERT = "assert.equal(answer(), 42)"
HEADER = "const test = require('node:test');\n"

INK = "fn test_demo()->Bool { return answer()==42; }"


class Ledgers(unittest.TestCase):
    def test_register_each_module_once_and_reject_other_versions(self):
        with tempfile.TemporaryDirectory() as temp:
            base = Path(temp) / "paired_checks.json"
            extra = Path(temp) / "paired_frame.json"
            data = dict(revision="revision", node_ids=3, pairs=["original"])
            base.write_text(json.dumps(data))
            extra.write_text(json.dumps(dict(data, pairs=["frame"])))
            self.assertEqual(pairs.read_ledger(base)["pairs"], ["original", "frame"])
            for change in (dict(node_ids=1), dict(revision="stale"), dict(pairs="invalid")):
                extra.write_text(json.dumps(dict(data, **change)))
                with self.assertRaises(ValueError):
                    pairs.read_ledger(base)


def original_line(body, index=0):
    text = HEADER + "test('answer', t => {" + body + "});\ntest('answer', () => {});"
    checks, issues, _ = pairs.original.registrations(PATH, "fake", text)
    if issues:
        raise AssertionError(issues)
    return pairs.assertion_line(pairs.original.Source(text), PATH, checks[index], ASSERT)


class Anchors(unittest.TestCase):
    def test_ordinary_and_explicit_loop(self):
        self.assertEqual(original_line(ASSERT + ";"), 2)
        self.assertEqual(original_line("for(const n of [1,2]){" + ASSERT + ";}"), 2)

        self.assertEqual(original_line("for(let i=0;i<40;i++){" + ASSERT + ";}"), 2)

    def test_wrong_registration_same_title(self):
        with self.assertRaises(ValueError):
            original_line(ASSERT + ";", 1)

    def test_reject_unrelated_js_text(self):
        for template in ['/* %s; */', 'const text="%s;";', 'function unused(){%s;}',
                         'const unused=()=>{%s;};', 'if(false){%s;}', 'for(const n of []){%s;}',
                         'for(let i=0;i<0;i++){%s;}', 'return; %s;', 'let other=%s;', 't.test("child",()=>{%s;});']:
            with self.subTest(template=template), self.assertRaises(ValueError):
                original_line(template % ASSERT)

    def test_ink_term_in_final_return(self):
        self.assertEqual(pairs.ink_line(INK, "test_demo", "answer()==42"), 1)
        with self.assertRaises(ValueError):
            pairs.ink_line(INK, "test_demo", "answer()")

    def test_reject_unrelated_ink_text(self):
        for body in ['/* answer()==42 */ return true;', 'let x=answer()==42; return true;',
                     'return true || answer()==42;', 'return false && answer()==42;',
                     'return answer()==42 || true;', 'return call(answer()==42);',
                     'return true; return answer()==42;', 'return true; } fn helper()->Bool {return answer()==42;']:
            with self.subTest(body=body), self.assertRaises(ValueError):
                pairs.ink_line("fn test_demo()->Bool {" + body + "}", "test_demo", "answer()==42")

    def test_reject_call_without_comparison(self):
        with self.assertRaises(ValueError):
            pairs.ink_line("fn test_demo()->Bool {return answer();}", "test_demo", "answer()")


class Inventory(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ledger = pairs.read_ledger()
        wanted = {p["id"].split(":")[0] for p in cls.ledger["pairs"]}
        cls.selected = {}

        def sources():
            for path, blob, raw in pairs.original.sources(pairs.REPO):
                if path in wanted:
                    cls.selected[path] = raw.decode("utf8")
                yield path, blob, raw

        cls.data = pairs.original.inventory(sources())

    def test_complete_denominator_and_each_anchor(self):
        result = pairs.report(self.data, self.ledger, self.selected)
        n = len(self.ledger["pairs"])
        self.assertGreater(n, 0)
        self.assertEqual(result["counts"], pairs.counts(6373, n))
        self.assertEqual(len(result["files"]), 1246)
        self.assertEqual(result["inventory"]["cli_ok_sites"], 190)
        for key in result["counts"]:
            self.assertEqual(result["counts"][key], sum(f["counts"][key] for f in result["files"].values()))
        self.assertTrue(any(file["counts"]["paired"] == 0 for file in result["files"].values()))

    def test_fail_closed(self):
        row = self.ledger["pairs"][0]
        for patch in [dict(node_ids=1), dict(revision="changed"), dict(pairs=[row, row]),
                      dict(pairs=[dict(row, id="unknown")]), dict(pairs=[dict(row, title="other")]),
                      dict(pairs=[dict(row, assertion="assert(false)")]), dict(pairs=[dict(row, residual=" ")]),
                      dict(pairs=[dict(row, candidate="tests/../bad.test.ink:test_demo")]),
                      dict(pairs=[dict(row, excerpt="old()==42")])]:
            with self.subTest(patch=patch), self.assertRaises(ValueError):
                pairs.report(self.data, dict(self.ledger, **patch), self.selected)


if __name__ == "__main__":
    unittest.main()
