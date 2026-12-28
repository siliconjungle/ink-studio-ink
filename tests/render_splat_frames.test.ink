module Studio.RenderSplatFramesTests;

import "../src/render_splat_settings.ink" as settings;
import "../src/render_splat_fields.ink" as fields;
import "render_splat_fixture.ink" as fixture;

// ee23e527 tests/animated-splat-fields.test.js:26, including the later
// seek to time 18 and the rewind to -1. Reproduce the numbers by calling
// K.splatFields.compile({fields:[{id:preset,preset}]}).frame(t,{birthIds})
// then folding a Uint32Array view of every float and the serial sidecar
// with Math.imul(h ^ word, 16777619) >>> 0. Empty IDs contribute 0xffffffff.
record Digest {live:u32,data:u32,ids:u32,}
fn hash(h:u32,bits:u32)->u32 {
    return word_narrow_u64_to_u32(word_widen_u32_to_u64(h^bits)*16777619);
}
fn digest(frame:fields.Frame)->Digest {
    let initial:u32=2166136261;
    let data=foldl(frame.data,initial,fn(x)=>fn(h)=>hash(h,f32_bits(x)));
    let serial=frame.birthIds.fold(fn(q)=>q,fn(e)=>[]);
    var ids:u32=2166136261;
    var live:u32=0;
    for id in serial {
        if is_finite(id) {live=live+1;}
        ids=hash(ids,u32_from_f64(id).fold(fn(n)=>n,fn(e)=>4294967295));
    }
    return Digest{live:live,data:data,ids:ids};
}
fn render(p:settings.Plan,t:f64,into:fields.Frame)->Result<fields.Frame,String> {
    return fields.write(p,0,t,into,fn(q)=>fields.still());
}
record Series {early:Digest,later:Digest,last:Digest,off:Digest,}
fn seek(p:settings.Plan,expected:Series)->Result<Bool,String> {
    let first=render(p,2f64,fields.blank(p,true))?;
    let end=render(p,18f64,first)?;
    let off=render(p,-1f64,end)?;
    let replay=render(p,2f64,off)?;
    let later=render(p,2.5f64,replay)?;
    return Ok(first.data==replay.data && first.data!=later.data &&
        digest(first)==expected.early && digest(end)==expected.last && digest(off)==expected.off &&
        digest(later)==expected.later && digest(replay)==expected.early);
}
fn d(n:u32,data:u32,ids:u32)->Digest {return Digest{live:n,data:data,ids:ids};}
fn verify(name:String,s:Series)->Bool {
    return fixture.plan(name).fold(fn(p)=>seek(p,s).fold(fn(ok)=>ok,fn(e)=>false),fn(e)=>false);
}
fn test_aurora_frames_and_birth_ids_match_after_nonsequential_seeks()->Bool {
    let expected=Series{early:d(200,1706965411,259037694),later:d(242,415466008,3624715997),
        last:d(297,1482348370,4136670843),off:d(0,2010656005,4207386686)};
    return verify("aurora",expected);
}
fn test_embers_frames_and_birth_ids_match_after_nonsequential_seeks()->Bool {
    let expected=Series{early:d(62,3406796897,3457060443),later:d(67,905786676,1213693300),
        last:d(67,1834848294,2664679755),off:d(0,4014635013,2414890914)};
    return verify("embers",expected);
}
fn test_dust_wall_frames_and_birth_ids_match_after_nonsequential_seeks()->Bool {
    let expected=Series{early:d(115,1529781348,2274593298),later:d(117,3189404720,3810671334),
        last:d(131,1066202993,2048981086),off:d(0,2114216453,2395307674)};
    return verify("dust-wall",expected);
}
fn test_wake_frames_and_birth_ids_match_after_nonsequential_seeks()->Bool {
    let expected=Series{early:d(118,2605575764,2643266774),later:d(111,2331905265,2541730532),
        last:d(126,614595607,1272946143),off:d(0,872502341,1683739875)};
    return verify("wake",expected);
}
