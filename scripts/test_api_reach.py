"""Run python3 -B scripts/test_api_reach.py. No compiler or pinned checkout required."""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("studio_api_reach", Path(__file__).with_name("api_reach.py"))
reach = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reach)

MAPPING = """
KIT.direct implemented nested/math.add case.test_direct
KIT.helper implemented nested/math.add case.test_helper
KIT.gone partial nested/math.disjoint case.test_unrelated
KIT.manual partial nested/math.disjoint probe:case.run_extra
KIT.unlinked partial nested/math.add -
KIT.many partial nested/math.add,nested/math.disjoint case.test_direct,case.test_unrelated,probe:case.run_extra
KIT.state implemented nested/math.read,nested/math.store case.test_state
KIT.loop implemented nested/math.add case.test_cycle
KIT.other partial other.add -
"""


class CallPaths(unittest.TestCase):
    def write(self, name, text):
        file = self.root / name
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text, encoding="utf8")

    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.write("src/nested/math.ink", '''
module Math;
pub fn add<T>(n:T)->Bool {return true;}
pub fn disjoint()->Bool {return false;}
query read()->Bool reads(State) {return true;}
change store()->Bool writes(State) {return read();}
''')
        self.write("src/other.ink", '''
module Other;
pub fn add()->Bool {return false;}
''')
        self.write("src/indirect.ink", '''
module Indirect;
import "./nested/math.ink" as library;
fn inner()->Bool { return library.add<List<u32>>([3]); }
fn outer()->Bool {return inner();}
''')
        self.write("tests/case.test.ink", r'''
module Case;
import "../src/nested/math.ink" as op;
import "../src/other.ink" as different;
import "../src/indirect.ink" as bridge;
import "std:json" as json;
fn helper()->Bool { return bridge.outer(); }
fn sibling()->Bool { return op.disjoint(); }
fn a()->Bool { return b(); }
fn b()->Bool { return a() || op.add(4); }
fn test_cycle()->Bool { return a(); }
fn test_direct()->Bool { return helper() && op /* inline */ . add<u32>(2); }
pub fn test_helper()->Bool { return [1].map(fn(x)=>helper()).at_or(0,false); }
fn test_state()->Bool { return op.store(); }
fn test_unrelated()->Bool {
    // op.disjoint(); sibling();
    let note = "ignore \"; } op.disjoint();";
    /* nested /* { */ op.disjoint(); */
    return json.disjoint() || obj.op.disjoint() || obj.sibling();
}
fn run_extra()->Bool {return op.disjoint();}
graphics {
    fn test_shader_only()->Bool {return different.add();}
}
''')
        # Use exactly the declarations and row format accepted by coverage.py.
        public, evidence = reach.api.symbols(self.root)
        docs = {line.split()[0]: {} for line in MAPPING.splitlines() if line.strip()}
        docs["KIT.noMapping"] = {}
        self.rows = list(reach.api.audit(docs, public, evidence, MAPPING))
        self.data = reach.measure(self.rows, self.root)
        self.entries = {r["path"]: r for r in self.data["rows"]}

    def test_direct_beats_longer_path_and_keeps_namespaces(self):
        direct = self.entries["KIT.direct"]
        self.assertEqual(direct["status"], "direct")
        self.assertEqual(direct["links"][0]["paths"]["nested/math.add"],
                         ["tests/case.test.ink::test_direct", "src/nested/math.ink::add"])
        self.assertFalse(direct["gap"])
        self.assertEqual(self.entries["KIT.other"]["unreviewed_hits"], [])

    def test_local_helper_and_imported_non_pub_intermediates(self):
        entry = self.entries["KIT.helper"]
        self.assertEqual(entry["status"], "transitive_only")
        self.assertEqual(entry["links"][0]["paths"]["nested/math.add"],
                         ["tests/case.test.ink::test_helper", "tests/case.test.ink::helper",
                          "src/indirect.ink::outer", "src/indirect.ink::inner", "src/nested/math.ink::add"])

    def test_cycle_stops_and_state_targets_are_callable(self):
        self.assertEqual(self.entries["KIT.loop"]["status"], "transitive_only")
        state = self.entries["KIT.state"]
        self.assertEqual(state["status"], "direct")
        self.assertEqual(state["unreached"], [])
        self.assertEqual(state["links"][0]["paths"]["nested/math.read"][-2:],
                         ["src/nested/math.ink::store", "src/nested/math.ink::read"])

    def test_state_modifiers_preserve_local_paths(self):
        self.write("src/monitor.ink", '''
module Monitor;
pub adaptive fn weight() -> Bool { return true; }
adaptive query read() -> Bool reads(Input) { return weight(); }
pub learn change save() -> Bool writes(Input) { return read(); }
spec change signature() -> Bool writes(Input);
''')
        self.write("tests/watch.test.ink", '''
module Watch;
import "../src/monitor.ink" as op;
query test_query() -> Bool { return op.read(); }
change test_change() -> Bool { return op.save(); }
adaptive fn test_adaptive() -> Bool { return true; }
fn test_watch() -> Bool { return op.save(); }
''')
        edges, starts = reach.graph(self.root)
        start = ("tests/watch.test.ink", "test_watch")
        self.assertEqual({item for item in starts if item[0] == start[0]}, {start})
        path = "src/monitor.ink"
        self.assertEqual(reach.paths(edges, [start]), {start: None, (path, "save"): start,
                         (path, "read"): (path, "save"), (path, "weight"): (path, "read")})
        self.assertNotIn((path, "signature"), edges)

    def test_probes_helpers_and_graphics_are_not_implicit_tests(self):
        self.assertEqual(self.data["test_declarations"], 5)
        self.assertEqual(self.entries["KIT.gone"]["status"], "no_path")
        self.assertEqual(self.entries["KIT.manual"]["links"],
                         [dict(test="probe:case.run_extra", status="manual_probe", paths={})])
        self.assertEqual(self.entries["KIT.manual"]["status"], "probe_only")
        self.assertEqual(self.data["counts"]["probes_excluded"], 2)
        self.assertEqual(self.data["counts"]["probe_only"], 1)
        self.assertEqual(self.data["counts"]["no_link"], 2)
        missing = self.entries["KIT.unlinked"]
        self.assertEqual(missing["unreviewed_hits"], ["nested/math.add"])
        self.assertEqual(missing["status"], "no_link")
        self.assertEqual(self.data["unmapped"], 1)

    def test_partial_evidence_survives_aggregation_and_gap_filter(self):
        entry = self.entries["KIT.many"]
        self.assertEqual(entry["unreached"], ["nested/math.disjoint"])
        self.assertEqual(entry["status"], "direct")
        self.assertTrue(entry["gap"])
        self.assertEqual(self.data["counts"]["no_path"], 1)
        self.assertEqual(self.data["scopes"]["partial"]["no_path_links"], 2)
        gaps = reach.measure(reversed(self.rows), self.root, gaps=True)
        self.assertEqual(gaps["counts"], self.data["counts"])
        self.assertEqual([r["path"] for r in gaps["rows"]],
                         ["KIT.gone", "KIT.manual", "KIT.many", "KIT.other", "KIT.unlinked"])

    def test_a_working_sibling_link_cannot_hide_an_unrelated_test(self):
        row = dict(path="KIT.mixed", scope="implemented", implementations=["nested/math.add"],
                   evidence=["case.test_direct", "case.test_unrelated"])
        data = reach.measure([row], self.root, gaps=True)
        self.assertEqual(data["counts"]["no_path_links"], 1)
        self.assertEqual(data["rows"][0]["unreached"], [])
        self.assertEqual(data["rows"][0]["status"], "direct")
        # An explicitly excluded probe neither creates nor repairs a gap.
        row["evidence"][1] = "probe:case.run_extra"
        self.assertEqual(reach.measure([row], self.root, gaps=True)["rows"], [])

    def test_function_parameters_and_local_values_do_not_become_calls(self):
        imports, defs, _ = reach.parse("tests/n.test.ink", '''
import "../src/nested/math.ink" as m;
fn thunk(cb:fn()->Bool)->Bool {return cb();}
fn fake()->Bool {let local = fn()=>false; return local() || m.read == m.read;}
fn shadow(m:T)->Bool {return m.read();}
fn param()->Bool {return value.fold(fn(m,id)=>m.read(id),fn(e)=>false);}
fn restored()->Bool {return value.fold(fn(m)=>m.store(),fn(e)=>m.read());}
fn object()->Bool {return data.m.read() || data.read();}
''')
        self.assertEqual(imports, {"m": "src/nested/math.ink"})
        self.assertNotIn((None, "cb"), defs["thunk"])
        self.assertNotIn((None, "local"), defs["fake"])
        self.assertNotIn(("m", "read"), defs["fake"] | defs["shadow"])
        self.assertNotIn(("m", "read"), defs["param"] | defs["object"])
        self.assertNotIn(("m", "store"), defs["restored"])
        self.assertIn(("m", "read"), defs["restored"])

    def test_unresolved_import_fails_explicitly(self):
        self.write("tests/other.test.ink", 'import "../src/missing.ink" as miss;')
        with self.assertRaisesRegex(ValueError, "imports missing file"):
            reach.graph(self.root)
        self.write("tests/other.test.ink", 'import "../../outside.ink" as miss;')
        with self.assertRaisesRegex(ValueError, "escapes"):
            reach.graph(self.root)

    def test_cli_json_and_summary_are_deterministic(self):
        def command(*args):
            out = io.StringIO()
            with patch.object(sys, "argv", ["api_reach.py", "--prefix", "KIT", *args]), \
                    patch.object(reach.api, "ROOT", self.root), \
                    patch.object(reach.api, "report", return_value=dict(rows=self.rows, revision="fixture")) as audit, \
                    contextlib.redirect_stdout(out):
                reach.main()
            self.assertEqual(audit.call_args.args[1:], ("KIT",))
            return out.getvalue()

        a = command("--json")
        self.assertEqual(a, command("--json"))
        self.assertEqual(json.loads(a)["counts"], self.data["counts"])
        self.assertIn("no_path_links", command())
        self.assertIn("KIT.many", command("--gaps"))
        self.assertNotIn("KIT.direct", command("--gaps"))


if __name__ == "__main__":
    unittest.main()
