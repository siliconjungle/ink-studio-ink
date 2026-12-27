module Studio.AsciiAtlasTests;
import "../src/porttype_ascii.ink" as a;

// Studio ee23e527 kza-ascii.js. FNV over each original byte, Unicode
// scalar, or Float32 word (both rows of the Rebirth RGBA32F table).
fn digest(data:List<u32>)->u32 {
    var h:u32=2166136261;
    for x in data {h=(h ^ x)*16777619;}
    return h;
}
fn test_rebirth_atlas()->Bool {
    let x=a.atlas(a.circles());
    let l=a.layout(x);
    let values=x.table.map(fn(v)=>f32_bits(f32_from_f64(v)));
    return l.width==384 && x.height==64 && length(x.codes)==505 && l.columns==654 &&
        l.sets==[vec2(0,95),vec2(95,254),vec2(349,256),vec2(605,49)] &&
        digest(x.pixels)==2566509537 && digest(x.codes)==4080050728 && digest(values)==3076659269;
}
