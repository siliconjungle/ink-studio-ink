module Studio.SculptAffineTests;
import "../src/sculpt_capture.ink" as s;
import "../src/sculpt_transform.ink" as tr;
import "../src/geometry_sdf.ink" as sdf;
import "../src/rig.ink" as r;
import "../src/sampling.ink" as sample;
import "../src/rig_bake.ink" as rig;
import "../src/splat_builder.ink" as builder;

// ee23e527 kc-data.affineSolidSpace, the transformed block follows a
// stationary stamp. Its returned bounds include ghosts, modelBounds omits them.
fn pose()->r.Transform {
    let axes=r.axes(r.point(-1.5f64,0.25f64,0f64),r.point(0f64,0.75f64,0f64),r.point(0f64,0f64,1f64));
    return r.Transform{axes:axes,offset:r.point(1f64,2f64,3f64)};
}
fn near(a:f64,x:f64)->Bool {return a>x-1e-12f64 && a<x+1e-12f64;}
fn test_affine_rejects_singular_and_pathological_scales()->Bool {
    let a=tr.affine(r.Transform{..pose(),axes:r.diagonal(1f64,0f64,1f64)});
    let b=tr.affine(r.Transform{..pose(),axes:r.diagonal(1f64,0.00001f64,1f64)});
    let c=tr.affine(r.Transform{..pose(),axes:r.diagonal(1f64,1025f64,1f64)});
    return a.fold(fn(t)=>false,fn(e)=>e=="Distance scaling needs an invertible matrix") &&
        b.fold(fn(t)=>false,fn(e)=>e=="A sculpt affine needs usable distance and sampling scales") &&
        c.fold(fn(t)=>false,fn(e)=>e=="A sculpt affine needs usable distance and sampling scales");
}
fn rock(t:tr.Space)->Bool {
    let a=s.retain(s.makeSculpt());
    let stone=s.stone(s.resume(a),r.point(0.1f64,0.2f64,0.3f64),0.2f64,None,s.defaults());
    let z=tr.apply(s.retain(stone),tr.start(a),t);
    let p=s.ready(s.resume(z),8187);
    let q=r.place(pose(),r.point(0.2f64,0.25f64,0.3f64));
    let far=r.place(pose(),r.point(1f64,0.25f64,0.3f64));
    return near(t.scale,0.6943650748294123f64)&&near(t.envelope,1.5811388300841924f64) &&
        near(s.distance(p,r.point(0.9f64,2.15f64,3.3f64)),-0.1137733117846381f64) &&
        z.solids.map(fn(row)=>row.bump==0f64 && near(s.psd(p,row,q),-0.07749188025297075f64)&&
            near(s.psd(p,row,far),0.40731678928495807f64))==[true];
}
fn test_affine_noise_evaluates_in_original_coordinates()->Bool {
    return tr.affine(pose()).fold(fn(t)=>rock(t),fn(e)=>false);
}
fn build(before:s.Recipe)->s.Recipe {
    let center=r.point(0.1f64,0f64,0f64);
    let body=s.box(s.resume(before),center,None,r.point(0.1f64,0.05f64,0.15f64),0.02f64,None,s.brush(s.defaults()));
    let cut=s.ball(body,center,None,r.point(0.025f64,0.025f64,0.025f64),None,s.brush(s.Options{..s.defaults(),negative:true}));
    let ghost=s.ball(cut,r.point(1f64,1f64,0f64),None,r.point(0.1f64,0.1f64,0.1f64),None,s.brush(s.Options{..s.defaults(),ghost:true}));
    return s.retain(ghost);
}
fn localBox(row:s.Stamp)->Bool {
    let q=sdf.geometryBounds(row.part.geometry,r.point(0.1f64,0.05f64,0.15f64),false);
    return q.min==r.point(0.6875f64,1.9625f64,2.85f64)&&q.max==r.point(1.0125f64,2.0375f64,3.15f64);
}
fn check(t:tr.Space)->Bool {
    let a=s.retain(s.ball(s.makeSculpt(),r.zero(),None,r.point(0.2f64,0.2f64,0.2f64),None,s.brush(s.defaults())));
    let start=tr.start(a);
    let after=tr.apply(build(a),start,t);
    let p=s.ready(s.resume(after),8187);
    let all=tr.boundsSince(after,start).fold(fn(q)=>near(q.min.x,-0.4081138830084192f64)&&near(q.max.y,2.9081138830084194f64),fn(u)=>false);
    let visible=s.modelBounds(after,0f64).fold(fn(q)=>q.min.x== -0.2f64&&near(q.max.y,2.2958039891549813f64),fn(e)=>false);
    return all && visible && after.solids.drop(1).map(fn(row)=>localBox(row))==[true] &&
        near(s.distance(p,r.zero()),-0.2f64)&&near(s.distance(p,r.point(0.85f64,2f64,3f64)),0.01735912687073531f64);
}
fn test_affine_transforms_only_new_stamps_in_all_lists()->Bool {
    return tr.affine(pose()).fold(fn(t)=>check(t),fn(e)=>false);
}
// Slate Crossing physics/character.js biped tube and default foot with
// different bindings so the original winner at the ankle is observable.
fn tag(i:u32)->rig.Binding {
    return rig.Binding{joints:vec2(i,0),blend:None,palette:vec4(i,i,i,0),tones:3,bias:0f64,alpha:1.0,eye:false};
}
fn limb(t:tr.Space)->s.Recipe {
    let base=s.retain(s.Sculpt{..s.makeSculpt(),res:0.055f64,aoR:0.07f64,aoK:1.3f64});
    let o=s.brush(s.defaults());
    let shin=s.tube(s.resume(base),[r.point(0f64,0.2f64,0f64),r.zero()],0.05f64,0.04f64,Some(tag(2)),o);
    let foot=s.ball(shin,r.point(0.05f64,-0.04f64,0f64),None,r.point(0.1f64,0.05f64,0.06f64),Some(tag(3)),o);
    return tr.apply(s.retain(foot),tr.start(base),t);
}
fn test_affine_character_shin_and_foot_capture()->Bool {
    let recipe=tr.affine(pose()).fold(fn(t)=>limb(t),fn(e)=>s.retain(s.makeSculpt()));
    let result=s.bake(s.resume(recipe),builder.makeBuilder(8187,[0,1,2,3]));
    let rows=result.points;
    let start=rows.map(fn(p)=>p.center==vec3(0.9720833333333333,2.1375,3.0)&&p.normal.x== -0.9591516567036534);
    let mid=rows.map(fn(p)=>p.joints.x==2 && p.normal.z== -0.9983349007759825);
    let end=rows.map(fn(p)=>p.joints.x==3 && p.center==vec3(0.9273986653336463,1.9330769230769231,3.003500357481606));
    return length(rows)==160 && length(rows.filter(fn(p)=>p.joints.x==2))==94 &&
        start.at_or(0,false)&&mid.at_or(80,false)&&end.at_or(159,false);
}
fn tubeSamples(p:s.Stamp)->Bool {
    let a=sample.Endpoint{center:r.point(0f64,0.2f64,0f64),radius:0.05f64};
    let b=sample.Endpoint{center:r.zero(),radius:0.04f64};
    let pts=sdf.tubeSamples(p.part.geometry,a,b,0.055f64);
    let bounds=sdf.tubeBounds(p.part.geometry);
    return length(pts)==95 && near(pts.at_or(0,r.zero()).x,0.9720833333333333f64)&&
        near(pts.at_or(94,r.zero()).z,3.0087107056939333f64) &&
        near(bounds.min.x,0.915f64)&&near(bounds.max.x,1.1375f64)&&near(bounds.max.y,2.1875f64);
}
fn turned(p:s.Stamp)->Bool {
    let shape=p.part.geometry;
    let side=sdf.profileTimes(0.1f64,sdf.sourceSpacing(shape,0.055f64)).map(fn(t)=>0.05f64-0.02f64*t);
    let pts=sdf.profile(shape,0.1f64,side,0.05f64,0.03f64,0.055f64);
    return length(pts)==39 && near(pts.at_or(0,r.zero()).x,0.931875f64) && near(pts.at_or(38,r.zero()).z,2.989081608217859f64);
}
fn manual(t:tr.Space)->Bool {
    let base=s.lathe(s.makeSculpt(),r.zero(),None,0.1f64,0.05f64,0.03f64,0.05f64,None,s.brush(s.defaults()));
    let lathe=s.retain(base).solids.map(fn(p)=>turned(tr.transformStamp(p,t)));
    return limb(t).solids.take(1).map(fn(p)=>tubeSamples(p))==[true] && lathe==[true];
}
fn test_affine_tube_endpoints_and_profile_sampling()->Bool {
    return tr.affine(pose()).fold(fn(t)=>manual(t),fn(e)=>false);
}
