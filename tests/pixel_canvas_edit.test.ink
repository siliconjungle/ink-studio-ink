module Studio.PixelCanvasEditTest;

import "../src/pixel_frame.ink" as raster;
import "std:json" as json;
import "../src/pixel_canvas_edit.ink" as edit;
import "../src/pixel_canvas_registration.ink" as registration;
import "../src/pixel_document.ink" as editor;
import "../src/pixel_paint.ink" as paint;
import "../src/pixel_values.ink" as value;

fn field(k: String, v: json.Json) -> json.Member { return json.Member { key: k, value: v }; }
fn text(k: String, v: String) -> json.Member { return field(k, json.text(v)); }
fn number(k: String, n: String) -> json.Member { return field(k, json.number(n)); }
fn array_field(k: String, rows: List<json.Json>) -> json.Member { return field(k, json.array(rows)); }
fn numbers(values: List<String>) -> json.Json { return json.array(values.map(fn(x) => json.number(x))); }
fn pair(x: String, y: String) -> json.Json { return numbers([x, y]); }
fn get(row: json.Json, k: String) -> json.Json { return value.get(value.fields(row), k); }
fn rows(row: json.Json, k: String) -> List<json.Json> { return value.items(get(row, k)); }
fn updated(row: json.Json, k: String, v: json.Json) -> json.Json {
    return json.object(paint.replace(value.fields(row), k, v));
}
fn dot(id: String, x: String, y: String) -> json.Json {
    return json.object([text("swatch", id), field("at", pair(x, y))]);
}
fn frame(id: String, duration: String, layers: List<json.Member>) -> json.Json {
    return json.object([text("id", id), number("durationMs", duration), field("cels", json.object(layers))]);
}
fn document(w: String, h: String, palette: List<json.Member>, layers: List<json.Json>, frames: List<json.Json>) -> json.Json {
    return json.object([text("format", "ink-studio/pixel-art"), number("version", "2"), number("width", w), number("height", h),
        field("pixelAspect", pair("1", "1")), field("palette", json.object(palette)), array_field("layers", layers), array_field("frames", frames)]);
}

// The two cels, one clipped layer, rear frame, saved selection and
// protected blanks from ee23e527 tests/pixel-canvas-transforms.test.js.
fn artwork() -> json.Json {
    let rect = json.object([text("type", "rect"), field("rect", numbers(["2", "1", "3", "2"]))]);
    let base = json.object([array_field("marks", [json.object([text("swatch", "blue"), field("shape", rect)])])]);
    let fade = json.object([number("alpha", "128"), array_field("runs", [numbers(["1", "2", "1"])])]);
    let remove = json.object([field("swatch", json.null()), field("at", pair("3", "1"))]);
    let ink = json.object([text("id", "glaze"), array_field("marks", [dot("rust", "2", "1"), fade, remove, dot("rust", "5", "1")])]);
    let front = frame("front", "120", [field("base", base), field("ink", ink)]);
    let rear = frame("rear", "240", [field("base", json.object([array_field("marks", [dot("blue", "7", "5")])]))]);
    let art = document("8", "6", [text("rust", "#cc381a"), text("blue", "#204968")],
        [json.object([text("id", "base")]), json.object([text("id", "ink"), text("clip", "base")])], [front, rear]);
    let pivot = json.object([text("id", "pivot"), text("kind", "pivot"), field("at", pair("2.5", "1")), text("frame", "front")]);
    let grid = json.object([text("id", "grid"), text("kind", "grid"), field("at", pair("0", "0")), field("step", pair("4", "2"))]);
    let selected = json.object([text("id", "line"), text("frame", "front"), array_field("pixels", [pair("0", "0"), pair("2", "1"), pair("3", "1")])]);
    let detail = json.object([text("id", "hold"), array_field("pixels", [pair("7", "0"), pair("2", "1")])]);
    let fields = paint.replace(value.fields(art), "pixelAspect", pair("1", "2"));
    return json.object(fields.concat([array_field("guides", [pivot, grid]), array_field("selections", [selected]), array_field("protectedDetails", [detail])]));
}

fn crop() -> List<json.Member> { return [text("type", "crop"), field("rect", numbers(["2", "1", "4", "3"]))]; }
fn pad(x: String, y: String) -> List<json.Member> {
    return [text("type", "pad"), field("margins", numbers([x, y, "0", "0"]))];
}

// Use the same document preparation and packed cel planes as
// edit_pixel_editor_canvas. Reopen the result before checking it.
record Document { source: json.Json, art: raster.Artwork, positions: List<List<u32>>, }

fn prepare(source: json.Json, positions: List<List<u32>>, slots: List<raster.SlotPlane>,
    runs: List<raster.RunPlane>) -> Document {
    return editor.prepare_editor(source, positions, slots, runs).fold(fn(opened) =>
        Document { source: opened.source, art: opened.artwork, positions: positions }, fn(err) =>
        Document { source: json.text(err), art: raster.empty_artwork(), positions: [] });
}
fn input(source: json.Json) -> Document { return prepare(source, [], [], []); }
fn reopen(doc: edit.Edited) -> Document { return prepare(doc.source, doc.positions, doc.slots, doc.runs); }
fn output(result: Result<edit.Edited, String>) -> edit.Edited {
    return result.fold(fn(doc) => doc, fn(error) =>
        edit.Edited { source: json.text(error), positions: [], slots: [], runs: [], changed: false, target: json.null() });
}
fn sample(doc: edit.Edited, id: String, cel: String) -> editor.FrameRaster {
    return editor.rasterize_compact_pixel_frame(doc.source, doc.slots, doc.runs, id, "", cel).fold(fn(image) => image,
        fn(err) => editor.FrameRaster { width: 0, height: 0, frame: err, slots: [], alpha: [], clipping: [], ids: [], rgba: [] });
}
fn pixels(doc: edit.Edited) -> List<json.Json> {
    return rows(doc.source, "protectedDetails").map(fn(row) => get(row, "pixels"));
}

fn test_crop_moves_cels_guides_masks_and_reports_lost_detail() -> Bool {
    let source = artwork();
    let start = input(source);
    let result = edit.apply(start.source, start.art, [], json.object(crop()), false);
    let cropped = output(result);
    let restored = reopen(cropped);
    let raw = sample(cropped, "", "glaze");
    let rear = sample(cropped, "rear", "");
    let before = get(cropped.target, "beforeGrid");
    let grid = get(cropped.target, "grid");
    let lost = json.object([text("id", "hold"), number("pixels", "1")]);
    let guides = rows(cropped.source, "guides").map(fn(row) => get(row, "at"));
    let frames = rows(cropped.source, "frames");
    return before == pair("8", "6") && grid == pair("4", "3") && cropped.changed && restored.source == cropped.source &&
        rows(cropped.target, "droppedProtected") == [lost] && get(cropped.source, "pixelAspect") == pair("1", "2") &&
        get(cropped.source, "layers") == get(source, "layers") &&
        frames.map(fn(row) => get(row, "id")) == [json.text("front"), json.text("rear")] &&
        frames.map(fn(row) => get(row, "durationMs")) == [json.number("120"), json.number("240")] &&
        guides == [pair("0.5", "0"), pair("-2", "-1")] && cropped.positions == [[0, 1]] &&
        pixels(cropped) == [json.array([pair("0", "0")])] && raw.slots.take(4) == [0, -2, -1, 0] &&
        raw.alpha.at_or(0, 0) == 128 && raw.clipping.at_or(3, 255) == 0 &&
        length(rear.rgba) == 12 && rear.rgba.filter(fn(c) => c != 0) == [];
}

fn test_trim_keeps_the_last_frame_and_protected_blanks() -> Bool {
    let detail = json.object([text("id", "hold"), array_field("pixels", [pair("1", "4")])]);
    let art = updated(artwork(), "protectedDetails", json.array([detail]));
    let start = input(art);
    let trim = json.object([text("type", "trim")]);
    let result = edit.apply(start.source, start.art, [], trim, false);
    let trimmed = output(result);
    let rear = sample(trimmed, "rear", "");
    let size = get(trimmed.target, "grid");
    let empty = updated(updated(updated(updated(art, "frames", json.array([frame("empty", "100", [])])),
        "guides", json.array([])), "selections", json.array([])), "protectedDetails", json.array([]));
    let other = input(empty);
    let blank = output(edit.apply(other.source, other.art, [], trim, false));
    return size == pair("7", "5") && pixels(trimmed) == [json.array([pair("0", "3")])] &&
        rear.width == 7 && rear.height == 5 && rear.slots.at_or(34, -1) == 1 &&
        !blank.changed && blank.source == empty;
}

// Bound artwork requires an explicit policy, including a no-op reframe.
fn test_editor_bindings_follow_crop_and_pad_then_reframe() -> Bool {
    let source = json.object([text("id", "source"), text("scene", "panel"), text("object", "wall"), text("frame", "front")]);
    let target = json.object([text("id", "wear"), text("kind", "surface-channel"), text("binding", "source"),
        text("chart", "front"), text("channel", "wear")]);
    let bound = updated(updated(artwork(), "sceneBindings", json.array([source])), "destinations", json.array([target]));
    let start = input(bound);
    let policy = text("bindingPolicy", "preserve");
    let missing = edit.apply(start.source, start.art, [], json.object(crop()), false);
    let bad = edit.apply(start.source, start.art, [], json.object(crop().concat([text("bindingPolicy", "ignore")])), false);
    let scoped = edit.apply(start.source, start.art, [], json.object(crop().concat([policy])), true);
    let crop_result = edit.apply(start.source, start.art, [], json.object(crop().concat([policy])), false);
    let cropped = reopen(output(crop_result));
    let first = get(rows(cropped.source, "sceneBindings").at_or(0, json.null()), "canvas");
    let pad_result = edit.apply(cropped.source, cropped.art, cropped.positions, json.object(pad("1", "0").concat([policy])), false);
    let padded = reopen(output(pad_result));
    let second = get(rows(padded.source, "sceneBindings").at_or(0, json.null()), "canvas");
    let reset = json.object([text("type", "resize"), field("size", pair("5", "3")), text("bindingPolicy", "reframe")]);
    let reset_result = edit.apply(padded.source, padded.art, padded.positions, reset, false);
    let reframed = output(reset_result);
    let original = registration.uv(start.art.grid, registration.position(2f64, 1f64), json.null());
    return missing == Err("Use bindingPolicy preserve or reframe for a bound canvas") &&
        bad == Err("Choose preserve or reframe for canvas bindings") &&
        scoped == Err("A canvas edit applies to the whole document") &&
        get(first, "offset") == pair("2", "1") && get(second, "offset") == pair("1", "1") &&
        registration.uv(cropped.art.grid, registration.position(0f64, 0f64), first) == original &&
        registration.uv(padded.art.grid, registration.position(1f64, 0f64), second) == original &&
        padded.positions == [[1, 2]] && !reframed.changed && rows(reframed.source, "sceneBindings") == [source] &&
        rows(reframed.source, "destinations") == [target];
}

// Stale runs are [row, column, count] in the current document. The chart
// stays in source coordinates until an explicit reframe removes it.
fn rim_binding() -> json.Json {
    return json.object([text("id", "rim"), text("scene", "panel"), text("object", "rail")]);
}
fn stale_document() -> Document {
    let chart = json.object([field("size", pair("16", "12")), field("offset", pair("1", "1")), field("scale", pair("1.5", "0.5"))]);
    let lost = numbers(["0", "0", "2"]);
    let runs = [lost, numbers(["1", "2", "3"]), numbers(["3", "1", "3"]), numbers(["5", "7", "1"])];
    let front = json.object([text("id", "plate"), text("scene", "panel"), text("object", "wall"), text("frame", "front"),
        field("canvas", chart), array_field("stale", runs)]);
    let rim = updated(rim_binding(), "stale", json.array([lost]));
    return input(updated(artwork(), "sceneBindings", json.array([front, rim])));
}

fn charts_reset(result: edit.Edited) -> Bool {
    let report = rows(result.target, "bindings").at_or(0, json.null());
    let after = rows(result.source, "sceneBindings");
    return !result.changed && after.at_or(1, json.null()) == rim_binding() &&
        rows(after.at_or(0, json.null()), "stale") == [numbers(["0", "0", "2"]), numbers(["1", "0", "2"]),
            numbers(["4", "0", "2"]), numbers(["5", "0", "2"])] &&
        !value.has(value.fields(after.at_or(0, json.null())), "canvas") &&
        get(get(report, "before"), "scale") == pair("1.5", "0.25") &&
        value.has(value.fields(report), "after") && get(report, "after") == json.null();
}

fn test_stale_runs_follow_surviving_samples_across_two_bound_charts() -> Bool {
    let start = stale_document();
    let policy = text("bindingPolicy", "preserve");
    let cut = edit.apply(start.source, start.art, [], json.object(crop().concat([policy])), false);
    let cropped = reopen(output(cut));
    let bindings = rows(cropped.source, "sceneBindings");
    let plate = bindings.at_or(0, json.null());
    let shrink = json.object([text("type", "resample"), field("size", pair("2", "3")), policy]);
    let small = edit.apply(cropped.source, cropped.art, cropped.positions, shrink, false);
    let reduced = reopen(output(small));
    let saved = rows(reduced.source, "sceneBindings").at_or(0, json.null());
    let grow = json.object([text("type", "resample"), field("size", pair("4", "6")), policy]);
    let large = edit.apply(reduced.source, reduced.art, reduced.positions, grow, false);
    let expanded = reopen(output(large));
    let reset = json.object([text("type", "resize"), field("size", pair("4", "6")), text("bindingPolicy", "reframe")]);
    let finish = edit.apply(expanded.source, expanded.art, expanded.positions, reset, false);
    return rows(plate, "stale") == [numbers(["0", "0", "3"]), numbers(["2", "0", "2"])] &&
        !value.has(value.fields(bindings.at_or(1, json.null())), "stale") &&
        get(get(plate, "canvas"), "offset") == pair("4", "1.5") &&
        rows(saved, "stale") == [numbers(["0", "0", "1"]), numbers(["2", "0", "1"])] &&
        get(get(saved, "canvas"), "scale") == pair("3", "0.5") && charts_reset(output(finish));
}

fn test_legacy_crop_and_named_canvas_destination() -> Bool {
    let ink = json.object([text("id", "ink"), array_field("marks", [dot("rust", "1", "1")])]);
    let legacy = json.object([text("format", "ink-studio/pixel-art"), number("version", "1"), number("width", "2"),
        number("height", "2"), field("palette", json.object([text("rust", "#cc381a")])), array_field("layers", [ink])]);
    let old = input(legacy);
    let cut = json.object([text("type", "crop"), field("rect", numbers(["1", "1", "1", "1"]))]);
    let first = edit.apply(old.source, old.art, [], cut, false);
    let rust = sample(output(first), "artwork", "");
    let custom = json.object([text("id", "canvas"), text("kind", "raster")]);
    let doc = input(updated(artwork(), "destinations", json.array([custom])));
    let second = edit.apply(doc.source, doc.art, [], json.object(pad("1", "0")), false);
    let padded = output(second);
    let destinations = rows(padded.source, "destinations");
    return rust.slots == [0] && rust.ids == ["rust"] && get(padded.source, "width") == json.number("9") &&
        destinations == [custom];
}

fn test_pad_target_and_reapplication_from_untouched_input() -> Bool {
    let doc = input(artwork());
    let op = json.object(pad("1", "1"));
    let result = edit.apply(doc.source, doc.art, [], op, false);
    let shifted = output(result);
    let again = edit.apply(doc.source, doc.art, [], op, false);
    let target_size = get(shifted.target, "grid");
    return target_size == pair("9", "7") && shifted.positions == [[10, 21, 22]] &&
        get(shifted.target, "beforeGrid") == pair("8", "6") && get(shifted.target, "offset") == pair("-1", "-1") &&
        result == again && doc.source == artwork();
}

// Snapshot immediately before pad-art in ee23e527 tests/pixel-cel-timeline.test.js:94.
// The held cel is shifted one row up. Padding must not bring back its clipped gold dot.
fn offset_hold() -> json.Json {
    let fade = json.object([number("alpha", "128"), array_field("runs", [numbers(["1", "1", "1"])])]);
    let gold = json.object([text("swatch", "gold"), array_field("runs", [numbers(["0", "2", "1"])])]);
    let painted = json.object([array_field("marks", [dot("red", "1", "1"), fade, dot("red", "3", "2"), gold])]);
    let held = json.object([text("id", "two/ink"), text("hold", "one/ink"), field("offset", pair("0", "-1"))]);
    let ink = json.object([text("id", "ink"), field("offset", pair("0", "0"))]);
    return document("4", "3", [text("red", "#bd2020"), text("gold", "#f1dc74")],
        [ink, json.object([text("id", "shadow")])], [frame("one", "100", [field("ink", painted)]),
            frame("two", "130", [field("ink", held)]), frame("three", "70", [])]);
}

fn test_padding_materializes_the_offset_hold_at_its_visible_positions() -> Bool {
    let doc = input(offset_hold());
    let raw = editor.rasterize_pixel_frame(doc.source, "two", "ink", "");
    let before = raw.fold(fn(image) => image.slots.at_or(1, -1), fn(err) => -1);
    let result = edit.apply(doc.source, doc.art, [], json.object(pad("1", "1")), false);
    let padded = output(result);
    let moved = sample(padded, "two", "two/ink");
    let first = sample(padded, "one", "one/ink");
    let second = rows(padded.source, "frames").at_or(1, json.null());
    let cel = value.fields(get(get(second, "cels"), "ink"));
    return moved.slots.at_or(7, -1) == before && before == 0 && moved.ids == ["red", "gold"] &&
        moved.alpha.at_or(7, 0) == 128 && moved.slots.at_or(14, -1) == 0 &&
        moved.slots.filter(fn(p) => p >= 0) == [0, 0] && first.slots.at_or(8, -1) == 1 &&
        !value.has(cel, "hold") && !value.has(cel, "offset") && value.get(cel, "id") == json.text("two/ink") &&
        rows(padded.source, "layers").at_or(0, json.null()) == json.object([text("id", "ink")]);
}

// ee23e527 tests/pixel-protection.test.js:76. The hold frame needs
// a red accent that the centre of the first area sample misses.
fn protected_art(collide: Bool) -> json.Json {
    let palette = [text("red", "#cf424a"), text("blue", "#244976"), text("yellow", "#fcdc78")];
    let red = json.text("red");
    let blue = json.text("blue");
    let blank = json.null();
    let slots = [red, blue, blank, blank, blank, blank, blue, blue, blank, blank, blank, blank,
        blank, blank, blank, blank, json.text("yellow"), blank];
    let cel = json.object([array_field("slots", slots), array_field("marks", [])]);
    let frames = ["start", "hold", "end", "after"].map(fn(id) => frame(id, "100", [field("ink", cel)]));
    let art = document("6", "3", palette, [json.object([text("id", "ink")])], frames);
    let glint = json.object([text("id", "glint"), text("kind", "accent"), text("frame", "hold"), array_field("pixels", [pair("0", "0")])]);
    let gap = json.object([text("id", "slot"), text("kind", "gap"),
        array_field("frames", [json.text("hold"), json.text("end")]), array_field("pixels", [pair("2", "1")])]);
    let ink = json.object([text("id", "colliding-ink"), text("kind", "contour"), text("frame", "hold"), array_field("pixels", [pair("1", "1")])]);
    return updated(art, "protectedDetails", json.array(if collide { [glint, gap, ink] } else { [glint, gap] }));
}

fn resample(x: String, y: String, filter: String) -> json.Json {
    return json.object([text("type", "resample"), field("size", pair(x, y)), text("filter", filter)]);
}

fn test_area_resampling_keeps_scoped_accents_and_gaps() -> Bool {
    let start = input(protected_art(false));
    let result = edit.apply(start.source, start.art, [], resample("3", "1", "area"), false);
    let reduced = output(result);
    let held = sample(reduced, "hold", "");
    let after = sample(reduced, "after", "");
    let end = sample(reduced, "end", "");
    let again = reopen(reduced);
    let extended = edit.apply(again.source, again.art, again.positions, json.object(pad("1", "2")), false);
    let padded = output(extended);
    let moved = sample(padded, "hold", "");
    return pixels(reduced) == [json.array([pair("0", "0")]), json.array([pair("1", "0")])] &&
        held.rgba.at_or(0, 0) == 0xcf424aff && after.slots.at_or(0, -1) == 1 &&
        after.ids.at_or(1, "") == "blue" && end.rgba.at_or(1, 1) == 0 &&
        pixels(padded) == [json.array([pair("1", "2")]), json.array([pair("2", "2")])] &&
        moved.rgba.at_or(9, 0) == 0xcf424aff;
}

fn test_protected_crop_loss_and_nearest_collision_are_rejected() -> Bool {
    let start = input(protected_art(false));
    let clip = json.object([text("type", "crop"), field("rect", numbers(["1", "0", "5", "3"]))]);
    let loss = edit.apply(start.source, start.art, [], clip, false);
    let clash = input(protected_art(true));
    let conflict = edit.apply(clash.source, clash.art, [], resample("3", "1", "nearest"), false);
    return loss == Err("Canvas transform would discard protected detail glint at 0, 0") &&
        conflict == Err("Canvas transform would combine different protected pixels at 0, 0") &&
        start.source == protected_art(false);
}

// ee23e527 tests/pixel-directional-views.test.js:44. Asset-space anchors
// stay fixed while the per-view pin and pivot move with their canvas.
fn view(id: String, yaw: String, pitch: String) -> json.Json {
    return json.object([text("frame", id), number("pose", "0"), number("yaw", yaw), number("pitch", pitch),
        field("pivot", pair("2", "2")), number("unitsPerPixel", "0.1")]);
}
fn directional_art() -> json.Json {
    let pin = json.object([text("id", "pin"), text("part", "latch"), field("point", numbers(["0", "0", "0"]))]);
    let rim = updated(updated(view("rim", "0.65", "0"), "anchors", json.object([field("pin", pair("3", "2"))])),
        "handoff", json.text("exact"));
    let directions = json.object([number("version", "1"), array_field("approvedSwatches", [json.text("rust"), json.text("gold")]),
        array_field("partAnchors", [pin]), array_field("views", [view("front", "0", "0"), rim, view("high", "0.65", "0.4")])]);
    let art = document("5", "4", [text("rust", "#b04a2f"), text("gold", "#f4cf72"), text("slate", "#33474f")],
        [json.object([text("id", "art")])], [frame("front", "100", []), frame("rim", "100", []), frame("high", "100", [])]);
    return updated(art, "directional", directions);
}
fn test_directional_registration_moves_only_image_anchors() -> Bool {
    let start = input(directional_art());
    let result = edit.apply(start.source, start.art, [], json.object(pad("1", "2")), false);
    let shifted = get(output(result).source, "directional");
    let view = rows(shifted, "views").at_or(1, json.null());
    let pin = get(get(view, "anchors"), "pin");
    let uneven = edit.apply(start.source, start.art, [], resample("10", "4", "nearest"), false);
    return get(view, "pivot") == pair("3", "4") && pin == pair("4", "4") &&
        get(shifted, "partAnchors") == get(get(start.source, "directional"), "partAnchors") &&
        get(view, "unitsPerPixel") == json.number("0.1") && get(view, "handoff") == json.text("exact") &&
        uneven == Err("Directional view registration needs uniform canvas resampling");
}

// ee23e527 tests/pixel-slices.test.js:71. Slice bounds contribute to trim
// even when the edge pixels are blank.
fn slice_art() -> json.Json {
    let fade = json.object([number("alpha", "17"), array_field("runs", [numbers(["3", "3", "1"])])]);
    let cel = json.object([array_field("marks", [dot("rust", "2", "2"), dot("ivory", "3", "3"), fade])]);
    let idle = frame("idle", "100", [field("ink", cel)]);
    let held = frame("held", "100", [field("ink", json.object([text("hold", "idle/ink")]))]);
    let source = document("8", "7", [text("rust", "#ad5437"), text("ivory", "#fff6d3")],
        [json.object([text("id", "ink")])], [idle, held, frame("speak", "150", []), frame("tail", "100", [])]);
    let nine = field("nineSlice", numbers(["1", "1", "1", "1"]));
    let a = json.object([text("frame", "speak"), field("bounds", numbers(["2", "2", "5", "4"])), field("pivot", pair("2", "0.5")), nine]);
    let b = json.object([text("frame", "idle"), field("bounds", numbers(["1", "1", "6", "5"])), field("pivot", pair("2.5", "3")), nine]);
    let panel = json.object([text("id", "panel"), text("label", "Speech panel"), array_field("keys", [a, b])]);
    let icon = json.object([text("frame", "speak"), field("bounds", numbers(["4", "3", "1", "1"]))]);
    let badge = json.object([text("id", "badge"), array_field("keys", [icon])]);
    return updated(source, "slices", json.array([panel, badge]));
}
fn idle_key(doc: edit.Edited) -> json.Json {
    let after = get(get(doc.target, "slices"), "after");
    let panel = value.items(after).at_or(0, json.null());
    return rows(panel, "keys").at_or(1, json.null());
}
fn test_slice_registration_retains_nonempty_stretch_and_pivot() -> Bool {
    let doc = input(slice_art());
    let left = json.object([text("type", "crop"), field("rect", numbers(["2", "0", "6", "7"]))]);
    let sliver = json.object([text("type", "crop"), field("rect", numbers(["2", "2", "1", "2"]))]);
    let lost = edit.apply(doc.source, doc.art, [], sliver, false);
    let result = edit.apply(doc.source, doc.art, [], left, false);
    let cropped = idle_key(output(result));
    let large = edit.apply(doc.source, doc.art, [], resample("16", "14", "nearest"), false);
    let scaled = idle_key(output(large));
    let trim = edit.apply(doc.source, doc.art, [], json.object([text("type", "trim")]), false);
    let trimmed = output(trim);
    return get(cropped, "nineSlice") == numbers(["0", "1", "1", "1"]) &&
        get(cropped, "bounds") == numbers(["0", "1", "5", "5"]) &&
        get(scaled, "pivot") == pair("5.5", "6.5") && get(scaled, "nineSlice") == numbers(["2", "2", "2", "2"]) &&
        get(scaled, "bounds") == numbers(["2", "2", "12", "10"]) &&
        get(trimmed.target, "grid") == pair("6", "5") && get(idle_key(trimmed), "bounds") == numbers(["0", "0", "6", "5"]) &&
        lost == Err("Canvas edit would remove the stretch area of slice panel on frame speak");
}
