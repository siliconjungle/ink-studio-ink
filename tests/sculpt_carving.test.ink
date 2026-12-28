module Studio.SculptCarvingTests;
import "../src/sculpt_capture.ink" as s;
import "../src/geometry_profile.ink" as profile;
import "../src/rig.ink" as r;
import "../src/rig_bake.ink" as rig;
import "../src/splat_builder.ink" as builder;

// Original k3-shapes.revolve through a smooth group. The S.capture probe
// uses Slate Crossing physics/character.js's noisy top-ramp and jitter rules.
fn brush(o:s.Options,k:u32)->s.Brush {
    return s.Brush{..s.brush(o),top:Some(s.Top{min:0.25f64,colors:[k+5,k+6]})};
}
fn tag(k:u32)->Option<rig.Binding> {
    return Some(rig.Binding{joints:vec2(k,k),blend:None,palette:vec4(k+1,k+2,0,0),tones:2,bias:0f64,alpha:1.0,eye:false});
}
fn carved()->s.Prepared {
    let seed=s.Sculpt{..s.makeSculpt(),res:0.1f64,aoR:0.07f64,aoK:1.3f64};
    let g=s.grp(seed,0.025f64);
    let body=s.box(g.next,r.zero(),None,r.point(0.16f64,0.09f64,0.13f64),0.025f64,tag(1),brush(g.options,1));
    let lid=s.ball(body,r.point(0f64,0.085f64,0f64),None,r.point(0.14f64,0.07f64,0.11f64),tag(2),brush(g.options,2));
    let ring=[profile.uv(0f64,-0.25f64),profile.uv(0.058f64,-0.25f64),profile.uv(0.058f64,0.25f64),profile.uv(0f64,0.25f64)];
    let cutter=brush(s.Options{..s.defaults(),negative:true},3);
    return s.ready(s.revolve(lid,[ring],r.zero(),tag(3),cutter),8187);
}
fn near(a:f64,x:f64)->Bool {return a>x-1e-12f64&&a<x+1e-12f64;}
fn test_carved_axis_and_blended_lip()->Bool {
    let p=carved();
    return near(s.distance(p,r.zero()),0f64)&&near(s.distance(p,r.point(0.07f64,0.09f64,0f64)),-0.012f64)&&
        near(s.heightAt(p,0f64,0f64,1f64,0f64),0.16345000000000004f64)&&near(s.heightAt(p,0.08f64,0f64,1f64,0f64),0.15671968646233128f64);
}
fn test_carving_uses_winning_material_and_skin_tag()->Bool {
    let result=s.bakePrepared(carved(),builder.makeBuilder(8187,[0,1,2,3,4,5,6,7,8,9]));
    let rows=result.points;
    let cut=rows.filter(fn(p)=>p.joints.x==3);
    let first=cut.map(fn(p)=>p.palette.x==4&&p.center.z== -0.05866033230411892&&p.shade== -0.6352021227311343);
    let last=rows.map(fn(p)=>p.palette.x==7&&p.joints.x==2&&p.normal.y==0.7908133096146611&&p.shade== -0.25460434281207983);
    let owners=length(rows.filter(fn(p)=>p.joints.x==1))==42&&length(rows.filter(fn(p)=>p.joints.x==2))==15;
    return length(rows)==77 && owners && length(cut)==20 && length(rows.filter(fn(p)=>p.palette.x>5))==26 &&
        first.at_or(0,false)&&last.at_or(76,false);
}
