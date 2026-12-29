module Studio.GeometryRoutesHullTests;
import "../src/geometry_routes_hull.ink" as t;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_plans.ink" as plan;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn sample()->List<p.UV> {
    return [p.uv(3f64,0f64),p.uv(-1f64,1f64),p.uv(-1f64,-1f64),p.uv(0f64,0f64),p.uv(-1f64,-1f64)];
}
fn ring(value:Result<List<p.UV>,String>)->List<p.UV> {
    return value.fold(fn(rows)=>rows,fn(err)=>[]);
}
fn inside(bound:List<p.UV>,pt:p.UV,tolerance:f64)->Bool {
    var i:u32=0;
    var ok:Bool=length(bound)>=3;
    for a in bound {
        ok=ok && p.turn(a,plan.next(bound,i),pt)>= -tolerance;
        i=i+1;
    }
    return ok;
}
fn circles(points:List<p.UV>,bound:List<p.UV>)->Bool {
    var ok:Bool=true;
    for q in points {
        for i in 0..64 {
            let phi=v.tau()*f64_from_u32(i)/64f64;
            let at=p.uv(q.x+0.7f64*js.cos(phi),q.y+0.7f64*js.sin(phi));
            ok=ok && inside(bound,at,1e-8f64);
        }
    }
    return ok;
}
fn test_acute_hull()->Bool {
    let bare=ring(t.convexFootprint(sample(),0f64,None));
    let outline=ring(t.convexFootprint(sample(),0.7f64,None));
    return bare==[p.uv(-1f64,-1f64),p.uv(3f64,0f64),p.uv(-1f64,1f64)] &&
        length(outline)==10 && circles(sample(),outline);
}
fn ellipse(i:u32)->p.UV {
    let angle=f64_from_u32(i)*3.141592653589793f64/64f64;
    return p.uv(4f64+2.3f64*js.cos(angle),-5f64+0.8f64*js.sin(angle));
}
fn test_support_planes()->Bool {
    let points=p.indices(128).map(fn(i)=>ellipse(i));
    let dense=ring(t.convexFootprint(points,0.18f64,None));
    let coarse=ring(t.convexFootprint(points,0.18f64,Some(16)));
    return length(coarse)==16 && length(dense)==136 && length(dense)>length(coarse) &&
        foldl(dense,true,fn(q)=>fn(ok)=>ok && inside(coarse,q,1e-9f64));
}
fn test_hull_limits()->Bool {
    let invalid:Result<List<p.UV>,String>=Err("A clearance footprint needs finite XZ samples and a nonnegative margin");
    let a=p.uv(0f64,0f64);
    let b=p.uv(1f64,0f64);
    return t.convexFootprint([a,b,a],0f64,None)==Err("A clearance footprint needs noncollinear samples") &&
        t.convexFootprint([a,b,p.uv(0f64,1000001f64)],0f64,None)==invalid &&
        t.convexFootprint(sample(),-0.1f64,None)==invalid && t.convexFootprint(sample(),10001f64,None)==invalid &&
        t.convexFootprint(sample(),js.nan(),None)==invalid && t.convexFootprint(sample(),0f64,Some(0))==invalid &&
        t.convexFootprint(sample(),0f64,Some(257))==invalid && t.convexFootprint(buffer_fill(4097,a).freeze(),0f64,None)==invalid;
}
fn box()->List<p.UV> {return [p.uv(2f64,-1f64),p.uv(3f64,-1f64),p.uv(3f64,1f64),p.uv(2f64,1f64)];}
fn frame(result:Result<plan.Frame,String>)->plan.Frame {
    return result.fold(fn(x)=>x,fn(err)=>plan.frame(p.uv(0f64,0f64),0f64));
}
fn test_elevation_frame()->Bool {
    let f=frame(t.elevationFrame(p.uv(-0.3f64,0.4f64),1.5f64));
    let swept=ring(t.prismFootprint(f,box(),2f64,4f64,0f64,None));
    var ok:Bool=true;
    for y in [2f64,2.5f64,3f64,3.75f64,4f64] {
        for q in box() {
            let world=v.point(q.x,y,q.y);
            let local=plan.project(f,world);
            ok=ok && inside(swept,plan.vec(local),1e-8f64) && m.dist(plan.lift(f,local),world)<1e-9f64;
        }
    }
    let rise=t.grade(f,1.2f64).fold(fn(x)=>x,fn(err)=>0f64);
    let delta=v.sub(plan.lift(f,v.point(0.6f64,rise,-0.8f64)),plan.lift(f,v.zero()));
    let grade=delta.y/js.hypot(delta.x,delta.z);
    return m.abs(grade-1.2f64)<1e-8f64 && ok && length(swept)==6 && f.speed==0.5f64;
}
fn test_frame_limits()->Bool {
    let f=frame(t.elevationFrame(p.uv(1f64,0f64),0f64));
    let invalid:Result<plan.Frame,String>=Err("An elevation frame needs finite drift and datum");
    return t.elevationFrame(p.uv(0f64,js.infinity()),0f64)==invalid &&
        t.elevationFrame(p.uv(0f64,0f64),1000001f64)==invalid &&
        t.grade(f,0f64)==Err("Frame grade must be positive and finite") &&
        t.grade(f,js.infinity())==Err("Frame grade must be positive and finite") &&
        t.prismFootprint(f,box(),4f64,2f64,0f64,None)==Err("Frame footprints need a bounded ring and ordered heights") &&
        t.prismFootprint(f,box(),0f64,0f64,0f64,None)==Ok(box());
}
