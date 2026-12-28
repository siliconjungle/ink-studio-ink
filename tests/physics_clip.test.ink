module StudioPhysicsClipTests;
import "../src/physics_clip.ink" as delta;
import "../src/physics_review.ink" as review;
import "../src/physics_cloth.ink" as cloth;
import "../src/rig.ink" as r;

// Original phf-cloth-review.pack inflated bytes at ee23e527. Point 1
// alternates at both signed limits. Point 2 is protected, so remains exact.
fn frame(i:u32)->List<r.Point> {
    let x=if i==0 {0f64} else {if (i&1)==1 {32.767f64} else {-32.768f64}};
    return [r.point(choose(i==0,0f64,1f64),0f64,0f64),r.point(x,1f64,0f64),
        r.point(1f64,f64_from_u32(i)*0.125f64,0f64),r.point(0f64,0f64,choose(i==2,0.0008f64,0f64))];
}
fn encode(n:u32)->Result<delta.Payload,String> {
    let h=review.Header{nu:2,nv:2,fps:30,sourceTime:5f64,regions:["pin","free","protected","free"]};
    let clip=review.clip(h,cloth.index(n).map(fn(i)=>frame(i)))?;
    return delta.pack(clip,0.001f64);
}
fn short()->Result<Bool,String> {
    let p=encode(3)?;
    let c=delta.open(p)?;
    let x=review.sample(c,2f64/30f64)?;
    let corrupt=delta.Payload{..p,bytes:buffer(p.bytes).set(7,2).freeze()};
    return Ok(p.bytes.take(12)==[4,0,0,2,0,0,0,4,0,0,0,2] &&
        p.bytes.drop(60)==[0,0,0,0,128,0,63,0,255,1,127,0,0,0,0,0,0,128,62,0,0,1,0,0] &&
        x.at_or(3,r.zero()).z==0.0010000000474974513f64 && x.at_or(1,r.zero()).x== -32.768001556396484f64 &&
        delta.open(corrupt).fold(fn(v)=>false,fn(e)=>true));
}
fn test_lane_bytes_wrap_and_protected_regions_reject_lossy_widths()->Bool {
    return short().fold(fn(v)=>v,fn(e)=>false);
}
fn longClip()->Result<Bool,String> {
    let p=encode(32)?;
    let c=delta.open(p)?;
    let end=review.sample(c,c.duration)?;
    return Ok(length(p.bytes)==432 && p.bytes.drop(420)==[0,0,128,63,255,127,0,0,120,64,0,0] &&
        end.at_or(1,r.zero()).x==32.766998291015625f64 && end.at_or(2,r.zero()).y==3.875f64 && c.header.sourceTime==5f64 &&
        delta.open(delta.Payload{..p,bytes:p.bytes.drop(1)}).fold(fn(v)=>false,fn(e)=>true));
}
fn test_delta_restart_on_frame_31_and_short_final_block()->Bool {
    return longClip().fold(fn(v)=>v,fn(e)=>false);
}
