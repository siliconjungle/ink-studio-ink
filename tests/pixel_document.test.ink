module Studio.PixelDocumentTest;
import "../src/pixel_document.ink" as editor;
import "std:json" as json;

// ink-studio ee23e527e767bd90a47edc8a817c6774dbfd7a83
// tests/pixel-selections.test.js and cli/pixel-art.js createEditor.
// The full document transaction runs separately in scripts/check_pixel_document.py.
fn field(key: String, value: json.Json) -> json.Member {
    return json.Member { key: key, value: value };
}
fn text(key: String, value: String) -> json.Member { return field(key, json.text(value)); }
fn number(key: String, value: String) -> json.Member { return field(key, json.number(value)); }
fn array_field(key: String, rows: List<json.Json>) -> json.Member { return field(key, json.array(rows)); }
fn coords(items: List<String>) -> json.Json { return json.array(items.map(fn(n) => json.number(n))); }
fn at(x: String, y: String) -> json.Member { return field("at", coords([x, y])); }
fn dot(swatch: String, x: String, y: String) -> json.Json {
    return json.object([text("swatch", swatch), at(x, y)]);
}
fn opacity(x: String, alpha: String) -> json.Json {
    return json.object([number("alpha", alpha), array_field("runs", [coords(["2", x, "1"])])]);
}
fn palette() -> json.Json {
    return json.object([text("rust", "#b53129"), text("alias", "#b53129"),
        text("near", "#bb3129"), text("blue", "#243b6a")]);
}
fn artwork() -> json.Json {
    let ink = json.object([text("id", "drawing"), array_field("marks", [
        dot("rust", "1", "1"), dot("alias", "2", "1"), dot("rust", "5", "1"),
        dot("near", "6", "1"), dot("rust", "3", "2"), dot("rust", "1", "2"),
        dot("rust", "2", "2"), opacity("1", "0"), opacity("2", "128")])]);
    let top = json.object([array_field("marks", [dot("blue", "2", "1")])]);
    let cels = json.object([field("ink", ink), field("top", top)]);
    let front = json.object([text("id", "front"), number("durationMs", "100"), field("cels", cels)]);
    let back = json.object([text("id", "back"), number("durationMs", "100"), field("cels", json.object([]))]);
    return json.object([text("format", "ink-studio/pixel-art"), number("version", "2"),
        number("width", "8"), number("height", "6"), field("pixelAspect", coords(["1", "1"])),
        field("palette", palette()), array_field("layers", [json.object([text("id", "ink")]), json.object([text("id", "top")])]),
        array_field("frames", [front, back])]);
}

fn test_two_cels_retain_palette_identity_and_opacity() -> Bool {
    let source = artwork();
    let valid = editor.open_pixel_document(source).fold(fn(row) => !row.legacy && row.document == source, fn(err) => false);
    let raw = editor.rasterize_pixel_frame(source, "front", "ink", "");
    let cel = editor.rasterize_pixel_frame(source, "", "", "drawing");
    let composite = editor.rasterize_pixel_frame(source, "front", "", "");
    let second = editor.rasterize_pixel_frame(source, "back", "", "");
    return valid && raw == cel && raw.fold(fn(row) => row.frame == "front" && row.width == 8 && row.height == 6 &&
        row.ids == ["rust", "alias", "near", "blue"] && row.slots.drop(9).take(11) == [0,1,-1,-1,0,2,-1,-1,0,0,0] &&
        row.alpha.drop(17).take(2) == [0,128] && row.rgba.drop(17).take(3) == [3039897856,3039897984,3039898111],
        fn(err) => false) &&
        composite.fold(fn(row) => row.slots.drop(9).take(11) == [0,3,-1,-1,0,2,-1,-1,-1,0,0] &&
            row.rgba.at_or(10, 0) == 607873791, fn(err) => false) &&
        second.fold(fn(row) => length(row.rgba) == 48 && row.rgba.filter(fn(v) => v != 0) == [], fn(err) => false);
}

fn wand_pixels(raster: editor.FrameRaster, query: json.Json) -> List<u32> {
    return editor.select_pixel_indices([query], raster.width, raster.height, raster.rgba, json.object([]))
        .fold(fn(sites) => sites, fn(err) => []);
}
fn test_wand_distinguishes_composite_cel_and_nearby_colours() -> Bool {
    let adjacent = json.object([text("type", "wand"), at("1", "1")]);
    let islands = json.object([text("type", "wand"), at("1", "1"), field("connected", json.boolean(false))]);
    let near = json.object([text("type", "wand"), at("1", "1"), field("connected", json.boolean(false)), number("tolerance", "6")]);
    let source = artwork();
    let raw = editor.rasterize_pixel_frame(source, "front", "ink", "");
    let composite = editor.rasterize_pixel_frame(source, "front", "", "");
    return raw.fold(fn(row) => wand_pixels(row, adjacent) == [9,10] && wand_pixels(row, islands) == [9,10,13,19] &&
        wand_pixels(row, near) == [9,10,13,14,19], fn(err) => false) &&
        composite.fold(fn(row) => wand_pixels(row, adjacent) == [9], fn(err) => false);
}

fn mask_words(row: editor.FrameRaster, nodes: List<json.Json>) -> Result<List<u32>, String> {
    return editor.select_pixel_words_from_raster(nodes, row.width, row.height, row.rgba, json.object([]), [], false,
        row.slots, row.alpha, row.clipping, row.ids);
}
fn test_swatch_ignores_invisible_rust_and_the_same_rgb_alias() -> Bool {
    let rust = json.object([text("type", "swatch"), text("id", "rust")]);
    let hidden = json.object([text("type", "swatch"), at("1", "2")]);
    let seed = json.object([text("type", "cluster"), at("1", "1")]);
    // The public native query list encodes child references as one-based indices.
    let diagonal = json.object([text("type", "cluster"), at("1", "1"), number("connectivity", "8"), number("source", "2")]);
    let raw = editor.rasterize_pixel_frame(artwork(), "front", "ink", "");
    return raw.fold(fn(row) => mask_words(row, [rust]) == Ok([795136,0]) &&
        mask_words(row, [hidden]) == Ok([0,0]) && mask_words(row, [seed]) == Ok([512,0]) &&
        mask_words(row, [diagonal, rust]) == Ok([786944,0]), fn(err) => false);
}

fn test_marquee_words_and_selection_limits() -> Bool {
    let rect = json.object([text("type", "rectangle"), field("rect", coords(["1","2","3","2"]))]);
    let ellipse = json.object([text("type", "ellipse"), field("rect", coords(["1","1","4","4"]))]);
    let cycle = json.object([text("type", "invert"), number("source", "1")]);
    let saved = json.object([]);
    return editor.select_pixel_indices([rect], 8, 6, [], saved) == Ok([17,18,19,25,26,27]) &&
        editor.select_pixel_words([ellipse], 8, 6, [], saved, [], false) == Ok([505285632,12]) &&
        editor.select_pixel_indices([cycle], 8, 6, [], saved) == Err("A selection query supports at most 32 operations");
}
