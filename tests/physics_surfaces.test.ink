module StudioPhysicsSurfaceTests;
import "../src/physics_stamps.ink" as s;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// ee23e527 pa9-surface-state.appearance, PixelLook.nearest
fn test_saturated_roof_darkens_and_smooths_preserving_solid_palette()->Bool {
    let palette=[0f64,64f64,128f64,192f64,255f64].map(fn(v)=>r.point(v,v,v));
    let ids:List<u32>=[1,2,3,4,9];
    let wet=s.scalar("wetness",1f64,s.rectangle(s.full()));
    let surface=s.chart("roof",s.uv(1f64,1f64),s.defaults(),[wet]);
    let sample=s.sample(surface,s.uv(0.5f64,0.5f64)).fold(fn(v)=>v,fn(e)=>s.emptySample());
    let painted=s.finish(ids,palette,r.point(1f64,1f64,1f64),0.8f64,sample);
    return painted.surfaceId=="roof" && painted.indices==[1,1,2,3,1] && painted.roughness==0.25f64 &&
        g.abs(painted.albedo.x-0.64f64)<1e-8f64 && g.abs(painted.albedo.y-0.72f64)<1e-8f64 &&
        g.abs(painted.albedo.z-0.8f64)<1e-8f64 && s.ramp(ids,palette,s.emptySample())==ids;
}
fn test_padding_and_split_triangle_correspondence()->Bool {
    let a=s.Corner{chart:"roof",uv:s.uv(0f64,0f64)};
    let b=s.Corner{..a,uv:s.uv(1f64,0f64)};
    let c=s.Corner{..a,uv:s.uv(0f64,1f64)};
    let w=[0.25f64,0.25f64,0.5f64];
    let seam=s.corresponding([a,b,s.Corner{..c,chart:"wall"}],w);
    let inside=s.corresponding([a,b,c],w);
    return seam.fold(fn(v)=>v==None,fn(e)=>false) &&
        inside.fold(fn(v)=>v==Some(s.Corner{..a,uv:s.uv(0.25f64,0.5f64)}),fn(e)=>false) &&
        s.corresponding([a,b,c],[1f64,1f64,0f64]).fold(fn(v)=>false,fn(e)=>true) &&
        s.editBounds(None).fold(fn(v)=>v==s.full(),fn(e)=>false) &&
        s.editBounds(Some(s.uv(0.1f64,0.2f64))).fold(fn(v)=>v.high==s.uv(0.9f64,0.8f64),fn(e)=>false) &&
        s.editBounds(Some(s.uv(0.5f64,0f64))).fold(fn(v)=>false,fn(e)=>true);
}
fn test_channel_units_count_surrogate_pairs()->Bool {
    let part="🌦🌦🌦🌦🌦🌦🌦🌦";
    let half=string_concat(part,part);
    let rain=s.Channel{..s.number("rain",0f64,0f64,1f64),units:string_concat(half,half)};
    return s.channels([rain]).fold(fn(v)=>length(v)==7,fn(e)=>false) &&
        s.channels([s.Channel{..rain,units:string_concat(rain.units,"x")}]).fold(fn(v)=>false,fn(e)=>true);
}

fn roofHit(rows:List<s.Projector>,z:f64,direction:f64,id:String,wet:f64)->Bool {
    let hit=s.projected(rows,r.point(1f64,0.5f64,z),r.point(0f64,0f64,direction));
    return hit.chart==id && hit.uv==s.uv(0.25f64,0.5f64) && s.get(hit,"wetness").scalar==wet;
}
fn test_skew_roofs_choose_nearest_chart_then_check_stamp_depth_and_facing()->Bool {
    let wet=s.Stamp{..s.scalar("wetness",1f64,s.rectangle(s.full())),frontOnly:true,maxDepth:0.01f64};
    let p=s.plane("roof",r.zero(),r.point(2f64,0f64,0f64),r.point(1f64,1f64,0f64));
    let roof=s.Plane{..p,twoSided:true,stamps:[wet]};
    let other=s.Plane{..roof,id:"second",origin:r.point(0f64,0f64,0.04f64)};
    let rows=s.projection([roof,other],s.defaults(),false).fold(fn(v)=>v,fn(e)=>[]);
    return roofHit(rows,0.01f64,1f64,"roof",1f64) && roofHit(rows,0.01f64,-1f64,"roof",0f64) &&
        roofHit(rows,0.02f64,1f64,"roof",0f64) && roofHit(rows,0.035f64,1f64,"second",1f64) &&
        s.locate(rows,r.point(1f64,0.5f64,0.09f64),r.point(0f64,0f64,1f64)).chart=="" &&
        s.projection([s.Plane{..p,v:p.u}],s.defaults(),true).fold(fn(v)=>false,fn(e)=>true);
}
