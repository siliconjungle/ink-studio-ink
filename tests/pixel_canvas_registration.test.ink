module Studio.PixelCanvasRegistrationTest;

import "std:json" as json;
import "../src/pixel_canvas.ink" as canvas;
import "../src/pixel_canvas_edit.ink" as edit;
import "../src/pixel_canvas_registration.ink" as reg;
import "../src/pixel_mask.ink" as mask;
import "../src/portpixel_canvas.ink" as port;

fn field(key: String, value: json.Json) -> json.Member { return json.Member { key: key, value: value }; }
fn text(key: String, value: String) -> json.Member { return field(key, json.text(value)); }
fn numbers(values: List<String>) -> json.Json { return json.array(values.map(fn(token) => json.number(token))); }
fn grid(w: u32, h: u32) -> mask.Grid { return mask.Grid { width: w, height: h }; }
fn xy(x: f64, y: f64) -> mask.Position { return mask.Position { x: x, y: y }; }

fn registration(size: List<String>, offset: List<String>, scale: List<String>) -> json.Json {
    return json.object([field("size", numbers(size)), field("offset", numbers(offset)), field("scale", numbers(scale))]);
}

fn plan(w: u32, h: u32, kind: String, key: String, input: List<String>) -> canvas.Canvas {
    let operation = json.object([text("type", kind), field(key, numbers(input))]);
    return port.plan(w, h, operation, None, None).fold(fn(map) => map, fn(error) =>
        canvas.Canvas { before: grid(0, 0), grid: grid(0, 0), offset: vec2(0, 0), sx: 0f64, sy: 0f64, filter: "", index: [] });
}

fn test_registered_requires_all_three_pairs_and_only_expected_keys() -> Bool {
    let size = ["8", "6"];
    let zero = ["0", "0"];
    let unit = ["1", "1"];
    let extra = json.object([field("size", numbers(size)), field("offset", numbers(zero)),
        field("scale", numbers(unit)), text("policy", "preserve")]);
    let wrong_type = json.object([field("size", numbers(size)), field("offset", json.array([json.text("0"), json.number("0")])),
        field("scale", numbers(unit))]);
    return reg.registered(registration(["1", "512"], ["-0.25", "10.5"], ["0.125", "9"])) &&
        !reg.registered(json.null()) && !reg.registered(json.array([])) && !reg.registered(extra) &&
        !reg.registered(wrong_type) && !reg.registered(json.object([field("size", numbers(size))])) &&
        !reg.registered(registration(["1.5", "6"], zero, unit)) && !reg.registered(registration(["8", "513"], zero, unit)) &&
        !reg.registered(registration(["0", "6"], zero, unit)) && !reg.registered(registration(["8"], zero, unit)) &&
        !reg.registered(registration(size, ["0", "0", "0"], unit)) && !reg.registered(registration(size, zero, ["1"])) &&
        !reg.registered(registration(size, ["1e309", "0"], unit)) && !reg.registered(registration(size, zero, ["0", "1"])) &&
        !reg.registered(registration(size, zero, ["1", "-2"])) && !reg.registered(registration(size, zero, ["1", "1e309"]));
}

// ee23e527 tests/pixel-canvas-transforms.test.js:92. Keep the same 8 by 6
// chart while the front cel is cropped and one column is added on the left.
fn test_preserved_chart_and_reframed_uv() -> Bool {
    let original = reg.uv(grid(8, 6), xy(2f64, 1f64), json.null());
    let crop = plan(8, 6, "crop", "rect", ["2", "1", "4", "3"]);
    let first = reg.preserve(crop, json.null()).fold(fn(v) => v, fn(e) => json.null());
    let pad = plan(4, 3, "pad", "margins", ["1", "0", "0", "0"]);
    let second = reg.preserve(pad, first).fold(fn(v) => v, fn(e) => json.null());
    let reframed = reg.uv(grid(5, 3), xy(1f64, 0f64), json.null());
    return first == registration(["8", "6"], ["2", "1"], ["1", "1"]) &&
        second == registration(["8", "6"], ["1", "1"], ["1", "1"]) &&
        original == Some(xy(0.3125f64, 0.75f64)) && reg.uv(crop.grid, xy(0f64, 0f64), first) == original &&
        reg.uv(pad.grid, xy(1f64, 0f64), second) == original &&
        reframed == Some(xy(0.3f64, 1f64 - 0.5f64 / 3f64));
}

fn test_registration_composes_scaled_offsets_and_elides_identity() -> Bool {
    let stretch = plan(8, 6, "resample", "size", ["16", "3"]);
    let first = reg.preserve(stretch, json.null()).fold(fn(v) => v, fn(e) => json.null());
    let cut = plan(16, 3, "crop", "rect", ["3", "1", "6", "2"]);
    let second = reg.preserve(cut, first).fold(fn(v) => v, fn(e) => json.null());
    let undo = plan(16, 3, "resample", "size", ["8", "6"]);
    let same = plan(8, 6, "resize", "size", ["8", "6"]);
    let equivalent = registration(["8.0", "6.00"], ["0", "0"], ["1", "1"]);
    return first == registration(["8", "6"], ["0", "0"], ["0.5", "2"]) &&
        second == registration(["8", "6"], ["1.5", "2"], ["0.5", "2"]) &&
        reg.sourcePoint(cut.grid, xy(0f64, 0f64), second) == Some(xy(1.75f64, 3f64)) &&
        reg.preserve(undo, first) == Ok(json.null()) && reg.preserve(same, equivalent) == Ok(json.null());
}

fn test_preserve_checks_composed_size_and_numeric_range() -> Bool {
    let half = plan(8, 6, "resample", "size", ["4", "3"]);
    let huge = registration(["8", "6"], ["0", "0"], ["1e308", "1"]);
    let wrong_size = registration(["513", "6"], ["0", "0"], ["1", "1"]);
    let malformed = registration(["8", "6"], ["1", "2", "3"], ["1", "1"]);
    let issue = "Canvas registration is outside the numeric range";
    return reg.registered(huge) && reg.preserve(half, huge) == Err(issue) &&
        reg.preserve(half, wrong_size) == Err(issue) && reg.preserve(half, malformed) == Err(issue);
}

fn test_padded_pixels_outside_the_chart_have_no_source_or_uv() -> Bool {
    let pad = plan(8, 6, "pad", "margins", ["1", "0", "0", "0"]);
    let saved = reg.preserve(pad, json.null()).fold(fn(v) => v, fn(e) => json.null());
    let g = pad.grid;
    return saved == registration(["8", "6"], ["-1", "0"], ["1", "1"]) &&
        reg.sourcePoint(g, xy(0f64, 0f64), saved) == None && reg.uv(g, xy(0f64, 0f64), saved) == None &&
        reg.sourcePoint(g, xy(1f64, 0f64), saved) == Some(xy(0.5f64, 0.5f64)) &&
        reg.sourcePoint(g, xy(0.5f64, -0.5f64), saved) == Some(xy(0f64, 0f64)) &&
        reg.uv(g, xy(0.5f64, -0.5f64), saved) == Some(xy(0f64, 1f64)) &&
        reg.sourcePoint(g, xy(8.5f64, 0f64), saved) == None && reg.uv(g, xy(1f64, 5.5f64), saved) == None;
}

fn axis(name: String, at: String) -> json.Json {
    return json.object([text("id", name), text("kind", "axis"), text("axis", name), field("at", json.number(at))]);
}
fn lines(x: String, y: String, u: String, v: String) -> json.Json {
    return json.object([text("kind", "grid"), field("at", numbers([x, y])), field("step", numbers([u, v]))]);
}
fn pivot(x: String, y: String) -> json.Json {
    return json.object([text("kind", "pivot"), field("at", numbers([x, y])), text("frame", "front")]);
}

fn test_guides_choose_the_axis_and_keep_frame_metadata() -> Bool {
    let map = plan(2, 4, "resample", "size", ["4", "2"]);
    let input = json.array([axis("x", "0"), axis("y", "-1"), lines("-0.25", "-1", "8192", "1"), pivot("2.5", "1")]);
    let output = json.array([axis("x", "0.5"), axis("y", "-0.5"), lines("0", "0", "8192", "1"), pivot("5.5", "0.5")]);
    return edit.guides(map, input) == output && edit.guides(map, json.null()) == json.null() &&
        edit.guides(map, json.array([])) == json.array([]) &&
        port.coordinate(2.5f64, 0f64, 0.5f64) == 5.5f64 && port.coordinate(1f64, 0f64, 2f64) == 0.25f64;
}

fn test_guide_rounding_uses_half_cells_and_whole_grid_edges() -> Bool {
    let cut = plan(8, 6, "crop", "rect", ["2", "1", "4", "3"]);
    let input = json.array([pivot("2.5", "1"), lines("0", "0", "4", "2")]);
    let moved = json.array([pivot("0.5", "0"), lines("-2", "-1", "4", "2")]);
    let same = plan(2, 2, "resize", "size", ["2", "2"]);
    let raw = json.array([lines("0.49999999999999994", "-0.5", "1", "2"), axis("x", "2147483649.5")]);
    let expected = json.array([lines("0", "0", "1", "2"), axis("x", "2147483649.5")]);
    return edit.guides(cut, input) == moved && edit.guides(same, raw) == expected &&
        port.coordinate(2.5f64, 2f64, 1f64) == 0.5f64 && port.coordinate(1f64, 1f64, 1f64) == 0f64;
}
