module StudioPhysicsStampsTests;
import "../src/physics_stamps.ink" as ink;
import "../src/physics_tips.ink" as tips;
import "../src/pixel_brush.ink" as pixel;
import "../src/physics_world.ink" as w;
import "../src/physics_cloth.ink" as cloth;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as g;

// Original KIT.world.runtime.create, ee23e527e767bd90a47edc8a817c6774dbfd7a83.
// The bitmap is authored top row first. Physical stroke width is measured
// on the 2 by 2 rest sheet while the rain-loaded center moves independently.
fn close(a:f64,b:f64)->Bool {return g.abs(a-b)<1e-8f64;}
fn tile()->ink.Brush {
    let clip=ink.rect(ink.uv(0.1f64,0.1f64),ink.uv(0.9f64,0.9f64));
    return ink.bitmap(clip,["#.",".#"]);
}
fn edit()->ink.Stamp {return ink.Stamp{..ink.paint("paint",ink.rgb(255),tile()),strength:0.4f64};}
fn stamps()->List<ink.Stamp> {
    let base=ink.rectangle(ink.full());
    let line=ink.stroke([ink.uv(0.1f64,0.2f64),ink.uv(0.9f64,0.2f64)],0.2f64,0.25f64);
    return [ink.Stamp{..ink.paint("paint",ink.rgb(16711680),base),strength:0.5f64},
        ink.Stamp{..ink.scalar("heat",100f64,line),strength:0.6f64},
        ink.Stamp{..ink.scalar("heat",18f64,tile()),mode:"add",strength:0.25f64},
        ink.Stamp{..ink.scalar("ink",100f64,base),mode:"add"}];
}
fn world()->w.World {
    let at=r.point(-1f64,1f64,-1f64);
    let u=r.point(2f64,0f64,0f64);
    let v=r.point(0f64,0f64,2f64);
    let grid=cloth.Spec{..w.fabricGrid(at,u,v),nu:3,nv:3,stretch:0.001f64,shear:0.001f64};
    let anchors=[w.fixed("a",0,at),w.fixed("b",2,r.add(at,u)),w.fixed("c",6,r.add(at,v)),w.fixed("d",8,r.add(r.add(at,u),v))];
    let water=w.Collector{..w.collector(0.08f64),rain:0.035f64,density:160f64};
    let tarp=w.Shape{..w.sheet("tarp",grid),chart:"woven",mass:2f64,attachments:anchors,water:water,stamps:stamps()};
    let config=w.Config{..w.settings(),ground:-2f64,damping:4f64,surfaceChannels:[ink.number("ink",2f64,0f64,7f64)]};
    return w.deformables(config,[tarp]).fold(fn(q)=>q,fn(e)=>w.World{config:config,meshes:[]});
}
fn state(s:Result<w.State,String>)->w.State {return s.fold(fn(q)=>q,fn(e)=>w.State{shapes:[],events:[],queued:[]});}
fn sample(s:Result<ink.Sample,String>)->ink.Sample {return s.fold(fn(q)=>q,fn(e)=>ink.emptySample());}
fn after(scene:w.World)->w.State {
    let set=state(w.stamp(scene,w.initial(scene,[]),"tarp",edit()));
    return state(w.step(scene,set,w.idle(),0.05f64,0.05f64));
}
fn face(scene:w.World,q:w.State)->ink.Sample {
    return sample(w.surfaceFace(scene,q,"tarp",2,[0.25f64,0.5f64,0.25f64]));
}
fn test_moving_wet_sheet_rest_uv_and_coverage_follow_actual_face_nodes()->Bool {
    let scene=world();
    let next=after(scene);
    let a=face(scene,next);
    let b=sample(w.surfaceState(scene,next,"tarp",ink.uv(0.65f64,0.28f64)));
    let d=sample(w.surfaceState(scene,next,"tarp",ink.uv(1f64,1f64)));
    let paint=ink.get(a,"paint");
    let receipt=foldl(next.events,false,fn(ev)=>fn(prev)=>prev ||
        (ev.kind=="surface-stamped" && ev.shape=="tarp" && ev.chart=="woven" && ev.channel=="paint"));
    return receipt && a.chart=="woven" && a.uv==ink.uv(0.75f64,0.125f64) &&
        close(paint.coverage,0.7f64) && close(paint.color.x,0.4285714285714286f64) &&
        close(paint.color.z,0.5714285714285715f64) && ink.get(a,"ink").scalar==7f64 &&
        close(ink.get(a,"heat").scalar,41.396f64) && close(ink.get(b,"heat").scalar,40.025887999999995f64) &&
        close(ink.get(d,"heat").scalar,20f64) && ink.get(d,"paint").coverage==0.5f64 &&
        ink.get(a,"wetness").scalar==0f64 && close(w.water(w.motion(next,"tarp")).retained,0.007f64);
}
fn test_restore_before_cut_loses_correspondence_but_keeps_uv_and_paint()->Bool {
    let scene=world();
    let next=after(scene);
    let saved=state(w.restore(scene,next.shapes));
    let center=w.motion(saved,"tarp").motion.positions.at_or(4,r.zero());
    let cut=state(w.cut(scene,saved,"tarp",center,0.15f64));
    let later=state(w.step(scene,cut,w.idle(),0.05f64,0.1f64));
    let expected=face(scene,next);
    let live=sample(w.surfaceState(scene,later,"tarp",expected.uv));
    return expected.chart=="woven" && expected==face(scene,saved) && face(scene,later).chart=="" && live==expected &&
        length(w.motion(later,"tarp").stamps)==5 && length(later.queued)==0;
}
fn test_no_invalid_extra_channels_corrupt_rows_or_unsupported_rope_actions()->Bool {
    let cfg=w.settings();
    let line=w.Shape{..w.rope("line",[r.zero(),r.point(1f64,0f64,0f64)]),stamps:[edit()]};
    let scene=world();
    let s=w.initial(scene,[]);
    let bad=ink.Stamp{..edit(),channel:"unconfigured"};
    let row=w.Body{..w.motion(s,"tarp"),stamps:[bad]};
    let reject=w.restore(scene,[row]).fold(fn(q)=>false,fn(e)=>true);
    return reject && w.deformables(cfg,[line]).fold(fn(q)=>false,fn(e)=>true) &&
        w.stamp(scene,s,"tarp",bad).fold(fn(q)=>false,fn(e)=>true) &&
        ink.channels([ink.color("heat")]).fold(fn(q)=>false,fn(e)=>true) &&
        ink.channels([ink.color("wetness")]).fold(fn(q)=>true,fn(e)=>false) &&
        w.surfaceFace(scene,s,"tarp",1,[0f64,1f64,0.1f64]).fold(fn(q)=>false,fn(e)=>true);
}
fn raster()->ink.Tip {
    let settings=pixel.Settings{angle:90f64,size:vec2(4,2),tint:None,dynamics:pixel.no_dynamics()};
    let palette=[pixel.Swatch{id:"blue",color:4495820},pixel.Swatch{id:"red",color:16724736}];
    let brush=pixel.Brush{width:2,height:2,anchor:vec2(0,0),palette:palette,slots:[0,-1,1,1],settings:settings};
    return tips.retained(brush).fold(fn(q)=>q,fn(e)=>ink.emptyTip());
}
fn test_retained_brush_rotation_preserves_transparent_cells_and_source_swatch()->Bool {
    let tip=raster();
    let brush=ink.retained(tip,ink.uv(0.5f64,0.5f64),ink.uv(0.1f64,0.1f64));
    let mark=ink.Stamp{..ink.paint("paint",r.zero(),brush),fromTip:true};
    let chart=ink.chart("woven",ink.uv(2f64,2f64),ink.defaults(),[mark]);
    let first=ink.get(sample(ink.sample(chart,ink.uv(0.5f64,0.5f64))),"paint");
    let second=ink.get(sample(ink.sample(chart,ink.uv(0.4f64,0.3f64))),"paint");
    let hole=ink.get(sample(ink.sample(chart,ink.uv(0.5f64,0.3f64))),"paint");
    return tip.width==2 && tip.height==4 && tip.left== -1 && tip.top== -1 && tip.slots==[1,0,1,0,1,-1,1,-1] &&
        close(first.color.x,0.26666666666666666f64) && close(first.color.y,0.6f64) && close(first.color.z,0.8f64) &&
        second.color==r.point(1f64,0.2f64,0f64) && hole.coverage==0f64;
}

fn test_retained_pigment_keeps_source_ids_and_holes()->Bool {
    let brush=ink.retained(raster(),ink.uv(0.5f64,0.5f64),ink.uv(0.1f64,0.1f64));
    let mark=ink.Stamp{..ink.paint("pigment",r.zero(),brush),fromTip:true};
    let defs=ink.materialChannels([]).fold(fn(a)=>a,fn(e)=>[]);
    let chart=ink.chart("woven",ink.uv(2f64,2f64),defs,[mark]);
    let blue=ink.get(sample(ink.sample(chart,ink.uv(0.5f64,0.5f64))),"pigment");
    let red=ink.get(sample(ink.sample(chart,ink.uv(0.4f64,0.3f64))),"pigment");
    let hole=ink.get(sample(ink.sample(chart,ink.uv(0.5f64,0.3f64))),"pigment");
    return blue.swatch=="blue" && red.swatch=="red" && red.color==ink.rgb(16724736) && hole.coverage==0f64;
}

fn skewBrush(at:r.Point,direction:r.Point)->ink.Plane {
    let base=ink.plane("trim",r.point(0f64,0f64,2f64),r.point(4f64,0f64,0f64),r.point(1f64,2f64,0f64));
    let brush=ink.restBrush(raster(),at,Some(direction),ink.uv(0.25f64,0.5f64));
    let mark=ink.Stamp{..ink.paint("pigment",r.zero(),brush),fromTip:true};
    return ink.Plane{..base,stamps:[mark]};
}
fn paletteAt(s:ink.Sampler,u:f64,v:f64)->String {
    return ink.get(sample(ink.read(s,ink.uv(u,v),0f64,1f64)),"pigment").swatch;
}
fn test_skew_chart_samples_projected_tangent_and_physical_pixel_size()->Bool {
    let p=skewBrush(r.point(2.5f64,1f64,2.01f64),r.point(0f64,1f64,2f64));
    let defs=ink.materialChannels([]).fold(fn(v)=>v,fn(e)=>[]);
    let sampler=ink.restSampler(p,defs).fold(fn(v)=>v,fn(e)=>ink.Sampler{id:"",layers:[],defs:[]});
    return paletteAt(sampler,0.5f64,0.5f64)=="blue" && paletteAt(sampler,0.5f64,0.375f64)=="red" &&
        paletteAt(sampler,0.75f64,0.5f64)=="" && paletteAt(sampler,0.78125f64,0.375f64)=="red";
}
fn rejectedBrush(at:r.Point,direction:r.Point)->Bool {
    let defs=ink.materialChannels([]).fold(fn(v)=>v,fn(e)=>[]);
    return ink.restSampler(skewBrush(at,direction),defs).fold(fn(v)=>false,fn(e)=>true);
}
fn test_rest_tip_requires_in_bounds_anchor_and_nonzero_planar_direction()->Bool {
    let right=r.point(1f64,0f64,0f64);
    return rejectedBrush(r.point(2.5f64,1f64,2.04f64),right) && rejectedBrush(r.point(5f64,1f64,2f64),right) &&
        rejectedBrush(r.point(2.5f64,1f64,2f64),r.point(0f64,0f64,1f64));
}
