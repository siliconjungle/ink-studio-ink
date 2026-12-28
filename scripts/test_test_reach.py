"""Run python3 -B scripts/test_test_reach.py. No compiler or generated output."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("studio_reach", Path(__file__).with_name("test_reach.py"))
reach = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reach)


class Declarations(unittest.TestCase):
    def test_comments_literals_and_top_level_bool_tests(self):
        body = r'''
        module Sample;
        /* import "no.ink" as x; /* } */ fn test_fake()->Bool { */
        // graphics { import "missing.ink" as k;
        import /* comment */ "../src/real.ink"
            as lib; import "std:json" as codec;
        pub fn test_ok ( /* none */ ) -> Bool {
            let t = "\"; } import \"ignore.ink\" as x; /*";
            if true { return true; }
            return false;
        }
        fn other()->Bool {return false;}
        fn test_num()->u32 {return 1;}
        fn test_seed(seed:u64)->Bool {return true;}
        fn test_next()->Bool{return true;} fn test_last()->Bool{return false;}
        '''
        self.assertEqual(reach.scan(body), (["../src/real.ink", "std:json"], False,
                                            ["test_ok", "test_next", "test_last"], 1))

    def test_malformed_input_does_not_silently_hide_imports(self):
        for body in ('import "missing.ink"', 'import no as x;', '/* open', '"open', 'fn f(){', '}'):
            with self.subTest(body=body), self.assertRaises(ValueError):
                reach.scan(body)

    def test_long_cycle(self):
        graph = {i: {(i + 1) % 2000} for i in range(2000)}
        self.assertEqual(reach.closure(graph, 0), set(graph))


class ImportGraph(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        (self.root / "tests").mkdir()
        self.write("src/unused.ink")

    def write(self, path, body=""):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(body, encoding="utf8")

    def command(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with patch.object(sys, "argv", ["test_reach.py", "--root", str(self.root), *args]), \
                contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            status = reach.main()
        return status, out.getvalue(), err.getvalue()

    def test_distinct_roots_cycles_duplicates_and_fixture_boundaries(self):
        self.write("src/nested/a.ink", 'import "../b.ink" as b;')
        self.write("src/b.ink", 'import "nested/a.ink" as a; import "std:json" as j;')
        self.write("src/a.ink", 'import "b.ink" as b;')
        self.write("src/fixture.ink", 'import "b.ink" as b;')
        self.write("src/special.ink")
        self.write("tests/helper.ink", 'import "../src/a.ink" as a; fn test_hidden()->Bool {}')
        self.write("tests/shader.ink", 'import "../src/fixture.ink" as s; graphics {fn test_x()->Bool {}}')
        self.write("tests/helper2.ink", 'import "../src/special.ink" as z;')
        self.write("tests/sub/ignored.test.ink", 'import "../../src/unused.ink" as u;')
        self.write("tests/one.test.ink", '''
            import "../src/./nested/a.ink" as a;
            import "../src/nested/a.ink" as again;
            import "helper.ink" as h; fn test_run()->Bool{} graphics {}
        ''')
        self.write("tests/two.test.ink", '''
            import "../src/b.ink" as b; import "std:json" as j;
            fn test_run()->Bool{} fn trace()->Bool{}
        ''')
        status, raw, err = self.command("--json")
        self.assertEqual((status, err), (0, ""))
        result = json.loads(raw)
        self.assertEqual(result["counts"], dict(source_files=6, test_files=5, bool_tests=2,
                                                 other_suite_bool_functions=1, non_suite_only=2, source_only=1))
        self.assertEqual(result["reach"]["suite"], dict(files=2, direct=2, indirect_only=1,
                                                        including_dependencies=3, outside=3))
        self.assertEqual(result["reach"]["shader"]["including_dependencies"], 3)
        self.assertEqual(result["reach"]["other"]["files"], 2)
        self.assertEqual(result["std_imports"], ["std:json"])
        nodes = result["modules"]
        self.assertEqual(nodes["src/nested/a.ink"]["suite"],
                         {"tests/one.test.ink": "direct", "tests/two.test.ink": "indirect"})
        self.assertEqual(nodes["src/a.ink"]["suite"], {"tests/one.test.ink": "indirect"})
        self.assertEqual(nodes["src/fixture.ink"]["suite"], {})
        self.assertEqual(nodes["src/fixture.ink"]["shader"], {"tests/shader.ink": "direct"})
        self.assertIsNone(nodes["src/nested/a.ink"]["gap"])
        self.assertEqual(nodes["src/a.ink"]["gap"], "indirect_only")
        self.assertEqual(nodes["src/fixture.ink"]["gap"], "non_suite_only")
        self.assertEqual(nodes["src/special.ink"]["gap"], "non_suite_only")
        self.assertEqual(nodes["src/unused.ink"]["gap"], "source_only")
        self.assertIn("No test execution", result["scope"])
        self.assertEqual(self.command("--json")[1], raw)

    def test_broken_paths_are_diagnosed_even_outside_the_suite_graph(self):
        self.write("tests/start.test.ink", r'''
            import "../src/unused.ink" as local;
            import "missing.ink" as no;
            import "../\u002e\u002e/src/unused.ink" as escape;
            import "/src/unused.ink" as absolute;
            import "..\\src\\unused.ink" as backslashes;
            import "../vendor/data.ink" as external;
        ''')
        self.write("src/unreached.ink", 'import "missing.ink" as no;')
        self.write("vendor/data.ink", "/* must not be opened")
        status, raw, err = self.command("--json")
        self.assertEqual((status, err), (1, ""))
        result = json.loads(raw)
        self.assertEqual(result["reach"]["suite"]["direct"], 1)
        self.assertEqual(len(result["problems"]), 6)
        self.assertEqual({x["reason"] for x in result["problems"]},
                         {"missing Ink file", "import escapes the project", "unsafe import path",
                          "outside src/**/*.ink and tests/*.ink"})
        self.assertEqual(self.command()[0], 1)

    def test_symlink_is_never_opened(self):
        self.write("outside.ink", "/* must not be opened")
        (self.root / "src/linked.ink").symlink_to(self.root / "outside.ink")
        with self.assertRaisesRegex(ValueError, "regular Ink file"):
            reach.measure(self.root)

    def test_empty_tests(self):
        result = reach.measure(self.root)
        self.assertEqual(result["reach"]["suite"]["files"], 0)
        self.assertEqual(result["counts"]["source_only"], 1)


class Studio(unittest.TestCase):
    def test_live_inventory(self):
        result = reach.measure()
        self.assertEqual(result["problems"], [])
        self.assertEqual(result["counts"]["source_files"], len(list((reach.ROOT / "src").rglob("*.ink"))))
        self.assertEqual(result["reach"]["suite"]["files"], len(list((reach.ROOT / "tests").glob("*.test.ink"))))
        self.assertEqual(result["modules"]["src/render_sampling.ink"]["shader"]["tests/render_sampling.ink"],
                         "direct")
        self.assertEqual(result["modules"]["src/physics_cloth.ink"]["suite"]["tests/physics_cloth.test.ink"],
                         "direct")
        self.assertEqual(result["counts"]["source_only"] + result["counts"]["non_suite_only"],
                         result["reach"]["suite"]["outside"])


if __name__ == "__main__":
    unittest.main()
