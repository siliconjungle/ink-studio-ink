module Studio.RenderSplatUploadTests;

import "../src/render_splat_upload.ink" as u;
import "../src/render_splats.ink" as splats;
import "../src/render_budget.ink" as budget;
import "../src/splats_lod.ink" as lod;
import "../src/rig.ink" as r;

// Studio ee23e527, p79-splat-lod.writeRow, rendering/splats.upload,
// frame-budget.uploadRows and Slate e1d8ce65 app.js textureRows.
fn sample()->u.StaticSplat {
    let cov=lod.Cov{a:2f64,b:0.1f64,c:-0.2f64,d:3f64,e:0.01f64,f:4f64};
    return u.StaticSplat{position:r.point(-1f64,0.5f64,2f64),color:r.point(0.5f64,0.25f64,1f64),
        opacity:0.75f64,cov:cov,normal:None};
}
fn test_native_four_texels()->Bool {
    let row:List<f32>=[-1.0,0.5,2.0,2.25,2.0,0.1,-0.2,16728192.0,3.0,0.01,4.0,0.0,0.0,0.0,0.0,0.0];
    return u.pack([sample()],3f64).fold(fn(q)=>q==row,fn(error)=>false);
}
fn rejected(s:u.StaticSplat,scale:f64)->Bool {
    return u.pack([s],scale).fold(fn(q)=>false,fn(error)=>true);
}
fn test_invalid_native_channels()->Bool {
    let s=sample();
    return rejected(s,0f64) && rejected(s,10.01f64) &&
        rejected(u.StaticSplat{..s,color:r.point(1f64,-0.01f64,0f64)},3f64) &&
        rejected(u.StaticSplat{..s,normal:Some(r.zero())},3f64) &&
        rejected(u.StaticSplat{..s,cov:lod.Cov{..s.cov,b:7f64}},3f64) &&
        rejected(u.StaticSplat{..s,position:r.point(1000001f64,0f64,0f64)},3f64);
}
fn span(a:u32,b:u32)->budget.Span {return budget.Span{start:a,end:b};}
fn layout(n:u32,cap:u32)->u.Layout {
    return u.layout(n*16,n,cap).fold(fn(l)=>l,fn(e)=>u.Layout{count:0,capacity:0,rows:0,words:0});
}
fn transfer(x:u32,y:u32,w:u32,h:u32,offset:u32,pad:u32)->u.Transfer {
    let rect=splats.Rectangle{x:x,y:y,width:w,height:h,offset:offset};
    return u.Transfer{rect:rect,read:w*h*4-pad,zeros:pad};
}
fn test_exact_actor_writes_never_fill_the_neighbors()->Bool {
    let l=layout(1025,0);
    let expected=[transfer(2040,0,8,1,8160,0),transfer(0,1,2048,1,8192,0),transfer(0,2,4,1,16384,0),
        transfer(0,1,4,1,8192,0)];
    let writes=u.exact(l,[span(510,1025),span(513,513),span(512,513)]);
    return writes.fold(fn(t)=>t==expected,fn(e)=>false);
}
fn test_replacement_and_stage_clear_incomplete_last_row()->Bool {
    let l=layout(513,0);
    let initial=u.full(l);
    let expected=[transfer(0,1,2048,1,8192,8176)];
    return initial.allocate && initial.next.live==[1,1] && initial.writes==[transfer(0,0,2048,2,0,8176)] &&
        u.stage(l,[0,1],0).fold(fn(q)=>q==expected,fn(e)=>false);
}
fn test_animation_dirty_gap_and_capacity_padding()->Bool {
    let l=layout(2,3072);
    let expected=[transfer(0,0,2048,3,0,24544),transfer(0,5,2048,1,40960,8192)];
    return u.stage(l,[1,0,1,0,0,1],1).fold(fn(q)=>q==expected,fn(e)=>false);
}
fn test_bad_lengths_overflow_and_spans_are_rejected_before_upload()->Bool {
    let l=layout(2,16);
    return u.layout(31,1,1).fold(fn(v)=>false,fn(e)=>true) &&
        u.layout(32,2,1).fold(fn(v)=>false,fn(e)=>true) &&
        u.layout(32,3,3).fold(fn(v)=>false,fn(e)=>true) &&
        u.layout(0,0,268434945).fold(fn(v)=>false,fn(e)=>true) &&
        u.exact(l,[span(0,1),span(2,3)]).fold(fn(v)=>false,fn(e)=>true) &&
        u.exact(l,[span(2,0)]).fold(fn(v)=>false,fn(e)=>true) &&
        u.stage(l,[0,1],0).fold(fn(v)=>false,fn(e)=>true);
}
// app.js streamRowNeedsUpload: effect slots 2 and 3 are not actor
// visibility. Slot 512 at y=-30 is live. Move below, hold, reappear.
fn attempt(before:u.Resident,y:f32)->Result<u.Plan,String> {
    let l=layout(513,0);
    var data:Buffer<f32>=buffer_fill(8208,0.0);
    data=data.set(35,1.0).set(8193,y).set(8195,1.0);
    return u.stream(l,data,before,[1,1],[span(2,4)]);
}
fn update(before:u.Resident,y:f32)->u.Plan {
    return attempt(before,y).fold(fn(p)=>p,fn(e)=>u.full(layout(0,0)));
}
fn test_stream_clears_once_ignoring_visible_effect_slots()->Bool {
    let init=u.full(layout(513,0));
    let a=update(init.next,-30.0);
    let b=update(a.next,-30.0);
    let c=update(b.next,-50.0);
    let d=update(c.next,-50.0);
    let e=update(d.next,0.0);
    let second=transfer(0,1,2048,1,8192,8176);
    return !a.allocate && a.next.live==[0,1] && a.writes==[transfer(0,0,8,1,0,0),transfer(16,0,2032,1,64,0),second] &&
        b.writes==[second] && c.writes==[second] && d.next.live==[0,0] && length(d.writes)==0 &&
        e.writes==[second] && e.next.live==[0,1];
}
fn test_row_growth_reallocates_before_any_partial_update()->Bool {
    let old=u.full(layout(512,0));
    return attempt(old.next,-50.0).fold(fn(p)=>p==u.full(layout(513,0)),fn(e)=>false);
}
fn test_effects_take_whole_rows_and_leave_edge_slots()->Bool {
    let l=layout(1,1536);
    let old=u.full(l);
    let writes=[transfer(0,0,2044,1,0,8160),transfer(4,2,2044,1,16400,8176)];
    let q=u.stream(l,buffer_fill(16,0.0),old.next,[1,1,1],[span(511,1025)]);
    return q.fold(fn(p)=>p.next.live==[0,1,0] && p.writes==writes,fn(e)=>false);
}
fn test_padded_payload_keeps_auxiliary_words_and_clears_tail()->Bool {
    var data:Buffer<f32>=buffer_fill(8208,0.0);
    data=data.set(8191,17.0).set(8195,1.0).set(8203,32768.0).set(8207,-1.0);
    let t=transfer(0,1,2048,1,8192,8176);
    let q=u.payload(data.freeze(),t);
    return q.fold(fn(row)=>length(row)==8192 && row.at_or(0,1.0)==0.0 && row.at_or(3,0.0)==1.0 &&
        row.at_or(11,0.0)==32768.0 && row.at_or(15,0.0)== -1.0 &&
        row.at_or(16,1.0)==0.0 && row.at_or(8191,1.0)==0.0,fn(e)=>false);
}
fn test_reject_stale_source_and_invalid_effect_ranges()->Bool {
    let l=layout(1,0);
    let t=transfer(0,0,4,1,0,0);
    let prior=u.full(l).next;
    return u.payload([],t).fold(fn(p)=>false,fn(e)=>true) &&
        u.stream(l,buffer_fill(16,0.0),prior,[1],[span(0,1),span(0,1)]).fold(fn(q)=>false,fn(e)=>true) &&
        u.stream(l,buffer_fill(32,0.0),prior,[1],[]).fold(fn(q)=>false,fn(e)=>true);
}

fn test_competing_draws()->Bool {
    return u.shares([830,830],830)==[415,415] && u.shares([830,301],830)==[529,301] &&
        u.shares([301,830],830)==[301,529] && u.shares([0,52,52,52],52)==[0,17,17,18] &&
        u.shares([3,1,4],30)==[3,1,4] && u.shares([0,1,0,2],1)==[0,0,0,1] &&
        u.shares([],1)==[] && u.shares([2,4],0)==[0,0];
}

// ee23e527e767bd90a47edc8a817c6774dbfd7a83 rendering/splats.js.
// Replay each recorded texSubImage2D into a Float32Array filled with -9.
// In the submitted interval word i is i/4, except for opacity at lane 3.
fn lane(i:u32)->f32 {
    if rem_or(i,16,0)==3 {return if i==8195 {0.0} else {1.0};}
    return f32_from_f64(f64_from_u32(i)*0.25f64);
}
fn residentSource(slots:u32,first:u32,last:u32)->List<f32> {
    let initial:Buffer<f32>=buffer_fill(slots*16,3.0);
    let words=repeat_until(16*(last-first),initial,fn(v)=>false,
        fn(i)=>fn(v)=>v.set(16*first+i,lane(16*first+i)));
    return words.freeze();
}
fn test_actor_crosses_512_without_clobbering_either_neighbor()->Bool {
    let src=residentSource(515,511,514);
    let s=u.upload512(buffer_fill(8240,-9.0),src,511,514);
    let a=s.texture.freeze();
    return s.error=="" && s.writes==[transfer(2044,0,4,1,8176,0),transfer(0,1,8,1,8192,0)] &&
        a.at_or(8175,0.0)== -9.0 && a.at_or(8176,0.0)==2044.0 && a.at_or(8195,1.0)==0.0 &&
        a.at_or(8223,0.0)==2055.75 && a.at_or(8224,0.0)== -9.0;
}
fn test_three_rectangles_preserve_all_packed_attributes()->Bool {
    let src=residentSource(14,2,13);
    let s=u.upload(buffer_fill(224,-9.0),src,2,13,3);
    let a=s.texture.freeze();
    let writes=[transfer(8,0,4,1,32,0),transfer(0,1,12,3,48,0),transfer(0,4,4,1,192,0)];
    return s.error=="" && s.writes==writes && a.drop(32).take(176)==src.drop(32).take(176) &&
        a.at_or(31,0.0)== -9.0 && a.at_or(32,0.0)==8.0 && a.at_or(207,0.0)==51.75 && a.at_or(208,0.0)== -9.0;
}
fn test_empty_and_rejected_uploads_leave_resident_rows_untouched()->Bool {
    let src=residentSource(2,0,2);
    let empty=u.upload(buffer_fill(16,-9.0),src,2,2,3);
    let missing=u.upload(empty.texture,src,0,2,3);
    let width=u.upload(missing.texture,src,0,1,0);
    let past=u.upload512(width.texture,src,0,3);
    return empty.error=="" && empty.writes==[] && missing.error=="Splat destination too small" &&
        width.error=="Invalid splat texture range" && past.error==width.error &&
        past.texture.freeze()==buffer_fill(16,-9.0).freeze();
}
fn test_submit_clears_only_padding_and_rejects_a_stale_tail_atomically()->Bool {
    let src=residentSource(2,0,2);
    let a=transfer(0,0,4,1,0,0);
    let stale=transfer(4,0,8,1,16,0);
    let partial=transfer(4,0,8,1,16,16);
    let failed=u.submitPlan(buffer_fill(64,-9.0),src,[a,stale]);
    let ok=u.submitPlan(failed.texture,src,[partial]);
    let dst=ok.texture.freeze();
    return failed.error=="Invalid splat upload plan" && failed.writes==[] && ok.error=="" &&
        dst.take(16)==buffer_fill(16,-9.0).freeze() && dst.drop(16).take(16)==src.drop(16) &&
        dst.drop(32).take(16)==buffer_fill(16,0.0).freeze() && dst.drop(48)==buffer_fill(16,-9.0).freeze();
}
