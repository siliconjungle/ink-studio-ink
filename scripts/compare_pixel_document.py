"""Compare native pixel edits with the pinned Studio editor, entirely in memory.

python3 -B scripts/compare_pixel_document.py --original ../../ink-studio --ink /path/to/ink [--json]
Use --case paste-quarter to run a single operation. The original Git object database
is read by Node for this command only. Studio, its normal test suite and the
independent state replay in check_pixel_document.py do not require Node.

The original and Ink each keep a real named selection. Each operation starts a
fresh draft on that document, edits the raw layer and evaluates its composite.
Compare coordinates, slots, alpha, palette IDs, preview and transformed masks.
The protected move starts from the selected document with a locked accent.
It must reject an ordinary move and preserve the accent on an explicit carry.
Revision strings are owned by the host. Only rollback to the supplied revision
is checked in Ink. This does not compare encoders or rendered GPU output.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

if __package__:
    from . import check_pixel_document as pixel
else:
    import check_pixel_document as pixel


# Read CommonJS modules by object ID instead of trusting a sibling checkout's
# current files. Supply only the pinned toolkit pieces used by these operations
# via the index.load() boundary, avoiding the index's on-disk bundle builder.
ORACLE = r"""
const fs = require('node:fs');
const {execFileSync} = require('node:child_process');
const path = require('node:path').posix;
const {isBuiltin} = require('node:module');
const {revision, document, actions, locks} = JSON.parse(fs.readFileSync(0,'utf8'));
const pinned = file => execFileSync('git',['show',revision+':'+file],{encoding:'utf8',maxBuffer:2**22});
const KIT={}, modules = new Map();
function load(name, parent='') {
    if (isBuiltin(name)) return require(name);
    if (!name.startsWith('.')) throw Error('external dependency '+name);
    let file = path.join(path.dirname(parent),name);
    if (file==='index.js' || file==='.') return {load:()=>({KIT})};
    if (file.startsWith('../') || path.isAbsolute(file)) throw Error('invalid module path');
    if (!path.extname(file)) file += '.js';
    if (modules.has(file)) return modules.get(file).exports;
    const src=pinned(file), context={exports:{}};
    modules.set(file,context);
    if(file.endsWith('.json')) context.exports = JSON.parse(src);
    else Function('module','exports','require','__filename','__dirname',src)(
      context, context.exports, dep=>load(dep,file),file,path.dirname(file));
    return context.exports;
}
for(const file of ['p00-procedural','p23-authoring-document'])
  Function('KIT',pinned('src/kit/'+file+'.js'))(KIT);
Function('KIT','PixelPaintTools',pinned('src/kit/par-drawing-pixel-shapes.js'))(KIT,load('./src/pixel-paint-tools.js'));
const {createEditor}=load('./cli/pixel-art.js');
let editor=createEditor(document);
const makePatch=(id, op) => ({id,frame:'front',revision:editor.describe().revision,operation:op});
const save={id:'rust-islands',layer:'ink',query:{type:'wand',at:[1,1],connected:false}};
const result={initial: editor.describe().revision};
editor.begin("Select paint");
editor.apply({...makePatch("pick-rust",save), destination:"selections"});
editor.commit();
const selected={selection:'rust-islands',layer:'ink'};
result.selected=editor.describe().revision;
result.brush=editor.captureBrush(selected);
result.clip=editor.copySelection(selected);
const ordinary=editor;
result.cases = [];
for (const [id,fields] of actions) {
    const op={...fields};
    if(op.tool==='paste' && !op.clipboard) op.clipboard=result.clip;
    if(op.tool==='brush') op.brush=result.brush;
    editor=op.carryProtection ? createEditor({...ordinary.snapshot(),protectedDetails:locks}) : ordinary;
    const before=editor.describe().revision;
    editor.begin(id);
    const blocked=op.carryProtection ?
      editor.previewEdit(makePatch(id,{...op,carryProtection:false})).conflicts[0] : undefined;
    editor.apply(makePatch(id,op));
    const target=editor.receipts().at(-1).affectedTargets[0];
    const preview=editor.previewChanges();
    const row={id,target,before,blocked,revision:editor.describe().revision,
       ink:editor.stamp({layer:'ink'}), visible:editor.stamp(),
       changes:preview.pixels.map(p=>p.at), count:preview.pixelCount};
    if(op.resultSelection) row.selected=editor.select({type:'recall',id:op.resultSelection}).pixels;
    editor.cancel();
    row.restored=editor.describe().revision;
    result.cases.push(row);
}
process.stdout.write(JSON.stringify(result));
"""


def drawing(tool, **fields):
    return dict(tool=tool, layer="ink", **fields)


def shape(swatch, kind, *, drawing_grid=None, **geometry):
    op = drawing("shape", swatch=swatch, shape={"type": kind, **geometry})
    if drawing_grid is not None:
        op["drawing"] = drawing_grid
    return op


def paste(**placement):
    return drawing("paste", transform=placement, resultSelection="placed")


def indexed(width, slots, **settings):
    return {"format": "ink-studio/pixel-clipboard", "version": 2, "origin": [0, 0],
            "palette": [pixel.SWATCHES[i] for i in (0, 3, 1)], "width": width,
            "height": len(slots) // width, "slots": slots, **settings}


def rotate(rotation):
    # The original diagonal-cluster fixture distinguishes these two samplers.
    return {**paste(at=[2, 0], angle=30, rotation=rotation),
            "clipboard": indexed(3, [0, 1, 0, 1, 1, 1, 0, 1, 0])}


# Compact exercises of the drawing-grid, brush and transform options from
# tests/pixel-{paint-tools,cleanup,color-roundtrip,selection-transforms,protection}.test.js.
LOCKS = [{"id": "glint", "kind": "accent", "frame": "front", "pixels": [[1, 1]]}]
CASES = {
    "perfect-pencil": drawing("pencil", swatch="blue", points=[[2, 1], [3, 1], [3, 2], [4, 3], [5, 4]],
                              pixelPerfect=True),
    "mirrored-wrap": drawing("pencil", swatch="near", points=[[7, 1], [9, 3]],
                             drawing={"mirrorX": 3.5, "mirrorY": 2, "wrapX": True, "wrapY": True}),
    "clear-alpha": drawing("eraser", points=[[1, 2], [3, 2]]),
    "fill-border": drawing("fill", swatch="rust", at=[7, 5], drawing={"wrapX": True, "wrapY": True}),
    "masked-fill": pixel.FILL,
    "hollow-ellipse": shape("near", "ellipse", rect=[0, 0, 8, 6], fill=False),
    "mirrored-line": shape("blue", "line", drawing_grid={"mirrorX": 3.5}, **{"from": [0, 0], "to": [3, 5], "width": 2}),
    "staircase": shape("near", "staircase", axis="x", direction=[1, -1], lengths=[1, 2, 3], **{"from": [0, 5]}),
    "stamp-capture": drawing("brush", at=[5, 3]),
    "grow-edge": drawing("cleanup", kind="cluster", mode="grow", pixels=[[1, 1], [1, 0], [0, 1]], maxChanges=4),
    "grow-alpha": drawing("cleanup", kind="cluster", mode="grow", pixels=[[2, 2], [2, 3]], maxChanges=2),
    "replace-rust": drawing("replace-swatch", selection="rust-islands", **{"from": "rust", "to": "blue"}),
    "rgba-alias": drawing("rgba", pixels=[{"at": [2, 1], "rgba": [181, 49, 41, 128], "swatch": "alias"},
                                         {"at": [2, 2], "rgba": None}, {"at": [6, 4], "rgba": [18, 110, 45, 37]}]),
    "move-overlap": drawing("transform", selection="rust-islands", transform={"offset": [1, 0]},
                            resultSelection="moved"),
    "flip-copy": drawing("transform", mode="copy", selection="rust-islands",
                         transform={"at": [2, 3], "flipX": True}, resultSelection="placed"),
    "paste-quarter": paste(at=[3, 0], angle=90),
    "paste-clipped": paste(at=[-2, 4], flipY=True, size=[7, 3]),
    "paste-oblique": paste(at=[1, 0], angle=-32),
    "paste-aware": paste(at=[0, 0], angle=31, size=[6, 3], rotation="pixel-aware"),
    "paste-alpha": {**paste(at=[3, 3], angle=90),
                    "clipboard": indexed(2, [0, 1, 2, 0, 1, 2], alpha=[128, 0, 200, 255, 22, 255])},
    "paste-nearest": rotate("nearest"),
    "paste-pixel-aware": rotate("pixel-aware"),
    "carry-glint": drawing("transform", selection="rust-islands", transform={"at": [2, 3]},
                           carryProtection=True, resultSelection="placed"),
}


def reference(args, selected):
    request = {"revision": pixel.ORIGINAL, "document": pixel.DOCUMENT,
               "actions": list(selected.items()), "locks": LOCKS}
    env = {**os.environ, "GIT_NO_LAZY_FETCH": "1", "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_REPLACE_OBJECTS": "1"}
    version = subprocess.check_output(["git", "rev-parse", "--verify", pixel.ORIGINAL + "^{commit}"],
                                      cwd=args.original, env=env, text=True).strip()
    if version != pixel.ORIGINAL:
        raise ValueError("Original commit mismatch")
    response = subprocess.check_output(
        [args.node, "--max-old-space-size=64", "--v8-pool-size=1", "-e", ORACLE],
        text=True, input=json.dumps(request), cwd=args.original, env=env)
    result = json.loads(response)
    pixel.equal([row["id"] for row in result["cases"]], list(selected), "original scenarios")
    return result


def capture(e, original):
    pixel.open_editor(e)
    clipboard = pixel.pick_islands(e)
    e.check(clipboard, original["clip"], "copied clipboard")
    options = e.data({"selection": "rust-islands", "layer": "ink"})
    tip = e.call("capture_pixel_editor_brush", options, [])
    brush = {"format": "ink-studio/pixel-brush", "version": 1, **tip,
             "slots": [None if slot == -1 else slot for slot in tip["slots"]]}
    e.check(brush, original["brush"], "captured brush")
    return clipboard, brush


def stamp(e, options):
    answer = e.call("export_pixel_command_stamp", e.data(options))
    raster = answer["raster"]
    item = {**answer["info"], "slots": [None if slot == -1 else slot for slot in raster["slots"]]}
    if raster["alpha"]:
        item["alpha"] = raster["alpha"]
    if raster["knockouts"]:
        item["knockouts"] = raster["knockouts"]
    if answer["selections"]:
        item["selections"] = answer["selections"]
    return item


def placed_sites(e, name):
    selected = e.select({"type": "recall", "id": name})
    w, h = selected["grid"]["width"], selected["grid"]["height"]
    words = selected["words"]
    return [[i % w, i // w] for i in range(w * h) if words[i // 32] & (1 << (i % 32))]


def paint(e, operation):
    if operation["tool"] != "rgba":
        return e.paint(operation)
    # The native RGBA wire format carries position (bit 18 means clear),
    # RGBA bytes in display order and a name index per authored pixel.
    rows, names = [], []
    for point in operation["pixels"]:
        x, y = point["at"]
        rgba = point["rgba"]
        position = y * pixel.GRID["width"] + x
        rows.extend([position | (1 << 18 if rgba is None else 0), int.from_bytes(bytes(rgba or []), "big"),
                     len(names) if "swatch" in point else 0xffffffff])
        if "swatch" in point:
            names.append(point["swatch"])
    return e.edit("paint_pixel_editor", e.data(operation), [], [], rows, names, {"Some": "front"}, pixel.NONE)


def cleanup_pixel(value):
    return {"state": value["state"], "swatch": value["swatch"].get("Some"), "rgba": value["rgba"].get("Some")}


def exercise(e, row, operation, draft_source, receipt):
    name = row["id"]
    first = len(e.steps) + 1
    baseline = e.assertions
    if operation.get("carryProtection"):
        e.reset()
        guarded = {**draft_source["document"], "protectedDetails": LOCKS}
        e.check(e.edit("load_pixel_editor", e.data(guarded), draft_source["positions"], [], []),
                pixel.GRID, name + " guarded grid")
        e.edit("start_pixel_journal", row["before"], "", 3)
        draft_source = e.call("snapshot_pixel_editor")
    e.check(e.call("pixel_journal")["cursor"]["revision"], row["before"], name + " initial cursor")
    e.edit("begin_pixel_edit", name)
    if operation.get("carryProtection"):
        blocked = e.paint({**operation, "carryProtection": False}, error=True)
        conflict = {key: blocked[key] for key in ("layer", "code", "message")}
        e.check({**conflict, "at": blocked["at"]["Some"]}, row["blocked"], name + " protected conflict")
        e.check(e.call("snapshot_pixel_editor"), draft_source, name + " rejected move is atomic")
    target = row["target"]
    report = paint(e, operation)
    for key in ("tool", "layer", "frame", "cel", "pixelCount", "runs"):
        e.check(report[key], target[key], name + " " + key)
    if report["tool"] == "replace-swatch":
        for key in ("from", "to", "selection"):
            e.check(report[key]["Some"], target[key], name + " " + key)
    if report["tool"] == "rgba":
        e.check(report["addedSwatches"], target["addedSwatches"], name + " palette additions")
    if report["tool"] == "cleanup":
        details = report["cleanup"]["Some"]
        e.check(details["kind"], target["cleanup"], name + " kind")
        e.check(details["mode"]["Some"], target["mode"], name + " mode")
        e.check(details["maximum"], target["maxChanges"], name + " budget")
        edits = [{"at": edit["at"], "before": cleanup_pixel(edit["before"]), "after": cleanup_pixel(edit["after"])}
                 for edit in details["changes"]]
        e.check(edits, target["changes"], name + " cleanup changes")
    if "selected" in row:
        placement = report["transform"]["Some"]
        for key in ("bounds", "clippedPixels", "selectionRuns"):
            e.check(placement[key], target[key], name + " " + key)
        e.check(placed_sites(e, operation["resultSelection"]), row["selected"], name + " result selection")
        if operation.get("carryProtection"):
            e.check(placement["carriedProtection"], target["carriedProtection"], name + " locked accent")
            e.check(e.call("pixel_editor_metadata")["protectedDetails"], target["carriedProtection"],
                    name + " carried metadata")
    e.accept(row["revision"], receipt)
    e.check(stamp(e, {"layer": "ink"}), row["ink"], name + " raw layer")
    e.check(stamp(e, {}), row["visible"], name + " composite")
    preview = e.call("pixel_draft_diff", 48, False)["changes"]
    e.check(preview["pixelCount"], row["count"], name + " visible count")
    e.check([edit["site"]["at"] for edit in preview["pixels"]], row["changes"], name + " change sites")
    e.check(e.edit("cancel_pixel_edit"), True, name + " cancel")
    e.check(row["restored"], row["before"], name + " original restored")
    e.check(e.call("snapshot_pixel_editor"), draft_source, name + " restored source and masks")
    e.check(e.call("pixel_journal")["cursor"]["revision"], row["restored"], name + " restored cursor")
    return {"case": name, "tool": report["tool"], "first_step": first, "last_step": len(e.steps),
            "changed": report["pixelCount"], "visible": preview["pixelCount"],
            "assertions": e.assertions - baseline}


def compare(args):
    selected = {args.case: CASES[args.case]} if args.case else CASES
    original = reference(args, selected)
    pixel.equal(original["initial"], pixel.START, "document hash")
    pixel.equal(original["selected"], pixel.PICKED, "selection hash")
    outcomes = []
    with subprocess.Popen([args.ink, "dev", str(pixel.SOURCE), "--stdio"], text=True,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as process:
        e = pixel.Editor(process)
        clipboard, brush = capture(e, original)
        baseline = e.call("snapshot_pixel_editor")
        guarded = False
        for number, row in enumerate(original["cases"], 2):
            operation = dict(selected[row["id"]])
            if guarded and not operation.get("carryProtection"):
                e.reset()
                clipboard, brush = capture(e, original)
                baseline = e.call("snapshot_pixel_editor")
            guarded = operation.get("carryProtection", False)
            if operation["tool"] == "brush":
                operation["brush"] = brush
            if operation["tool"] == "paste" and "clipboard" not in operation:
                operation["clipboard"] = clipboard
            try:
                outcomes.append(exercise(e, row, operation, baseline, number))
            except (AssertionError, KeyError, ValueError, RuntimeError) as exc:
                raise AssertionError(f"{row['id']} at step {len(e.steps)}: {exc}") from exc
        process.stdin.close()
        if process.wait() != 0:
            raise RuntimeError("Ink dev exited unsuccessfully")
    digest = hashlib.sha256(json.dumps(original, sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    return {"format": 1, "result": "passed", "original": pixel.ORIGINAL, "expected_sha256": digest,
            "source_sha256": hashlib.sha256(pixel.SOURCE.read_bytes()).hexdigest(),
            "driver_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
            "module_identity": e.identity, "cases": outcomes, "step_count": len(e.steps),
            "assertions": e.assertions, "protocol_assertions": 2 * len(e.steps)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--original", required=True, type=Path, help="Original Studio Git repository")
    parser.add_argument("--node", default="node")
    parser.add_argument("--ink", default=os.environ.get("INK", "ink"))
    parser.add_argument("--case", choices=CASES)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()
    try:
        result = compare(args)
    except (AssertionError, OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as exc:
        if args.json:
            print(json.dumps({"format": 1, "result": "failed", "error": str(exc)}, sort_keys=True))
        else:
            print(str(exc), file=sys.stderr)
        return 1
    if args.json:
        print(json.dumps(result, sort_keys=True, separators=(",", ":")))
    else:
        count = len(result["cases"])
        noun = "scenario" if count == 1 else "scenarios"
        print(f"Matched {count} original editor {noun} with {result['assertions']} checks "
              f"across {result['step_count']} action calls.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
