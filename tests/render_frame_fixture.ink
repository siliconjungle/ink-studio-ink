module Studio.RenderFrameFixture;
import "../src/render_frame_splats.ink" as fs;
import "../src/particle_stage.ink" as ps;

// For every active W.data[i*16..i*16+12] fold the Float32 words in order,
// h = Math.imul(h ^ word,16777619) >>> 0, starting at 2166136261.
fn hash(h:u32,v:f32)->u32 {
    return word_narrow_u64_to_u32(word_widen_u32_to_u64(h^f32_bits(v))*16777619);
}
pub fn rows(f:fs.Frame,span:ps.Pool,n:u32,expected:u32)->Bool {
    let data=f.stage.scene.data;
    var digest:u32=2166136261;
    var active:u32=0;
    var i:u32=span.first;
    while i<span.first+span.n limit 4096 {
        if data.at_or(16*i+3,0.0)>0.0 {
            for j in 0..12 {digest=hash(digest,data.at_or(16*i+j,0.0));}
            active=active+1;
        }
        i=i+1;
    }
    return active==n && digest==expected;
}
