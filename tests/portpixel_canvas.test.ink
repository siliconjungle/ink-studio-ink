module Studio.PortPixelCanvasTest;

import "std:json" as json;
import "../src/portpixel_canvas.ink" as port;
import "../src/pixel_canvas.ink" as canvas;
import "../src/pixel_frame.ink" as frame;
import "../src/pixel_mask.ink" as mask;

fn field(key: String, value: json.Json) -> json.Member { return json.Member { key: key, value: value }; }
fn text(key: String, value: String) -> json.Member { return field(key, json.text(value)); }
fn numbers(key: String, tokens: List<String>) -> json.Member {
    return field(key, json.array(tokens.map(fn(s) => json.number(s))));
}
fn grid(w: u32, h: u32) -> mask.Grid { return mask.Grid { width: w, height: h }; }
fn size(w: String, h: String) -> json.Member { return numbers("size", [w, h]); }
fn area(w: String, h: String) -> List<json.Member> {
    return [text("type", "resample"), size(w, h), text("filter", "area")];
}
fn editor_raster(before: mask.Grid, op: List<json.Member>, slots: List<i32>, alpha: List<u32>) -> canvas.Raster {
    let raw = frame.Captured { found: true, slots: slots, alpha: alpha, clipping: [] };
    return canvas.plan(before, op, canvas.empty_bounds(before)).fold(fn(map) =>
        canvas.raster(canvas.sampling(map), raw, []), fn(issue) => canvas.Raster { slots: [], alpha: [] });
}

fn test_identity_map_retains_raw_cel() -> Bool {
    let image = editor_raster(grid(2, 2), area("2", "2"), [0, -1, 1, -2], [255, 255, 128, 255]);
    let direct = port.rasterize(planned(2, 2, area("2", "2")), [0, -1, 1, -2], [255, 255, 128, 255], []);
    return direct == image && image.slots == [0, -1, 1, -2] && image.alpha == [255, 255, 128, 255];
}

// In ee23e527 raster() computes width/w*height/h. Multiplying the two
// scale factors instead changes the first three half-byte decisions.
fn test_area_coverage_rounds_after_both_dimensions() -> Bool {
    let image = editor_raster(grid(1, 6), area("5", "3"), [0, -1, -1, -1, -1, -1], [1]);
    let direct = port.rasterize(planned(1, 6, area("5", "3")), [0, -1, -1, -1, -1, -1], [1], []);
    return direct == image && image.slots.take(5) == [0, 0, 0, 0, 0] && image.alpha.take(5) == [0, 0, 0, 1, 0] &&
        image.slots.drop(5) == [-1, -1, -1, -1, -1, -1, -1, -1, -1, -1];
}

fn invalid_map() -> canvas.Canvas {
    return canvas.Canvas { before: grid(0, 0), grid: grid(0, 0), offset: vec2(0, 0),
        sx: 0.0f64, sy: 0.0f64, filter: "", index: [] };
}
fn planned(w: u32, h: u32, fields: List<json.Member>) -> canvas.Canvas {
    return port.plan(w, h, json.object(fields), None, None).fold(fn(map) => map, fn(err) => invalid_map());
}
fn problem(w: u32, h: u32, fields: List<json.Member>) -> String {
    return port.plan(w, h, json.object(fields), None, None).fold(fn(map) => "", fn(err) => err);
}
fn resize(w: String, h: String, anchor: String) -> List<json.Member> {
    return [text("type", "resize"), size(w, h), text("anchor", anchor)];
}
fn pad(margins: List<String>) -> List<json.Member> {
    return [text("type", "pad"), numbers("margins", margins)];
}
fn crop(rect: List<String>) -> List<json.Member> {
    return [text("type", "crop"), numbers("rect", rect)];
}

// ee23e527 tests/pixel-canvas-transforms.test.js:32. Blank palette entries
// use -1 in the Ink plane. Missing alpha is represented by an empty list.
fn test_indexed_palette_and_opacity() -> Bool {
    let slots: List<i32> = [0, -1, 1, -2];
    let alpha: List<u32> = [255, 255, 128, 255];
    let large = port.rasterize(planned(2, 2, resize("3", "3", "bottom-right")), slots, alpha, []);
    let small = port.rasterize(planned(2, 2, resize("1", "1", "bottom-right")), slots, [], []);
    let nearest = planned(2, 2, [text("type", "resample"), size("1", "1")]);
    let point = port.rasterize(nearest, slots, [], []);
    let box = planned(2, 2, area("1", "1"));
    let reduced = port.rasterize(box, slots, alpha, []);
    let tie = port.rasterize(box, [1, 0, -1, -1], [], []);
    return large.slots == [-1, -1, -1, -1, 0, -1, -1, 1, -2] &&
        large.alpha == [255, 255, 255, 255, 255, 255, 255, 128, 255] &&
        small.slots == [-2] && nearest.filter == "nearest" && point.slots == [-2] && point.alpha == [] &&
        reduced.slots == [0] && reduced.alpha == [96] && tie.slots == [0] && tie.alpha == [128];
}

fn test_area_protects_the_nearest_source_even_if_blank() -> Bool {
    let box = planned(4, 1, area("2", "1"));
    let red = port.rasterize(box, [6, 3, 8, 2], [255, 32, 200, 100], [0, 0, 9]);
    let blank = port.rasterize(box, [6, -1, 8, 2], [255, 32, 200, 100], [0]);
    let hole = port.rasterize(planned(2, 2, area("1", "1")), [0, -1, 1, -2], [], [0]);
    return box.index == [1, 3] && red.slots == [3, 8] && red.alpha == [32, 150] &&
        blank.slots == [-1, 8] && blank.alpha == [255, 150] && hole.slots == [-2] && hole.alpha == [];
}

fn test_knockout_majority_and_transparent_pigment_ties() -> Bool {
    let thirds = planned(3, 1, area("1", "1"));
    let transparent = port.rasterize(thirds, [8, 2, 8], [0, 0, 0], []);
    let equal = port.rasterize(thirds, [8, 2, 8], [10, 20, 10], []);
    let majority = port.rasterize(thirds, [-2, -2, 4], [], []);
    let split = port.rasterize(planned(2, 1, area("1", "1")), [-2, 4], [], []);
    return transparent.slots == [8] && transparent.alpha == [0] &&
        equal.slots == [2] && equal.alpha == [13] && majority.slots == [-2] && majority.alpha == [] &&
        split.slots == [4] && split.alpha == [128];
}

fn test_limits_and_schema_are_checked_before_indexing() -> Bool {
    let invalid = "Choose a crop, trim, pad, resize, or resample canvas operation";
    let outside = "Crop needs an in-bounds [x,y,width,height] rectangle";
    let bad_size = "Canvas dimensions must be whole pixels from 1 to 512";
    let no_record = port.plan(2, 2, json.null(), None, None);
    return no_record.fold(fn(map) => false, fn(err) => err == invalid) &&
        problem(0, 2, area("1", "1")) == invalid && problem(2, 513, area("1", "1")) == invalid &&
        problem(2, 2, [text("type", "rotate")]) == invalid &&
        problem(2, 2, [text("type", "resize"), size("3", "3"), text("filter", "area")]) == invalid &&
        problem(2, 2, crop(["1", "0", "2", "1"])) == outside &&
        problem(2, 2, crop(["-1", "0", "1", "1"])) == outside &&
        problem(2, 2, crop(["0", "0", "0", "1"])) == outside &&
        problem(2, 2, crop(["0", "0", "1.5", "1"])) == outside &&
        problem(2, 2, [text("type", "trim")]) == outside &&
        problem(512, 2, pad(["1", "0", "0", "0"])) == bad_size &&
        problem(2, 2, area("0", "3")) == bad_size && problem(2, 2, area("1", "2.5")) == bad_size;
}

fn test_custom_edge_limits_and_fixed_margin_cap() -> Bool {
    let expanded = port.plan(512, 1, json.object(pad(["1", "0", "0", "0"])), None, Some(513));
    let narrow = port.plan(2, 2, json.object(area("4", "3")), None, Some(3));
    let huge = port.plan(1, 1, json.object(area("1025", "1")), None, Some(1024));
    let margin = port.plan(1, 1, json.object(pad(["512", "0", "0", "0"])), None, Some(1024));
    return expanded.fold(fn(map) => map.grid == grid(513, 1) && map.offset == vec2(-1, 0) &&
        map.index.take(3) == [-1, 0, 1] && map.index.at_or(512, -1) == 511, fn(err) => false) &&
        narrow.fold(fn(map) => false, fn(err) => err == "Canvas dimensions must be whole pixels from 1 to 3") &&
        huge.fold(fn(map) => false, fn(err) => err == "Canvas dimensions must be whole pixels from 1 to 1024") &&
        margin.fold(fn(map) => false, fn(err) => err == "Padding needs nonnegative whole [left,top,right,bottom] margins");
}

fn test_resize_anchors_and_half_cell_bias() -> Bool {
    let names = ["top-left", "top", "top-right", "left", "center", "right", "bottom-left", "bottom", "bottom-right"];
    let offsets = names.map(fn(name) => planned(8, 6, resize("3", "9", name)).offset);
    let default_op = json.object([text("type", "resize"), size("3", "3")]);
    let fallback = port.plan(2, 2, default_op, None, None).fold(fn(map) => map, fn(err) => invalid_map());
    let null_filter = planned(2, 2, [text("type", "resample"), size("3", "3"), field("filter", json.null())]);
    return offsets == [vec2(0, 0), vec2(3, 0), vec2(5, 0), vec2(0, -1), vec2(3, -1), vec2(5, -1),
        vec2(0, -3), vec2(3, -3), vec2(5, -3)] &&
        fallback.offset == vec2(0, 0) && fallback.index == [0, 1, -1, 2, 3, -1, -1, -1, -1] &&
        null_filter.filter == "nearest" && null_filter.index == [0, 1, 1, 2, 3, 3, 2, 3, 3] &&
        problem(2, 2, resize("1", "1", "middle")) == "Choose a canvas resize anchor" &&
        problem(2, 2, [text("type", "resample"), size("1", "1"), text("filter", "linear")]) == "Choose nearest or area resampling";
}

fn test_extent_includes_blank_protection_and_last_frame() -> Bool {
    let op = json.object([text("type", "trim")]);
    let empty = port.extent(8f64, 6f64);
    let paint = port.include(port.include(empty, 2f64, 1f64), 7f64, 5f64);
    let all = port.include(paint, 1f64, 4f64);
    let empty_map = port.plan(8, 6, op, Some(empty), None);
    let clipped = port.plan(8, 6, op, Some(all), None).fold(fn(map) => map, fn(err) => invalid_map());
    let invalid = port.plan(8, 6, op, Some(port.include(empty, 1.5f64, 2f64)), None);
    return port.rect(empty, 8f64, 6f64) == [0f64, 0f64, 8f64, 6f64] &&
        port.rect(all, 8f64, 6f64) == [1f64, 1f64, 7f64, 5f64] &&
        empty_map.fold(fn(map) => map.index.at_or(47, -1) == 47 && !canvas.changed(map), fn(err) => false) &&
        clipped.grid == grid(7, 5) && clipped.offset == vec2(1, 1) && clipped.index.take(2) == [9, 10] &&
        invalid.fold(fn(map) => false, fn(err) => err == "Crop needs an in-bounds [x,y,width,height] rectangle");
}

fn test_region_uses_distinct_inputs_and_row_major_output() -> Bool {
    let cut = planned(8, 6, crop(["2", "1", "4", "3"]));
    let selected = port.region(8f64, 4, [[0f64, 0f64], [2f64, 1f64], [3f64, 1f64], [0f64, 0f64]], cut.index);
    let wide = planned(2, 1, area("4", "2"));
    let expanded = port.region(2f64, 4, [[0f64, 0f64], [0f64, 0f64], [0.5f64, 0f64],
        [4294967296f64, 0f64], [2.5f64, 0f64]], wide.index);
    return selected.pixels == [[0, 0], [1, 0]] && selected.discarded == 1 &&
        expanded.pixels == [[0, 0], [1, 0], [0, 1], [1, 1]] && expanded.discarded == 3 &&
        port.region(8f64, 4, [], cut.index).pixels == [];
}
