module StudioPhysicsClipTests;
import "../src/physics_deflate.ink" as transport;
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

fn compressed()->Result<Bool,String> {
    let p=encode(3)?;
    let input=delta.Compact{format:"ink-cloth-delta-v1",header:p.header,frameCount:3,step:0.001f64,byteLength:84,data:"eJxjYWBgYmBgYGGA0GigwR6VxqKCwZ7hP2M9lGPHwMDIwAAAeIAEiA=="};
    let expected=delta.open(p)?;
    let decoded=delta.openCompact(input)?;
    return Ok(decoded==expected);
}
fn test_open_compressed_clip_from_original_runtime()->Bool {return compressed().fold(fn(v)=>v,fn(e)=>false);}

fn dynamicClip()->Result<Bool,String> {
    let payload=encode(3)?;
    let input=delta.Compact{format:"ink-cloth-delta-v1",header:payload.header,frameCount:128,step:0.001f64,byteLength:1584,
        data:"eJzVlLERwCAMA0WOQZgEPAqbwGhsRoq4SQ6UwhQgFypcSP7CHrgAeDz+UU1vX6dKtzyuOzYFnYyttLSQZWIRcECaGs82NptXpts9OTdCWVqklE3BBp3ImVEOOW1I+UzO/HHg53GskpJTRHp1GZ2nxeKowQ1C8Lba"};
    let clip=delta.openCompact(input)?;
    let at=review.sample(clip,31f64/30f64)?;
    let end=review.sample(clip,clip.duration)?;
    return Ok(at.at_or(2,r.zero()).y==0.375f64 && end.at_or(2,r.zero()).y==0.125f64 &&
        end.at_or(1,r.zero()).x==32.766998291015625f64);
}
fn test_dynamic_huffman_review_survives_four_key_restarts()->Bool {
    return dynamicClip().fold(fn(v)=>v,fn(e)=>false);
}
fn transfer()->Result<Bool,String> {
    let p=encode(32)?;
    let original=delta.open(p)?;
    let compact=delta.packCompact(original,0.001f64)?;
    let result=delta.openCompact(compact)?;
    return Ok(result==original && compact.byteLength==432 && string_byte_len(compact.data)<432 &&
        delta.openCompact(delta.Compact{..compact,byteLength:431}).fold(fn(v)=>false,fn(e)=>true) &&
        delta.openCompact(delta.Compact{..compact,data:"eJxjYWBgYmBgYGGA0GigwR6VxqKCwZ7hP2M9lGPHwMDIwAAAeIAEiA=="}).fold(fn(v)=>false,fn(e)=>true));
}
fn test_pack_compact_shrinks_sparse_clip_and_rejects_wrong_inflated_size()->Bool {
    return transfer().fold(fn(v)=>v,fn(e)=>false);
}

// This exact fixed-code zlib stream was opened by phf-cloth-review.open
// on the pin. Its last free coordinate decoded as 0.0010000000474974513.
fn portable()->Result<Bool,String> {
    let p=encode(3)?;
    let c=delta.open(p)?;
    let saved=delta.packCompact(c,0.001f64)?;
    let broken=delta.Compact{..saved,data:"eAFjYWBgYmBgYGFgYGBiwAAN9gxg0GDPgAM0MNgz/GesZwCDBjsGBkYGBgB4gASJ"};
    return Ok(saved.data=="eAFjYWBgYmBgYGFgYGBiwAAN9gxg0GDPgAM0MNgz/GesZwCDBjsGBkYGBgB4gASI" &&
        delta.openCompact(broken).fold(fn(v)=>false,fn(e)=>true) &&
        delta.openCompact(delta.Compact{..saved,data:"eJx==="}).fold(fn(v)=>false,fn(e)=>true));
}
fn test_writer_bytes_open_in_original_and_damaged_checksum_is_rejected()->Bool {
    return portable().fold(fn(v)=>v,fn(e)=>false);
}

fn storedClip()->Result<Bool,String> {
    let raw=cloth.index(192).map(fn(i)=>144+rem_or(i,112,0));
    let data=transport.write(raw);
    let expanded=transport.read(data,192)?;
    return Ok(expanded==raw && string_byte_len(data)==272 &&
        transport.read(string_concat(data,"AAAA"),192).fold(fn(v)=>false,fn(e)=>true));
}
fn test_high_entropy_payload_uses_stored_block_and_rejects_trailing_bytes()->Bool {
    return storedClip().fold(fn(v)=>v,fn(e)=>false);
}
