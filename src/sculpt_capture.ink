module Studio.SculptCapture;

import "rig.ink" as r;
import "sculpt.ink" as model;
import "geometry_sdf.ink" as sdf;
import "rig_bake.ink" as rig;
import "gaussian.ink" as gaussian;
import "noise.ink" as noise;
import "splat_builder.ink" as builder;

// makeSculpt's retained geometry with the character capture sink. Spacing
// belongs to the part at authoring time, occlusion belongs to the bake.
record Sculpt {
    res:f64, aoR:f64, aoK:f64, nextGroup:u32,
    solids:Buffer<rig.Part>, cuts:Buffer<rig.Part>, ghosts:Buffer<rig.Part>,
}
record Options { group:u32, blend:f64, spacing:f64, negative:Bool, ghost:Bool, }
record Group { next:Sculpt, options:Options, }
record Capture { next:Sculpt, scene:builder.Builder, points:List<gaussian.SkinPoint>, }

pub fn makeSculpt()->Sculpt {
    return Sculpt{res:0.09f64,aoR:0.14f64,aoK:1.5f64,nextGroup:1,
        solids:Buffer.empty(),cuts:Buffer.empty(),ghosts:Buffer.empty()};
}
pub fn defaults()->Options {
    return Options{group:0,blend:0f64,spacing:0f64,negative:false,ghost:false};
}
pub fn grp(s:Sculpt,k:f64)->Group {
    let o=Options{..defaults(),group:s.nextGroup,blend:k};
    return Group{next:Sculpt{..s,nextGroup:s.nextGroup+1},options:o};
}
pub fn add(s:Sculpt,shape:model.Model,binding:Option<rig.Binding>,o:Options)->Sculpt {
    let id=if o.group==0 {s.nextGroup} else {o.group};
    let counter=if o.group==0 {s.nextGroup+1} else {s.nextGroup};
    let res=if o.spacing==0f64 {s.res} else {o.spacing};
    let p=rig.Part{geometry:shape,group:id,blend:o.blend,spacing:res,binding:binding};
    if o.ghost { return Sculpt{..s,nextGroup:counter,ghosts:s.ghosts.push(p)}; }
    if o.negative { return Sculpt{..s,nextGroup:counter,cuts:s.cuts.push(p)}; }
    return Sculpt{..s,nextGroup:counter,solids:s.solids.push(p)};
}

// S.tube interpolates radii by cumulative distance, not point index.
pub fn taper(points:List<r.Point>,base:f64,tip:f64)->model.Model {
    let path=sdf.path(points);
    var radii:Buffer<f64>=Buffer.empty();
    for seg in path.segments {
        radii=radii.push(r.mix(base,tip,seg.base)).push(r.mix(base,tip,seg.tip));
    }
    return sdf.tube(path,radii.freeze(),r.max(base,tip));
}

pub fn bake(s:Sculpt,b:builder.Builder)->Capture {
    let authored=rig.RigSculpt{solids:s.solids.freeze(),cuts:s.cuts.freeze(),ghosts:s.ghosts.freeze(),
        occlusion_step:s.aoR,occlusion_strength:s.aoK};
    let points=rig.bind_from(authored,b.settings.seed,b.settings.random);
    // Character.capture draws one shade jitter per committed point. No
    // jitter for rejected projections and no draws for empty captures.
    let stream=noise.advance(b.settings.random,length(points));
    let settings=builder.Settings{..b.settings,random:stream,born:None,wet:None};
    let next=Sculpt{..makeSculpt(),res:s.res,aoR:s.aoR,aoK:s.aoK,nextGroup:s.nextGroup};
    return Capture{next:next,scene:builder.Builder{..b,settings:settings},points:points};
}
