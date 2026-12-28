module Studio.RenderShadowFieldTest;
import "../src/render_shadow_field.ink" as f;
import "../src/render_shadow_volume.ink" as shadow;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as math;

// Slate scene.js and render/moon-shadows.js e1d8ce65. Triangles with a
// single X coordinate put each padding class on a light-space boundary.
fn field(pot:f64)->f.Surface {
    let names=["deck","stone","leaves","powder","mushroom","windway","marker","pot","actor","bark"];
    let parts=names.map_indexed(fn(i)=>fn(k)=>f.Part{key:k,first:i*3,count:3,slot:35});
    var data:Buffer<f64>=Buffer.empty();
    for x in [0f64,0f64,17f64,0f64,2.75f64,6f64,4f64,math.fround(pot),0f64,17f64] {
        for j in 0..3 {data=data.push(x).push(0f64).push(0f64).push(0f64).push(0f64);}
    }
    return f.Surface{..f.surface(1,data.freeze(),0,parts),deckCount:3,
        characters:[f.Span{first:24,count:3}],changes:[f.Span{first:21,count:3}]};
}
fn above()->f.Light {return f.light(r.zero(),2f64,r.point(0f64,1f64,0f64));}
fn plan(c:f.Cache,s:f.Surface,l:f.Light,m:f.Motion,deferred:Bool)->f.Plan {
    return f.prepare(c,s,l,m,deferred).fold(fn(v)=>v,fn(e)=>
        f.plan(f.empty(),shadow.Volume{center:r.zero(),extent:1f64,basis:shadow.absent()},l,false,false,[999],false));
}
fn test_field_and_falling_tree()->Bool {
    let s=field(7f64);
    let a=plan(f.empty(),s,above(),f.still(),false);
    let boxes=a.next.casters;
    let forced=f.runs(boxes,a.volume,8,[]);
    return a.redraw&&a.replace&&a.spans==[3,3,12,9]&&forced==[3,6,12,9,27,3]&&
        boxes.map(fn(c)=>c.box.radius.x)==[0.08f64,2f64,0.76f64,4f64,2f64,0.08f64,2f64]&&
        f.runs(boxes,a.volume,8,[false,true])==[3,3,12,9,27,3];
}
fn test_revised_pottery_bounds()->Bool {
    let a=plan(f.empty(),field(7f64),above(),f.still(),false);
    let motion=f.Motion{..f.still(),geometry:1};
    let b=plan(a.next,field(2.01f64),above(),motion,false);
    let c=plan(b.next,field(2.01f64),above(),motion,false);
    return b.redraw&&!b.replace&&b.spans==[3,3,12,12]&&!c.redraw&&length(c.spans)==0&&
        b.next.casters.map(fn(v)=>v.box.radius.x).at_or(5,0f64)==0.015f64&&
        b.next.casters.map(fn(v)=>v.box.center.x).at_or(5,0f64)==2.009999990463257f64;
}
fn test_fallback_and_deferred_clear()->Bool {
    let s=field(7f64);
    let light=f.Light{..above(),center:r.point(90f64,0f64,0f64)};
    let clear=plan(f.empty(),s,light,f.still(),true);
    let skip=plan(f.empty(),s,light,f.still(),false);
    let missing=f.Surface{..s,parts:s.parts.take(9)};
    let whole=plan(f.empty(),missing,light,f.still(),true);
    return clear.clearTriangle&&clear.spans==[3,3]&&!skip.clearTriangle&&skip.spans==[]&&
        whole.spans==[3,21,27,3]&&!whole.clearTriangle&&f.fieldVolumes(f.Surface{..s,actorOrSkin:true})==[];
}
fn step(c:f.Cache,s:f.Surface,phase:f64,x:f64,actor:f64)->f.Plan {
    let l=f.Light{..above(),extent:16.5f64,center:r.point(0.1f64,0.3f64,-4f64),size:1280,
        stable:true,tolerance:0.25f64,direction:r.point(x,1f64,0f64)};
    let m=f.Motion{..f.still(),actor:[actor],wind:1f64,phase:phase,hz:16f64};
    return plan(c,s,l,m,false);
}
// From the original prepare() through its early-out, using the campaign's
// 16 Hz wind clock, 1/4 texel tolerance and 1/512 actor quantization.
fn test_projection_reuse()->Bool {
    let s=field(7f64);
    let a=step(f.empty(),s,0f64,0f64,0f64);
    let b=step(a.next,s,0.06f64,0.00015f64,0.0009f64);
    let c=step(b.next,s,0.0625f64,0.00015f64,0.0009f64);
    let d=step(c.next,s,0.063f64,0.00015f64,0.001f64);
    let e=step(d.next,s,0.064f64,0.0003f64,0.001f64);
    let last=step(e.next,s,0.065f64,0.00031f64,0.001f64);
    return a.redraw&&!b.redraw&&c.redraw&&d.redraw&&e.redraw&&!last.redraw&&
        a.volume.center==r.point(0.103125f64,0.3f64,-3.99609375f64)&&d.volume==a.volume&&
        math.abs(e.volume.center.x-0.10321500435127448f64)<1e-12f64&&last.volume==e.volume;
}

// Light strength, filter and receiver bias are live uniforms. They
// change on a cache hit without a raster pass, even after a disabled frame.
fn test_resume_and_invalidation()->Bool {
    let s=field(7f64);
    let m=f.still();
    let a=plan(f.empty(),s,above(),m,false);
    let off=plan(a.next,s,f.Light{..above(),strength:0f64},m,false);
    let resumed=plan(off.next,s,f.Light{..above(),strength:0.31f64,filter:2.25f64,bias:0.049f64},m,false);
    let skin=plan(resumed.next,s,above(),f.Motion{..m,skin:1},false);
    let contact=plan(skin.next,s,above(),f.Motion{..m,skin:1,foliage:2},false);
    let hidden=plan(contact.next,s,above(),f.Motion{..m,skin:1,foliage:2,dead:[4]},false);
    let other=plan(a.next,f.Surface{..s,id:2},above(),m,false);
    return !off.redraw&&off.strength==0f64&&!resumed.redraw&&resumed.strength==0.31f64&&
        resumed.filter==2.25f64&&resumed.bias==0.049f64&&skin.redraw&&contact.redraw&&hidden.redraw&&
        !hidden.replace&&other.redraw&&other.replace;
}
fn test_invalid_requests()->Bool {
    let l=above();
    let s=field(1f64);
    return f.prepare(f.empty(),s,f.Light{..l,size:127},f.still(),false).fold(fn(v)=>false,fn(e)=>true)&&
        f.prepare(f.empty(),f.Surface{..s,castStart:1},l,f.still(),false).fold(fn(v)=>false,fn(e)=>true);
}
// shadow-volume.js rejects only a proven separation. A NaN coordinate
// propagates through the envelope and a NaN mode requests the usual test.
fn test_conservative_classification()->Bool {
    let a=shadow.envelope([math.nan(),0f64,0f64,99f64,0f64,0f64],0,6,3,12,6,0.015f64);
    let v=shadow.volume(r.zero(),1f64,shadow.absent(),shadow.axes(above().direction),128,0f64,false);
    let b=shadow.envelope([99f64,0f64,0f64],0,3,3,18,3,0.015f64);
    return is_nan(a.radius.x)&&shadow.runs([a,b],v,[math.nan(),math.nan()])==[12,6];
}

// e1d8ce65 abbey/render.js advance. Per-bone masks are sampled on
// every draw. The common object envelope uses Float32 world positions.
fn bones(entries:List<f.Indexed>)->Bool {
    let v=shadow.volume(r.zero(),2f64,shadow.absent(),shadow.axes(above().direction),128,0f64,false);
    return entries.map(fn(p)=>p.box.center.x).at_or(0,0f64)==0.6999999769032001f64&&
        entries.map(fn(p)=>p.box.radius.x).at_or(2,0f64)==0.614999975413084f64&&
        f.indexedRuns(entries,v,[],[])==[45,18]&&
        f.indexedRuns(entries,v,[],[16])==[45,6,54,9]&&
        f.indexedRuns(entries,v,[],[34])==[51,3]&&
        f.indexedRuns(entries,v,[],[50])==[]&&f.indexedRuns(entries,v,[true],[])==[];
}
fn test_indexed_fragments()->Bool {
    let points=[r.point(0f64,1f64,0f64),r.point(1f64,0f64,1f64),r.point(2f64,-1f64,0f64)];
    let m=r.axes(r.point(0f64,0f64,1.2f64),r.point(0f64,2f64,0f64),r.point(-1f64,0f64,0f64));
    let t=r.Transform{axes:m,offset:r.point(0.1f64,2f64,0f64)};
    let cuts=[f.Piece{id:1,count:6},f.Piece{id:4,count:3},f.Piece{id:5,count:9}];
    return f.indexed(points,t,0,45,18,cuts).fold(fn(a)=>bones(a),fn(e)=>false)&&
        f.indexed(points,t,0,45,18,cuts.take(2)).fold(fn(a)=>false,fn(e)=>true);
}
