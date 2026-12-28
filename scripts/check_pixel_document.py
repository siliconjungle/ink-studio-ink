"""Replay the pinned Studio editor decisions against real Ink state actions.

Run python3 -B scripts/check_pixel_document.py --ink /path/to/ink [--json]
One dev process owns the journal. No compiler products or reports are written.
The pure *.test.ink cases cover rendering and mask computations separately.

To regenerate the expectations, use createPixelEditor(DOCUMENT, {historyLimit: 3})
from the Studio revision below. Wrap each labelled group in begin and commit.
Pass apply a front-frame patch with describe().revision and the operation.
Save the wand mask to selections, capture a brush and copySelection, then
paint the shape. Group the paste at [2,3] and move by [1,0] in one draft.
Compare previewChanges, sample, inspect, stamp and history after each group.
Undo and redo through each empty stack, undo twice, branch with a fill and
cancel a tentative shape. The second revision in a group is its final cursor.
The checkpoint case uses dev reset to clear every state table, then stages
the selected source and its undo entry from their saved snapshots. It tests
the native checkpoint contract independently of any host session storage.
For Layout, change the blue swatch, add a guide, hold the front cel in the
back frame, draw into the shared cel and pad the canvas in one transaction.
The last two resets isolate a sliced tilemap and a still Workshop stamp.
Use tests/pixel-tilemap-editing.test.js with the badge key below. Compare
tilemapRaster, tilemapNeighborhood and slice. The stamp adapter uses the
slot order from tests/pixel-stamps.test.js with the native generated frame
name and duration. Compare stamp() before and after one pencil stroke.

JSON steps count action invocations from one. Each checks the commit decision
and version. Assertions count explicit comparisons of data and editor results
separately. Pure JSON assembly calls do not count as state actions.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "src" / "pixel_document.ink"
ORIGINAL = "ee23e527e767bd90a47edc8a817c6774dbfd7a83"

# tests/pixel-selections.test.js, the wand and named selection cases.
# The document and patch key order match cli/pixel-art.js createEditor.
DOCUMENT = {
    "format": "ink-studio/pixel-art", "version": 2, "width": 8, "height": 6, "pixelAspect": [1, 1],
    "palette": {"rust": "#b53129", "alias": "#b53129", "near": "#bb3129", "blue": "#243b6a"},
    "layers": [{"id": "ink"}, {"id": "top"}],
    "frames": [
        {"id": "front", "durationMs": 100, "cels": {
            "ink": {"id": "drawing", "marks": [
                {"swatch": "rust", "at": [1, 1]}, {"swatch": "alias", "at": [2, 1]},
                {"swatch": "rust", "at": [5, 1]}, {"swatch": "near", "at": [6, 1]},
                {"swatch": "rust", "at": [3, 2]}, {"swatch": "rust", "at": [1, 2]},
                {"swatch": "rust", "at": [2, 2]}, {"alpha": 0, "runs": [[2, 1, 1]]},
                {"alpha": 128, "runs": [[2, 2, 1]]},
            ]},
            "top": {"marks": [{"swatch": "blue", "at": [2, 1]}]},
        }},
        {"id": "back", "durationMs": 100, "cels": {}},
    ],
}
WAND = {"type": "wand", "at": [1, 1], "connected": False}
SAVE = {"id": "rust-islands", "layer": "ink", "query": WAND}
RECALL = {"type": "recall", "id": "rust-islands"}
SHAPE = {"tool": "shape", "shape": {"type": "rect", "rect": [0, 0, 8, 6]},
         "swatch": "blue", "layer": "ink", "selection": "rust-islands"}
FILL = {"tool": "fill", "at": [5, 1], "swatch": "blue", "layer": "ink", "selection": "rust-islands"}
RUNS = [[1, 1, 2], [1, 5, 1], [2, 3, 1]]
# Revision strings are host inputs observed via editor.describe().revision.
# Ink restores and checks them. It does not compute the original fingerprint.
START = "58fe122aa3c953a4ae4da4000ae16c5c50ef1218ce285b21b50334f63c893e8d"
PICKED = "07c7d5a440a02c67002c1757448e5b23fe8fe7cbca876f2ffc836b6ac7e87d6f"
PAINTED = "58c9f806dbfc19bb6be6fced08876ddab10897f478595fde1d677aabac9ae0b5"
FILLED = "a23e43dc1bc81e340ab6b7c6f14e1f3b69e4e4b7f9c86de198ef8d7896652f76"
DRAFT = "3c7ccb63f6ca886d39e7f44e7f81ded058ad652e99da096697980c11f229a949"
NONE = {"None": None}


def equal(actual, expected, label):
    if actual != expected or type(actual) is not type(expected):
        raise AssertionError(f"{label} expected {expected!r}, received {actual!r}")


def decode(v):
    """Unpack std:json values inside typed results from the Ink CLI."""
    if isinstance(v, list):
        return [decode(i) for i in v]
    if not isinstance(v, dict):
        return v
    if v.keys() != {"payload"}:
        return {k: decode(i) for k, i in v.items()}
    payload = v["payload"]
    for tag in range(5):
        if "Ok" in payload:
            if tag == 0:
                return None
            item = payload["Ok"]["item0"]
            return json.loads(item) if tag == 2 else decode(item)
        payload = payload["Err"]
    return {row["key"]: decode(row["value"]) for row in payload["item0"]}


class Editor:
    def __init__(self, process):
        self.process = process
        self.version = 0
        self.session = 1
        self.steps = []
        self.assertions = 0
        self.identity = self.read("startup")["identity"]

    def check(self, actual, expected, label):
        equal(actual, expected, label)
        self.assertions += 1

    def summary(self):
        names = sorted({step["action"] for step in self.steps})
        return {"format": 1, "result": "passed", "reference": ORIGINAL,
                "source": SOURCE.relative_to(ROOT).as_posix(),
                "source_sha256": hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
                "module_identity": self.identity,
                "driver_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
                "actions": names, "action_count": len(names), "sessions": self.session,
                "commits": sum(step["committed"] for step in self.steps),
                "step_count": len(self.steps), "steps": self.steps,
                "assertions": self.assertions, "protocol_assertions": 2 * len(self.steps)}

    def read(self, entry):
        raw = self.process.stdout.readline()
        if not raw:
            raise RuntimeError(f"Ink exited during {entry}")
        response = json.loads(raw)
        if not response["ok"]:
            raise RuntimeError(f"{entry} failed with {response['diagnostic']}")
        return response["result"]

    def send(self, name, args):
        print(json.dumps({"op": "call", "entry": name, "arguments": args}, separators=(",", ":")),
              file=self.process.stdin, flush=True)
        return self.read(name)

    def reset(self):
        print('{"op":"reset"}', file=self.process.stdin, flush=True)
        response = self.read("reset")
        self.check(response["identity"], self.identity, "unchanged checked module")
        self.check(response["replayed"], 0, "no state replay")
        self.version = 0
        self.session += 1

    def data(self, value):
        # Use the public JSON constructor to build the native input encoding.
        if isinstance(value, list):
            kind, values, keys = 4, value, []
        elif isinstance(value, dict):
            kind, values, keys = 5, list(value.values()), list(value)
        else:
            kind = {type(None): 0, bool: 1, int: 2, float: 2, str: 3}[type(value)]
            values, keys = [], []
        args = [kind, str(value) if kind in (2, 3) else "", value is True,
                [self.data(v) for v in values], keys]
        return self.send("pixel_json_value", args)["value"]

    def call(self, name, *args, change=False, error=False):
        self.steps.append({"step": len(self.steps) + 1, "session": self.session, "action": name,
                           "kind": "change" if change else "query", "rejected": error})
        outcome = self.send(name, args)
        equal(outcome["committed"], change and not error, name + " commit")
        if outcome["committed"]:
            self.version += 1
        equal(outcome["version"], self.version, name + " version")
        self.steps[-1].update(version=self.version, committed=outcome["committed"])
        result = decode(outcome["result"])
        if error:
            if not isinstance(result, dict) or result.keys() != {"Err"}:
                raise AssertionError(f"{name} expected a rejected operation, received {result!r}")
            return result["Err"]
        if isinstance(result, dict) and result.keys() == {"Err"}:
            raise AssertionError(f"{name} returned {result['Err']!r}")
        return result["Ok"] if isinstance(result, dict) and result.keys() == {"Ok"} else result

    def edit(self, name, *args, **kwargs):
        return self.call(name, *args, change=True, **kwargs)

    def select(self, query, *, frame=None, layer=None, cel=None, error=False):
        scope = [NONE if key is None else {"Some": key} for key in (frame, layer, cel)]
        return self.edit("select_pixel_editor", [self.data(query)], self.data({}), [], *scope, error=error)

    def paint(self, operation, *, error=False):
        return self.edit("paint_pixel_editor", self.data(operation), [], [], [], [], {"Some": "front"},
                         NONE, error=error)

    def history(self, revision, receipt, undo, redo=(), *, pending=False):
        journal = self.call("pixel_journal")
        self.check(journal["cursor"], {"revision": revision, "legacy": "", "receipt": receipt}, "cursor")
        self.check(journal["pending"], pending, "draft")
        self.check(journal["undo"], list(undo), "undo order")
        self.check(journal["redo"], list(redo), "redo order")
        self.check(self.call("describe_pixel_command_document")["revision"], revision, "art revision")

    def accept(self, revision, receipt):
        self.edit("accept_pixel_edit", revision, receipt)

    def commit(self, revision, receipt):
        self.accept(revision, receipt)
        self.check(self.edit("commit_pixel_edit"), True, "changed draft")


GRID = {"width": 8, "height": 6}
PICK = "Select paint"
PAINT = "Paint rust"
MOVE = "Paste and move"
ISLAND = "Fill island"
PASTED = "f2a295de7ccc8f927b358794338e82d77c01c5c34e762e3d562a8799cb6730bf"
MOVED = "65f4500b5bab1023c8631eed07665c6ff10b0a4c624646910cab6644b31b106c"
SWATCHES = [{"id": key, "color": color} for key, color in DOCUMENT["palette"].items()]
ISLANDS = [9, 10, 13, 19]
PASTE_SITES = [26, 27, 30, 36]
MOVE_SITES = [27, 28, 31, 37]


def open_editor(e):
    e.check(e.edit("load_pixel_editor", e.data(DOCUMENT), [], [], []), GRID, "loaded grid")
    e.edit("start_pixel_journal", START, "", 3)
    e.history(START, 0, [])
    e.check(e.call("pixel_editor_grid"), GRID, "grid")
    e.check(e.call("pixel_editor_metadata"), DOCUMENT, "source")
    e.check(e.call("pixel_editor_palette"), {"format": "ink-studio/pixel-palette", "version": 1,
          "swatches": SWATCHES, "ramps": []}, "palette identity")
    timeline = e.call("timeline_pixel_editor")
    e.check([(f["id"], f["startMs"], f["endMs"]) for f in timeline["frames"]],
          [("front", 0, 100), ("back", 100, 200)], "frame times")
    e.check([layer["cells"][0]["cel"] for layer in timeline["layers"]],
          ["drawing", "front/top"], "cel names")
    e.check(timeline["layers"][0]["cells"][1], {"frame": "back", "state": "empty", "cel": None},
          "empty back frame")
    as_cel = {"type": "wand", "at": [1, 1]}
    e.check(e.select(as_cel)["words"], [512, 0], "the top cel covers the alias")
    e.check(e.select(as_cel, cel="drawing")["words"], [1536, 0], "raw adjacent aliases")
    e.check(e.select({**WAND, "tolerance": 6}, layer="ink")["words"], [550400, 0], "near colour")
    e.check(e.select(WAND, layer="ink", cel="drawing", error=True),
          "Select from the composite, a layer or a cel", "ambiguous target")
    e.check(e.select(WAND, layer="ink"), {"frame": "front", "grid": GRID, "words": [534016, 0]},
          "wand islands")


def pick_islands(e):
    patch = {"id": "pick-rust", "revision": START, "frame": "front", "destination": "selections",
             "operation": SAVE}
    resolved = e.call("resolve_pixel_edit", e.data(patch))
    e.check(resolved, {"cel": NONE, "conflict": None, "destination": "selections", "direct": False,
                     "frame": "front", "kind": "selections"}, "selection destination")
    e.edit("begin_pixel_edit", PICK)
    e.edit("observe_pixel_preview")
    report = e.edit("save_pixel_editor_selection", e.data(SAVE), [e.data(WAND)], [], {"Some": "front"})
    e.check(report, {"frame": "front", "selection": "rust-islands", "tool": "wand",
                   "pixelCount": 4, "runs": RUNS}, "saved selection")
    e.check(e.call("pixel_preview_diff", 8, True)["pixelCount"], 0, "selection does not paint")
    e.commit(PICKED, 1)
    e.history(PICKED, 1, [PICK])
    e.check(e.call("snapshot_pixel_editor")["positions"], [ISLANDS], "saved drawing indices")
    e.check(e.select(RECALL)["words"], [534016, 0], "recalled mask")
    options = e.data({"selection": "rust-islands", "layer": "ink"})
    brush = e.call("capture_pixel_editor_brush", options, [])
    clip = e.call("copy_pixel_editor_selection", options)
    for obj, hole in [(brush, -1), (clip, -3)]:
        e.check([obj["width"], obj["height"]], [5, 2], "tight selection bounds")
        e.check(obj["palette"], SWATCHES[:2], "same colour retains distinct slots")
        e.check(obj["slots"], [0, 1, hole, hole, 0, hole, hole, 0, hole, hole], "captured mask")
    e.check(brush["anchor"], [2, 0], "brush anchor")
    e.check(brush["settings"], {"angle": 0, "size": [5, 2], "swatch": {"mode": "original"}}, "brush")
    e.check(clip["origin"], [1, 1], "clipboard origin")
    e.check(clip.pop("alpha"), [], "default opacity")
    # Transfer this actual capture using the portable v2 clipboard convention.
    return {"format": "ink-studio/pixel-clipboard", "version": 2, **clip,
            "slots": [None if slot == -3 else slot for slot in clip["slots"]]}


def restore_selection(e):
    layout = e.call("pixel_checkpoint_layout")
    e.check(layout["limit"], 3, "checkpoint limit")
    e.check([entry["label"] for entry in layout["past"]], [PICK], "retained entries")
    current = e.call("snapshot_pixel_checkpoint", 0)
    prior = e.call("snapshot_pixel_checkpoint", layout["past"][0]["id"])
    e.check(current["snapshot"]["positions"], [ISLANDS], "checkpoint selection")
    e.check(prior["snapshot"]["document"], DOCUMENT, "undo source")
    e.reset()
    e.check(e.call("pixel_editor_grid"), {"width": 0, "height": 0}, "fresh runtime grid")
    # Stage the active edition first, then the past editions in order.
    for identity, edition in enumerate((current, prior), 1):
        snapshot, cursor = edition["snapshot"], edition["cursor"]
        e.check(snapshot["edits"], [], "no pending raster patches in this checkpoint")
        e.edit("load_pixel_editor", e.data(snapshot["document"]), snapshot["positions"], [], [])
        e.edit("stage_pixel_checkpoint", identity, cursor["revision"], cursor["legacy"], cursor["receipt"])
    grid = e.edit("restore_pixel_checkpoint", layout["revision"], layout["limit"], [PICK], [], NONE)
    e.check(grid, GRID, "restored grid")
    e.history(PICKED, 1, [PICK])
    e.check(e.call("snapshot_pixel_editor"), current["snapshot"], "restored named selection")
    e.check(e.edit("travel_pixel_history", False), True, "restored undo")
    e.check(e.call("snapshot_pixel_editor"), prior["snapshot"], "restored previous edition")
    e.check(e.edit("travel_pixel_history", True), True, "restored redo")
    e.check(e.select(RECALL)["words"], [534016, 0], "restored selection cache")


def paint_islands(e):
    e.edit("begin_pixel_edit", PAINT)
    e.edit("observe_pixel_preview")
    e.edit("observe_pixel_edit")
    report = e.paint(SHAPE)
    e.check((report["pixelCount"], report["runs"], report["shape"]), (4, RUNS, {"Some": "rect"}),
          "shape clipped to the saved selection")
    e.check(e.call("pixel_edit_links"), NONE, "unshared drawing")
    draft = e.call("pixel_draft_diff", 8, False)
    visible = e.call("pixel_preview_diff", 8, False)
    e.check(draft["changes"], visible, "whole draft versus single operation")
    e.check(visible["pixelCount"], 3, "one changed pixel stays behind the top cel")
    e.check([row["site"]["at"] for row in visible["pixels"]], [[1, 1], [5, 1], [3, 2]], "visible sites")
    exact = e.call("pixel_preview_diff", 8, True)["exact"]["cells"]
    covered = [row for row in exact if row["layer"] == "ink" and row["site"]["at"] == [2, 1]]
    e.check(len(covered), 1, "hidden edit")
    e.check([covered[0][side]["Some"]["location"]["swatch"] for side in ("before", "after")],
          ["alias", "blue"], "hidden alias change")
    e.commit(PAINTED, 2)
    e.history(PAINTED, 2, [PICK, PAINT])
    options = e.data({"mode": "layer", "layer": "ink"})
    for point, swatch in [([5, 1], "blue"), ([6, 1], "near")]:
        sample = e.call("sample_pixel_editor", e.data(point), options)
        e.check(sample["swatch"], swatch, "paint boundary")
        e.check(sample["color"], DOCUMENT["palette"][swatch], "sampled pigment")
    inspected = e.call("inspect_pixel_command", e.data([1, 1]), e.data({}))
    e.check(inspected["document"]["palette"]["method"], "authored-index", "inspection method")
    e.check(inspected["document"]["palette"]["swatch"]["index"], 3, "painted slot")
    e.check([layer["fields"]["status"] for layer in inspected["layers"]], ["paint", "empty"],
          "inspection layers")
    stamp = e.call("export_pixel_command_stamp", e.data({"layer": "ink"}))["raster"]
    e.check(stamp["slots"][9:20], [3, 3, -1, -1, 3, 2, -1, -1, 0, 0, 3], "stamp slots")
    e.check(stamp["alpha"][17:19], [0, 128], "invisible and translucent paint retained")
    deck = e.call("export_pixel_command_layer_deck")
    e.check(deck["frames"][0]["cels"][0]["raster"], stamp, "first layer in deck")
    e.check(e.call("snapshot_pixel_editor")["edits"][0]["marks"][0]["runs"], RUNS, "persisted shape")


def paste_move(e, clipboard):
    # Two successful operations in one undo entry, despite a rejected first attempt.
    e.edit("begin_pixel_edit", MOVE)
    e.check(e.edit("begin_pixel_edit", "nested", error=True),
          "A document transaction is already active", "nested begin")
    for redo, name in [(False, "undo"), (True, "redo")]:
        e.check(e.edit("travel_pixel_history", redo, error=True),
              "Finish the active transaction before " + name, "pending " + name)
    paste = {"tool": "paste", "layer": "ink", "clipboard": clipboard, "transform": {"at": [2, 3]},
             "resultSelection": "more"}
    bad = {**clipboard, "slots": [2, *clipboard["slots"][1:]]}
    before = e.call("snapshot_pixel_editor")
    failure = e.paint({**paste, "clipboard": bad}, error=True)
    e.check([failure["code"], failure["message"]], ["invalid-edit", "Invalid indexed pixel clipboard"],
          "invalid palette index")
    e.check(e.call("snapshot_pixel_editor"), before, "aborted paste")
    report = e.paint(paste)
    e.check(report["pixelCount"], 4, "pasted sites")
    e.check(report["runs"], [[3, 2, 2], [3, 6, 1], [4, 4, 1]], "paste")
    e.check(report["transform"]["Some"]["bounds"], [2, 3, 5, 2], "paste bounds")
    e.accept(PASTED, 3)
    e.history(PASTED, 3, [PICK, PAINT], pending=True)
    move = {"tool": "transform", "layer": "ink", "selection": "more", "transform": {"offset": [1, 0]},
            "resultSelection": "moved"}
    report = e.paint(move)
    e.check(report["pixelCount"], 7, "overlap clears and rewrites seven distinct sites")
    e.check(report["runs"], [[3, 2, 3], [3, 6, 2], [4, 4, 2]], "overlap")
    placement = report["transform"]["Some"]
    e.check(placement["selectionRuns"], [[3, 3, 2], [3, 7, 1], [4, 5, 1]], "moved mask")
    e.check(placement["bounds"], [3, 3, 5, 2], "moved bounds")
    e.check(e.call("pixel_draft_diff", 8, False)["changes"]["pixelCount"], 4, "net changed sites")
    e.check(e.call("snapshot_pixel_editor")["positions"], [ISLANDS, PASTE_SITES, MOVE_SITES],
          "retained and resulting masks")
    result = e.call("export_pixel_command_stamp", e.data({"layer": "ink"}))["raster"]
    e.check([result["slots"][p] for p in MOVE_SITES], [0, 1, 0, 0], "aliases survived overlap")
    e.commit(MOVED, 4)
    e.history(MOVED, 4, [PICK, PAINT, MOVE])


def travel(e, snapshots):
    states = [(START, 0), (PICKED, 1), (PAINTED, 2), (MOVED, 4)]
    labels = [PICK, PAINT, MOVE]
    # Empty-stack attempts at both ends must retain the current document.
    for redo, index, changed in [(False, 2, True), (False, 1, True), (False, 0, True),
                                 (False, 0, False), (True, 1, True), (True, 2, True),
                                 (True, 3, True), (True, 3, False), (False, 2, True), (False, 1, True)]:
        e.check(e.edit("travel_pixel_history", redo), changed, "redo" if redo else "undo")
        e.history(*states[index], labels[:index], labels[index:][::-1])
        e.check(e.call("snapshot_pixel_editor"), snapshots[index], f"history step {index}")
        if not index:
            e.check(e.select(RECALL, error=True), "Unknown pixel selection rust-islands", "mask removed")
        else:
            e.check(e.select(RECALL)["words"], [534016, 0], "mask restored")
        raw = e.call("rasterize_pixel_editor", "front", "ink", "")
        e.check(raw["rgba"][10], 0x243b6aff if index >= 2 else 0xb53129ff, "restored hidden colour")
        e.check(raw["rgba"][28], 0xb53129ff if index == 3 else 0, "restored moved colour")


def branch(e):
    # A new commit from the saved selection retires both redo entries.
    e.edit("begin_pixel_edit", ISLAND)
    filled = e.paint(FILL)
    e.check((filled["pixelCount"], filled["runs"]), (1, [[1, 5, 1]]), "disconnected islands")
    e.commit(FILLED, 5)
    e.history(FILLED, 5, [PICK, ISLAND])
    e.check(e.edit("travel_pixel_history", True), False, "abandoned redo")
    previous = e.call("snapshot_pixel_editor")
    e.edit("begin_pixel_edit", "Discard")
    e.paint(SHAPE)
    e.accept(DRAFT, 6)
    e.history(DRAFT, 6, [PICK, ISLAND], pending=True)
    e.check(e.edit("cancel_pixel_edit"), True, "cancel")
    e.check(e.call("snapshot_pixel_editor"), previous, "cancel restoration")
    e.history(FILLED, 5, [PICK, ISLAND])
    e.check(e.edit("cancel_pixel_edit"), False, "no pending draft")
    e.edit("begin_pixel_edit", "No changes")
    e.check(e.edit("commit_pixel_edit"), False, "empty commit")
    e.history(FILLED, 5, [PICK, ISLAND])
    raw = e.call("rasterize_pixel_editor", "front", "ink", "")
    e.check([raw["rgba"][p] for p in ISLANDS], [0xb53129ff, 0xb53129ff, 0x243b6aff, 0xb53129ff],
          "cancel clears cached paint")
    stale = {"id": "paint-rust", "frame": "front", "revision": PICKED, "operation": SHAPE}
    invalid = e.call("resolve_pixel_edit", e.data(stale))["conflict"]
    e.check((invalid["code"], invalid["expected"], invalid["actual"]),
          ("stale-document", PICKED, FILLED), "revision guard")


def guarded(e):
    e.edit("begin_pixel_edit", "Guarded")
    e.edit("observe_pixel_preview")
    # The expected colour is stale. The rejected change cannot install its overlay.
    edit = {"point": {"Some": [5, 1]}, "at": e.data([5, 1]), "layer": {"Some": e.data("ink")},
            "from": {"Some": e.data("rust")}, "to": {"Some": e.data("near")}}
    failures = e.edit("replace_guarded_pixels", "fix", "front", NONE, [edit], True, error=True)
    e.check([f["code"] for f in failures], ["pixel-changed"], "stale colour")
    e.check(failures[0]["actual"]["swatch"], "blue", "guard reads the current frame")
    edit["from"] = {"Some": e.data("blue")}
    result = e.edit("replace_guarded_pixels", "fix", "front", NONE, [edit], True)
    e.check(result, {"frame": "front", "cel": "front/fix", "layer": "fix", "pixels": [[5, 1]]},
            "guarded replacement")
    preview = e.call("pixel_preview_diff", 4, False)
    e.check(preview["pixelCount"], 1, "single overlay site")
    after = preview["pixels"][0]["after"]["Some"]
    e.check(after["location"]["swatch"], "near", "overlay")
    e.check(after["underneath"]["swatch"], "blue", "source still present")
    e.check(e.edit("cancel_pixel_edit"), True, "remove preview overlay")


def layout(e):
    pigment = "1686d1f6814714732e5dd0c8ff029147267a7166d17fc09f391034198b88ec33"
    guided = "1a1fc445c170f72ef686952a456d29a1e82e6dbf171094cebbdc6ef26d6f9f5b"
    held = "f0365f9238c61a981afc469293776896aa248ee1a7ca691208c7c3cf8c9b8a44"
    drawn = "e8dc90671e59114c48b4660664dc847ff4e619016d04121671962566ecf514a2"
    padded = "d4f58de8441be70fae32d7b82bdd242079c999bb27970abd364ad5685d509fe6"
    e.check(e.call("slices_pixel_editor", NONE)["slices"], [], "unsliced source")
    extracted = e.call("extract_pixel_editor_palette", e.data({}))
    e.check([s["color"] for s in extracted["swatches"]], ["#b53129", "#243b6a", "#bb3129"],
            "palette extraction merges same-colour aliases")
    # Original cli/png.js paintRaster(editor.png()) decodes these slots and alpha.
    # Ink supplies the input planes for the host encoder.
    png = e.call("export_pixel_command_png", e.data({}))
    e.check(png["ids"], ["rust", "alias", "near", "blue"], "PNG swatch IDs")
    e.check(png["slots"][9:20], [0, 3, -1, -1, 3, 2, -1, -1, -1, 0, 0], "PNG slots")
    e.check([png["coverage"][i] for i in png["pixels"][17:19]], [0, 128], "PNG coverage")
    before = e.call("snapshot_pixel_editor")
    anchor = e.call("pixel_batch_anchor")
    e.check(anchor["documentRevision"], FILLED, "batch anchor")
    e.edit("begin_pixel_edit", "Layout")
    e.check(e.call("pixel_batch_draft"), {"anchor": anchor, "label": "Layout", "receipt": 5}, "batch draft")
    swatch = {"id": "blue", "color": "#21846a"}
    palette = e.edit("edit_pixel_editor_palette", e.data({"type": "swatch", "swatch": swatch}), False)
    e.check(palette["before"]["swatches"], SWATCHES, "initial palette")
    e.check(palette["after"]["swatches"][-1], swatch, "recoloured swatch")
    e.accept(pigment, 7)
    guide = {"upsert": [{"id": "vertical", "kind": "axis", "axis": "x", "at": 4}]}
    changes = e.edit("edit_pixel_editor_guides", e.data(guide))
    e.check(changes["guides"], [{"id": "vertical", "change": "added"}], "guide")
    e.accept(guided, 8)
    snap = e.call("snap_pixel_editor", e.data([3.7, 2.2]), e.data({"frame": "front"}))
    e.check((snap["at"], snap["position"], snap["hits"]), ([4, 2], [4, 2.2], {"x": "vertical"}), "axis snap")
    source = {"frame": "front", "layer": "ink"}
    target = {"frame": "back", "layer": "ink"}
    linked = e.edit("edit_pixel_editor_timeline", e.data({"type": "hold", "from": source, "to": target}))
    e.check(linked["hold"], "drawing", "timeline hold")
    e.accept(held, 9)
    groups = [{"source": {**source, "cel": "drawing"}, "holds": [{**target, "cel": "back/ink"}]}]
    e.check(e.call("timeline_pixel_editor")["linkGroups"], groups, "shared drawing")
    pencil = {"tool": "pencil", "layer": "ink", "swatch": "blue", "points": [[7, 5]]}
    patch = {"id": "pencilled", "frame": "front", "operation": pencil}
    command = {"format": "ink-studio/pixel-command", "version": 1, "action": "draw", "patch": patch}
    plan = {"action": "apply", "destination": {"Some": "raster"}, "tool": NONE}
    e.check(e.call("plan_pixel_batch_step", e.data(command)), plan, "batch draw route")
    patch["revision"] = held
    e.check(e.call("plan_pixel_command", e.data(command)), plan, "draw route")
    route = e.call("resolve_pixel_file_edit", e.data(patch), {"Some": e.data("front")}, False)
    e.check((route["destination"], route["frame"], route["conflict"]), ("raster", "front", None),
            "observed file edit")
    e.edit("observe_pixel_edit")
    e.check(e.paint(pencil)["runs"], [[5, 7, 1]], "last source pixel")
    e.check(e.call("pixel_edit_links"), {"Some": {"sharedDrawings": groups, "unlinked": []}},
            "the back frame shares the edited cel")
    e.accept(drawn, 10)
    options = e.data({**target, "mode": "layer"})
    sample = e.call("sample_pixel_editor", e.data([7, 5]), options)
    e.check((sample["cel"], sample["color"]), ("back/ink", "#21846a"), "recoloured held cel")
    pad = {"type": "pad", "margins": [1, 1, 0, 0]}
    canvas = e.edit("edit_pixel_editor_canvas", e.data(pad), False)
    e.check((canvas["beforeGrid"], canvas["grid"], canvas["offset"]), ([8, 6], [9, 7], [-1, -1]), "pad")
    e.commit(padded, 11)
    e.history(padded, 11, [PICK, ISLAND, "Layout"])
    e.check(e.call("snapshot_pixel_editor")["positions"], [[20, 21, 24, 31]], "selection after padding")
    e.check(e.select(RECALL)["words"], [2167406592, 0], "cached mask follows new stride")
    e.check(e.call("sample_pixel_editor", e.data([8, 6]), options)["color"], "#21846a", "translated hold")
    e.check(e.edit("travel_pixel_history", False), True, "undo all layout edits")
    e.check(e.call("snapshot_pixel_editor"), before, "full layout rollback")
    e.history(FILLED, 5, [PICK, ISLAND], ["Layout"])


def tilemap(e):
    e.reset()
    source = {
        "format": "ink-studio/pixel-art", "version": 2, "width": 3, "height": 2,
        "pixelAspect": [1, 1], "palette": {"stone": "#3c6672", "gold": "#ffc55c"},
        "layers": [{"id": "art"}], "frames": [
            {"id": "wall", "durationMs": 100, "cels": {"art": {"marks": [
                {"swatch": "stone", "at": [1, 1]}, {"swatch": "gold", "at": [2, 0]},
                {"alpha": 1, "runs": [[0, 2, 1]]}]}}},
            {"id": "lamp", "durationMs": 100, "cels": {"art": {
                "marks": [{"swatch": "gold", "at": [1, 1]}]}}}],
        "tilemap": {"version": 1, "width": 4, "height": 2, "cells": [
            {"at": [0, 0], "tile": "wall"}, {"at": [2, 0], "tile": "wall"}, {"at": [3, 1], "tile": "lamp"}]},
        "slices": [{"id": "badge", "keys": [{"frame": "wall", "bounds": [1, 0, 2, 2], "pivot": [1, 0.5]}]}],
    }
    e.edit("load_pixel_editor", e.data(source), [], [], [])
    e.edit("start_pixel_journal", "37cbdafa4b8f87779e449d1ec6f033d61632ec15fada6d2204fec1f1873f75c0", "", 3)
    report = e.call("inspect_pixel_tilemap", e.data([2, 0]))
    e.check(report["picked"], {"at": [2, 0], "tile": "wall"}, "tile choice")
    e.check(report["rasterSize"], [12, 4], "tilemap dimensions")
    stone, faint, gold = 0x3c6672ff, 0xffc55c01, 0xffc55cff
    expected = {2: faint, 8: faint, 13: stone, 19: stone, 46: gold}
    image = e.call("export_pixel_tilemap", 0)
    e.check(image, {"width": 12, "height": 4, "pixels": [expected.get(i, 0) for i in range(48)]},
            "translucent gold in both wall placements")
    window = e.call("export_pixel_tilemap_neighbors", e.data([0, 0]), 0)
    e.check((len(window["report"]["cells"]), len(window["report"]["seams"])), (9, 4), "neighborhood")
    border = {23: faint, 31: stone}
    e.check(window["image"], {"width": 9, "height": 6, "pixels": [border.get(i, 0) for i in range(54)]},
            "transparent outside map bounds")
    crop = e.call("export_pixel_slice", "badge", {"Some": "wall"})
    e.check((crop["width"], crop["height"], crop["pixels"]), (2, 2, [0, faint, stone, 0]), "sliced pixels")
    active = e.call("slices_pixel_editor", {"Some": "lamp"})["active"][0]
    e.check((active["keyFrame"], active["registration"]), ("wall", [2, 0.5]), "inherited half-pixel pivot")


def workshop(e):
    e.reset()
    # The original pixel-stamps.paint fixture starts with a transparent
    # second texel. Ink represents this by -1 in the parallel slot plane.
    stamp = {"width": 4, "height": 2, "palette": ["#563349", "#a9bd94"],
             "slots": [0, None, 0, 0, 1, 1, 1, 1]}
    source = e.data(stamp)
    plane = {"slots": [0, -1, 0, 0, 1, 1, 1, 1], "alpha": [], "knockouts": []}
    imported = e.send("open_pixel_workshop_stamp", [source, [[plane]]])["value"]["Ok"]
    e.edit("load_pixel_editor", imported["document"], [], imported["slots"], imported["runs"])
    e.edit("start_pixel_journal", "f317a2c52df3d8cadc5add608123011ca22a98865b99f87554a527b29c1dcfa6", "", 3)
    e.edit("retain_pixel_workshop_stamp", source)
    e.check(e.call("export_retained_pixel_workshop_stamp"), [], "unchanged stamp")
    e.edit("begin_pixel_edit", "Fill gap")
    operation = {"tool": "pencil", "layer": "image", "swatch": "slot-1", "points": [[1, 0]]}
    report = e.edit("paint_pixel_editor", e.data(operation), [], [], [], [], {"Some": "frame-1"}, NONE)
    e.check(report["runs"], [[0, 1, 1]], "fill stamp gap")
    e.commit("5ccd2aea1cf8592cf7bc6b35134b58e50dc2691e92ed23de20a7d0037c3efaaa", 1)
    changes = e.call("export_retained_pixel_workshop_stamp")
    e.check(changes, [{"index": 0, "layer": "image", "write_alpha": False,
                       "info": {"width": 4, "height": 2, "palette": stamp["palette"]},
                       "pixels": {**plane, "slots": [0, 1, 0, 0, 1, 1, 1, 1]}}], "stamp delta")
    e.check(e.edit("travel_pixel_history", False), True, "stamp undo")
    e.check(e.call("export_retained_pixel_workshop_stamp"), [], "unchanged after undo")


def replay(e):
    open_editor(e)
    snapshots = [e.call("snapshot_pixel_editor")]
    clipboard = pick_islands(e)
    restore_selection(e)
    snapshots.append(e.call("snapshot_pixel_editor"))
    paint_islands(e)
    snapshots.append(e.call("snapshot_pixel_editor"))
    paste_move(e, clipboard)
    snapshots.append(e.call("snapshot_pixel_editor"))
    travel(e, snapshots)
    branch(e)
    guarded(e)
    layout(e)
    tilemap(e)
    workshop(e)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ink", default=os.environ.get("INK", "ink"), help="Ink CLI executable")
    parser.add_argument("--json", action="store_true", help="Return a deterministic action trace")
    args = parser.parse_args()
    editor = None
    try:
        with subprocess.Popen([args.ink, "dev", str(SOURCE), "--stdio"], text=True,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
            editor = Editor(process)
            replay(editor)
            process.stdin.close()
            if process.wait() != 0:
                raise RuntimeError("Ink dev exited unsuccessfully")
    except (AssertionError, OSError, RuntimeError, ValueError, KeyError, IndexError, TypeError) as exc:
        if not args.json:
            raise
        last = editor.steps[-1] if editor and editor.steps else None
        print(json.dumps({"format": 1, "result": "failed", "last_step": last, "error": str(exc)},
                         sort_keys=True))
        return 1
    summary = editor.summary()
    if args.json:
        print(json.dumps(summary, sort_keys=True, separators=(",", ":")))
    else:
        print(f"Pixel editor passed {summary['assertions']} checks across {summary['action_count']} "
              f"distinct actions and {summary['step_count']} calls, with {summary['commits']} committed changes.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
